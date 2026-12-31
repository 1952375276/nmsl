/// 「导出」Tab 导出作品播放状态（长按作品「播放」弹出播放器弹框）
///
/// 复用全局 [PlaybackCoordinator] 与区间试听播放器，保证同一时刻只播放一个音频；
/// 弹框打开自动播放、关闭立即停止；切 Tab、切后台或开始其他试听时由协调器统一停止。
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/app_exception.dart';
import '../../core/utils/audio_playback_coordinator.dart';
import '../../domain/models/exported_work.dart';
import '../../infrastructure/player/preview_player_service.dart';
import '../editor/editor_provider.dart';

class ExportedWorkPlaybackState {
  const ExportedWorkPlaybackState({
    this.workId,
    this.playbackState = PreviewPlaybackState.idle,
    this.positionMs = 0,
    this.durationMs = 0,
  });

  /// 当前播放中的导出作品 ID（null 表示未在播放）
  final String? workId;
  final PreviewPlaybackState playbackState;
  final int positionMs;
  final int durationMs;

  bool get isPlaying => playbackState == PreviewPlaybackState.playing;
  bool get isLoading => playbackState == PreviewPlaybackState.loading;
  bool get isPaused => playbackState == PreviewPlaybackState.paused;

  ExportedWorkPlaybackState copyWith({
    String? workId,
    PreviewPlaybackState? playbackState,
    int? positionMs,
    int? durationMs,
    bool clearWorkId = false,
  }) => ExportedWorkPlaybackState(
    workId: clearWorkId ? null : (workId ?? this.workId),
    playbackState: playbackState ?? this.playbackState,
    positionMs: positionMs ?? this.positionMs,
    durationMs: durationMs ?? this.durationMs,
  );
}

class ExportedWorkPlaybackNotifier extends Notifier<ExportedWorkPlaybackState> {
  StreamSubscription<PreviewPlayerSnapshot>? _sub;

  @override
  ExportedWorkPlaybackState build() {
    final player = ref.read(previewPlayerServiceProvider);
    _sub = player.snapshotStream.listen(_onSnapshot);
    ref.onDispose(() => _sub?.cancel());
    return const ExportedWorkPlaybackState();
  }

  void _onSnapshot(PreviewPlayerSnapshot snap) {
    final current = state;
    if (snap.state == PreviewPlaybackState.idle) {
      if (current.workId == null) return;
      // 忽略上一轮停止产生的过期 idle 事件（当前播放器已进入新的加载/播放）
      if (ref.read(previewPlayerServiceProvider).snapshot.state !=
          PreviewPlaybackState.idle) {
        return;
      }
      ref.read(audioPlaybackCoordinatorProvider).end(kExportedWorkOwner);
      state = const ExportedWorkPlaybackState();
      return;
    }
    if (current.workId == null) return;
    final maxMs = current.durationMs > 0 ? current.durationMs : snap.positionMs;
    state = current.copyWith(
      playbackState: snap.state,
      positionMs: snap.positionMs.clamp(0, maxMs),
    );
  }

  /// 播放指定导出作品（自动从 0 开始；文件缺失抛 [FileExportException]）
  Future<void> play(ExportedWork work) async {
    if (!File(work.appPath).existsSync()) {
      throw const FileExportException('导出文件已不存在');
    }
    final durationMs = work.durationMs > 0 ? work.durationMs : 1000;
    final player = ref.read(previewPlayerServiceProvider);
    final coordinator = ref.read(audioPlaybackCoordinatorProvider);
    await coordinator.begin(
      kExportedWorkOwner,
      () => ref.read(previewPlayerServiceProvider).stop(),
      pause: () => ref.read(previewPlayerServiceProvider).pause(),
    );
    state = ExportedWorkPlaybackState(
      workId: work.id,
      playbackState: PreviewPlaybackState.loading,
      durationMs: durationMs,
    );
    await player.play(work.appPath, startMs: 0, endMs: durationMs);
  }

  /// 暂停当前播放
  Future<void> pause() async {
    if (state.workId == null || !state.isPlaying) return;
    await ref.read(previewPlayerServiceProvider).pause();
  }

  /// 继续播放（暂停后）
  Future<void> resume() async {
    if (state.workId == null || !state.isPaused) return;
    await ref.read(previewPlayerServiceProvider).resume();
  }

  /// 拖动进度条定位
  Future<void> seek(int positionMs) async {
    if (state.workId == null) return;
    final maxMs = state.durationMs > 0 ? state.durationMs : positionMs;
    final target = positionMs.clamp(0, maxMs);
    state = state.copyWith(positionMs: target);
    await ref.read(previewPlayerServiceProvider).seekTo(target);
  }

  /// 停止播放并释放独占标记（关闭弹框时调用）
  Future<void> stop() async {
    if (state.workId == null) return;
    ref.read(audioPlaybackCoordinatorProvider).end(kExportedWorkOwner);
    state = const ExportedWorkPlaybackState();
    await ref.read(previewPlayerServiceProvider).stop();
  }
}

final exportedWorkPlaybackProvider =
    NotifierProvider<ExportedWorkPlaybackNotifier, ExportedWorkPlaybackState>(
      ExportedWorkPlaybackNotifier.new,
    );
