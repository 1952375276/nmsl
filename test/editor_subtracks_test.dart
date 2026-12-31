// M3 多轨模式：副轨道勾选与选区状态单测
import 'dart:async';

import 'package:audioclipper/domain/models/audio_source.dart';
import 'package:audioclipper/features/editor/editor_provider.dart';
import 'package:audioclipper/features/library/audio_library_provider.dart';
import 'package:audioclipper/infrastructure/player/preview_player_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakePlayer implements PreviewPlayerController {
  final _controller = StreamController<PreviewPlayerSnapshot>.broadcast();
  @override
  Stream<PreviewPlayerSnapshot> get snapshotStream => _controller.stream;
  @override
  PreviewPlayerSnapshot snapshot = const PreviewPlayerSnapshot();
  @override
  Future<void> play(
    String path, {
    required int startMs,
    required int endMs,
  }) async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> seekTo(int positionMs) async {
    seekCount++;
    lastSeekMs = positionMs;
  }

  int seekCount = 0;
  int? lastSeekMs;
  @override
  void scheduleRangeUpdate({
    required String path,
    required int startMs,
    required int endMs,
  }) {}
  @override
  Future<void> dispose() async => _controller.close();
}

class _FakeLibrary extends AudioLibraryNotifier {
  _FakeLibrary(this.items);
  final List<AudioSource> items;

  @override
  AudioLibraryState build() =>
      AudioLibraryState(sources: items, selectedSource: items.firstOrNull);
}

AudioSource source(String id, int durationMs) => AudioSource(
  id: id,
  originalName: '$id.wav',
  cachedPath: '/tmp/$id.wav',
  durationMs: durationMs,
  sampleRate: 44100,
  channels: 1,
  peaks: const [0.3, 0.7],
);

void main() {
  final s1 = source('s1', 20000);
  final s2 = source('s2', 30000);
  final s3 = source('s3', 10000);
  final s4 = source('s4', 12000);

  ProviderContainer makeContainer() => ProviderContainer(
    overrides: [
      audioLibraryProvider.overrideWith(() => _FakeLibrary([s1, s2, s3, s4])),
      previewPlayerServiceProvider.overrideWithValue(_FakePlayer()),
    ],
  );

  test('勾选满 2 条副轨道才展开主轨道', () async {
    final container = makeContainer();
    addTearDown(container.dispose);
    final notifier = container.read(editorProvider.notifier);

    expect(container.read(editorProvider).isMultiTrack, isFalse);
    await notifier.toggleSubTrack('s1');
    expect(container.read(editorProvider).isMultiTrack, isFalse);
    await notifier.toggleSubTrack('s2');
    expect(container.read(editorProvider).isMultiTrack, isTrue);
    expect(container.read(editorProvider).selectedSourceIds, ['s1', 's2']);
  });

  test('副轨道选区独立钳制并支持 ±0.1s 微调', () async {
    final container = makeContainer();
    addTearDown(container.dispose);
    final notifier = container.read(editorProvider.notifier);

    await notifier.toggleSubTrack('s1');
    await notifier.toggleSubTrack('s2');

    notifier.setSubTrackRange('s1', startMs: 1500, endMs: 8000);
    notifier.setSubTrackRange('s2', startMs: 2000, endMs: 12000);
    notifier.nudgeSubTrackStart('s1', 100);
    notifier.nudgeSubTrackEnd('s2', -100);

    final state = container.read(editorProvider);
    expect(state.rangeOf('s1').startMs, 1600);
    expect(state.rangeOf('s1').endMs, 8000);
    expect(state.rangeOf('s2').startMs, 2000);
    expect(state.rangeOf('s2').endMs, 11900);

    // 尝试把 s1 起点拖过终点，保留最小 500ms
    notifier.setSubTrackRange('s1', startMs: 99999);
    expect(container.read(editorProvider).rangeOf('s1').startMs, 7500);
  });

  test('页内导入的新音频自动加入副轨道，取消勾选后收起主轨道', () async {
    final container = makeContainer();
    addTearDown(container.dispose);
    final notifier = container.read(editorProvider.notifier);

    await notifier.toggleSubTrack('s1');
    await notifier.toggleSubTrack('s2');
    final imported = s4;
    notifier.addImportedSource(imported);

    expect(container.read(editorProvider).selectedSourceIds, [
      's1',
      's2',
      's4',
    ]);
    expect(container.read(editorProvider).rangeOf('s4').endMs, 12000);

    await notifier.toggleSubTrack('s2');
    await notifier.toggleSubTrack('s4');
    expect(container.read(editorProvider).isMultiTrack, isFalse);
    expect(container.read(editorProvider).selectedDurationMs, s1.durationMs);
  });

  test('setSelectedSubTracks 一次性替换副轨道并重置各轨道选区', () async {
    final container = makeContainer();
    addTearDown(container.dispose);
    final notifier = container.read(editorProvider.notifier);

    await notifier.toggleSubTrack('s1');
    await notifier.toggleSubTrack('s2');
    notifier.setSubTrackRange('s1', startMs: 1000, endMs: 4000);

    notifier.setSelectedSubTracks(['s2', 's3']);
    final state = container.read(editorProvider);
    expect(state.selectedSourceIds, ['s2', 's3']);
    expect(state.isMultiTrack, isTrue);
    expect(state.rangeOf('s2'), (startMs: 0, endMs: s2.durationMs));
    expect(state.rangeOf('s3'), (startMs: 0, endMs: s3.durationMs));
    expect(state.subTrackRanges.containsKey('s1'), isFalse);

    notifier.setSelectedSubTracks(['s1']);
    expect(container.read(editorProvider).isMultiTrack, isFalse);
  });

  test('拖动副轨道播放游标 seekTo 并钳制到当前选区内', () async {
    final container = makeContainer();
    addTearDown(container.dispose);
    final notifier = container.read(editorProvider.notifier);
    final player = container.read(previewPlayerServiceProvider) as _FakePlayer;

    await notifier.toggleSubTrack('s1');
    await notifier.toggleSubTrack('s2');
    notifier.setSubTrackRange('s1', startMs: 2000, endMs: 8000);
    await notifier.togglePlaySubTrack('s1');
    expect(container.read(editorProvider).activeSubTrackId, 's1');

    await notifier.seekSubTrack('s1', 3000);
    expect(player.seekCount, 1);
    expect(player.lastSeekMs, 3000);
    expect(container.read(editorProvider).subTrackCursorMs, 5000);

    // 超出选区末尾时钳制到区间长度（8000-2000=6000）
    await notifier.seekSubTrack('s1', 99999);
    expect(player.lastSeekMs, 6000);
    expect(container.read(editorProvider).subTrackCursorMs, 8000);

    // 负值钳制到 0
    await notifier.seekSubTrack('s1', -500);
    expect(player.lastSeekMs, 0);
    expect(container.read(editorProvider).subTrackCursorMs, 2000);

    // 非激活副轨道忽略
    await notifier.seekSubTrack('s2', 1000);
    expect(player.seekCount, 3);
  });
}
