/// 主轨道片段状态（对应需求文档 2.1 Application 状态编排层、F-06 / F-07 / F-09）
///
/// 非破坏性裁剪：主轨道只保存 AudioClip（sourceId + 起止时间戳 + 音量/淡入淡出），
/// 源文件按 sourceId 缓存在 state.sources，不复制大音频文件。
/// 列表顺序即导出顺序；最多 kMaxSpliceClips 段。
/// 播放状态（playingClipId + playbackState）统一由 PreviewPlayerSnapshot 驱动，
/// 保证主轨道片段与底部操作框的播放按钮图标始终与真实状态一致。
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/audio_constants.dart';
import '../../core/errors/app_exception.dart';
import '../../core/utils/audio_playback_coordinator.dart';
import '../../core/utils/clip_range.dart';
import '../../core/utils/audio_filters.dart';
import '../../core/utils/undo_focus.dart';
import '../../core/utils/undo_redo_stack.dart';
import '../../domain/models/audio_clip.dart';
import '../../domain/models/audio_source.dart';
import '../../infrastructure/player/clip_preview_render_service.dart';
import '../../infrastructure/player/preview_player_service.dart';
import '../../infrastructure/player/timeline_preview_service.dart';
import '../../infrastructure/storage/workbench_storage.dart';

/// 主轨道片段试听播放器
final splicePlayerProvider = Provider<PreviewPlayerController>((ref) {
  final service = PreviewPlayerService();
  ref.onDispose(service.dispose);
  return service;
});

/// 主轨道整体顺序试听播放器
final mainTrackPlayerProvider = Provider<TimelinePlayerController>((ref) {
  final service = TimelinePreviewService();
  ref.onDispose(service.dispose);
  return service;
});

/// 单段片段带滤镜（变速/变调/人声清理）试听预合成服务
final clipPreviewRenderServiceProvider = Provider<ClipPreviewRenderService>(
  (ref) => ClipPreviewRenderService(),
);

class SpliceState {
  final List<AudioClip> clips;

  /// 按 sourceId 缓存的源文件（非破坏性裁剪的核心）
  final Map<String, AudioSource> sources;

  /// 当前激活试听的片段 ID（与 playbackState 一起决定按钮图标）
  final String? playingClipId;
  final PreviewPlaybackState playbackState;
  final int playbackPositionMs;

  /// 主轨道整体试听状态
  final TimelinePlaybackState timelineState;
  final int timelinePositionMs;
  final String? timelineActiveClipId;
  final double timelineRenderProgress;

  /// 片段未变化且已合成过试听文件（整合条常显条件，片段变化后失效）
  final bool timelineSynthesized;
  final bool canUndo;
  final bool canRedo;
  final String? errorMessage;

  const SpliceState({
    this.clips = const [],
    this.sources = const {},
    this.playingClipId,
    this.playbackState = PreviewPlaybackState.idle,
    this.playbackPositionMs = 0,
    this.timelineState = TimelinePlaybackState.idle,
    this.timelinePositionMs = 0,
    this.timelineActiveClipId,
    this.timelineRenderProgress = 0,
    this.timelineSynthesized = false,
    this.canUndo = false,
    this.canRedo = false,
    this.errorMessage,
  });

  int get totalDurationMs =>
      clips.fold<int>(0, (sum, clip) => sum + clip.durationMs);

  AudioSource? sourceOf(AudioClip clip) => sources[clip.sourceId];

  bool isPlayingClip(String clipId) =>
      playingClipId == clipId && playbackState == PreviewPlaybackState.playing;

  bool isTimelineClipActive(String clipId) =>
      timelineActiveClipId == clipId &&
      timelineState == TimelinePlaybackState.playing;

