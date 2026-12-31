/// 主轨道整体顺序试听服务（F-07 / F-09）
///
/// 按主轨道当前片段顺序，使用与导出一致的 FFmpeg 滤镜链
/// （裁剪、跨格式归一化、音量 0%~200%、淡入淡出、拼接）合成临时试听文件，
/// 再用 just_audio 播放，保证「听到的即导出的」与各自设置严格一致。
/// 合成结果按片段内容签名缓存：片段未修改时再次试听/暂停继续/反复播放直接复用上次
/// 合成文件，不再重复合成；片段变化时由 [invalidate] 清除缓存并隐藏整合条。
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:just_audio/just_audio.dart' hide AudioSource;

import '../../core/utils/clip_timeline.dart';
import '../../core/utils/file_cache_manager.dart';
import '../../domain/models/audio_clip.dart';
import '../../domain/models/audio_source.dart';
import '../../domain/models/export_config.dart';
import '../../domain/repositories/audio_engine.dart';
import '../engine/ffmpeg_audio_engine.dart';

enum TimelinePlaybackState { idle, loading, playing, paused }

class TimelinePlayerSnapshot {
  const TimelinePlayerSnapshot({
    this.state = TimelinePlaybackState.idle,
    this.positionMs = 0,
    this.activeClipId,
    this.renderProgress = 0,
    this.errorMessage,
    this.synthesized = false,
  });

  final TimelinePlaybackState state;

  /// 全局时间轴位置（毫秒）
  final int positionMs;

  /// 当前正在播放的片段 ID
  final String? activeClipId;

  /// 合成渲染进度 [0..1]
  final double renderProgress;
  final String? errorMessage;

  /// 当前片段内容是否已有可复用的合成结果（整合条常显条件）
  final bool synthesized;

  TimelinePlayerSnapshot copyWith({
    TimelinePlaybackState? state,
    int? positionMs,
    String? activeClipId,
    double? renderProgress,
    String? errorMessage,
    bool? synthesized,
    bool clearActiveClipId = false,
    bool clearError = false,
  }) => TimelinePlayerSnapshot(
    state: state ?? this.state,
    positionMs: positionMs ?? this.positionMs,
    activeClipId: clearActiveClipId
        ? null
        : (activeClipId ?? this.activeClipId),
    renderProgress: renderProgress ?? this.renderProgress,
    errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    synthesized: synthesized ?? this.synthesized,
  );
}

/// 主轨道试听控制器抽象接口，便于单元测试注入 Fake 实现
abstract class TimelinePlayerController {
  Stream<TimelinePlayerSnapshot> get snapshotStream;
  TimelinePlayerSnapshot get snapshot;
  Future<void> play(List<AudioClip> clips, List<AudioSource> sources);
  Future<void> pause();
  Future<void> resume();
  Future<void> stop();

  /// 拖动整合条定位到时间轴 [positionMs] 毫秒处
  /// （播放中从目标位置继续播放，暂停中仅移动位置保持暂停）
  Future<void> seekTo(int positionMs);

  /// 片段发生变化时清空合成缓存并回到未合成状态
  Future<void> invalidate();
  Future<void> dispose();
}

class TimelinePreviewService implements TimelinePlayerController {
  TimelinePreviewService({AudioPlayer? player, AudioEngine? engine})
    : _player = player ?? AudioPlayer(),
      _engine = engine ?? FfmpegAudioEngine() {
    _playerStateSub = _player.playerStateStream.listen(_handlePlayerState);
    _positionSub = _player.positionStream.listen(_handlePosition);
  }

  final AudioPlayer _player;
  final AudioEngine _engine;
  late final StreamSubscription<PlayerState> _playerStateSub;
  late final StreamSubscription<Duration> _positionSub;
  final StreamController<TimelinePlayerSnapshot> _snapshotController =
      StreamController<TimelinePlayerSnapshot>.broadcast();

  @override
  Stream<TimelinePlayerSnapshot> get snapshotStream =>
      _snapshotController.stream;

  @override
  TimelinePlayerSnapshot get snapshot => _snapshot;

  TimelinePlayerSnapshot _snapshot = const TimelinePlayerSnapshot();
  List<AudioClip> _clips = const [];
  List<AudioSource> _sources = const [];

  /// 已合成的试听缓存文件与对应片段签名
  String? _cachePath;
  String? _cacheSignature;

  /// 当前已加载到 just_audio 的文件路径
  String? _loadedPath;

  /// 下一次播放/继续时的起始时间轴位置（毫秒）
  int _startPositionMs = 0;
  int _generation = 0;

  int get _totalMs => _clips.fold<int>(0, (sum, clip) => sum + clip.durationMs);

  /// 测试可注入缓存目录（默认使用应用私有持久数据目录）
  @visibleForTesting
  static Directory? debugCacheDir;

  static Future<Directory> _cacheDir() async =>
      debugCacheDir ?? await FileCacheManager.dataDir;

  static String _cacheFilePath(Directory dir) =>
      '${dir.path}/timeline_preview.m4a';
  static String _sigFilePath(Directory dir) =>
      '${dir.path}/timeline_preview.sig';

