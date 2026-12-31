/// 区间试听服务（对应需求文档 2.3 / 2.7 节、F-05 / TC-06）
///
/// 技术要点：
/// - just_audio 的 setFilePath + setClip(start, end) 仅试听 [Start, End] 选中区间；
/// - positionStream 实时回报相对选区起点的播放游标，到达 End 时 processingState.completed
///   自动 stop() 并复位到选区起点；
/// - 拖动滑块时先 pause()，再按 80ms 防抖重设 clip（文档 2.7 避坑规范 2），
///   防止高频 seek 引起 Android ExoPlayer / iOS AVPlayer 解码器卡死；
/// - 配合 main.dart 中 AudioSessionConfiguration.music()，iOS 静音键拨下仍可出声。
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:just_audio/just_audio.dart';

import '../../core/constants/audio_constants.dart';

enum PreviewPlaybackState { idle, loading, playing, paused }

class PreviewPlayerSnapshot {
  const PreviewPlayerSnapshot({
    this.state = PreviewPlaybackState.idle,
    this.positionMs = 0,
    this.errorMessage,
  });

  final PreviewPlaybackState state;

  /// 相对选区起点的播放进度（毫秒），游标绝对位置 = startMs + positionMs
  final int positionMs;
  final String? errorMessage;

  PreviewPlayerSnapshot copyWith({
    PreviewPlaybackState? state,
    int? positionMs,
    String? errorMessage,
    bool clearError = false,
  }) => PreviewPlayerSnapshot(
    state: state ?? this.state,
    positionMs: positionMs ?? this.positionMs,
    errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
  );
}

/// 试听控制器抽象接口，便于单元测试注入 Fake 实现
abstract class PreviewPlayerController {
  Stream<PreviewPlayerSnapshot> get snapshotStream;
  PreviewPlayerSnapshot get snapshot;
  Future<void> play(String path, {required int startMs, required int endMs});
  Future<void> pause();
  Future<void> resume();
  Future<void> stop();

  /// 拖动播放游标：定位到当前试听区间内相对起点 [positionMs] 毫秒处
  /// （播放中从目标位置继续播放，暂停中仅移动位置保持暂停）
  Future<void> seekTo(int positionMs);
  void scheduleRangeUpdate({
    required String path,
    required int startMs,
    required int endMs,
  });
  Future<void> dispose();
}

class PreviewPlayerService implements PreviewPlayerController {
  PreviewPlayerService({AudioPlayer? player})
    : _player = player ?? AudioPlayer() {
    _playerStateSub = _player.playerStateStream.listen(_handlePlayerState);
    _positionSub = _player.positionStream.listen(_handlePosition);
  }

  final AudioPlayer _player;
  late final StreamSubscription<PlayerState> _playerStateSub;
  late final StreamSubscription<Duration> _positionSub;
  final StreamController<PreviewPlayerSnapshot> _snapshotController =
      StreamController<PreviewPlayerSnapshot>.broadcast();

  @override
  Stream<PreviewPlayerSnapshot> get snapshotStream =>
      _snapshotController.stream;

  @override
  PreviewPlayerSnapshot get snapshot => _snapshot;

  String? _loadedPath;
  int _startMs = 0;
  int _endMs = 0;
  int _generation = 0;
  bool _clipReady = false;
  Timer? _seekTimer;
  PreviewPlayerSnapshot _snapshot = const PreviewPlayerSnapshot();

  /// 加载选区并播放；startMs/endMs 为音频绝对毫秒
  @override
  Future<void> play(String path, {required int startMs, required int endMs}) =>
      _loadClip(path, startMs: startMs, endMs: endMs, autoPlay: true);

  /// 暂停当前试听
  @override
  Future<void> pause() async {
    await _player.pause();
  }

  /// 继续播放当前已加载的选区
  @override
  Future<void> resume() async {
    if (!_clipReady) return;
    if (_player.processingState == ProcessingState.completed) {
      await _player.seek(Duration.zero);
    }
    await _player.play();
  }

  /// 停止并复位游标到选区起点
  @override
  Future<void> stop() async {
    _seekTimer?.cancel();
    _generation++;
    await _player.pause();
    if (_clipReady) {
      await _player.seek(Duration.zero);
    }
    _emit(state: PreviewPlaybackState.idle, positionMs: 0);
  }