  SpliceState copyWith({
    List<AudioClip>? clips,
    Map<String, AudioSource>? sources,
    String? playingClipId,
    PreviewPlaybackState? playbackState,
    int? playbackPositionMs,
    TimelinePlaybackState? timelineState,
    int? timelinePositionMs,
    String? timelineActiveClipId,
    double? timelineRenderProgress,
    bool? timelineSynthesized,
    bool? canUndo,
    bool? canRedo,
    String? errorMessage,
    bool clearPlayingClipId = false,
    bool clearTimelineActiveClipId = false,
    bool clearError = false,
  }) => SpliceState(
    clips: clips ?? this.clips,
    sources: sources ?? this.sources,
    playingClipId: clearPlayingClipId
        ? null
        : (playingClipId ?? this.playingClipId),
    playbackState: playbackState ?? this.playbackState,
    playbackPositionMs: playbackPositionMs ?? this.playbackPositionMs,
    timelineState: timelineState ?? this.timelineState,
    timelinePositionMs: timelinePositionMs ?? this.timelinePositionMs,
    timelineActiveClipId: clearTimelineActiveClipId
        ? null
        : (timelineActiveClipId ?? this.timelineActiveClipId),
    timelineRenderProgress:
        timelineRenderProgress ?? this.timelineRenderProgress,
    timelineSynthesized: timelineSynthesized ?? this.timelineSynthesized,
    canUndo: canUndo ?? this.canUndo,
    canRedo: canRedo ?? this.canRedo,
    errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
  );
}

class SpliceNotifier extends Notifier<SpliceState> {
  /// 滑块调参等高频操作写入防抖
  static const Duration persistDebounce = Duration(milliseconds: 300);

  int _clipSeq = 0;
  final UndoRedoStack<SpliceState> _undoStack = UndoRedoStack<SpliceState>();
  bool _disposed = false;
  bool _restoreStarted = false;
  bool _persisting = false;
  bool _persistQueued = false;
  Timer? _persistTimer;

  @override
  SpliceState build() {
    // build 若因依赖变化重跑会触发上一次 onDispose，需重置；仅真正销毁时保持 true
    _disposed = false;
    ref.onDispose(() {
      _persistTimer?.cancel();
      _persistTimer = null;
      _disposed = true;
    });
    final player = ref.read(splicePlayerProvider);
    final subscription = player.snapshotStream.listen(_onPlayerSnapshot);
    ref.onDispose(subscription.cancel);

    final timelinePlayer = ref.read(mainTrackPlayerProvider);
    final timelineSubscription = timelinePlayer.snapshotStream.listen(
      _onTimelineSnapshot,
    );
    ref.onDispose(timelineSubscription.cancel);
    if (!_restoreStarted) {
      _restoreStarted = true;
      unawaited(_restoreWorkbench());
    }
    return SpliceState(
      canUndo: _undoStack.canUndo,
      canRedo: _undoStack.canRedo,
    );
  }

  /// 在可变操作前记录当前状态快照；连续滑块调参由 [UndoRedoStack] 合并为一步
  void _recordUndo({String? key}) {
    _undoStack.record(state, key: key);
    ref.read(undoFocusProvider.notifier).select(UndoOwner.splice);
    _syncUndoFlags();
  }

  void _syncUndoFlags() {
    state = state.copyWith(
      canUndo: _undoStack.canUndo,
      canRedo: _undoStack.canRedo,
    );
  }

  Future<void> _stopAllPlayback() async {
    await stopPlayback();
    await stopTimelinePlayback();
  }

  void _applyUndoSnapshot(SpliceState snapshot) {
    _invalidateTimelinePlayback();
    state = state.copyWith(
      clips: List<AudioClip>.from(snapshot.clips),
      sources: Map<String, AudioSource>.from(snapshot.sources),
      clearError: true,
    );
    _syncUndoFlags();
    _schedulePersist(immediate: true);
  }

  /// 撤销一步（覆盖增删片段、排序、裁剪区间与音量/淡入淡出调参）
  Future<void> undo() async {
    final previous = _undoStack.undo(state);
    if (previous == null) return;
    await _stopAllPlayback();
    _applyUndoSnapshot(previous);
  }

  /// 重做一步
  Future<void> redo() async {
    final next = _undoStack.redo(state);
    if (next == null) return;
    await _stopAllPlayback();
    _applyUndoSnapshot(next);
  }

