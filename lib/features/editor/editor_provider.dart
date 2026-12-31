/// 波形裁剪页状态（对应需求文档 2.1 Application 状态编排层、F-04 / F-05 / F-06）
///
/// 常驻主轨道 + 副轨道：每条副轨道独立裁剪选区，
/// 选中区间可多次加入主轨道（同一音频也可重复截取多段），
/// 选中区间可加入主轨道（复用 spliceProvider 的 AudioClip 列表）。
/// 区间钳制复用 clip_range 纯 Dart 逻辑（start < end、最小 500ms）。
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/audio_constants.dart';
import '../../core/utils/audio_playback_coordinator.dart';
import '../../core/utils/clip_range.dart';
import '../../core/utils/undo_focus.dart';
import '../../core/utils/undo_redo_stack.dart';
import '../../domain/models/audio_source.dart';
import '../../infrastructure/player/preview_player_service.dart';
import '../../infrastructure/storage/workbench_storage.dart';
import '../library/audio_library_provider.dart';

final previewPlayerServiceProvider = Provider<PreviewPlayerController>((ref) {
  final service = PreviewPlayerService();
  ref.onDispose(service.dispose);
  return service;
});

/// 副轨道区间（绝对毫秒）
typedef SubTrackRange = ({int startMs, int endMs});

class EditorState {
  final List<AudioSource> sources;
  final AudioSource? source;
  final int startMs;
  final int endMs;
  final PreviewPlaybackState playbackState;

  /// 播放游标绝对位置（毫秒）；0 表示未播放
  final int cursorMs;

  /// 手动勾选加入副轨道的音频 ID（顺序即副轨道顺序）
  final List<String> selectedSourceIds;

  /// 每条副轨道的裁剪选区
  final Map<String, SubTrackRange> subTrackRanges;

  /// 当前激活试听的副轨道 ID（为 null 时为单轨试听）
  final String? activeSubTrackId;
  final PreviewPlaybackState subTrackPlaybackState;
  final int subTrackCursorMs;

  /// 全局撤销 / 重做是否可用（由 Notifier 的快照栈同步）
  final bool canUndo;
  final bool canRedo;

  final String? errorMessage;

  const EditorState({
    this.sources = const [],
    this.source,
    this.startMs = 0,
    this.endMs = 0,
    this.playbackState = PreviewPlaybackState.idle,
    this.cursorMs = 0,
    this.selectedSourceIds = const [],
    this.subTrackRanges = const {},
    this.activeSubTrackId,
    this.subTrackPlaybackState = PreviewPlaybackState.idle,
    this.subTrackCursorMs = 0,
    this.canUndo = false,
    this.canRedo = false,
    this.errorMessage,
  });

  int get selectedDurationMs => math.max(0, endMs - startMs);
  bool get isPlaying => playbackState == PreviewPlaybackState.playing;

  /// 勾选 >= 2 条副轨道时展开主轨道区
  bool get isMultiTrack => selectedSourceIds.length >= 2;

  AudioSource? sourceOf(String id) {
    for (final s in sources) {
      if (s.id == id) return s;
    }
    return null;
  }

  SubTrackRange rangeOf(String id) =>
      subTrackRanges[id] ?? (startMs: 0, endMs: sourceOf(id)?.durationMs ?? 0);

  EditorState copyWith({
    List<AudioSource>? sources,
    AudioSource? source,
    int? startMs,
    int? endMs,
    PreviewPlaybackState? playbackState,
    int? cursorMs,
    List<String>? selectedSourceIds,
    Map<String, SubTrackRange>? subTrackRanges,
    String? activeSubTrackId,
    PreviewPlaybackState? subTrackPlaybackState,
    int? subTrackCursorMs,
    bool? canUndo,
    bool? canRedo,
    String? errorMessage,
    bool clearActiveSubTrack = false,
    bool clearError = false,
  }) => EditorState(
    sources: sources ?? this.sources,
    source: source ?? this.source,
    startMs: startMs ?? this.startMs,
    endMs: endMs ?? this.endMs,
    playbackState: playbackState ?? this.playbackState,
    cursorMs: cursorMs ?? this.cursorMs,
    selectedSourceIds: selectedSourceIds ?? this.selectedSourceIds,
    subTrackRanges: subTrackRanges ?? this.subTrackRanges,
    activeSubTrackId: clearActiveSubTrack
        ? null
        : (activeSubTrackId ?? this.activeSubTrackId),
    subTrackPlaybackState: subTrackPlaybackState ?? this.subTrackPlaybackState,
    subTrackCursorMs: subTrackCursorMs ?? this.subTrackCursorMs,
    canUndo: canUndo ?? this.canUndo,
    canRedo: canRedo ?? this.canRedo,
    errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
  );
}

