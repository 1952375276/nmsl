// 副轨道样式与起止微调控件单测
import 'dart:async';

import 'package:audioclipper/app/theme.dart';
import 'package:audioclipper/domain/models/audio_clip.dart';
import 'package:audioclipper/domain/models/audio_source.dart';
import 'package:audioclipper/features/editor/editor_provider.dart';
import 'package:audioclipper/features/editor/widgets/sub_track_tile.dart';
import 'package:audioclipper/features/editor/widgets/waveform_trimmer.dart';
import 'package:audioclipper/features/library/audio_library_provider.dart';
import 'package:audioclipper/features/splice/splice_provider.dart';
import 'package:audioclipper/infrastructure/player/preview_player_service.dart';
import 'package:audioclipper/infrastructure/player/timeline_preview_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeLibrary extends AudioLibraryNotifier {
  _FakeLibrary(this.items);
  final List<AudioSource> items;
  @override
  AudioLibraryState build() => AudioLibraryState(sources: items);
}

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
  Future<void> seekTo(int positionMs) async {}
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
  @override
  Stream<TimelinePlayerSnapshot> get snapshotStream => _controller.stream;
  @override
  TimelinePlayerSnapshot snapshot = const TimelinePlayerSnapshot();
  @override
  Future<void> play(List<AudioClip> clips, List<AudioSource> sources) async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> seekTo(int positionMs) async {}
  @override
  Future<void> invalidate() async {}
  @override
  Future<void> dispose() async => _controller.close();
}