  /// 启动时恢复主轨道片段与源缓存；片段未变且合成缓存有效时同时恢复整合条
  Future<void> _restoreWorkbench() async {
    try {
      final data = await ref.read(workbenchStorageProvider).loadSplice();
      if (_disposed || data == null) return;
      if (state.clips.isNotEmpty || state.sources.isNotEmpty) return;
      final sources = <String, AudioSource>{};
      var droppedSource = false;
      for (final source in data.sources) {
        if (await File(source.cachedPath).exists()) {
          sources[source.id] = source;
        } else {
          droppedSource = true;
        }
      }
      if (_disposed || state.clips.isNotEmpty || state.sources.isNotEmpty) {
        return;
      }
      final clips = List<AudioClip>.from(data.clips);
      state = state.copyWith(clips: clips, sources: sources, clearError: true);
      var synthesized = false;
      if (clips.isNotEmpty) {
        synthesized = await TimelinePreviewService.hasValidCache(
          clips: clips,
          sources: sources.values.toList(),
        );
      }
      if (_disposed || state.clips.length != clips.length) return;
      state = state.copyWith(timelineSynthesized: synthesized);
      if (droppedSource) _schedulePersist(immediate: true);
    } catch (_) {
      // 读取失败保持空主轨道，不影响使用
    }
  }

  void _schedulePersist({bool immediate = false}) {
    _persistTimer?.cancel();
    if (immediate) {
      _persistTimer = null;
      unawaited(_persist());
      return;
    }
    _persistTimer = Timer(persistDebounce, () {
      _persistTimer = null;
      unawaited(_persist());
    });
  }

  /// 立即写入尚未落盘的防抖数据（切后台 / 离开页面前调用）
  Future<void> flush() async {
    _persistTimer?.cancel();
    _persistTimer = null;
    await _persist();
  }

  /// 合并并发写入：拖动滑块等高频修改期间仅保留最新一次落盘
  Future<void> _persist() async {
    if (_disposed) return;
    if (_persisting) {
      _persistQueued = true;
      return;
    }
    _persisting = true;
    try {
      do {
        _persistQueued = false;
        final data = SpliceWorkbenchData(
          clips: List<AudioClip>.from(state.clips),
          sources: state.sources.values.toList(),
        );
        await ref.read(workbenchStorageProvider).saveSplice(data);
      } while (_persistQueued && !_disposed);
    } catch (_) {
      // 持久化失败不阻塞当前操作
    } finally {
      _persisting = false;
    }
  }

  /// 播放器状态是唯一事实来源：idle 时清除激活片段，其余状态保持 playingClipId
  void _onPlayerSnapshot(PreviewPlayerSnapshot snapshot) {
    if (snapshot.state == PreviewPlaybackState.idle) {
      ref.read(audioPlaybackCoordinatorProvider).end(kSpliceClipOwner);
    }
    state = state.copyWith(
      playbackState: snapshot.state,
      playbackPositionMs: snapshot.positionMs,
      clearPlayingClipId: snapshot.state == PreviewPlaybackState.idle,
      errorMessage: snapshot.errorMessage,
      clearError: snapshot.errorMessage == null,
    );
  }

  void _onTimelineSnapshot(TimelinePlayerSnapshot snapshot) {
    if (snapshot.state == TimelinePlaybackState.idle) {
      ref.read(audioPlaybackCoordinatorProvider).end(kTimelineOwner);
    }
    state = state.copyWith(
      timelineState: snapshot.state,
      timelinePositionMs: snapshot.positionMs,
      timelineActiveClipId: snapshot.activeClipId,
      timelineRenderProgress: snapshot.renderProgress,
      timelineSynthesized: snapshot.synthesized,
      clearTimelineActiveClipId: snapshot.activeClipId == null,
      errorMessage: snapshot.errorMessage,
      clearError: snapshot.errorMessage == null,
    );
  }

  /// 片段顺序或参数变化时终止旧的整轨试听并清除合成缓存与整合条，
  /// 避免播放过期内容，且下次试听需重新合成
  void _invalidateTimelinePlayback() {
    final needsInvalidate =
        state.timelineState != TimelinePlaybackState.idle ||
        state.timelineSynthesized ||
        state.timelinePositionMs != 0;
    if (needsInvalidate) {
      state = state.copyWith(
        timelineState: TimelinePlaybackState.idle,
        timelinePositionMs: 0,
        timelineRenderProgress: 0,
        timelineSynthesized: false,
        clearTimelineActiveClipId: true,
      );
      unawaited(ref.read(mainTrackPlayerProvider).invalidate());
    }
  }

