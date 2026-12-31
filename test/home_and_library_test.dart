// 操作台波形裁剪、所有音频图标网格、选择解耦与详情删除单测
import 'dart:async';

import 'package:audioclipper/app/router.dart';
import 'package:audioclipper/domain/models/audio_clip.dart';
import 'package:audioclipper/domain/models/audio_source.dart';
import 'package:audioclipper/features/editor/editor_provider.dart';
import 'package:audioclipper/features/editor/widgets/main_track.dart';
import 'package:audioclipper/features/home/home_page.dart';
import 'package:audioclipper/features/library/all_audio_page.dart';
import 'package:audioclipper/features/library/audio_library_provider.dart';
import 'package:audioclipper/features/library/audio_selection_provider.dart';
import 'package:audioclipper/features/library/widgets/audio_tile.dart';
import 'package:audioclipper/features/library/widgets/import_tile.dart';
import 'package:audioclipper/features/main/main_tab_page.dart';
import 'package:audioclipper/features/splice/splice_provider.dart';
import 'package:audioclipper/infrastructure/player/preview_player_service.dart';
import 'package:audioclipper/infrastructure/player/timeline_preview_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeLibrary extends AudioLibraryNotifier {
  @override
  AudioLibraryState build() => AudioLibraryState(
    sources: List.generate(
      17,
      (i) => AudioSource(
        id: 's$i',
        originalName: '音频_$i.wav',
        cachedPath: '/tmp/s$i.wav',
        durationMs: 20000,
        sampleRate: 44100,
        channels: 1,
        peaks: const [0.2, 0.7],
      ),
    ),
  );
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
  int seekCount = 0;
  int? lastSeekMs;
  int invalidateCount = 0;
  @override
  Future<void> play(List<AudioClip> clips, List<AudioSource> sources) async {
    _controller.add(
      const TimelinePlayerSnapshot(
        state: TimelinePlaybackState.playing,
        renderProgress: 1,
        synthesized: true,
      ),
    );
  }

  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  Future<void> stop() async {
    _controller.add(TimelinePlayerSnapshot(synthesized: snapshot.synthesized));
  }

  @override
  Future<void> seekTo(int positionMs) async {
    seekCount++;
    lastSeekMs = positionMs;
  }

  @override
  Future<void> invalidate() async {
    invalidateCount++;
    _controller.add(const TimelinePlayerSnapshot());
  }

  @override
  Future<void> dispose() async => _controller.close();
}

ProviderContainer makeContainer({TimelinePlayerController? timelinePlayer}) =>
    ProviderContainer(
      overrides: [
        audioLibraryProvider.overrideWith(_FakeLibrary.new),
        previewPlayerServiceProvider.overrideWithValue(_FakePlayer()),
        splicePlayerProvider.overrideWithValue(_FakePlayer()),
        mainTrackPlayerProvider.overrideWithValue(
          timelinePlayer ?? _FakeTimelinePlayer(),
        ),
      ],
    );

Widget wrap(Widget child, ProviderContainer container) =>
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: child,
        routes: Map.fromEntries(
          AppRoutes.builder.entries.where((e) => e.key != AppRoutes.home),
        ),
      ),
    );

