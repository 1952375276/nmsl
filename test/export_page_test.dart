// M4 / M5 导出页 UI 单测（F-11 / F-12 / F-13 / F-14）
import 'dart:async';
import 'dart:io';

import 'package:audioclipper/app/hand_drawn.dart';
import 'package:audioclipper/core/constants/audio_constants.dart';
import 'package:audioclipper/core/errors/app_exception.dart';
import 'package:audioclipper/domain/models/audio_clip.dart';
import 'package:audioclipper/domain/models/audio_source.dart';
import 'package:audioclipper/domain/models/export_config.dart';
import 'package:audioclipper/domain/repositories/audio_engine.dart';
import 'package:audioclipper/features/export/export_page.dart';
import 'package:audioclipper/features/export/export_provider.dart';
import 'package:audioclipper/features/splice/splice_provider.dart';
import 'package:audioclipper/infrastructure/export/export_destination_service.dart';
import 'package:audioclipper/infrastructure/export/share_service.dart';
import 'package:audioclipper/infrastructure/player/preview_player_service.dart';
import 'package:audioclipper/infrastructure/player/timeline_preview_service.dart';
import 'package:audioclipper/infrastructure/storage/device_storage_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeEngine implements AudioEngine {
  Completer<void>? gate;
  bool cancelled = false;
  ExportConfig? lastConfig;

  @override
  Future<AudioProbeResult> probe(String filePath) async =>
      const AudioProbeResult(
        durationMs: 10000,
        sampleRate: 44100,
        channels: 2,
        codecName: 'pcm',
      );
  @override
  Future<List<double>> extractWaveform(
    String filePath, {
    int barCount = kWaveformBarCount,
    void Function(double)? onProgress,
    int? durationMs,
  }) async => List.filled(barCount, 0.5);
  @override
  Future<String> export({
    required List<AudioClip> clips,
    required List<AudioSource> sources,
    required ExportConfig config,
    required String outputPath,
    ExportProgressCallback? onProgress,
  }) async {
    lastConfig = config;
    onProgress?.call(0.6);
    if (gate != null) await gate!.future;
    if (cancelled) throw const ExportCancelledException();
    await File(outputPath).writeAsBytes(List.filled(64, 1));
    onProgress?.call(1.0);
    return outputPath;
  }

  @override
  void cancel() {
    cancelled = true;
    gate?.complete();
  }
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

class _FakeWakelock implements WakelockController {
  @override
  Future<void> enable() async {}
  @override
  Future<void> disable() async {}
}

class _FakeDestinationService implements ExportDestinationService {
  ExportDestination? pickResult;
  bool libraryFail = false;
  int pickCallCount = 0;
  int libraryCallCount = 0;
  int openDirectoryCallCount = 0;
  int deleteLibraryCallCount = 0;

  @override
  Future<ExportDestination?> pickAndSave({
    required String sourcePath,
    required String suggestedName,
    required String mimeType,
  }) async {
    pickCallCount++;
    return pickResult;
  }

  @override
  Future<ExportDestination> saveToMusicLibrary({
    required String sourcePath,
    required String suggestedName,
    required String mimeType,
  }) async {
    libraryCallCount++;
    if (libraryFail) {
      throw const FileExportException('无法存入音乐库');
    }
    return ExportDestination(
      uri: 'content://media/$libraryCallCount',
      displayName: 'Music/AudioClipper/$suggestedName',
    );
  }

  @override
  Future<void> openDirectory({
    required String relativeDirectory,
    String? fileUri,
  }) async {
    openDirectoryCallCount++;
  }

  @override
  Future<void> clearAllLibraryExports() async {}

  @override
  Future<void> deleteFromMusicLibrary({required String uri}) async {
    deleteLibraryCallCount++;
  }
}

class _FakeStorageService implements DeviceStorageService {
  @override
  Future<int?> freeBytes() async => 1024 * 1024 * 1024;
}

class _FakeShareService implements ShareService {
  ShareOutcome outcome = ShareOutcome.success;
  int callCount = 0;
  String? lastPath;

  @override
  Future<ShareOutcome> shareFile({
    required String path,
    String? subject,
  }) async {
    callCount++;
    lastPath = path;
    return outcome;
  }
}