  /// 保存当前裁剪区间为待拼片段，返回新片段 ID。
  /// 超过队列上限或区间非法时抛 [AppException]。
  String addClip({
    required AudioSource source,
    required int startMs,
    required int endMs,
    double volume = kDefaultClipVolume,
    int fadeInMs = kDefaultFadeDurationMs,
    int fadeOutMs = kDefaultFadeDurationMs,
    double speed = kDefaultClipSpeed,
    int pitchSemitones = kDefaultPitchSemitones,
    VoiceCleanupLevel voiceCleanup = VoiceCleanupLevel.off,
  }) {
    _invalidateTimelinePlayback();
    if (state.clips.length >= kMaxSpliceClips) {
      throw InvalidClipException('主轨道最多支持 $kMaxSpliceClips 段，请先删除部分片段');
    }
    _recordUndo();
    final clipId =
        'clip_${++_clipSeq}_${DateTime.now().microsecondsSinceEpoch}';
    final clip = AudioClip.fromSource(
      clipId: clipId,
      source: source,
      startMs: startMs,
      endMs: endMs,
      volume: volume,
      fadeInMs: fadeInMs,
      fadeOutMs: fadeOutMs,
      speed: speed,
      pitchSemitones: pitchSemitones,
      voiceCleanup: voiceCleanup,
    );
    state = state.copyWith(
      clips: [...state.clips, clip],
      sources: {...state.sources, source.id: source},
      clearError: true,
    );
    _schedulePersist(immediate: true);
    return clipId;
  }

  /// 在主轨道片段编辑面板中重新调整起止点（校验后替换，保持音量与淡入淡出）
  Future<void> updateClipRange(
    String clipId, {
    required int startMs,
    required int endMs,
  }) async {
    _invalidateTimelinePlayback();
    final index = state.clips.indexWhere((c) => c.clipId == clipId);
    if (index < 0) return;
    final old = state.clips[index];
    final source = state.sources[old.sourceId];
    if (source == null) {
      state = state.copyWith(errorMessage: '源文件缓存已失效，请重新导入');
      return;
    }
    _recordUndo(key: 'clipRange:$clipId');
    final updated = AudioClip.fromSource(
      clipId: old.clipId,
      source: source,
      startMs: startMs,
      endMs: endMs,
      volume: old.volume,
      fadeInMs: old.fadeInMs,
      fadeOutMs: old.fadeOutMs,
      speed: old.speed,
      pitchSemitones: old.pitchSemitones,
      voiceCleanup: old.voiceCleanup,
    );
    if (state.playingClipId == clipId) {
      await stopPlayback();
    }
    final clips = List<AudioClip>.from(state.clips);
    clips[index] = updated;
    state = state.copyWith(clips: clips, clearError: true);
    _schedulePersist(immediate: true);
  }

  /// 编辑面板 ±0.1s 微调起点或终点
  Future<void> nudgeClipRange(
    String clipId, {
    int startDelta = 0,
    int endDelta = 0,
  }) async {
    final index = state.clips.indexWhere((c) => c.clipId == clipId);
    if (index < 0) return;
    final clip = state.clips[index];
    final source = state.sources[clip.sourceId];
    if (source == null) return;
    final start = stepClamped(
      clip.startMs,
      startDelta,
      min: 0,
      max: maxStartMs(clip.endMs),
    );
    final end = stepClamped(
      clip.endMs,
      endDelta,
      min: minEndMs(source.durationMs, startMs: clip.startMs),
      max: source.durationMs,
    );
    await updateClipRange(clipId, startMs: start, endMs: end);
  }