  /// 判断持久化的合成缓存是否与当前片段完全一致（重启后恢复整合条/直接复用）
  static Future<bool> hasValidCache({
    required List<AudioClip> clips,
    required List<AudioSource> sources,
  }) async {
    if (clips.isEmpty) return false;
    try {
      final dir = await _cacheDir();
      final cacheFile = File(_cacheFilePath(dir));
      final sigFile = File(_sigFilePath(dir));
      if (!await cacheFile.exists() || !await sigFile.exists()) return false;
      if (await cacheFile.length() <= 0) return false;
      final saved = (await sigFile.readAsString()).trim();
      return saved == timelineSignature(clips, sources);
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> play(List<AudioClip> clips, List<AudioSource> sources) async {
    final generation = ++_generation;
    await _player.stop();
    _loadedPath = null;
    if (generation != _generation) return;

    _clips = List.unmodifiable(clips);
    _sources = List.unmodifiable(sources);
    if (_clips.isEmpty) {
      await _deleteCacheFile();
      _startPositionMs = 0;
      _emit(const TimelinePlayerSnapshot());
      return;
    }

    final sourceMap = {for (final s in sources) s.id: s};
    for (final clip in _clips) {
      if (!sourceMap.containsKey(clip.sourceId)) {
        _emit(
          TimelinePlayerSnapshot(
            synthesized: _hasCache,
            errorMessage: '源文件已失效，请重新导入后再试',
          ),
        );
        return;
      }
    }

    final signature = timelineSignature(_clips, _sources);
    final dataDir = await _cacheDir();
    final cacheFilePath = _cacheFilePath(dataDir);
    final sigFile = File(_sigFilePath(dataDir));
    var cacheHit = false;
    final cachedPath = _cachePath;
    if (cachedPath != null && _cacheSignature == signature) {
      cacheHit = await File(cachedPath).exists();
    }
    // 重启后内存缓存为空，但持久目录中的合成文件与签名匹配时直接复用
    if (!cacheHit) {
      final cacheFile = File(cacheFilePath);
      if (await cacheFile.exists() && await sigFile.exists()) {
        final saved = (await sigFile.readAsString()).trim();
        if (saved == signature && await cacheFile.length() > 0) {
          cacheHit = true;
          _cachePath = cacheFilePath;
          _cacheSignature = signature;
        }
      }
    }

    if (!cacheHit) {
      _emit(
        const TimelinePlayerSnapshot(
          state: TimelinePlaybackState.loading,
          renderProgress: 0,
        ),
      );
      final tmpPath = '${dataDir.path}/timeline_preview.tmp.m4a';
      try {
        await FileCacheManager.deleteIfExists(tmpPath);
        if (generation != _generation) return;
        await _engine.export(
          clips: _clips,
          sources: _sources,
          config: const ExportConfig(
            format: ExportFormat.m4a,
            bitrate: ExportBitrate.kbps128,
            outputFileName: 'timeline_preview',
          ),
          outputPath: tmpPath,
          onProgress: (progress) {
            if (generation != _generation) return;
            _emit(
              _snapshot.copyWith(
                state: TimelinePlaybackState.loading,
                renderProgress: progress,
                clearError: true,
              ),
            );
          },
        );
        if (generation != _generation) {
          await FileCacheManager.deleteIfExists(tmpPath);
          return;
        }

        final cacheFile = File(cacheFilePath);
        if (await cacheFile.exists()) await cacheFile.delete();
        await File(tmpPath).rename(cacheFilePath);
        await sigFile.writeAsString(signature, flush: true);
        _cachePath = cacheFilePath;
        _cacheSignature = signature;
        _startPositionMs = 0;
      } catch (e) {
        await FileCacheManager.deleteIfExists(tmpPath);
        if (generation != _generation) return;
        await _deleteCacheFile();
        _emit(TimelinePlayerSnapshot(errorMessage: '主轨道试听失败，请重试：$e'));
        return;
      }
    }
    if (generation != _generation) return;

    final path = _cachePath!;
    _startPositionMs = _startPositionMs.clamp(0, _totalMs);
    _emit(
      TimelinePlayerSnapshot(
        state: TimelinePlaybackState.loading,
        positionMs: _startPositionMs,
        renderProgress: 1,
        synthesized: true,
        activeClipId: clipAtPosition(_clips, _startPositionMs)?.clipId,
      ),
    );
    try {
      await _player.setFilePath(path);
      _loadedPath = path;
      if (generation != _generation) return;
      if (_startPositionMs > 0) {
        await _player.seek(Duration(milliseconds: _startPositionMs));
        if (generation != _generation) return;
      }
      await _player.play();
    } catch (e) {
      if (generation != _generation) return;
      await _deleteCacheFile();
      _loadedPath = null;
      _startPositionMs = 0;
      _emit(TimelinePlayerSnapshot(errorMessage: '主轨道试听失败，请重试：$e'));
    }
  }

  @override
  Future<void> pause() async {
    if (_cachePath == null) return;
    await _player.pause();
    _emit(
      _snapshot.copyWith(
        state: TimelinePlaybackState.paused,
        synthesized: true,
      ),
    );
  }

  @override
  Future<void> resume() async {
    final path = _cachePath;
    if (path == null) return;
    try {
      if (_loadedPath != path) {
        await _player.setFilePath(path);
        _loadedPath = path;
      }
      if (_player.processingState == ProcessingState.completed) {
        _startPositionMs = 0;
        await _player.seek(Duration.zero);
      }
      await _player.play();
    } catch (e) {
      await _deleteCacheFile();
      _loadedPath = null;
      _startPositionMs = 0;
      _emit(TimelinePlayerSnapshot(errorMessage: '主轨道试听失败，请重试：$e'));
    }
  }

  @override
  Future<void> stop() async {
    _generation++;
    await _player.stop();
    _loadedPath = null;
    _startPositionMs = 0;
    // 保留合成缓存与 synthesized 状态：片段未变化时整合条常显且下次可直接复用
    _emit(TimelinePlayerSnapshot(synthesized: _hasCache));
  }

  @override
  Future<void> seekTo(int positionMs) async {
    final path = _cachePath;
    if (path == null || _clips.isEmpty) return;
    final total = _totalMs;
    final target = positionMs.clamp(0, total);
    final activeClipId = clipAtPosition(_clips, target)?.clipId;
    _startPositionMs = target;

    if (_snapshot.state == TimelinePlaybackState.idle ||
        _snapshot.state == TimelinePlaybackState.loading) {
      // 未在播放：仅记录位置，下次播放从该处开始
      _emit(
        _snapshot.copyWith(
          positionMs: target,
          activeClipId: activeClipId,
          clearActiveClipId: activeClipId == null,
          synthesized: true,
        ),
      );
      return;
    }

    try {
      if (_loadedPath != path ||
          _player.processingState == ProcessingState.idle) {
        await _player.setFilePath(path);
        _loadedPath = path;
      }
      await _player.seek(Duration(milliseconds: target));
    } catch (_) {
      // 定位失败保持原播放状态
    }
    _emit(
      _snapshot.copyWith(
        positionMs: target,
        activeClipId: activeClipId,
        clearActiveClipId: activeClipId == null,
        synthesized: true,
      ),
    );
  }

  @override
  Future<void> invalidate() async {
    _generation++;
    await _player.stop();
    _loadedPath = null;
    _clips = const [];
    _sources = const [];
    _startPositionMs = 0;
    await _deleteCacheFile();
    _emit(const TimelinePlayerSnapshot());
  }

  bool get _hasCache {
    final path = _cachePath;
    if (path == null) return false;
    return File(path).existsSync();
  }

  Future<void> _deleteCacheFile() async {
    final path = _cachePath;
    _cachePath = null;
    _cacheSignature = null;
    if (path != null) {
      await FileCacheManager.deleteIfExists(path);
    }
    try {
      final dir = await _cacheDir();
      await FileCacheManager.deleteIfExists(_cacheFilePath(dir));
      await FileCacheManager.deleteIfExists(_sigFilePath(dir));
      await FileCacheManager.deleteIfExists(
        '${dir.path}/timeline_preview.tmp.m4a',
      );
    } catch (_) {
      // 忽略缓存清理失败
    }
  }

  void _handlePosition(Duration position) {
    if (_snapshot.state != TimelinePlaybackState.playing) return;
    final positionMs = position.inMilliseconds.clamp(0, _totalMs);
    final clip = clipAtPosition(_clips, positionMs);
    _emit(
      _snapshot.copyWith(
        positionMs: positionMs,
        activeClipId: clip?.clipId,
        clearActiveClipId: clip == null,
      ),
    );
  }

  void _handlePlayerState(PlayerState playerState) {
    switch (playerState.processingState) {
      case ProcessingState.completed:
        unawaited(stop());
        break;
      case ProcessingState.buffering:
        if (_snapshot.state == TimelinePlaybackState.playing) {
          _emit(_snapshot.copyWith(state: TimelinePlaybackState.loading));
        }
        break;
      case ProcessingState.ready:
        if (playerState.playing &&
            _snapshot.state != TimelinePlaybackState.playing) {
          _emit(
            _snapshot.copyWith(
              state: TimelinePlaybackState.playing,
              renderProgress: 1,
              synthesized: true,
              clearError: true,
            ),
          );
        } else if (!playerState.playing &&
            _snapshot.state == TimelinePlaybackState.playing) {
          _emit(_snapshot.copyWith(state: TimelinePlaybackState.paused));
        }
        break;
      case ProcessingState.idle:
      case ProcessingState.loading:
        break;
    }
  }

  void _emit(TimelinePlayerSnapshot snapshot) {
    _snapshot = snapshot;
    if (!_snapshotController.isClosed) {
      _snapshotController.add(_snapshot);
    }
  }

  @override
  Future<void> dispose() async {
    _generation++;
    await _playerStateSub.cancel();
    await _positionSub.cancel();
    await _player.stop();
    // 退出/释放时保留持久化合成缓存，供下次启动直接复用
    _loadedPath = null;
    _cachePath = null;
    _cacheSignature = null;
    await _snapshotController.close();
    await _player.dispose();
  }
}
