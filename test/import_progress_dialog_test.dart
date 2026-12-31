// 导入音频进度弹出框与所有音频导入卡片单测
import 'dart:async';

import 'package:audioclipper/domain/models/audio_source.dart';
import 'package:audioclipper/features/library/all_audio_page.dart';
import 'package:audioclipper/features/library/audio_library_provider.dart';
import 'package:audioclipper/features/library/widgets/import_progress_dialog.dart';
import 'package:audioclipper/features/library/widgets/import_tile.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _imported = AudioSource(
  id: 'imported',
  originalName: '新导入.wav',
  cachedPath: '/tmp/imported.wav',
  durationMs: 3000,
  sampleRate: 44100,
  channels: 1,
  peaks: [0.4, 0.8],
);

class _ControlledLibrary extends AudioLibraryNotifier {
  _ControlledLibrary(this.initialProgress);

  final double initialProgress;
  final Completer<AudioSource?> completer = Completer<AudioSource?>();

  @override
  AudioLibraryState build() => const AudioLibraryState();

  @override
  Future<AudioSource?> importAudio() async {
    state = state.copyWith(
      importing: true,
      importProgress: initialProgress,
      clearError: true,
    );
    final source = await completer.future;
    state = source == null
        ? state.copyWith(importing: false, clearProgress: true)
        : state.copyWith(
            sources: [source, ...state.sources],
            importing: false,
            clearProgress: true,
          );
    return source;
  }
}

void main() {
  testWidgets('导入时弹出进度对话框显示进度条，结束后自动关闭并返回导入结果', (tester) async {
    final library = _ControlledLibrary(0.35);
    AudioSource? result;
    final container = ProviderContainer(
      overrides: [audioLibraryProvider.overrideWith(() => library)],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => ElevatedButton(
                onPressed: () async {
                  result = await importAudioWithProgressDialog(context, ref);
                },
                child: const Text('导入'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('导入'));
    await tester.pump();
    await tester.pump();

    expect(find.byType(ImportProgressDialog), findsOneWidget);
    expect(find.text('正在导入音频'), findsOneWidget);
    expect(find.text('导入进度 35%'), findsOneWidget);
    final indicator = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(indicator.value, closeTo(0.35, 0.001));

    library.completer.complete(_imported);
    await tester.pumpAndSettle();

    expect(find.byType(ImportProgressDialog), findsNothing);
    expect(result, _imported);
  });

  testWidgets('导入卡片不再显示进度圈与百分比，导入中禁用点击', (tester) async {
    var tapped = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ImportTile(importing: true, onTap: () => tapped++),
        ),
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('导入本地音频'), findsOneWidget);
    expect(find.byIcon(Icons.add), findsOneWidget);
    await tester.tap(find.byType(ImportTile));
    expect(tapped, 0);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: ImportTile(onTap: () => tapped++)),
      ),
    );
    await tester.tap(find.byType(ImportTile));
    expect(tapped, 1);
  });

  testWidgets('所有音频页点导入入口弹出进度对话框', (tester) async {
    final library = _ControlledLibrary(0.5);
    final container = ProviderContainer(
      overrides: [audioLibraryProvider.overrideWith(() => library)],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: AllAudioPage()),
      ),
    );

    await tester.tap(find.byTooltip('导入本地音频'));
    await tester.pump();
    await tester.pump();
    expect(find.byType(ImportProgressDialog), findsOneWidget);
    expect(find.text('导入进度 50%'), findsOneWidget);

    library.completer.complete(_imported);
    await tester.pumpAndSettle();
    expect(find.byType(ImportProgressDialog), findsNothing);
  });
}