  /// 调整主轨道片段音量与淡入淡出（F-09 参数在 M4 导出时生效）
  void updateClipParams(
    String clipId, {
    double? volume,
    int? fadeInMs,
    int? fadeOutMs,
    double? speed,
    int? pitchSemitones,
    VoiceCleanupLevel? voiceCleanup,
  }) {
    _invalidateTimelinePlayback();
    final index = state.clips.indexWhere((c) => c.clipId == clipId);
    if (index < 0) return;
    final old = state.clips[index];
    final source = state.sources[old.sourceId];
    if (source == null) {
      state = state.copyWith(errorMessage: '源文件缓存已失效，请重新导入');
      return;
    }
    _recordUndo(key: 'clipParams:$clipId');
    final nextSpeed = speed ?? old.speed;
    var nextFadeIn = fadeInMs ?? old.fadeInMs;
    var nextFadeOut = fadeOutMs ?? old.fadeOutMs;
    // 变速会改变输出时长：淡入淡出超出新时长时按比例收缩，避免滑块调整被校验中断
    final outputDuration =
        math.max(1, ((old.endMs - old.startMs) / nextSpeed).round());
    if (nextFadeIn + nextFadeOut > outputDuration) {
      final maxFade = outputDuration ~/ 2;
      nextFadeIn = math.min(nextFadeIn, maxFade);
      nextFadeOut = math.min(nextFadeOut, outputDuration - nextFadeIn);
    }
    final updated = AudioClip.fromSource(
      clipId: old.clipId,
      source: source,
      startMs: old.startMs,
      endMs: old.endMs,
      volume: volume ?? old.volume,
      fadeInMs: nextFadeIn,
      fadeOutMs: nextFadeOut,
      speed: nextSpeed,
      pitchSemitones: pitchSemitones ?? old.pitchSemitones,
      voiceCleanup: voiceCleanup ?? old.voiceCleanup,
    );
    final clips = List<AudioClip>.from(state.clips);
    clips[index] = updated;
    state = state.copyWith(clips: clips, clearError: true);
    _schedulePersist();
  }

  /// 段内删除中间一段（B2）：把删除区间从片段中挖掉，必要时拆分为前后两段。
  ///
  /// - 删除区间必须位于片段内部且不能把片段删空；
  /// - 删除片段头部/尾部时直接裁剪对应边界；
  /// - 严格位于中间时把原片段截为左段并在其后插入右段（保留音量，淡入淡出超出新时长时减半钳制）；
  /// - 返回新插入的右段 clipId；仅裁剪边界时返回 null；非法区间抛 [InvalidClipException]。
  Future<String?> splitDeleteMiddle(
    String clipId, {
    required int deleteStartMs,
    required int deleteEndMs,
  }) async {
    final index = state.clips.indexWhere((c) => c.clipId == clipId);
    if (index < 0) return null;
    final old = state.clips[index];
    final source = state.sources[old.sourceId];
    if (source == null) {
      state = state.copyWith(errorMessage: '源文件缓存已失效，请重新导入');
      return null;
    }
    if (deleteStartMs >= deleteEndMs) {
      throw const InvalidClipException('请选择要删除的区间');
    }
    final removeStart = deleteStartMs.clamp(old.startMs, old.endMs);
    final removeEnd = deleteEndMs.clamp(old.startMs, old.endMs);
    if (removeEnd <= removeStart) {
      throw const InvalidClipException('删除区间不在当前片段内');
    }

    final keepsHead = removeStart > old.startMs;
    final keepsTail = removeEnd < old.endMs;
    if (!keepsHead && !keepsTail) {
      throw const InvalidClipException('不能删除整个片段，请直接删除该片段');
    }
    if (keepsHead && removeStart - old.startMs < kMinClipDurationMs) {
      throw InvalidClipException(
        '删除后前段不足 ${kMinClipDurationMs ~/ 1000} 秒，请调整选区',
      );
    }
    if (keepsTail && old.endMs - removeEnd < kMinClipDurationMs) {
      throw InvalidClipException(
        '删除后后段不足 ${kMinClipDurationMs ~/ 1000} 秒，请调整选区',
      );
    }

    if (state.playingClipId == clipId) {
      await stopPlayback();
    }
    _recordUndo();
    _invalidateTimelinePlayback();

    AudioClip buildPiece({
      required String id,
      required int startMs,
      required int endMs,
    }) {
      final duration = endMs - startMs;
      final maxFade = duration ~/ 2;
      return AudioClip.fromSource(
        clipId: id,
        source: source,
        startMs: startMs,
        endMs: endMs,
        volume: old.volume,
        fadeInMs: old.fadeInMs > maxFade ? maxFade : old.fadeInMs,
        fadeOutMs: old.fadeOutMs > maxFade ? maxFade : old.fadeOutMs,
        speed: old.speed,
        pitchSemitones: old.pitchSemitones,
        voiceCleanup: old.voiceCleanup,
      );
    }

    final clips = List<AudioClip>.from(state.clips);
    if (keepsHead && keepsTail) {
      final left = buildPiece(
        id: old.clipId,
        startMs: old.startMs,
        endMs: removeStart,
      );
      final rightId =
          'clip_${++_clipSeq}_${DateTime.now().microsecondsSinceEpoch}';
      final right = buildPiece(
        id: rightId,
        startMs: removeEnd,
        endMs: old.endMs,
      );
      clips
        ..removeAt(index)
        ..insertAll(index, [left, right]);
      state = state.copyWith(clips: clips, clearError: true);
      _schedulePersist(immediate: true);
      return rightId;
    }

    final trimmed = keepsHead
        ? buildPiece(id: old.clipId, startMs: old.startMs, endMs: removeStart)
        : buildPiece(id: old.clipId, startMs: removeEnd, endMs: old.endMs);
    clips[index] = trimmed;
    state = state.copyWith(clips: clips, clearError: true);
    _schedulePersist(immediate: true);
    return null;
  }