void main() {
  testWidgets('所有音频以图标网格显示全部已导入音频，导入卡片位于首位', (tester) async {
    final container = makeContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(wrap(const AllAudioPage(), container));

    expect(find.byType(ImportTile), findsOneWidget);
    expect(find.text('导入本地音频'), findsOneWidget);
    expect(find.byType(AudioTile), findsNWidgets(17));
    expect(find.text('音频_0.wav'), findsOneWidget);
    expect(find.text('音频_16.wav'), findsOneWidget);
    expect(
      tester.getTopLeft(find.byType(ImportTile)).dx,
      lessThan(tester.getTopLeft(find.byType(AudioTile).first).dx),
    );
  });

  testWidgets('所有音频多选后点开始创作一次性带入常驻主/副轨道', (tester) async {
    final container = makeContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(wrap(const MainTabPage(), container));

    await tester.tap(find.text('所有音频'));
    await tester.pumpAndSettle();

    expect(find.text('已选 0'), findsOneWidget);
    expect(find.text('开始创作'), findsOneWidget);

    await tester.tap(find.text('全选'));
    await tester.pumpAndSettle();
    expect(find.text('已选 17'), findsOneWidget);

    await tester.tap(find.text('开始创作'));
    await tester.pumpAndSettle();

    expect(find.text('波形裁剪'), findsOneWidget);
    expect(find.byType(MainTrack), findsOneWidget);
    expect(find.text('副轨道（17 条）'), findsOneWidget);
    expect(container.read(editorProvider).selectedSourceIds.length, 17);
    expect(container.read(audioSelectionProvider), isEmpty);
  });

  testWidgets('所有音频单选同样一次性带入常驻主/副轨道', (tester) async {
    final container = makeContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(wrap(const MainTabPage(), container));
    await tester.tap(find.text('所有音频'));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(AudioTile).first);
    await tester.pumpAndSettle();
    expect(find.text('已选 1'), findsOneWidget);

    await tester.tap(find.text('开始创作'));
    await tester.pumpAndSettle();

    expect(find.text('波形裁剪'), findsOneWidget);
    expect(find.byType(MainTrack), findsOneWidget);
    expect(find.text('副轨道（1 条）'), findsOneWidget);
    expect(container.read(editorProvider).selectedSourceIds, ['s0']);
    expect(container.read(audioSelectionProvider), isEmpty);
  });

  testWidgets('所有音频勾选与波形裁剪副轨道完全解耦', (tester) async {
    final container = makeContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(wrap(const MainTabPage(), container));

    // 所有音频勾选 s0 并一次性带入，带入后勾选自动清空
    await tester.tap(find.text('所有音频'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(AudioTile).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始创作'));
    await tester.pumpAndSettle();
    expect(container.read(editorProvider).selectedSourceIds, ['s0']);
    expect(container.read(audioSelectionProvider), isEmpty);

    // 回到所有音频重新勾选其他音频，不应影响操作台副轨道
    await tester.tap(find.text('所有音频'));
    await tester.pumpAndSettle();
    expect(find.text('已选 0'), findsOneWidget);
    await tester.tap(find.byType(AudioTile).at(1));
    await tester.pumpAndSettle();
    expect(container.read(audioSelectionProvider), ['s1']);
    expect(container.read(editorProvider).selectedSourceIds, ['s0']);

    // 回到操作台，副轨道仍保留 s0
    await tester.tap(find.text('操作台'));
    await tester.pumpAndSettle();
    expect(find.text('副轨道（1 条）'), findsOneWidget);

    // 编辑页内通过右上角「添加音频」加入 s2，不应反映到所有音频勾选
    await tester.tap(find.byTooltip('添加音频'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, '音频_2.wav'));
    await tester.pumpAndSettle();
    expect(container.read(editorProvider).selectedSourceIds, ['s0', 's2']);

    await tester.tap(find.text('所有音频'));
    await tester.pumpAndSettle();
    expect(find.text('已选 1'), findsOneWidget);
    expect(container.read(audioSelectionProvider), ['s1']);
  });

  testWidgets('带入确认框点取消时保留所有音频勾选状态', (tester) async {
    final container = makeContainer();
    addTearDown(container.dispose);
    final source = container.read(audioLibraryProvider).sources.first;
    container
        .read(spliceProvider.notifier)
        .addClip(source: source, startMs: 0, endMs: 3000);

    await tester.pumpWidget(wrap(const MainTabPage(), container));
    await tester.tap(find.text('所有音频'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(AudioTile).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始创作'));
    await tester.pumpAndSettle();

    expect(find.text('主轨道已有 1 段片段'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();

    expect(container.read(audioSelectionProvider), ['s0']);
    expect(find.text('已选 1'), findsOneWidget);
    expect(container.read(editorProvider).selectedSourceIds, isEmpty);
  });

  testWidgets('长按音频卡片弹出详情框并可删除（提醒失效片段）', (tester) async {
    final container = makeContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(wrap(const MainTabPage(), container));
    await tester.tap(find.text('所有音频'));
    await tester.pumpAndSettle();

    await tester.longPress(find.byType(AudioTile).first);
    await tester.pumpAndSettle();

    expect(find.text('音频_0.wav'), findsWidgets);
    expect(find.text('44100 Hz'), findsOneWidget);
    expect(find.text('裁剪'), findsOneWidget);
    expect(find.text('删除'), findsOneWidget);

    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();
    expect(find.text('删除音频'), findsOneWidget);
    expect(find.textContaining('源文件已失效'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await tester.pumpAndSettle();

    expect(container.read(audioLibraryProvider).sources.length, 16);
    expect(find.text('所有音频 (16)'), findsOneWidget);
  });

  testWidgets('主轨道已有片段时从详情框点裁剪让用户选择保留或清空', (tester) async {
    final container = makeContainer();
    addTearDown(container.dispose);
    final source = container.read(audioLibraryProvider).sources.first;
    container
        .read(spliceProvider.notifier)
        .addClip(source: source, startMs: 0, endMs: 3000);

    await tester.pumpWidget(wrap(const MainTabPage(), container));
    await tester.tap(find.text('所有音频'));
    await tester.pumpAndSettle();
    await tester.longPress(find.byType(AudioTile).first);
    await tester.pumpAndSettle();

    expect(find.text('裁剪'), findsOneWidget);
    await tester.tap(find.text('裁剪'));
    await tester.pumpAndSettle();

    expect(find.text('主轨道已有 1 段片段'), findsOneWidget);
    expect(find.text('保留'), findsOneWidget);
    expect(find.text('清空'), findsOneWidget);

    await tester.tap(find.text('清空'));
    await tester.pumpAndSettle();

    expect(container.read(spliceProvider).clips, isEmpty);
    expect(find.text('波形裁剪'), findsOneWidget);
  });

  testWidgets('所有音频单点卡片仅勾选，长按显示详情框', (tester) async {
    final container = makeContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(wrap(const MainTabPage(), container));
    await tester.tap(find.text('所有音频'));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(AudioTile).first);
    await tester.pumpAndSettle();
    expect(container.read(audioSelectionProvider), ['s0']);
    expect(find.text('裁剪'), findsNothing);

    await tester.longPress(find.byType(AudioTile).first);
    await tester.pumpAndSettle();
    expect(find.text('裁剪'), findsOneWidget);
    expect(find.text('删除'), findsOneWidget);
  });

  testWidgets('操作台作为波形裁剪页常驻主副轨道并提供右上角导出与添加音频', (tester) async {
    final container = makeContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(wrap(const HomePage(), container));

    expect(find.byType(MainTrack), findsOneWidget);
    expect(find.text('副轨道（0 条）'), findsOneWidget);
    expect(find.byTooltip('导出'), findsOneWidget);
    expect(find.byTooltip('添加音频'), findsOneWidget);
    expect(find.byType(AudioTile), findsNothing);
  });

  testWidgets('主轨道提供试听入口并按当前片段顺序播放', (tester) async {
    final container = makeContainer();
    addTearDown(container.dispose);
    final source = container.read(audioLibraryProvider).sources.first;
    container.read(spliceProvider.notifier)
      ..addClip(source: source, startMs: 0, endMs: 2000)
      ..addClip(source: source, startMs: 3000, endMs: 5000);

    await tester.pumpWidget(wrap(const MainTrack(), container));
    expect(find.text('试听'), findsOneWidget);

    await tester.tap(find.text('试听'));
    await tester.pumpAndSettle();
    expect(
      container.read(spliceProvider).timelineState,
      TimelinePlaybackState.playing,
    );
    expect(container.read(spliceProvider).clips.length, 2);
  });

  testWidgets('主轨道合成后显示整合条，片段变化时隐藏，拖动整合条可定位进度', (tester) async {
    final timelinePlayer = _FakeTimelinePlayer();
    final container = makeContainer(timelinePlayer: timelinePlayer);
    addTearDown(container.dispose);
    final source = container.read(audioLibraryProvider).sources.first;
    final notifier = container.read(spliceProvider.notifier);
    notifier
      ..addClip(source: source, startMs: 0, endMs: 2000)
      ..addClip(source: source, startMs: 2000, endMs: 5000);

    await tester.pumpWidget(wrap(const MainTrack(), container));
    expect(find.text('合成进度'), findsNothing);
    expect(find.byKey(const ValueKey('timeline_integrated_bar')), findsNothing);

    await tester.tap(find.text('试听'));
    await tester.pumpAndSettle();
    expect(find.text('合成进度'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('timeline_integrated_bar')),
      findsOneWidget,
    );
    expect(find.text('00:00.0 / 00:05.0'), findsOneWidget);

    final bar = find.byKey(const ValueKey('timeline_integrated_bar'));
    final box = tester.getRect(bar);
    final gesture = await tester.startGesture(
      box.centerLeft + const Offset(4, 0),
    );
    await gesture.moveTo(Offset(box.left + box.width * 0.5, box.center.dy));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();

    expect(timelinePlayer.seekCount, 1);
    expect(timelinePlayer.lastSeekMs, closeTo(2500, 200));
    expect(
      container.read(spliceProvider).timelinePositionMs,
      closeTo(2500, 200),
    );

    // 片段变化后整合条隐藏并失效合成缓存
    notifier.addClip(source: source, startMs: 0, endMs: 1000);
    await tester.pumpAndSettle();
    expect(find.text('合成进度'), findsNothing);
    expect(timelinePlayer.invalidateCount, greaterThanOrEqualTo(1));
  });

  testWidgets('主轨道长按拖动松手后无空指针异常且顺序更新', (tester) async {
    final container = makeContainer();
    addTearDown(container.dispose);
    final source = container.read(audioLibraryProvider).sources.first;
    final notifier = container.read(spliceProvider.notifier);
    notifier
      ..addClip(source: source, startMs: 0, endMs: 2000)
      ..addClip(source: source, startMs: 2000, endMs: 4000)
      ..addClip(source: source, startMs: 4000, endMs: 6000);
    final originalIds = container
        .read(spliceProvider)
        .clips
        .map((c) => c.clipId)
        .toList();

    await tester.pumpWidget(wrap(const MainTrack(), container));
    final firstCenter = tester.getCenter(find.text('1'));
    final gesture = await tester.startGesture(firstCenter);
    await tester.pump(const Duration(milliseconds: 260));
    await gesture.moveBy(const Offset(210, 0));
    await tester.pump(const Duration(milliseconds: 32));
    await gesture.up();
    await tester.pump();
    await tester.pumpAndSettle();

    final afterIds = container
        .read(spliceProvider)
        .clips
        .map((c) => c.clipId)
        .toList();
    expect(afterIds, [originalIds[1], originalIds[2], originalIds[0]]);
  });
}