void main() {
  late Directory tempDir;
  late _FakeEngine engine;
  late _FakeDestinationService destination;
  late _FakeShareService share;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('audioclipper_page_');
    engine = _FakeEngine();
    destination = _FakeDestinationService();
    share = _FakeShareService();
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  ProviderContainer makeContainer() => ProviderContainer(
    overrides: [
      splicePlayerProvider.overrideWithValue(_FakePlayer()),
      mainTrackPlayerProvider.overrideWithValue(_FakeTimelinePlayer()),
      audioEngineProvider.overrideWithValue(engine),
      wakelockControllerProvider.overrideWithValue(_FakeWakelock()),
      exportDirProvider.overrideWith((ref) async => tempDir),
      exportDestinationServiceProvider.overrideWithValue(destination),
      deviceStorageServiceProvider.overrideWithValue(_FakeStorageService()),
      shareServiceProvider.overrideWithValue(share),
    ],
  );

  /// 交替让真实文件 IO 推进与 pump 刷新假异步区，直到状态机满足条件
  Future<void> settle(
    WidgetTester tester,
    ProviderContainer container,
    bool Function(ExportState state) done,
  ) async {
    for (var i = 0; i < 400; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
      if (done(container.read(exportProvider))) break;
    }
    await tester.pump();
    await tester.pumpAndSettle();
  }

  Future<void> dismissToast(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  }

  Future<void> addClip(ProviderContainer container) async {
    container
        .read(spliceProvider.notifier)
        .addClip(
          source: AudioSource(
            id: 's1',
            originalName: '测试.wav',
            cachedPath: '/tmp/s1.wav',
            durationMs: 20000,
            sampleRate: 44100,
            channels: 1,
            peaks: const [0.5],
          ),
          startMs: 0,
          endMs: 3000,
        );
  }

  testWidgets('导出页提供格式/码率/文件名，导出后提示成功路径并自动存入音乐库', (tester) async {
    final container = makeContainer();
    addTearDown(container.dispose);
    await addClip(container);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: ExportPage()),
      ),
    );

    expect(find.text('导出与分享'), findsOneWidget);
    expect(find.text('1 段 · 00:03.0'), findsOneWidget);
    expect(find.text('MP3'), findsOneWidget);
    expect(find.text('M4A (AAC)'), findsOneWidget);
    expect(find.text('128 kbps'), findsOneWidget);
    expect(find.text('192 kbps'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('开始导出'), findsOneWidget);

    await tester.tap(find.text('M4A (AAC)'));
    await tester.tap(find.text('128 kbps'));
    await tester.enterText(find.byType(TextField), '我的剪辑');
    await tester.pump();
    await tester.tap(find.text('开始导出'));
    await settle(tester, container, (s) => s.outputPath != null && !s.busy);

    expect(find.text('导出完成'), findsOneWidget);
    expect(find.text('分享'), findsOneWidget);
    expect(find.text('另存到…'), findsOneWidget);
    expect(find.text('打开目录'), findsOneWidget);
    expect(find.text('已存入音乐库：Music/AudioClipper/我的剪辑.m4a'), findsNothing);
    expect(find.textContaining('我的剪辑.m4a'), findsWidgets);
    expect(
      find.textContaining('导出成功：Music/AudioClipper/我的剪辑.m4a'),
      findsOneWidget,
    );
    expect(find.textContaining('「导出」Tab'), findsOneWidget);
    expect(destination.libraryCallCount, 1);
    expect(destination.pickCallCount, 0);
    expect(engine.lastConfig?.format, ExportFormat.m4a);
    expect(engine.lastConfig?.bitrate, ExportBitrate.kbps128);
    expect(
      container.read(exportProvider).outputPath,
      '${tempDir.path}/我的剪辑.m4a',
    );

    await dismissToast(tester);
  });

  testWidgets('导出成功后显示快捷操作卡片，Toast 采用高对比配色并引导去「导出」Tab', (tester) async {
    final container = makeContainer();
    addTearDown(container.dispose);
    await addClip(container);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: ExportPage()),
      ),
    );

    await tester.tap(find.text('开始导出'));
    await settle(tester, container, (s) => s.outputPath != null && !s.busy);

    expect(find.text('导出完成'), findsOneWidget);
    expect(find.text('分享'), findsOneWidget);
    expect(find.text('另存到…'), findsOneWidget);
    expect(find.text('打开目录'), findsOneWidget);
    expect(find.text('开始导出'), findsOneWidget);
    expect(destination.libraryCallCount, 1);
    expect(destination.pickCallCount, 0);
    expect(share.callCount, 0);

    final toastText = find.textContaining('导出成功：Music/AudioClipper/测试_');
    expect(toastText, findsOneWidget);
    expect(find.textContaining('可在「导出」Tab 查看与管理'), findsOneWidget);
    final toastBox = tester.widget<SketchBox>(
      find.ancestor(of: toastText, matching: find.byType(SketchBox)),
    );
    expect(toastBox.fill, HandDrawn.lightInk);
    expect(toastBox.borderColor, HandDrawn.noteYellow);

    await dismissToast(tester);
  });

  testWidgets('音乐库保存失败时 Toast 仍提示导出路径并说明未能存入音乐库', (tester) async {
    final container = makeContainer();
    addTearDown(container.dispose);
    await addClip(container);
    destination.libraryFail = true;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: ExportPage()),
      ),
    );

    await tester.tap(find.text('开始导出'));
    await settle(tester, container, (s) => s.outputPath != null && !s.busy);

    expect(find.text('导出完成'), findsOneWidget);
    expect(find.text('分享'), findsOneWidget);
    expect(find.text('另存到…'), findsOneWidget);
    expect(
      find.textContaining('导出成功：${tempDir.path}/测试_'),
      findsOneWidget,
    );
    expect(find.textContaining('无法存入音乐库'), findsOneWidget);
    expect(find.textContaining('「导出」Tab'), findsOneWidget);

    await dismissToast(tester);
  });

  testWidgets('导出中显示进度条与取消按钮，取消后提示已取消', (tester) async {
    final container = makeContainer();
    addTearDown(container.dispose);
    await addClip(container);
    engine.gate = Completer<void>();

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: ExportPage()),
      ),
    );

    await tester.tap(find.text('开始导出'));
    await settle(tester, container, (s) => s.exporting && s.progress > 0);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('导出中 60%'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);
    expect(find.text('开始导出'), findsNothing);

    await tester.tap(find.text('取消'));
    await settle(tester, container, (s) => s.cancelled && !s.exporting);
    expect(find.text('已取消导出'), findsOneWidget);
    expect(find.text('导出完成'), findsNothing);
    expect(destination.libraryCallCount, 0);

    await dismissToast(tester);
  });
}