  /// 删除片段并回收不再被引用的源文件缓存
  Future<void> removeClip(String clipId) async {
    _invalidateTimelinePlayback();
    final remaining = state.clips.where((c) => c.clipId != clipId).toList();
    if (remaining.length == state.clips.length) return;
    _recordUndo();
    final usedSourceIds = remaining.map((c) => c.sourceId).toSet();
    final sources = Map<String, AudioSource>.fromEntries(
      state.sources.entries.where((e) => usedSourceIds.contains(e.key)),
    );
    if (state.playingClipId == clipId) {
      await stopPlayback();
    }
    state = state.copyWith(
      clips: remaining,
      sources: sources,
      clearPlayingClipId: state.playingClipId == clipId,
    );
    _schedulePersist(immediate: true);
  }

  /// ReorderableListView.onReorderItem 拖动排序（newIndex 已由 Flutter 扣除旧位置影响）
  /// 列表顺序即导出顺序
  void reorder(int oldIndex, int newIndex) {
    _invalidateTimelinePlayback();
    final clips = List<AudioClip>.from(state.clips);
    if (oldIndex < 0 || oldIndex >= clips.length) return;
    if (newIndex < 0 || newIndex >= clips.length) return;
    _recordUndo();
    final item = clips.removeAt(oldIndex);
    clips.insert(newIndex, item);
    state = state.copyWith(clips: clips);
    _schedulePersist(immediate: true);
  }

  /// 按原始索引把片段从 from 拖到 to（供主轨道水平时间轴长按拖动使用）
  void moveClipTo(int from, int to) {
    _invalidateTimelinePlayback();
    final clips = List<AudioClip>.from(state.clips);
    if (from < 0 ||
        from >= clips.length ||
        to < 0 ||
        to >= clips.length ||
        from == to) {
      return;
    }
    _recordUndo();
    final item = clips.removeAt(from);
    clips.insert(to, item);
    state = state.copyWith(clips: clips);
    _schedulePersist(immediate: true);
  }

  /// 上移/下移按钮调整顺序
  void moveClip(int index, int delta) {
    _invalidateTimelinePlayback();
    final clips = List<AudioClip>.from(state.clips);
    final target = index + delta;
    if (index < 0 ||
        index >= clips.length ||
        target < 0 ||
        target >= clips.length) {
      return;
    }
    _recordUndo();
    final item = clips.removeAt(index);
    clips.insert(target, item);
    state = state.copyWith(clips: clips);
    _schedulePersist(immediate: true);
  }

  /// 音频被删除时保留主轨道片段，只移除源缓存，使其显示「源文件已失效」
  Future<void> invalidateSource(String sourceId) async {
    _invalidateTimelinePlayback();
    final activeIndex = state.clips.indexWhere(
      (c) => c.clipId == state.playingClipId,
    );
    final isPlayingDeleted =
        activeIndex >= 0 && state.clips[activeIndex].sourceId == sourceId;
    if (isPlayingDeleted) {
      await stopPlayback();
    }
    final sources = Map<String, AudioSource>.from(state.sources)
      ..remove(sourceId);
    state = state.copyWith(
      sources: sources,
      clearPlayingClipId: isPlayingDeleted,
    );
    _schedulePersist(immediate: true);
  }

  /// 清空重建
  Future<void> clear() async {
    _recordUndo();
    _invalidateTimelinePlayback();
    await stopPlayback();
    await ref.read(mainTrackPlayerProvider).invalidate();
    state = const SpliceState();
    _schedulePersist(immediate: true);
  }

  Future<void> stopPlayback() async {
    ref.read(audioPlaybackCoordinatorProvider).end(kSpliceClipOwner);
    await ref.read(splicePlayerProvider).stop();
  }

