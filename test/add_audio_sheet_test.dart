// 操作台「添加音频」与移除独立拼接队列页的单测
import 'dart:async';

import 'package:audioclipper/domain/models/audio_source.dart';
import 'package:audioclipper/features/editor/editor_provider.dart';
import 'package:audioclipper/features/home/home_page.dart';
import 'package:audioclipper/features/library/audio_library_provider.dart';
import 'package:audioclipper/infrastructure/player/preview_player_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeLibrary extends AudioLibraryNotifier {
  @override
  AudioLibraryState build() => AudioLibraryState(
        sources: List.generate(
          3,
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
  Future<void> play(String path, {required int startMs, required int endMs}) async {
  }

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
  }) {
  }

  @override
  Future<void> dispose() async => _controller.close();
}

Widget buildEditor(ProviderContainer container) => UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: HomePage()),
    );

void main() {
  testWidgets('右上角添加音频图标可勾选已导入音频加入副轨道', (tester) async {
    final container = ProviderContainer(
      overrides: [
        audioLibraryProvider.overrideWith(_FakeLibrary.new),
        previewPlayerServiceProvider.overrideWithValue(_FakePlayer()),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(buildEditor(container));

    expect(find.byTooltip('添加音频'), findsOneWidget);
    expect(find.text('导入新音频'), findsNothing);

    await tester.tap(find.byTooltip('添加音频'));
    await tester.pumpAndSettle();

    expect(find.text('导入新音频'), findsOneWidget);
    expect(find.text('已导入音频（3）'), findsOneWidget);
    expect(find.widgetWithText(ListTile, '音频_0.wav'), findsOneWidget);

    await tester.tap(find.widgetWithText(ListTile, '音频_1.wav'));
    await tester.pumpAndSettle();

    expect(container.read(editorProvider).selectedSourceIds, ['s1']);
    expect(find.text('已加入副轨道：音频_1.wav'), findsOneWidget);

    // 再次打开并点同一条，可移出副轨道
    await tester.tap(find.byTooltip('添加音频'));
    await tester.pumpAndSettle();
    expect(find.text('已加入'), findsOneWidget);
    await tester.tap(find.widgetWithText(ListTile, '音频_1.wav'));
    await tester.pumpAndSettle();

    expect(container.read(editorProvider).selectedSourceIds, isEmpty);
    expect(find.text('已移出副轨道：音频_1.wav'), findsOneWidget);
  });

  testWidgets('裁剪页常驻主副轨道且右上角有导出图标', (tester) async {
    final container = ProviderContainer(
      overrides: [
        audioLibraryProvider.overrideWith(_FakeLibrary.new),
        previewPlayerServiceProvider.overrideWithValue(_FakePlayer()),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(buildEditor(container));

    expect(find.text('主轨道'), findsOneWidget);
    expect(find.text('副轨道（0 条）'), findsOneWidget);
    expect(find.byTooltip('导出'), findsOneWidget);
    expect(find.byTooltip('添加音频'), findsOneWidget);
    expect(find.text('保存为待拼片段'), findsNothing);
    expect(find.text('去导出'), findsNothing);
    expect(find.textContaining('队列 0'), findsNothing);
  });
}
