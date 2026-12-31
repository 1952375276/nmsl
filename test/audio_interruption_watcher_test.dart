// 音频中断 / 拔耳机监听单测（F-15，TC-17）
import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:audioclipper/core/utils/audio_interruption_watcher.dart';
import 'package:audioclipper/core/utils/audio_playback_coordinator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('来电等音频中断开始时暂停试听，中断结束不自动恢复', () async {
    final coordinator = PlaybackCoordinator();
    final events = <String>[];
    await coordinator.begin(
      kEditorSubTrackOwner,
      () async => events.add('stop'),
      pause: () async => events.add('pause'),
    );

    final interruptions = StreamController<AudioInterruptionEvent>.broadcast();
    final noisy = StreamController<void>.broadcast();
    final watcher = AudioInterruptionWatcher(coordinator)
      ..attachStreams(
        interruptions: interruptions.stream,
        becomingNoisy: noisy.stream,
      );
    addTearDown(() async {
      await watcher.dispose();
      await interruptions.close();
      await noisy.close();
    });

    interruptions.add(AudioInterruptionEvent(true, AudioInterruptionType.pause));
    await Future<void>.delayed(Duration.zero);
    expect(events, ['pause']);

    // 中断结束：不自动恢复播放
    interruptions.add(AudioInterruptionEvent(false, AudioInterruptionType.pause));
    await Future<void>.delayed(Duration.zero);
    expect(events, ['pause']);
  });

  test('拔耳机（becomingNoisy）立即暂停，避免外放惊吓', () async {
    final coordinator = PlaybackCoordinator();
    final events = <String>[];
    await coordinator.begin(
      kTimelineOwner,
      () async => events.add('stop'),
      pause: () async => events.add('pause'),
    );

    final interruptions = StreamController<AudioInterruptionEvent>.broadcast();
    final noisy = StreamController<void>.broadcast();
    final watcher = AudioInterruptionWatcher(coordinator)
      ..attachStreams(
        interruptions: interruptions.stream,
        becomingNoisy: noisy.stream,
      );
    addTearDown(() async {
      await watcher.dispose();
      await interruptions.close();
      await noisy.close();
    });

    noisy.add(null);
    await Future<void>.delayed(Duration.zero);
    expect(events, ['pause']);
  });

  test('duck 类中断同样暂停试听', () async {
    final coordinator = PlaybackCoordinator();
    final events = <String>[];
    await coordinator.begin(
      kSpliceClipOwner,
      () async => events.add('stop'),
      pause: () async => events.add('pause'),
    );

    final interruptions = StreamController<AudioInterruptionEvent>.broadcast();
    final noisy = StreamController<void>.broadcast();
    final watcher = AudioInterruptionWatcher(coordinator)
      ..attachStreams(
        interruptions: interruptions.stream,
        becomingNoisy: noisy.stream,
      );
    addTearDown(() async {
      await watcher.dispose();
      await interruptions.close();
      await noisy.close();
    });

    interruptions.add(AudioInterruptionEvent(true, AudioInterruptionType.duck));
    await Future<void>.delayed(Duration.zero);
    expect(events, ['pause']);
  });
}