  Future<void> stopTimelinePlayback() async {
    ref.read(audioPlaybackCoordinatorProvider).end(kTimelineOwner);
    await ref.read(mainTrackPlayerProvider).stop();
  }

  /// 主轨道整体试听：idle→合成并播放、loading/playing→暂停、paused→继续
  Future<void> toggleTimelinePlayback() async {
    final player = ref.read(mainTrackPlayerProvider);
    switch (state.timelineState) {
      case TimelinePlaybackState.loading:
      case TimelinePlaybackState.playing:
        await player.pause();
        break;
      case TimelinePlaybackState.paused:
        await player.resume();
        break;
      case TimelinePlaybackState.idle:
        await ref
            .read(audioPlaybackCoordinatorProvider)
            .begin(
              kTimelineOwner,
              () => ref.read(mainTrackPlayerProvider).stop(),
              pause: () => ref.read(mainTrackPlayerProvider).pause(),
            );
        if (state.clips.isEmpty) {
          state = state.copyWith(errorMessage: '主轨道为空，请先加入片段');
          return;
        }
        state = state.copyWith(
          timelineState: TimelinePlaybackState.loading,
          timelineRenderProgress: 0,
          clearTimelineActiveClipId: true,
          clearError: true,
        );
        await player.play(state.clips, state.sources.values.toList());
        break;
    }
  }

  /// 拖动主轨道整合条（进度条）定位到 [positionMs] 毫秒处：
  /// 播放中从目标位置继续播放，暂停/未播放时仅移动位置；整合条仅在已合成时可用
  Future<void> seekTimeline(int positionMs) async {
    if (!state.timelineSynthesized || state.clips.isEmpty) return;
    final target = positionMs.clamp(0, state.totalDurationMs);
    state = state.copyWith(timelinePositionMs: target);
    await ref.read(mainTrackPlayerProvider).seekTo(target);
  }

  /// 单段试听控制：idle→播放、loading/playing→暂停、paused→继续
  Future<void> togglePlayClip(AudioClip clip) async {
    await ref
        .read(audioPlaybackCoordinatorProvider)
        .begin(
          kSpliceClipOwner,
          () => ref.read(splicePlayerProvider).stop(),
          pause: () => ref.read(splicePlayerProvider).pause(),
        );
    final player = ref.read(splicePlayerProvider);
    if (state.playingClipId == clip.clipId) {
      switch (state.playbackState) {
        case PreviewPlaybackState.playing:
        case PreviewPlaybackState.loading:
          await player.pause();
          break;
        case PreviewPlaybackState.paused:
          await player.resume();
          break;
        case PreviewPlaybackState.idle:
          await _startClip(player, clip);
          break;
      }
      return;
    }
    await _startClip(player, clip);
  }

  Future<void> _startClip(
    PreviewPlayerController player,
    AudioClip clip,
  ) async {
    final source = state.sources[clip.sourceId];
    if (source == null) {
      state = state.copyWith(
        errorMessage: '源文件缓存已失效，请重新导入',
        clearPlayingClipId: true,
      );
      return;
    }
    // 先标记激活片段，再 await 播放，避免加载中按钮状态滞后
    state = state.copyWith(
      playingClipId: clip.clipId,
      playbackState: PreviewPlaybackState.loading,
      clearError: true,
    );
    if (clipNeedsPreviewRender(clip)) {
      // 变速/变调/人声清理：先用与导出相同的滤镜链合成临时试听文件，再整段播放
      try {
        final rendered = await ref
            .read(clipPreviewRenderServiceProvider)
            .render(clip, source);
        if (state.playingClipId != clip.clipId) return;
        await player.play(
          rendered,
          startMs: 0,
          endMs: clip.durationMs,
        );
      } catch (e) {
        state = state.copyWith(
          errorMessage: '试听生成失败，请重试：$e',
          clearPlayingClipId: true,
          playbackState: PreviewPlaybackState.idle,
        );
      }
      return;
    }
    await player.play(
      source.cachedPath,
      startMs: clip.startMs,
      endMs: clip.endMs,
    );
  }

  void clearError() => state = state.copyWith(clearError: true);
}

final spliceProvider = NotifierProvider<SpliceNotifier, SpliceState>(
  SpliceNotifier.new,
);