  /// 拖动播放游标 seek：坐标为相对选区起点的毫秒数（0 .. end-start）
  @override
  Future<void> seekTo(int positionMs) async {
    if (!_clipReady) return;
    final maxMs = math.max(0, _endMs - _startMs);
    final target = positionMs.clamp(0, maxMs);
    await _player.seek(Duration(milliseconds: target));
    _emit(state: _snapshot.state, positionMs: target);
  }

  /// 拖动滑块时调用：立刻暂停，80ms 防抖后按新区间重设 clip 并复位游标
  @override
  void scheduleRangeUpdate({
    required String path,
    required int startMs,
    required int endMs,
  }) {
    _seekTimer?.cancel();
    _generation++;
    if (_snapshot.state == PreviewPlaybackState.playing) {
      unawaited(pause());
      _emit(
        state: PreviewPlaybackState.paused,
        positionMs: _snapshot.positionMs,
      );
    }
    _seekTimer = Timer(
      const Duration(milliseconds: kPreviewSeekDebounceMs),
      () => unawaited(
        _loadClip(path, startMs: startMs, endMs: endMs, autoPlay: false),
      ),
    );
  }

  Future<void> _loadClip(
    String path, {
    required int startMs,
    required int endMs,
    required bool autoPlay,
  }) async {
    _seekTimer?.cancel();
    final generation = ++_generation;
    await _player.pause();
    if (generation != _generation) return;

    _startMs = startMs;
    _endMs = endMs;
    _clipReady = false;
    _emit(state: PreviewPlaybackState.loading, positionMs: 0, clearError: true);

    try {
      if (_loadedPath != path) {
        await _player.setFilePath(path);
        _loadedPath = path;
      }
      if (generation != _generation) return;

      await _player.setClip(
        start: Duration(milliseconds: startMs),
        end: Duration(milliseconds: endMs),
      );
      if (generation != _generation) return;

      await _player.seek(Duration.zero);
      if (generation != _generation) return;
      _clipReady = true;

      if (autoPlay) {
        await _player.play();
      } else {
        _emit(state: PreviewPlaybackState.idle, positionMs: 0);
      }
    } catch (e) {
      if (generation != _generation) return;
      _clipReady = false;
      _emit(
        state: PreviewPlaybackState.idle,
        positionMs: 0,
        errorMessage: '试听加载失败，请重试：$e',
      );
    }
  }

  void _handlePosition(Duration position) {
    if (_snapshot.state != PreviewPlaybackState.playing) return;
    final maxMs = math.max(0, _endMs - _startMs);
    _emit(
      state: PreviewPlaybackState.playing,
      positionMs: position.inMilliseconds.clamp(0, maxMs),
    );
  }

  void _handlePlayerState(PlayerState playerState) {
    switch (playerState.processingState) {
      case ProcessingState.completed:
        // 到达 End 自动停止并复位（TC-06）
        unawaited(stop());
        break;
      case ProcessingState.buffering:
        if (_snapshot.state == PreviewPlaybackState.playing) {
          _emit(
            state: PreviewPlaybackState.loading,
            positionMs: _snapshot.positionMs,
          );
        }
        break;
      case ProcessingState.ready:
        if (playerState.playing &&
            _snapshot.state != PreviewPlaybackState.playing) {
          _emit(
            state: PreviewPlaybackState.playing,
            positionMs: _snapshot.positionMs,
          );
        } else if (!playerState.playing &&
            _snapshot.state == PreviewPlaybackState.playing) {
          _emit(
            state: PreviewPlaybackState.paused,
            positionMs: _snapshot.positionMs,
          );
        }
        break;
      case ProcessingState.idle:
      case ProcessingState.loading:
        break;
    }
  }

  void _emit({
    required PreviewPlaybackState state,
    required int positionMs,
    String? errorMessage,
    bool clearError = false,
  }) {
    _snapshot = _snapshot.copyWith(
      state: state,
      positionMs: positionMs,
      errorMessage: errorMessage,
      clearError: clearError,
    );
    if (!_snapshotController.isClosed) {
      _snapshotController.add(_snapshot);
    }
  }

  @override
  Future<void> dispose() async {
    _seekTimer?.cancel();
    _generation++;
    await _playerStateSub.cancel();
    await _positionSub.cancel();
    await _snapshotController.close();
    await _player.dispose();
  }
}
