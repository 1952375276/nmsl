// M3 拼接队列状态单测（F-06 / F-07 / TC-11，使用 Fake 试听控制器）
import 'dart:async';

import 'package:audioclipper/core/constants/audio_constants.dart';
import 'package:audioclipper/core/errors/app_exception.dart';
import 'package:audioclipper/domain/models/audio_clip.dart';
import 'package:audioclipper/domain/models/audio_source.dart';
import 'package:audioclipper/features/splice/splice_provider.dart';
import 'package:audioclipper/infrastructure/player/preview_player_service.dart';
import 'package:audioclipper/infrastructure/player/timeline_preview_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakePlayer implements PreviewPlayerController {
  int listenerCount = 0;
  late final StreamController<PreviewPlayerSnapshot> _controller;

  _FakePlayer() {
    _controller = StreamController<PreviewPlayerSnapshot>.broadcast(
      onListen: () => listenerCount++,
      onCancel: () => listenerCount--,
    );
  }

  @override
  Stream<PreviewPlayerSnapshot> get snapshotStream => _controller.stream;
  @override
  PreviewPlayerSnapshot snapshot = const PreviewPlayerSnapshot();
  String? lastPath;
  int? lastStart;
  int? lastEnd;
  int stopCount = 0;
  int pauseCount = 0;
  int resumeCount = 0;
  int seekCount = 0;
  int? lastSeekPositionMs;

  Future<void> emit(PreviewPlayerSnapshot snapshot) async {
    _controller.add(snapshot);
    await Future<void>.delayed(Duration.zero);
  }

  @override
  Future<void> play(
    String path, {
    required int startMs,
    required int endMs,
  }) async {
    lastPath = path;
    lastStart = startMs;
    lastEnd = endMs;
  }

  @override
  Future<void> pause() async => pauseCount++;
  @override
  Future<void> resume() async => resumeCount++;
  @override
  Future<void> stop() async => stopCount++;
  @override
  Future<void> seekTo(int positionMs) async {
    seekCount++;
    lastSeekPositionMs = positionMs;
  }

  @override
  void scheduleRangeUpdate({
    required String path,
    required int startMs,
    required int endMs,
  }) {}
  @override
  Future<void> dispose() async => _controller.close();
}

class _FakeTimelinePlayer implements TimelinePlayerController {
  final _controller = StreamController<TimelinePlayerSnapshot>.broadcast();
  TimelinePlayerSnapshot _snapshot = const TimelinePlayerSnapshot();
  int playCount = 0;
  int stopCount = 0;
  int pauseCount = 0;
  int resumeCount = 0;
  int invalidateCount = 0;
  int seekCount = 0;
  int? lastSeekPositionMs;
  List<AudioClip>? lastClips;

  @override
  Stream<TimelinePlayerSnapshot> get snapshotStream => _controller.stream;
  @override
  TimelinePlayerSnapshot get snapshot => _snapshot;

  Future<void> emit(TimelinePlayerSnapshot snapshot) async {
    _snapshot = snapshot;
    _controller.add(snapshot);
    await Future<void>.delayed(Duration.zero);
  }

  @override
  Future<void> play(List<AudioClip> clips, List<AudioSource> sources) async {
    playCount++;
    lastClips = List.unmodifiable(clips);
    await emit(
      const TimelinePlayerSnapshot(
        state: TimelinePlaybackState.playing,
        renderProgress: 1,
        synthesized: true,
      ),
    );
  }

  @override
  Future<void> pause() async {
    pauseCount++;
    await emit(_snapshot.copyWith(state: TimelinePlaybackState.paused));
  }

  @override
  Future<void> resume() async {
    resumeCount++;
    await emit(_snapshot.copyWith(state: TimelinePlaybackState.playing));
  }

  @override
  Future<void> stop() async {
    stopCount++;
    await emit(TimelinePlayerSnapshot(synthesized: _snapshot.synthesized));
  }

  @override
  Future<void> seekTo(int positionMs) async {
    seekCount++;
    lastSeekPositionMs = positionMs;
  }

  @override
  Future<void> invalidate() async {
    invalidateCount++;
    stopCount++;
    await emit(const TimelinePlayerSnapshot());
  }

