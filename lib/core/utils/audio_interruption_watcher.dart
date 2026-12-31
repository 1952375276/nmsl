/// 音频焦点中断监听（F-15，TC-17）
///
/// 监听系统音频中断（来电、其他应用抢占播放焦点）与拔耳机事件：
/// 立即暂停当前试听并保留进度，中断结束后不自动恢复播放，避免外放惊吓。
library;

import 'dart:async';

import 'package:audio_session/audio_session.dart';

import 'audio_playback_coordinator.dart';

class AudioInterruptionWatcher {
  AudioInterruptionWatcher(this._coordinator);

  final PlaybackCoordinator _coordinator;
  StreamSubscription<AudioInterruptionEvent>? _interruptionSub;
  StreamSubscription<void>? _noisySub;

  /// 绑定系统音频会话
  void attach(AudioSession session) {
    attachStreams(
      interruptions: session.interruptionEventStream,
      becomingNoisy: session.becomingNoisyEventStream,
    );
  }

  /// 允许单元测试注入事件流
  void attachStreams({
    required Stream<AudioInterruptionEvent> interruptions,
    required Stream<void> becomingNoisy,
  }) {
    unawaited(_interruptionSub?.cancel());
    unawaited(_noisySub?.cancel());
    _interruptionSub = interruptions.listen((event) {
      // begin = 中断开始（来电 / 其它应用抢占）；duck 也按暂停处理，避免外放惊吓
      if (event.begin) {
        unawaited(_coordinator.pauseAll());
      }
    });
    _noisySub = becomingNoisy.listen((_) {
      // 拔掉耳机 / 蓝牙断开：立刻暂停，防止切到扬声器外放
      unawaited(_coordinator.pauseAll());
    });
  }

  Future<void> dispose() async {
    await _interruptionSub?.cancel();
    await _noisySub?.cancel();
    _interruptionSub = null;
    _noisySub = null;
  }
}
