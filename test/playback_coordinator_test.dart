// 全局播放互斥、离页停止与音频中断暂停协调器单测
import 'package:audioclipper/core/utils/audio_playback_coordinator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('begin 停止上一个播放器，保证同时只有一个音频在播放', () async {
    final coordinator = PlaybackCoordinator();
    final stopped = <String>[];

    await coordinator.begin(kEditorSubTrackOwner, () async {
      stopped.add('subTrack');
    });
    await coordinator.begin(kTimelineOwner, () async {
      stopped.add('timeline');
    });

    expect(stopped, ['subTrack']);

    await coordinator.begin(kSpliceClipOwner, () async {
      stopped.add('clip');
    });
    expect(stopped, ['subTrack', 'timeline']);

    // 同一 owner 重复申请不会重复停止自己
    await coordinator.begin(kSpliceClipOwner, () async {
      stopped.add('clip');
    });
    expect(stopped, ['subTrack', 'timeline']);
  });

  test('end 释放独占，stopAll 停止当前播放并清空拥有者', () async {
    final coordinator = PlaybackCoordinator();
    final stopped = <String>[];

    await coordinator.begin(kTimelineOwner, () async {
      stopped.add('timeline');
    });
    coordinator.end(kTimelineOwner);
    await coordinator.stopAll();
    expect(stopped, isEmpty);

    await coordinator.begin(kEditorSingleOwner, () async {
      stopped.add('single');
    });
    await coordinator.stopAll();
    expect(stopped, ['single']);
    await coordinator.stopAll();
    expect(stopped, ['single']);
  });

  test('pauseAll 调用暂停回调并保留独占，之后 stopAll 仍能停止', () async {
    final coordinator = PlaybackCoordinator();
    final events = <String>[];

    await coordinator.begin(
      kEditorSubTrackOwner,
      () async => events.add('stop'),
      pause: () async => events.add('pause'),
    );
    await coordinator.pauseAll();
    expect(events, ['pause']);

    // 暂停后再次 begin 同一 owner 不会停止/清空自己
    await coordinator.begin(
      kEditorSubTrackOwner,
      () async => events.add('stop'),
      pause: () async => events.add('pause'),
    );
    expect(events, ['pause']);

    await coordinator.stopAll();
    expect(events, ['pause', 'stop']);
  });

  test('中断暂停回调异常时退回停止，避免继续外放', () async {
    final coordinator = PlaybackCoordinator();
    final events = <String>[];

    await coordinator.begin(
      kTimelineOwner,
      () async => events.add('stop'),
      pause: () async {
        events.add('pause');
        throw StateError('pause failed');
      },
    );
    await coordinator.pauseAll();
    expect(events, ['pause', 'stop']);
  });

  test('没有暂停回调或无活动播放时 pauseAll 安全返回', () async {
    final coordinator = PlaybackCoordinator();
    await coordinator.pauseAll();

    final stopped = <String>[];
    await coordinator.begin(kEditorSingleOwner, () async {
      stopped.add('single');
    });
    await coordinator.pauseAll();
    expect(stopped, ['single']);
  });
}
