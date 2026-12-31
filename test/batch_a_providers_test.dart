// 批次 A Provider 与 UI 单测：全局撤销重做、智能命名、一键重试、中断恢复、首次引导
import 'dart:async';
import 'dart:io';

import 'package:audioclipper/app/theme.dart';
import 'package:audioclipper/core/constants/audio_constants.dart';
import 'package:audioclipper/domain/models/audio_clip.dart';
import 'package:audioclipper/domain/models/audio_source.dart';
import 'package:audioclipper/domain/models/export_config.dart';
import 'package:audioclipper/domain/repositories/audio_engine.dart';
import 'package:audioclipper/features/editor/editor_provider.dart';
import 'package:audioclipper/features/export/export_provider.dart';
import 'package:audioclipper/features/home/widgets/first_run_guide.dart';
import 'package:audioclipper/features/library/audio_library_provider.dart';
import 'package:audioclipper/features/splice/splice_provider.dart';
import 'package:audioclipper/infrastructure/export/export_destination_service.dart';
import 'package:audioclipper/infrastructure/export/export_notification_service.dart';
import 'package:audioclipper/infrastructure/export/share_service.dart';
import 'package:audioclipper/infrastructure/player/preview_player_service.dart';
import 'package:audioclipper/infrastructure/player/timeline_preview_service.dart';
import 'package:audioclipper/infrastructure/storage/device_storage_service.dart';
import 'package:audioclipper/infrastructure/storage/export_progress_storage.dart';
import 'package:audioclipper/infrastructure/storage/workbench_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakePlayer implements PreviewPlayerController {
  final _controller = StreamController<PreviewPlayerSnapshot>.broadcast();
  @override
  Stream<PreviewPlayerSnapshot> get snapshotStream => _controller.stream;
  @override
  PreviewPlayerSnapshot snapshot = const PreviewPlayerSnapshot();
  @override
  Future<void> play(String path, {required int startMs, required int endMs}) async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> resume() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> seekTo(int positionMs) async {}
  @override
  void scheduleRangeUpdate({required String path, required int startMs, required int endMs}) {}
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

class _MemoryWorkbenchStorage implements WorkbenchStorage {
  SpliceWorkbenchData? splice;
  EditorWorkbenchData? editor;
  @override
  Future<SpliceWorkbenchData?> loadSplice() async => splice;
  @override
  Future<void> saveSplice(SpliceWorkbenchData data) async {
    splice = SpliceWorkbenchData(clips: List.of(data.clips), sources: List.of(data.sources));
  }
  @override
  Future<EditorWorkbenchData?> loadEditor() async => editor;
  @override
  Future<void> saveEditor(EditorWorkbenchData data) async {
    editor = EditorWorkbenchData(
      selectedSourceIds: List.of(data.selectedSourceIds),
      ranges: Map.of(data.ranges),
    );
  }
}

class _FixedLibrary extends AudioLibraryNotifier {
  _FixedLibrary(this.items);
  final List<AudioSource> items;
  @override
  AudioLibraryState build() =>
      AudioLibraryState(sources: items, selectedSource: items.firstOrNull);
}

class _FakeEngine implements AudioEngine {
  Object? errorToThrow;
  int callCount = 0;
  @override
  Future<AudioProbeResult> probe(String filePath) async =>
      const AudioProbeResult(durationMs: 10000, sampleRate: 44100, channels: 2, codecName: 'pcm');
  @override
  Future<List<double>> extractWaveform(String filePath,
          {int barCount = kWaveformBarCount,
          void Function(double)? onProgress,
          int? durationMs}) async =>
      List.filled(barCount, 0.5);
  @override
  Future<String> export({
    required List<AudioClip> clips,
    required List<AudioSource> sources,
    required ExportConfig config,
    required String outputPath,
    ExportProgressCallback? onProgress,
  }) async {
    callCount++;
    onProgress?.call(0.6);
    if (errorToThrow != null) throw errorToThrow!;
    await File(outputPath).writeAsBytes(List.filled(64, 1));
    onProgress?.call(1.0);
    return outputPath;
  }
  @override
  void cancel() {}
}

class _FakeWakelock implements WakelockController {
  @override
  Future<void> enable() async {}
  @override
  Future<void> disable() async {}
}

class _FakeDestination implements ExportDestinationService {
  int libraryCallCount = 0;
  @override
  Future<ExportDestination> saveToMusicLibrary({
    required String sourcePath,
    required String suggestedName,
    required String mimeType,
  }) async {
    libraryCallCount++;
    return ExportDestination(
      uri: 'content://media/1',
      displayName: 'Music/AudioClipper/$suggestedName',
    );
  }
  @override
  Future<ExportDestination?> pickAndSave({
    required String sourcePath,
    required String suggestedName,
    required String mimeType,
  }) async =>
      null;
  @override
  Future<bool> openDirectory({required String relativeDirectory, String? fileUri}) async => true;
  @override
  Future<void> deleteFromMusicLibrary({required String uri}) async {}
  @override
  Future<void> clearAllLibraryExports() async {}
}