  @override
  Future<void> dispose() async => _controller.close();
}

AudioSource makeSource(String id) => AudioSource(
  id: id,
  originalName: '$id.wav',
  cachedPath: '/tmp/$id.wav',
  durationMs: 30000,
  sampleRate: 44100,
  channels: 1,
  peaks: const [0.2, 0.8],
);

void main() {
  ProviderContainer makeContainer(
    _FakePlayer player, {
    _FakeTimelinePlayer? timelinePlayer,
  }) => ProviderContainer(
    overrides: [
      splicePlayerProvider.overrideWithValue(player),
      mainTrackPlayerProvider.overrideWithValue(
        timelinePlayer ?? _FakeTimelinePlayer(),
      ),
    ],
  );

  test('添加片段为非破坏性：队列只记录 sourceId，源文件按 id 缓存', () {
    final container = makeContainer(_FakePlayer());
    addTearDown(container.dispose);
    final notifier = container.read(spliceProvider.notifier);
    final source = makeSource('src_a');

    final id = notifier.addClip(source: source, startMs: 1000, endMs: 5000);
    final state = container.read(spliceProvider);

    expect(state.clips.length, 1);
    expect(state.clips.single.clipId, id);
    expect(state.clips.single.sourceId, 'src_a');
    expect(state.sources['src_a']?.cachedPath, '/tmp/src_a.wav');
    expect(state.totalDurationMs, 4000);
  });

  test('队列超过 20 段时抛 InvalidClipException', () {
    final container = makeContainer(_FakePlayer());
    addTearDown(container.dispose);
    final notifier = container.read(spliceProvider.notifier);
    final source = makeSource('src_a');

    for (var i = 0; i < kMaxSpliceClips; i++) {
      notifier.addClip(source: source, startMs: 0, endMs: 1000 + i * 100);
    }
    expect(
      () => notifier.addClip(source: source, startMs: 0, endMs: 2000),
      throwsA(isA<InvalidClipException>()),
    );
    expect(container.read(spliceProvider).clips.length, kMaxSpliceClips);
  });

  test('删除片段后回收不再被引用的源文件缓存', () async {
    final container = makeContainer(_FakePlayer());
    addTearDown(container.dispose);
    final notifier = container.read(spliceProvider.notifier);

    notifier.addClip(source: makeSource('src_a'), startMs: 0, endMs: 1000);
    notifier.addClip(source: makeSource('src_b'), startMs: 0, endMs: 1000);
    final firstId = container.read(spliceProvider).clips.first.clipId;
    await notifier.removeClip(firstId);

    final state = container.read(spliceProvider);
    expect(state.clips.length, 1);
    expect(state.sources.containsKey('src_a'), isFalse);
    expect(state.sources.containsKey('src_b'), isTrue);
  });

  test('拖拽排序与上移下移即时改变导出顺序', () {
    final container = makeContainer(_FakePlayer());
    addTearDown(container.dispose);
    final notifier = container.read(spliceProvider.notifier);
    final source = makeSource('src_a');

    notifier.addClip(source: source, startMs: 0, endMs: 1000);
    notifier.addClip(source: source, startMs: 1000, endMs: 2000);
    notifier.addClip(source: source, startMs: 2000, endMs: 3000);

    // onReorderItem 语义：把 index 0 拖到调整后的 index 2
    notifier.reorder(0, 2);
    expect(
      container.read(spliceProvider).clips.map((c) => c.startMs).toList(),
      [1000, 2000, 0],
    );

    notifier.moveClip(2, -1);
    expect(
      container.read(spliceProvider).clips.map((c) => c.startMs).toList(),
      [1000, 0, 2000],
    );
  });

  test('moveClipTo 按原始索引拖动排序（主轨道水平时间轴）', () {
    final container = makeContainer(_FakePlayer());
    addTearDown(container.dispose);
    final notifier = container.read(spliceProvider.notifier);
    final source = makeSource('src_a');

    notifier.addClip(source: source, startMs: 0, endMs: 1000);
    notifier.addClip(source: source, startMs: 1000, endMs: 2000);
    notifier.addClip(source: source, startMs: 2000, endMs: 3000);

    // 把第 0 段拖到第 2 段位置
    notifier.moveClipTo(0, 2);
    expect(
      container.read(spliceProvider).clips.map((c) => c.startMs).toList(),
      [1000, 2000, 0],
    );
    // 把第 2 段拖回第 0 段位置
    notifier.moveClipTo(2, 0);
    expect(
      container.read(spliceProvider).clips.map((c) => c.startMs).toList(),
      [0, 1000, 2000],
    );
  });

  test('单段试听按片段区间播放，播放/暂停/继续与停止状态一致', () async {
    final player = _FakePlayer();
    final container = makeContainer(player);
    addTearDown(container.dispose);
    final notifier = container.read(spliceProvider.notifier);

    notifier.addClip(source: makeSource('src_a'), startMs: 3000, endMs: 8000);
    final clip = container.read(spliceProvider).clips.single;

    await notifier.togglePlayClip(clip);
    expect(player.lastPath, '/tmp/src_a.wav');
    expect(player.lastStart, 3000);
    expect(player.lastEnd, 8000);
    expect(container.read(spliceProvider).playingClipId, clip.clipId);

    await player.emit(
      const PreviewPlayerSnapshot(state: PreviewPlaybackState.playing),
    );
    await notifier.togglePlayClip(clip);
    expect(player.pauseCount, 1);

    await player.emit(
      const PreviewPlayerSnapshot(state: PreviewPlaybackState.paused),
    );
    await notifier.togglePlayClip(clip);
    expect(player.resumeCount, 1);

    await notifier.stopPlayback();
    expect(player.stopCount, 1);
  });

  test('清空重建重置队列与源缓存并停止试听', () async {
    final player = _FakePlayer();
    final container = makeContainer(player);
    addTearDown(container.dispose);
    final notifier = container.read(spliceProvider.notifier);

    notifier.addClip(source: makeSource('src_a'), startMs: 0, endMs: 1000);
    await notifier.clear();

    final state = container.read(spliceProvider);
    expect(state.clips, isEmpty);
    expect(state.sources, isEmpty);
    expect(player.stopCount, 1);
  });

  test('编辑面板可改单段起止点与音量淡入淡出', () async {
    final container = makeContainer(_FakePlayer());
    addTearDown(container.dispose);
    final notifier = container.read(spliceProvider.notifier);

    notifier.addClip(source: makeSource('src_a'), startMs: 1000, endMs: 9000);
    final id = container.read(spliceProvider).clips.single.clipId;

    await notifier.updateClipRange(id, startMs: 2000, endMs: 7000);
    notifier.updateClipParams(id, volume: 1.5, fadeInMs: 40, fadeOutMs: 30);
    await notifier.nudgeClipRange(id, startDelta: 100, endDelta: -100);

    final clip = container.read(spliceProvider).clips.single;
    expect(clip.startMs, 2100);
    expect(clip.endMs, 6900);
    expect(clip.volume, 1.5);
    expect(clip.fadeInMs, 40);
    expect(clip.fadeOutMs, 30);
  });

  test('播放状态由 snapshot 驱动，按钮状态与真实播放一致', () async {
    final player = _FakePlayer();
    final container = makeContainer(player);
    addTearDown(container.dispose);
    final notifier = container.read(spliceProvider.notifier);

    notifier.addClip(source: makeSource('src_a'), startMs: 1000, endMs: 5000);
    final clip = container.read(spliceProvider).clips.single;

    await notifier.togglePlayClip(clip);
    expect(container.read(spliceProvider).playingClipId, clip.clipId);
    expect(
      container.read(spliceProvider).playbackState,
      PreviewPlaybackState.loading,
    );

    await player.emit(
      const PreviewPlayerSnapshot(state: PreviewPlaybackState.playing),
    );
    expect(container.read(spliceProvider).isPlayingClip(clip.clipId), isTrue);

    await player.emit(
      const PreviewPlayerSnapshot(state: PreviewPlaybackState.paused),
    );
    expect(
      container.read(spliceProvider).playbackState,
      PreviewPlaybackState.paused,
    );
    expect(container.read(spliceProvider).playingClipId, clip.clipId);

    await player.emit(
      const PreviewPlayerSnapshot(state: PreviewPlaybackState.idle),
    );
    expect(container.read(spliceProvider).playingClipId, isNull);
    expect(
      container.read(spliceProvider).playbackState,
      PreviewPlaybackState.idle,
    );
  });

  test('invalidateSource 保留片段但移除源缓存以标记源文件已失效', () async {
    final player = _FakePlayer();
    final container = makeContainer(player);
    addTearDown(container.dispose);
    final notifier = container.read(spliceProvider.notifier);

    final a = makeSource('src_a');
    final b = makeSource('src_b');
    notifier.addClip(source: a, startMs: 0, endMs: 1000);
    notifier.addClip(source: b, startMs: 0, endMs: 1000);
    final clipA = container.read(spliceProvider).clips.first;

    await notifier.togglePlayClip(clipA);
    await notifier.invalidateSource('src_a');

    final state = container.read(spliceProvider);
    expect(state.clips.length, 2);
    expect(state.sourceOf(state.clips.first), isNull);
    expect(state.sourceOf(state.clips.last)?.id, 'src_b');
    expect(state.playingClipId, isNull);
    expect(player.stopCount, greaterThanOrEqualTo(1));
  });

  test('主轨道整体试听按当前片段顺序播放，暂停/继续与变更失效一致', () async {
    final singlePlayer = _FakePlayer();
    final timelinePlayer = _FakeTimelinePlayer();
    final container = makeContainer(
      singlePlayer,
      timelinePlayer: timelinePlayer,
    );
    addTearDown(container.dispose);
    final notifier = container.read(spliceProvider.notifier);

    notifier.addClip(source: makeSource('src_a'), startMs: 0, endMs: 2000);
    notifier.addClip(source: makeSource('src_b'), startMs: 1000, endMs: 4000);
    final clips = container.read(spliceProvider).clips;

    await notifier.toggleTimelinePlayback();
    expect(timelinePlayer.playCount, 1);
    expect(
      timelinePlayer.lastClips!.map((c) => c.clipId).toList(),
      clips.map((c) => c.clipId).toList(),
    );
    expect(
      container.read(spliceProvider).timelineState,
      TimelinePlaybackState.playing,
    );

    await notifier.toggleTimelinePlayback();
    expect(timelinePlayer.pauseCount, 1);
    expect(
      container.read(spliceProvider).timelineState,
      TimelinePlaybackState.paused,
    );

    await notifier.toggleTimelinePlayback();
    expect(timelinePlayer.resumeCount, 1);

    notifier.moveClipTo(0, 1);
    expect(timelinePlayer.stopCount, greaterThanOrEqualTo(1));
    expect(
      container.read(spliceProvider).timelineState,
      TimelinePlaybackState.idle,
    );
    expect(container.read(spliceProvider).clips.first.clipId, clips[1].clipId);
  });

  test('主轨道试听激活片段随时间轴位置切换', () async {
    final timelinePlayer = _FakeTimelinePlayer();
    final container = makeContainer(
      _FakePlayer(),
      timelinePlayer: timelinePlayer,
    );
    addTearDown(container.dispose);
    final notifier = container.read(spliceProvider.notifier);

    notifier.addClip(source: makeSource('src_a'), startMs: 0, endMs: 2000);
    notifier.addClip(source: makeSource('src_b'), startMs: 1000, endMs: 4000);
    final clips = container.read(spliceProvider).clips;

    await notifier.toggleTimelinePlayback();
    await timelinePlayer.emit(
      const TimelinePlayerSnapshot(
        state: TimelinePlaybackState.playing,
        activeClipId: 'clip_x',
        positionMs: 2500,
        renderProgress: 1,
      ),
    );
    expect(container.read(spliceProvider).timelineActiveClipId, 'clip_x');
    expect(
      container.read(spliceProvider).isTimelineClipActive('clip_x'),
      isTrue,
    );
    expect(
      container.read(spliceProvider).isTimelineClipActive(clips.first.clipId),
      isFalse,
    );
  });

  test('主轨道试听与单段试听互斥，同时只有一个播放器播放', () async {
    final singlePlayer = _FakePlayer();
    final timelinePlayer = _FakeTimelinePlayer();
    final container = makeContainer(
      singlePlayer,
      timelinePlayer: timelinePlayer,
    );
    addTearDown(container.dispose);
    final notifier = container.read(spliceProvider.notifier);

    notifier.addClip(source: makeSource('src_a'), startMs: 0, endMs: 2000);
    final clip = container.read(spliceProvider).clips.first;

    await notifier.toggleTimelinePlayback();
    expect(timelinePlayer.playCount, 1);

    await notifier.togglePlayClip(clip);
    expect(timelinePlayer.stopCount, greaterThanOrEqualTo(1));
    expect(singlePlayer.lastPath, '/tmp/src_a.wav');

    await notifier.toggleTimelinePlayback();
    expect(singlePlayer.stopCount, greaterThanOrEqualTo(1));
    expect(timelinePlayer.playCount, 2);
  });

  test('主轨道合成完成后保持已合成状态，片段变化时失效并清除合成缓存', () async {
    final timelinePlayer = _FakeTimelinePlayer();
    final container = makeContainer(
      _FakePlayer(),
      timelinePlayer: timelinePlayer,
    );
    addTearDown(container.dispose);
    final notifier = container.read(spliceProvider.notifier);

    notifier.addClip(source: makeSource('src_a'), startMs: 0, endMs: 2000);
    notifier.addClip(source: makeSource('src_b'), startMs: 0, endMs: 3000);
    expect(container.read(spliceProvider).timelineSynthesized, isFalse);

    await notifier.toggleTimelinePlayback();
    expect(container.read(spliceProvider).timelineSynthesized, isTrue);

    // 暂停 / 继续不影响已合成状态
    await notifier.toggleTimelinePlayback();
    expect(container.read(spliceProvider).timelineSynthesized, isTrue);
    await notifier.toggleTimelinePlayback();
    expect(container.read(spliceProvider).timelineSynthesized, isTrue);

    // 片段顺序变化：失效并通知清除缓存
    notifier.moveClipTo(0, 1);
    expect(container.read(spliceProvider).timelineSynthesized, isFalse);
    expect(timelinePlayer.invalidateCount, 1);

    // 重新试听合成后恢复显示
    await notifier.toggleTimelinePlayback();
    expect(container.read(spliceProvider).timelineSynthesized, isTrue);
    expect(timelinePlayer.playCount, 2);

    // 调整片段参数同样失效
    notifier.updateClipParams(
      container.read(spliceProvider).clips.first.clipId,
      volume: 0.5,
    );
    expect(container.read(spliceProvider).timelineSynthesized, isFalse);
    expect(timelinePlayer.invalidateCount, 2);
  });

  test('拖动整合条定位播放进度：仅已合成时生效，暂停/未播放也可移动位置', () async {
    final timelinePlayer = _FakeTimelinePlayer();
    final container = makeContainer(
      _FakePlayer(),
      timelinePlayer: timelinePlayer,
    );
    addTearDown(container.dispose);
    final notifier = container.read(spliceProvider.notifier);

    notifier.addClip(source: makeSource('src_a'), startMs: 0, endMs: 2000);
    notifier.addClip(source: makeSource('src_b'), startMs: 0, endMs: 3000);

    // 未合成前拖动无效
    await notifier.seekTimeline(1000);
    expect(timelinePlayer.seekCount, 0);

    await notifier.toggleTimelinePlayback();
    await notifier.toggleTimelinePlayback(); // 暂停
    expect(
      container.read(spliceProvider).timelineState,
      TimelinePlaybackState.paused,
    );

    await notifier.seekTimeline(2500);
    expect(timelinePlayer.seekCount, 1);
    expect(timelinePlayer.lastSeekPositionMs, 2500);
    expect(container.read(spliceProvider).timelinePositionMs, 2500);

    // 超出总时长时钳制到末尾
    await notifier.seekTimeline(99999);
    expect(timelinePlayer.lastSeekPositionMs, 5000);
  });
}
