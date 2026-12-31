// M2 EditorNotifier 区间状态编排单测（使用 Fake 试听控制器，避免平台通道依赖）
import 'dart:async';

import 'package:audioclipper/core/constants/audio_constants.dart';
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

  int? lastPlayStart;
  int? lastPlayEnd;
  int? lastSeekMs;
  int seekCount = 0;
  int? scheduledStart;
  int? scheduledEnd;
  int scheduleCount = 0;
  int stopCount = 0;

  @override
  Future<void> play(String path, {required int startMs, required int endMs}) async {
    lastPlayStart = startMs;
    lastPlayEnd = endMs;
  }

  @override
  Future<void> pause() async {}

  @override
  Future<void> resume() async {}

  @override
  Future<void> stop() async {
    stopCount++;
  }

  @override
  Future<void> seekTo(int positionMs) async {
    seekCount++;
    lastSeekMs = positionMs;
  }

  @override
  void scheduleRangeUpdate({
    required String path,
    required int startMs,
    required int endMs,
  }) {
    scheduleCount++;
    scheduledStart = startMs;
    scheduledEnd = endMs;
  }

  @override
  Future<void> dispose() async => _controller.close();
}

class _FakeAudioLibrary extends AudioLibraryNotifier {
  _FakeAudioLibrary(this.source);
  final AudioSource source;

  @override
  AudioLibraryState build() =>
      AudioLibraryState(sources: [source], selectedSource: source);
}

void main() {
  const source = AudioSource(
    id: 'src_test',
    originalName: 'test.wav',
    cachedPath: '/tmp/src_test.wav',
    durationMs: 20000,
    sampleRate: 44100,
    channels: 1,
    peaks: [0.5, 0.8],
  );

  ProviderContainer makeContainer(_FakePlayer player) => ProviderContainer(
        overrides: [
          audioLibraryProvider.overrideWith(() => _FakeAudioLibrary(source)),
          previewPlayerServiceProvider.overrideWithValue(player),
        ],
      );

  test('初始区间为整段音频', () {
    final container = makeContainer(_FakePlayer());
    addTearDown(container.dispose);
    final editor = container.read(editorProvider);
    expect(editor.startMs, 0);
    expect(editor.endMs, source.durationMs);
    expect(editor.selectedDurationMs, source.durationMs);
  });

  test('拖动起点越过终点时钳制到 endMs - 500ms 并触发防抖重设', () {
    final player = _FakePlayer();
    final container = makeContainer(player);
    addTearDown(container.dispose);
    final notifier = container.read(editorProvider.notifier);

    notifier.setStartMs(99999);
    expect(container.read(editorProvider).startMs, source.durationMs - kMinClipDurationMs);
    expect(player.scheduleCount, 1);
    expect(player.scheduledStart, source.durationMs - kMinClipDurationMs);
    expect(player.scheduledEnd, source.durationMs);
  });

  test('拖动终点越过起点时钳制到 startMs + 500ms', () {
    final container = makeContainer(_FakePlayer());
    addTearDown(container.dispose);
    final notifier = container.read(editorProvider.notifier);

    notifier.setStartMs(5000);
    notifier.setEndMs(1000);
    expect(container.read(editorProvider).endMs, 5500);
    expect(container.read(editorProvider).selectedDurationMs, kMinClipDurationMs);
  });

  test('±0.1s 微调精确移动 100ms 且不越界', () {
    final container = makeContainer(_FakePlayer());
    addTearDown(container.dispose);
    final notifier = container.read(editorProvider.notifier);

    notifier.setStartMs(1500);
    notifier.setEndMs(18000);

    notifier.nudgeStart(100);
    notifier.nudgeEnd(-100);
    expect(container.read(editorProvider).startMs, 1600);
    expect(container.read(editorProvider).endMs, 17900);

    for (var i = 0; i < 20; i++) {
      notifier.nudgeStart(-100);
    }
    expect(container.read(editorProvider).startMs, 0);
  });

  test('播放时传入当前选区起止时间', () async {
    final player = _FakePlayer();
    final container = makeContainer(player);
    addTearDown(container.dispose);
    final notifier = container.read(editorProvider.notifier);

    notifier.setStartMs(12000);
    notifier.setEndMs(19000);
    await notifier.togglePlay();

    expect(player.lastPlayStart, 12000);
    expect(player.lastPlayEnd, 19000);
  });
}