class EditorNotifier extends Notifier<EditorState> {
  /// 拖动/调整选区等高频操作写入防抖
  static const Duration persistDebounce = Duration(milliseconds: 300);

  // 勾选列表与选区保存在 Notifier 实例上，避免 audioLibrary 刷新（导入新音频）时重置
  final List<String> _selectedIds = [];
  final Map<String, SubTrackRange> _ranges = {};
  final UndoRedoStack<EditorState> _undoStack = UndoRedoStack<EditorState>();
  bool _disposed = false;
  bool _restoreStarted = false;
  bool _persisting = false;
  bool _persistQueued = false;
  Timer? _persistTimer;

  @override
  EditorState build() {
    // build 会因依赖（音频库恢复）变化而重跑，onDispose 在重跑前也会触发，
    // 因此每次 build 都要重置 _disposed，只有 Provider 真正销毁时才保持 true
    _disposed = false;
    final library = ref.watch(
      audioLibraryProvider.select((s) => (s.sources, s.restored)),
    );
    final sources = library.$1;
    final libraryRestored = library.$2;
    final selectedSource = ref.watch(
      audioLibraryProvider.select((s) => s.selectedSource),
    );
    final player = ref.read(previewPlayerServiceProvider);
    final subscription = player.snapshotStream.listen(_onPlayerSnapshot);
    ref.onDispose(() {
      subscription.cancel();
      _persistTimer?.cancel();
      _persistTimer = null;
      _disposed = true;
    });

    if (!_restoreStarted) {
      _restoreStarted = true;
      unawaited(_restoreWorkbench());
    }

    // 源已失效时清理勾选与选区（须等音频库恢复完成，避免启动瞬间清空全部勾选）
    if (libraryRestored) {
      final validIds = sources.map((s) => s.id).toSet();
      final beforeIds = _selectedIds.length;
      final beforeRanges = _ranges.length;
      _selectedIds.removeWhere((id) => !validIds.contains(id));
      _ranges.removeWhere((id, _) => !validIds.contains(id));
      if (_selectedIds.length != beforeIds || _ranges.length != beforeRanges) {
        unawaited(Future<void>.microtask(() => _persist()));
      }
    }

    if (player.snapshot.state != PreviewPlaybackState.idle) {
      unawaited(player.stop());
    }
    return EditorState(
      sources: sources,
      source: selectedSource,
      startMs: 0,
      endMs: selectedSource?.durationMs ?? 0,
      selectedSourceIds: List.unmodifiable(_selectedIds),
      subTrackRanges: Map.unmodifiable(_ranges),
      canUndo: _undoStack.canUndo,
      canRedo: _undoStack.canRedo,
    );
  }

  /// 在可变操作前记录当前状态快照；连续滑块拖动由 [UndoRedoStack] 自动合并为一步
  void _recordUndo({String? key}) {
    _undoStack.record(state, key: key);
    ref.read(undoFocusProvider.notifier).select(UndoOwner.editor);
    _syncUndoFlags();
  }

  void _syncUndoFlags() {
    state = state.copyWith(
      canUndo: _undoStack.canUndo,
      canRedo: _undoStack.canRedo,
    );
  }

  Future<void> _stopPreview() async {
    final coordinator = ref.read(audioPlaybackCoordinatorProvider);
    coordinator.end(kEditorSingleOwner);
    coordinator.end(kEditorSubTrackOwner);
    await ref.read(previewPlayerServiceProvider).stop();
  }

  void _applyUndoSnapshot(EditorState snapshot) {
    _selectedIds
      ..clear()
      ..addAll(snapshot.selectedSourceIds);
    _ranges
      ..clear()
      ..addAll(snapshot.subTrackRanges);
    state = state.copyWith(
      source: snapshot.source,
      startMs: snapshot.startMs,
      endMs: snapshot.endMs,
      selectedSourceIds: List.unmodifiable(_selectedIds),
      subTrackRanges: Map.unmodifiable(_ranges),
      clearError: true,
    );
    _syncUndoFlags();
    _schedulePersist(immediate: true);
    _scheduleRangeUpdate();
    final activeId = state.activeSubTrackId;
    final activeSource = activeId == null ? null : state.sourceOf(activeId);
    if (activeSource != null) {
      final range = state.rangeOf(activeSource.id);
      ref.read(previewPlayerServiceProvider).scheduleRangeUpdate(
            path: activeSource.cachedPath,
            startMs: range.startMs,
            endMs: range.endMs,
          );
    }
  }