void main() {
  final source = AudioSource(
    id: 's1',
    originalName: '测试音频.wav',
    cachedPath: '/tmp/s1.wav',
    durationMs: 20000,
    sampleRate: 44100,
    channels: 2,
    peaks: const [0.3, 0.8, 0.5],
  );

  ProviderContainer makeContainer() => ProviderContainer(
    overrides: [
      audioLibraryProvider.overrideWith(() => _FakeLibrary([source])),
      previewPlayerServiceProvider.overrideWithValue(_FakePlayer()),
      splicePlayerProvider.overrideWithValue(_FakePlayer()),
      mainTrackPlayerProvider.overrideWithValue(_FakeTimelinePlayer()),
    ],
  );

  Widget wrap(Widget child, ProviderContainer container) =>
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      );

  testWidgets('副轨道起点与终点都有 ±0.1s 微调按钮', (tester) async {
    final container = makeContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      wrap(SubTrackTile(source: source, index: 0), container),
    );

    expect(find.byTooltip('起点 -0.1s'), findsOneWidget);
    expect(find.byTooltip('起点 +0.1s'), findsOneWidget);
    expect(find.byTooltip('终点 -0.1s'), findsOneWidget);
    expect(find.byTooltip('终点 +0.1s'), findsOneWidget);

    await tester.tap(find.byTooltip('起点 +0.1s'));
    await tester.pumpAndSettle();
    expect(container.read(editorProvider).rangeOf('s1').startMs, 100);

    await tester.tap(find.byTooltip('终点 -0.1s'));
    await tester.pumpAndSettle();
    expect(container.read(editorProvider).rangeOf('s1').endMs, 19900);
  });

  testWidgets('加入主轨道按钮为图标 + 文字，选区边界条颜色区分', (tester) async {
    final container = makeContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      wrap(SubTrackTile(source: source, index: 0), container),
    );

    final button = find.widgetWithText(FilledButton, '加入主轨道');
    expect(button, findsOneWidget);
    expect(
      find.descendant(of: button, matching: find.byIcon(Icons.add)),
      findsOneWidget,
    );

    final trimmer = tester.widget<WaveformTrimmer>(
      find.byType(WaveformTrimmer),
    );
    expect(
      trimmer.startHandleColor,
      AppTheme.selectionStartHandle(Brightness.light),
    );
    expect(
      trimmer.endHandleColor,
      AppTheme.selectionEndHandle(Brightness.light),
    );
    expect(trimmer.startHandleColor, isNot(trimmer.endHandleColor));

    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(container.read(spliceProvider).clips.length, 1);
  });

  testWidgets('波形裁剪只有按住左右边界条才能调整选区，点击/拖动波形其他位置无效', (tester) async {
    int? startChanged;
    int? endChanged;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              height: 96,
              child: WaveformTrimmer(
                peaks: const [0.5, 0.8, 0.6],
                startMs: 5000,
                endMs: 15000,
                durationMs: 20000,
                onStartChanged: (v) => startChanged = v,
                onEndChanged: (v) => endChanged = v,
              ),
            ),
          ),
        ),
      ),
    );
    final rect = tester.getRect(find.byType(WaveformTrimmer));

    // 点击并拖动波形中部（远离左右边界条）不应移动任何边界
    final middle = await tester.startGesture(
      Offset(rect.left + rect.width * 0.5, rect.center.dy),
    );
    await middle.moveBy(const Offset(40, 0));
    await tester.pump();
    await middle.up();
    await tester.pump();
    expect(startChanged, isNull);
    expect(endChanged, isNull);

    // 按住起点边界条（5000/20000 = 0.25）拖动到 0.35 处
    final startDrag = await tester.startGesture(
      Offset(rect.left + rect.width * 0.25, rect.center.dy),
    );
    await startDrag.moveBy(Offset(rect.width * 0.1, 0));
    await tester.pump();
    await startDrag.up();
    await tester.pump();
    expect(startChanged, closeTo(7000, 300));
    expect(endChanged, isNull);

    // 按住终点边界条（15000/20000 = 0.75）拖动到 0.65 处
    final endDrag = await tester.startGesture(
      Offset(rect.left + rect.width * 0.75, rect.center.dy),
    );
    await endDrag.moveBy(Offset(-rect.width * 0.1, 0));
    await tester.pump();
    await endDrag.up();
    await tester.pump();
    expect(endChanged, closeTo(13000, 300));
  });

  testWidgets('按住播放游标拖动可 seek 到对应位置且不改动选区', (tester) async {
    final seeks = <int>[];
    int? startChanged;
    int? endChanged;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              height: 96,
              child: WaveformTrimmer(
                peaks: const [0.5, 0.8, 0.6],
                startMs: 0,
                endMs: 20000,
                durationMs: 20000,
                cursorMs: 5000,
                onCursorChanged: seeks.add,
                onStartChanged: (v) => startChanged = v,
                onEndChanged: (v) => endChanged = v,
              ),
            ),
          ),
        ),
      ),
    );
    final rect = tester.getRect(find.byType(WaveformTrimmer));

    // 游标在 0.25 处，拖到 0.6 处
    final drag = await tester.startGesture(
      Offset(rect.left + rect.width * 0.25, rect.center.dy),
    );
    await drag.moveBy(Offset(rect.width * 0.35, 0));
    await tester.pump();
    await drag.up();
    await tester.pump();

    expect(seeks, isNotEmpty);
    expect(seeks.last, closeTo(12000, 600));
    expect(startChanged, isNull);
    expect(endChanged, isNull);
  });

  testWidgets('播放游标与边界条很近时按落点就近选择操控目标', (tester) async {
    final seeks = <int>[];
    int? startChanged;
    int? endChanged;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              height: 96,
              child: WaveformTrimmer(
                peaks: const [0.5, 0.8, 0.6],
                startMs: 5000,
                endMs: 15000,
                durationMs: 20000,
                // 起点在 x=75，游标 5500 在 x=82.5，两者仅相隔 7.5px
                cursorMs: 5500,
                onCursorChanged: seeks.add,
                onStartChanged: (v) => startChanged = v,
                onEndChanged: (v) => endChanged = v,
              ),
            ),
          ),
        ),
      ),
    );
    final rect = tester.getRect(find.byType(WaveformTrimmer));

    // 按住游标中心（离起点边界只有 7.5px）：应拖游标而不是边界条
    final cursorDrag = await tester.startGesture(
      Offset(rect.left + rect.width * 0.275, rect.center.dy),
    );
    await cursorDrag.moveBy(Offset(rect.width * 0.1, 0));
    await tester.pump();
    await cursorDrag.up();
    await tester.pump();
    expect(seeks, isNotEmpty);
    expect(seeks.last, closeTo(7500, 600));
    expect(startChanged, isNull);
    expect(endChanged, isNull);

    // 按住起点边界条中心：应调起点而不是游标
    final seeksBefore = seeks.length;
    final handleDrag = await tester.startGesture(
      Offset(rect.left + rect.width * 0.25, rect.center.dy),
    );
    await handleDrag.moveBy(Offset(rect.width * 0.1, 0));
    await tester.pump();
    await handleDrag.up();
    await tester.pump();
    expect(startChanged, isNotNull);
    expect(startChanged, greaterThan(5000));
    expect(seeks.length, seeksBefore);
  });

  testWidgets('无播放游标时点击拖动波形不会触发 seek', (tester) async {
    final seeks = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 300,
              height: 96,
              child: WaveformTrimmer(
                peaks: const [0.5, 0.8, 0.6],
                startMs: 5000,
                endMs: 15000,
                durationMs: 20000,
                onCursorChanged: seeks.add,
              ),
            ),
          ),
        ),
      ),
    );
    final rect = tester.getRect(find.byType(WaveformTrimmer));
    final drag = await tester.startGesture(
      Offset(rect.left + rect.width * 0.5, rect.center.dy),
    );
    await drag.moveBy(const Offset(50, 0));
    await tester.pump();
    await drag.up();
    await tester.pump();
    expect(seeks, isEmpty);
  });
}
