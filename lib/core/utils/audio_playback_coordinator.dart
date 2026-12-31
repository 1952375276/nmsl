/// 全局音频播放互斥与离页停止协调器
///
/// 应用中存在副轨道区间试听、片段单段试听、主轨道整轨试听三个播放器；
/// 本协调器保证同一时刻只有一个播放器处于活动状态，
/// 并在离开编辑页或应用进入后台时统一停止所有播放；
/// 来电 / 拔耳机等音频中断时通过 [pauseAll] 暂停当前试听，避免外放惊吓。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

const String kEditorSingleOwner = 'editorSingle';
const String kEditorSubTrackOwner = 'editorSubTrack';
const String kSpliceClipOwner = 'spliceClip';
const String kTimelineOwner = 'timeline';
const String kExportedWorkOwner = 'exportedWork';

class PlaybackCoordinator {
  String? _activeOwner;
  Future<void> Function()? _activeStop;
  Future<void> Function()? _activePause;
  bool _stopping = false;

  /// 申请独占播放权：先停止当前正在播放的其它播放器，再登记新拥有者。
  /// [pause] 为可选暂停回调，用于音频中断 / 拔耳机时保留进度暂停。
  Future<void> begin(
    String owner,
    Future<void> Function() stop, {
    Future<void> Function()? pause,
  }) async {
    if (_activeOwner == owner) {
      _activePause = pause ?? _activePause;
      return;
    }
    await stopAll();
    _activeOwner = owner;
    _activeStop = stop;
    _activePause = pause;
  }

  /// 播放器回到 idle 时释放独占标记。
  void end(String owner) {
    if (_activeOwner == owner) {
      _activeOwner = null;
      _activeStop = null;
      _activePause = null;
    }
  }

  /// 暂停当前活动播放器（来电 / 拔耳机中断）；无暂停回调时退回停止。
  /// 保留独占标记，用户可继续播放，之后仍可被 [stopAll] 停止。
  Future<void> pauseAll() async {
    if (_stopping) return;
    final pause = _activePause;
    if (_activeOwner == null) return;
    if (pause != null) {
      try {
        await pause();
      } catch (_) {
        // 暂停失败时退回到停止，保证不外放
        await stopAll();
      }
    } else {
      await stopAll();
    }
  }

  /// 停止所有播放并清空拥有者（离开页面 / 切后台调用）。
  Future<void> stopAll() async {
    if (_stopping) return;
    _stopping = true;
    final stop = _activeStop;
    _activeOwner = null;
    _activeStop = null;
    _activePause = null;
    try {
      if (stop != null) await stop();
    } finally {
      _stopping = false;
    }
  }
}

final audioPlaybackCoordinatorProvider =
    Provider<PlaybackCoordinator>((ref) => PlaybackCoordinator());