  /// 撤销一步（覆盖副轨道勾选/选区与单轨裁剪区间）
  Future<void> undo() async {
    final previous = _undoStack.undo(state);
    if (previous == null) return;
    await _stopPreview();
    _applyUndoSnapshot(previous);
  }

  /// 重做一步
  Future<void> redo() async {
    final next = _undoStack.redo(state);
    if (next == null) return;
    await _stopPreview();
    _applyUndoSnapshot(next);
  }

  /// 启动时恢复副轨道勾选顺序与各轨道裁剪选区
  Future<void> _restoreWorkbench() async {
    try {
      final data = await ref.read(workbenchStorageProvider).loadEditor();
      if (_disposed || data == null) return;
      if (_selectedIds.isNotEmpty || _ranges.isNotEmpty) return;
      final library = ref.read(audioLibraryProvider);
      final sourcesById = {for (final s in library.sources) s.id: s};
      final restoredIds = <String>[];
      final restoredRanges = <String, SubTrackRange>{};
      var changed = false;
      for (final id in data.selectedSourceIds) {
        if (restoredIds.contains(id)) {
          changed = true;
          continue;
        }
        final source = sourcesById[id];
        if (library.restored && source == null) {
          changed = true;
          continue;
        }
        restoredIds.add(id);
        final saved = data.ranges[id];
        if (source != null && source.durationMs > 0) {
          final duration = source.durationMs;
          final maxStart = math.max(0, duration - kMinClipDurationMs);
          final start = (saved?.startMs ?? 0).clamp(0, maxStart);
          final minEnd = math.min(duration, start + kMinClipDurationMs);
          final end = (saved?.endMs ?? duration).clamp(minEnd, duration);
          if (saved == null || saved.startMs != start || saved.endMs != end) {
            changed = true;
          }
          restoredRanges[id] = (startMs: start, endMs: end);
        } else if (saved != null) {
          restoredRanges[id] = saved;
        }
      }
      if (_disposed) return;
      if (_selectedIds.isNotEmpty || _ranges.isNotEmpty) return;
      _selectedIds
        ..clear()
        ..addAll(restoredIds);
      _ranges
        ..clear()
        ..addAll(restoredRanges);
      state = state.copyWith(
        selectedSourceIds: List.unmodifiable(_selectedIds),
        subTrackRanges: Map.unmodifiable(_ranges),
        clearError: true,
      );
      if (changed) _schedulePersist(immediate: true);
    } catch (_) {
      // 读取失败保持空副轨道，不影响使用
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
        final data = EditorWorkbenchData(
          selectedSourceIds: List<String>.from(_selectedIds),
          ranges: Map<String, SubTrackRange>.from(_ranges),
        );
        await ref.read(workbenchStorageProvider).saveEditor(data);
      } while (_persistQueued && !_disposed);
    } catch (_) {
      // 持久化失败不阻塞当前操作
    } finally {
      _persisting = false;
    }
  }

  void _onPlayerSnapshot(PreviewPlayerSnapshot snapshot) {
    final coordinator = ref.read(audioPlaybackCoordinatorProvider);
    if (state.activeSubTrackId != null) {
      final owner = kEditorSubTrackOwner;
      if (snapshot.state == PreviewPlaybackState.idle) coordinator.end(owner);
      final range = state.rangeOf(state.activeSubTrackId!);
      final cursor = snapshot.state == PreviewPlaybackState.idle
          ? 0
          : math.min(range.endMs, range.startMs + snapshot.positionMs);
      state = state.copyWith(
        subTrackPlaybackState: snapshot.state,
        subTrackCursorMs: cursor,
        clearActiveSubTrack: snapshot.state == PreviewPlaybackState.idle,
        errorMessage: snapshot.errorMessage,
        clearError: snapshot.errorMessage == null,
      );
      return;
    }
    if (snapshot.state == PreviewPlaybackState.idle) {
      coordinator.end(kEditorSingleOwner);
    }
    final cursor = snapshot.state == PreviewPlaybackState.idle
        ? 0
        : math.min(state.endMs, state.startMs + snapshot.positionMs);
    state = state.copyWith(
      playbackState: snapshot.state,
      cursorMs: cursor,
      errorMessage: snapshot.errorMessage,
      clearError: snapshot.errorMessage == null,
    );
  }

  /// 在「所有音频」页一次性设定勾选的副轨道（进入裁剪页前完成多选）
  void setSelectedSubTracks(List<String> ids) {
    _recordUndo();
    _selectedIds
      ..clear()
      ..addAll(ids.where((id) => state.sourceOf(id) != null));
    _ranges.clear();
    for (final id in _selectedIds) {
      final source = state.sourceOf(id);
      if (source != null) {
        _ranges[id] = (startMs: 0, endMs: source.durationMs);
      }
    }
    state = state.copyWith(
      selectedSourceIds: List.unmodifiable(_selectedIds),
      subTrackRanges: Map.unmodifiable(_ranges),
      clearError: true,
    );
    _schedulePersist(immediate: true);
  }

  /// 勾选/取消勾选副轨道
  Future<void> toggleSubTrack(String sourceId) async {
    final source = state.sourceOf(sourceId);
    if (source == null) return;
    _recordUndo();
    if (_selectedIds.contains(sourceId)) {
      _selectedIds.remove(sourceId);
      _ranges.remove(sourceId);
      if (state.activeSubTrackId == sourceId) {
        await stopSubTrack();
      }
    } else {
      _selectedIds.add(sourceId);
      _ranges[sourceId] = (startMs: 0, endMs: source.durationMs);
    }
    state = state.copyWith(
      selectedSourceIds: List.unmodifiable(_selectedIds),
      subTrackRanges: Map.unmodifiable(_ranges),
      clearError: true,
    );
    _schedulePersist(immediate: true);
  }

  /// 确保音频在副轨道中（已存在则保留其选区）
  void ensureSubTrack(String sourceId) {
    final source = state.sourceOf(sourceId);
    if (source == null || _selectedIds.contains(sourceId)) return;
    _recordUndo();
    _selectedIds.add(sourceId);
    _ranges[sourceId] = (startMs: 0, endMs: source.durationMs);
    state = state.copyWith(
      selectedSourceIds: List.unmodifiable(_selectedIds),
      subTrackRanges: Map.unmodifiable(_ranges),
      clearError: true,
    );
    _schedulePersist(immediate: true);
  }

  /// 在裁剪页内导入新音频成功后自动加入副轨道
  void addImportedSource(AudioSource source) {
    _recordUndo();
    if (!_selectedIds.contains(source.id)) {
      _selectedIds.add(source.id);
    }
    _ranges[source.id] = (startMs: 0, endMs: source.durationMs);
    state = state.copyWith(
      selectedSourceIds: List.unmodifiable(_selectedIds),
      subTrackRanges: Map.unmodifiable(_ranges),
      clearError: true,
    );
    _schedulePersist(immediate: true);
  }

  void setSubTrackRange(String sourceId, {int? startMs, int? endMs}) {
    final source = state.sourceOf(sourceId);
    if (source == null) return;
    final current = state.rangeOf(sourceId);
    final nextStart = clampStartMs(
      startMs ?? current.startMs,
      endMs: endMs ?? current.endMs,
    );
    final nextEnd = clampEndMs(
      endMs ?? current.endMs,
      durationMs: source.durationMs,
      startMs: nextStart,
    );
    if (nextStart == current.startMs && nextEnd == current.endMs) return;
    _recordUndo(key: 'subRange:$sourceId');
    final range = (startMs: nextStart, endMs: nextEnd);
    _ranges[sourceId] = range;
    state = state.copyWith(
      subTrackRanges: Map.unmodifiable(_ranges),
      clearError: true,
    );
    _schedulePersist();
    if (state.activeSubTrackId == sourceId) {
      ref
          .read(previewPlayerServiceProvider)
          .scheduleRangeUpdate(
            path: source.cachedPath,
            startMs: nextStart,
            endMs: nextEnd,
          );
    }
  }

  void nudgeSubTrackStart(String sourceId, int deltaMs) {
    final source = state.sourceOf(sourceId);
    if (source == null) return;
    final range = state.rangeOf(sourceId);
    setSubTrackRange(
      sourceId,
      startMs: stepClamped(
        range.startMs,
        deltaMs,
        min: 0,
        max: maxStartMs(range.endMs),
      ),
    );
  }

  void nudgeSubTrackEnd(String sourceId, int deltaMs) {
    final source = state.sourceOf(sourceId);
    if (source == null) return;
    final range = state.rangeOf(sourceId);
    setSubTrackRange(
      sourceId,
      endMs: stepClamped(
        range.endMs,
        deltaMs,
        min: minEndMs(source.durationMs, startMs: range.startMs),
        max: source.durationMs,
      ),
    );
  }

  /// 副轨道选区试听
  Future<void> togglePlaySubTrack(String sourceId) async {
    final player = ref.read(previewPlayerServiceProvider);
    final source = state.sourceOf(sourceId);
    if (source == null) return;

    if (state.activeSubTrackId == sourceId) {
      switch (state.subTrackPlaybackState) {
        case PreviewPlaybackState.playing:
        case PreviewPlaybackState.loading:
          await player.pause();
          break;
        case PreviewPlaybackState.paused:
          await player.resume();
          break;
        case PreviewPlaybackState.idle:
          await _startSubTrack(player, source);
          break;
      }
      return;
    }
    await _startSubTrack(player, source);
  }

  Future<void> _startSubTrack(
    PreviewPlayerController player,
    AudioSource source,
  ) async {
    final range = state.rangeOf(source.id);
    await ref
        .read(audioPlaybackCoordinatorProvider)
        .begin(
          kEditorSubTrackOwner,
          () => ref.read(previewPlayerServiceProvider).stop(),
          pause: () => ref.read(previewPlayerServiceProvider).pause(),
        );
    state = state.copyWith(
      activeSubTrackId: source.id,
      subTrackPlaybackState: PreviewPlaybackState.loading,
      clearError: true,
    );
    await player.play(
      source.cachedPath,
      startMs: range.startMs,
      endMs: range.endMs,
    );
  }

  Future<void> stopSubTrack() async {
    ref.read(audioPlaybackCoordinatorProvider).end(kEditorSubTrackOwner);
    await ref.read(previewPlayerServiceProvider).stop();
  }

  /// 拖动副轨道播放游标到当前选区内的相对位置（毫秒）
  Future<void> seekSubTrack(String sourceId, int relativeMs) async {
    final source = state.sourceOf(sourceId);
    if (source == null || state.activeSubTrackId != sourceId) return;
    final range = state.rangeOf(sourceId);
    final maxMs = math.max(0, range.endMs - range.startMs);
    final target = relativeMs.clamp(0, maxMs);
    state = state.copyWith(subTrackCursorMs: range.startMs + target);
    await ref.read(previewPlayerServiceProvider).seekTo(target);
  }

  // ---------- 单轨裁剪模式（勾选 < 2 条） ----------

  void setStartMs(int value) {
    final source = state.source;
    if (source == null) return;
    final clamped = clampStartMs(value, endMs: state.endMs);
    if (clamped == state.startMs) return;
    _recordUndo(key: 'singleRange:${state.source?.id}');
    state = state.copyWith(startMs: clamped, clearError: true);
    _scheduleRangeUpdate();
  }

  void setEndMs(int value) {
    final source = state.source;
    if (source == null) return;
    final clamped = clampEndMs(
      value,
      durationMs: source.durationMs,
      startMs: state.startMs,
    );
    if (clamped == state.endMs) return;
    _recordUndo(key: 'singleRange:${state.source?.id}');
    state = state.copyWith(endMs: clamped, clearError: true);
    _scheduleRangeUpdate();
  }

  void nudgeStart(int deltaMs) {
    final source = state.source;
    if (source == null) return;
    setStartMs(
      stepClamped(state.startMs, deltaMs, min: 0, max: maxStartMs(state.endMs)),
    );
  }

  void nudgeEnd(int deltaMs) {
    final source = state.source;
    if (source == null) return;
    setEndMs(
      stepClamped(
        state.endMs,
        deltaMs,
        min: minEndMs(source.durationMs, startMs: state.startMs),
        max: source.durationMs,
      ),
    );
  }

  Future<void> togglePlay() async {
    final source = state.source;
    if (source == null) return;
    final player = ref.read(previewPlayerServiceProvider);

    switch (state.playbackState) {
      case PreviewPlaybackState.playing:
      case PreviewPlaybackState.loading:
        await player.pause();
        break;
      case PreviewPlaybackState.paused:
        await player.resume();
        break;
      case PreviewPlaybackState.idle:
        await ref
            .read(audioPlaybackCoordinatorProvider)
            .begin(
              kEditorSingleOwner,
              () => ref.read(previewPlayerServiceProvider).stop(),
              pause: () => ref.read(previewPlayerServiceProvider).pause(),
            );
        await player.play(
          source.cachedPath,
          startMs: state.startMs,
          endMs: state.endMs,
        );
        break;
    }
  }

  Future<void> stop() async {
    ref.read(audioPlaybackCoordinatorProvider).end(kEditorSingleOwner);
    await ref.read(previewPlayerServiceProvider).stop();
  }

  void _scheduleRangeUpdate() {
    final source = state.source;
    if (source == null) return;
    ref
        .read(previewPlayerServiceProvider)
        .scheduleRangeUpdate(
          path: source.cachedPath,
          startMs: state.startMs,
          endMs: state.endMs,
        );
  }

  void clearError() => state = state.copyWith(clearError: true);
}

final editorProvider = NotifierProvider<EditorNotifier, EditorState>(
  EditorNotifier.new,
);