class _FakeStorage implements DeviceStorageService {
  @override
  Future<int?> freeBytes() async => 1024 * 1024 * 1024;
}

class _FakeShare implements ShareService {
  @override
  Future<ShareOutcome> shareFile({required String path, String? subject}) async =>
      ShareOutcome.success;
}

class _RecordingNotification implements ExportNotificationController {
  final List<String> calls = [];
  bool permission = true;
  @override
  Future<bool> requestPermission() async {
    calls.add('permission');
    return permission;
  }
  @override
  Future<void> start(String title) async => calls.add('start:$title');
  @override
  Future<void> update(int progress, String title) async => calls.add('update:$progress');
  @override
  Future<void> complete({required String title, required String body, required bool failed}) async {
    calls.add('complete:$title:$failed');
  }
}

class _MemoryProgressStorage extends ExportProgressStorage {
  InterruptedExportInfo? info;
  @override
  Future<InterruptedExportInfo?> load() async => info;
  @override
  Future<void> save(InterruptedExportInfo value) async => info = value;
  @override
  Future<void> clear() async => info = null;
}

void main() {
  late Directory tempDir;
  late AudioSource source;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('audioclipper_batch_a_');
    source = AudioSource(
      id: 's1',
      originalName: '会议录音.wav',
      cachedPath: '${tempDir.path}/s1.wav',
      durationMs: 20000,
      sampleRate: 44100,
      channels: 1,
      peaks: const [0.2, 0.8],
    );
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  group('EditorNotifier 撤销重做', () {
    ProviderContainer makeEditorContainer(_MemoryWorkbenchStorage storage) => ProviderContainer(
          overrides: [
            audioLibraryProvider.overrideWith(() => _FixedLibrary([source])),
            previewPlayerServiceProvider.overrideWithValue(_FakePlayer()),
            workbenchStorageProvider.overrideWithValue(storage),
          ],
        );

    test('副轨道勾选与选区可撤销重做并落盘', () async {
      final storage = _MemoryWorkbenchStorage();
      final container = makeEditorContainer(storage);
      addTearDown(container.dispose);
      final notifier = container.read(editorProvider.notifier);

      expect(container.read(editorProvider).canUndo, isFalse);
      notifier.toggleSubTrack('s1');
      expect(container.read(editorProvider).selectedSourceIds, ['s1']);
      expect(container.read(editorProvider).canUndo, isTrue);

      notifier.setSubTrackRange('s1', startMs: 1000, endMs: 5000);
      // 模拟一次连续拖动：同一 key 合并为一步
      notifier.setSubTrackRange('s1', startMs: 2000, endMs: 6000);
      expect(container.read(editorProvider).subTrackRanges['s1']!.startMs, 2000);

      await notifier.undo();
      expect(container.read(editorProvider).subTrackRanges['s1']!.startMs, 0);
      await notifier.undo();
      expect(container.read(editorProvider).selectedSourceIds, isEmpty);
      await notifier.flush();

      await notifier.redo();
      expect(container.read(editorProvider).selectedSourceIds, ['s1']);
      await notifier.redo();
      expect(container.read(editorProvider).subTrackRanges['s1']!.startMs, 2000);
    });
  });

  group('SpliceNotifier 撤销重做', () {
    ProviderContainer makeSpliceContainer(_MemoryWorkbenchStorage storage) => ProviderContainer(
          overrides: [
            splicePlayerProvider.overrideWithValue(_FakePlayer()),
            mainTrackPlayerProvider.overrideWithValue(_FakeTimelinePlayer()),
            workbenchStorageProvider.overrideWithValue(storage),
          ],
        );

    test('新增、调参、删除与清空均可撤销/重做', () async {
      final storage = _MemoryWorkbenchStorage();
      final container = makeSpliceContainer(storage);
      addTearDown(container.dispose);
      final notifier = container.read(spliceProvider.notifier);

      final clipId = notifier.addClip(source: source, startMs: 0, endMs: 5000);
      notifier.updateClipParams(clipId, volume: 1.5);
      notifier.updateClipParams(clipId, volume: 0.5);
      expect(container.read(spliceProvider).clips.single.volume, 0.5);

      await notifier.undo();
      expect(container.read(spliceProvider).clips.single.volume, 1.0);
      await notifier.undo();
      expect(container.read(spliceProvider).clips, isEmpty);
      await notifier.redo();
      expect(container.read(spliceProvider).clips, hasLength(1));

      await notifier.removeClip(clipId);
      expect(container.read(spliceProvider).clips, isEmpty);
      await notifier.undo();
      expect(container.read(spliceProvider).clips.single.clipId, clipId);

      await notifier.clear();
      expect(container.read(spliceProvider).clips, isEmpty);
      await notifier.undo();
      expect(container.read(spliceProvider).clips, hasLength(1));
    });
  });

  group('ExportNotifier 批次 A', () {
    late _FakeEngine engine;
    late _RecordingNotification notification;
    late _MemoryProgressStorage progressStorage;

    ProviderContainer makeExportContainer() => ProviderContainer(
          overrides: [
            splicePlayerProvider.overrideWithValue(_FakePlayer()),
            mainTrackPlayerProvider.overrideWithValue(_FakeTimelinePlayer()),
            audioEngineProvider.overrideWithValue(engine),
            wakelockControllerProvider.overrideWithValue(_FakeWakelock()),
            exportDirProvider.overrideWith((ref) async => tempDir),
            exportDestinationServiceProvider.overrideWithValue(_FakeDestination()),
            deviceStorageServiceProvider.overrideWithValue(_FakeStorage()),
            shareServiceProvider.overrideWithValue(_FakeShare()),
            exportNotificationControllerProvider.overrideWithValue(notification),
            exportProgressStorageProvider.overrideWithValue(progressStorage),
          ],
        );

    setUp(() {
      engine = _FakeEngine();
      notification = _RecordingNotification();
      progressStorage = _MemoryProgressStorage();
    });

    test('智能默认命名与系统通知', () async {
      final container = makeExportContainer();
      addTearDown(container.dispose);
      container.read(spliceProvider.notifier).addClip(source: source, startMs: 0, endMs: 3000);
      final notifier = container.read(exportProvider.notifier);
      notifier.refreshSuggestedName(now: DateTime(2026, 12, 31));
      expect(container.read(exportProvider).outputName, '会议录音_20261231');

      await notifier.startExport();
      final state = container.read(exportProvider);
      expect(state.outputPath, endsWith('会议录音_20261231.mp3'));
      expect(state.interruptedExport, isNull);
      expect(progressStorage.info, isNull);
      expect(notification.calls, contains('permission'));
      expect(notification.calls.any((c) => c.startsWith('start:')), isTrue);
      expect(notification.calls.contains('complete:导出完成:false'), isTrue);
    });

    test('失败原因可读分类并支持一键重试', () async {
      final container = makeExportContainer();
      addTearDown(container.dispose);
      container.read(spliceProvider.notifier).addClip(source: source, startMs: 0, endMs: 3000);
      final notifier = container.read(exportProvider.notifier);
      notifier.setOutputName('重试测试');

      engine.errorToThrow = const FileSystemException('No space left on device');
      await notifier.startExport();
      var state = container.read(exportProvider);
      expect(state.errorMessage, contains('存储空间不足'));
      expect(state.canRetryError, isTrue);
      expect(notification.calls.contains('complete:导出失败:true'), isTrue);

      engine.errorToThrow = null;
      await notifier.retryExport();
      state = container.read(exportProvider);
      expect(state.errorMessage, isNull);
      expect(state.outputPath, endsWith('重试测试.mp3'));
      expect(engine.callCount, 2);
    });

    test('跨重启恢复上次未完成导出提示并可清除', () async {
      progressStorage.info = InterruptedExportInfo(
        name: '上次未完成的作品.mp3',
        progress: 0.6,
        startedAtMs: DateTime.now().millisecondsSinceEpoch,
      );
      final container = makeExportContainer();
      addTearDown(container.dispose);
      container.read(exportProvider);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(container.read(exportProvider).interruptedExport?.name, '上次未完成的作品.mp3');
      await container.read(exportProvider.notifier).clearInterruptedExport();
      expect(container.read(exportProvider).interruptedExport, isNull);
      expect(progressStorage.info, isNull);
    });
  });

  testWidgets('FirstRunGuideCard 展示 3 步试玩并可跳过', (tester) async {
    var skipped = false;
    var started = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: FirstRunGuideCard(
            loading: false,
            onStart: () => started = true,
            onSkip: () => skipped = true,
          ),
        ),
      ),
    );
    expect(find.text('3 步试玩'), findsOneWidget);
    expect(find.textContaining('20 秒示例音频'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('demo_skip_button')));
    expect(skipped, isTrue);
    await tester.tap(find.byKey(const ValueKey('demo_start_button')));
    expect(started, isTrue);
  });
}
