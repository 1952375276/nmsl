// M4 / M5 导出状态机、音乐库保存、分享与异常兜底单测（F-10 ~ F-15）
import 'dart:async';
import 'dart:io';

import 'package:audioclipper/core/constants/audio_constants.dart';
import 'package:audioclipper/core/errors/app_exception.dart';
import 'package:audioclipper/domain/models/audio_clip.dart';
import 'package:audioclipper/domain/models/audio_source.dart';
import 'package:audioclipper/domain/models/export_config.dart';
import 'package:audioclipper/domain/repositories/audio_engine.dart';
import 'package:audioclipper/features/export/export_history_provider.dart';
import 'package:audioclipper/features/export/export_provider.dart';
import 'package:audioclipper/features/splice/splice_provider.dart';
import 'package:audioclipper/infrastructure/export/export_destination_service.dart';
import 'package:audioclipper/infrastructure/export/share_service.dart';
import 'package:audioclipper/infrastructure/player/preview_player_service.dart';
import 'package:audioclipper/infrastructure/player/timeline_preview_service.dart';
import 'package:audioclipper/infrastructure/storage/device_storage_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeExportEngine implements AudioEngine {
  List<AudioClip>? lastClips;
  ExportConfig? lastConfig;
  String? lastOutputPath;
  int callCount = 0;
  bool cancelled = false;
  bool emitProgress = true;
  Object? errorToThrow;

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
  }) async =>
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
    lastClips = List.unmodifiable(clips);
    lastConfig = config;
    lastOutputPath = outputPath;
    if (emitProgress) {
      onProgress?.call(0.5);
      await Future<void>.delayed(Duration.zero);
    }
    if (errorToThrow != null) throw errorToThrow!;
    if (cancelled) throw const ExportCancelledException();
    await File(outputPath).writeAsBytes(List.filled(128, 1));
    onProgress?.call(1.0);
    return outputPath;
  }

  @override
  void cancel() => cancelled = true;
}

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

class _FakeWakelock implements WakelockController {
  @override
  Future<void> enable() async {}
  @override
  Future<void> disable() async {}
}

class _FakeDestinationService implements ExportDestinationService {
  ExportDestination? pickResult;
  Object? pickError;
  int pickCallCount = 0;
  String? lastPickSourcePath;
  String? lastPickName;
  String? lastPickMime;

  bool libraryFail = false;
  Object? libraryError;
  int libraryCallCount = 0;
  String? lastLibrarySourcePath;
  String? lastLibraryName;
  String? lastLibraryMime;
  int openDirectoryCallCount = 0;
  String? lastOpenDirectory;
  int deleteLibraryCallCount = 0;
  String? lastDeletedLibraryUri;

  @override
  Future<void> openDirectory({
    required String relativeDirectory,
    String? fileUri,
  }) async {
    openDirectoryCallCount++;
    lastOpenDirectory = relativeDirectory;
  }

  @override
  Future<void> clearAllLibraryExports() async {}

  @override
  Future<void> deleteFromMusicLibrary({required String uri}) async {
    deleteLibraryCallCount++;
    lastDeletedLibraryUri = uri;
  }

  @override
  Future<ExportDestination?> pickAndSave({
    required String sourcePath,
    required String suggestedName,
    required String mimeType,
  }) async {
    pickCallCount++;
    lastPickSourcePath = sourcePath;
    lastPickName = suggestedName;
    lastPickMime = mimeType;
    if (pickError != null) throw pickError!;
    return pickResult;
  }

  @override
  Future<ExportDestination> saveToMusicLibrary({
    required String sourcePath,
    required String suggestedName,
    required String mimeType,
  }) async {
    libraryCallCount++;
    lastLibrarySourcePath = sourcePath;
    lastLibraryName = suggestedName;
    lastLibraryMime = mimeType;
    if (libraryFail) {
      throw libraryError ?? const FileExportException('无法存入音乐库');
    }
    return ExportDestination(
      uri: 'content://media/$libraryCallCount',
      displayName: 'Music/AudioClipper/$suggestedName',
    );
  }
}

class _FakeStorageService implements DeviceStorageService {
  int? free = 1024 * 1024 * 1024;
  int callCount = 0;

  @override
  Future<int?> freeBytes() async {
    callCount++;
    return free;
  }
}

class _FakeShareService implements ShareService {
  ShareOutcome outcome = ShareOutcome.success;
  Object? errorToThrow;
  int callCount = 0;
  String? lastPath;
  String? lastSubject;

  @override
  Future<ShareOutcome> shareFile({required String path, String? subject}) async {
    callCount++;
    lastPath = path;
    lastSubject = subject;
    if (errorToThrow != null) throw errorToThrow!;
    return outcome;
  }
}

void main() {
  late Directory tempDir;
  late _FakeExportEngine engine;
  late _FakeDestinationService destination;
  late _FakeStorageService storage;
  late _FakeShareService share;

  ProviderContainer makeContainer() => ProviderContainer(
        overrides: [
          splicePlayerProvider.overrideWithValue(_FakePlayer()),
          mainTrackPlayerProvider.overrideWithValue(_FakeTimelinePlayer()),
          audioEngineProvider.overrideWithValue(engine),
          wakelockControllerProvider.overrideWithValue(_FakeWakelock()),
          exportDirProvider.overrideWith((ref) async => tempDir),
          exportDestinationServiceProvider.overrideWithValue(destination),
          deviceStorageServiceProvider.overrideWithValue(storage),
          shareServiceProvider.overrideWithValue(share),
        ],
      );

  AudioSource makeSource(String id) => AudioSource(
        id: id,
        originalName: '$id.wav',
        cachedPath: '/tmp/$id.wav',
        durationMs: 20000,
        sampleRate: 44100,
        channels: 1,
        peaks: const [0.2, 0.8],
      );

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('audioclipper_export_');
    engine = _FakeExportEngine();
    destination = _FakeDestinationService();
    storage = _FakeStorageService();
    share = _FakeShareService();
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('文件名清洗、格式码率配置与预估大小', () {
    final container = makeContainer();
    addTearDown(container.dispose);
    final notifier = container.read(exportProvider.notifier);

    notifier.setFormat(ExportFormat.m4a);
    notifier.setBitrate(ExportBitrate.kbps128);
    notifier.setOutputName(' 伴奏 (现场版)/\'test\'? ');

    final state = container.read(exportProvider);
    expect(state.format, ExportFormat.m4a);
    expect(state.bitrate, ExportBitrate.kbps128);
    expect(state.sanitizedName, '伴奏 (现场版)_\'test\'_');
    expect(state.config.outputFileName, state.sanitizedName);
    expect(
      state.estimateBytes(10000),
      (128 * 1000 / 8 * 10 * kExportDiskSafetyFactor).round(),
    );
  });

  test('按主轨道片段顺序导出并回报进度，重复触发被忽略', () async {
    final container = makeContainer();
    addTearDown(container.dispose);
    final spliceNotifier = container.read(spliceProvider.notifier);
    spliceNotifier.addClip(source: makeSource('a'), startMs: 0, endMs: 2000);
    spliceNotifier.addClip(source: makeSource('b'), startMs: 1000, endMs: 3000);
    final expectedIds =
        container.read(spliceProvider).clips.map((c) => c.clipId).toList();

    final notifier = container.read(exportProvider.notifier);
    notifier.setFormat(ExportFormat.m4a);
    notifier.setBitrate(ExportBitrate.kbps192);
    notifier.setOutputName('音频剪辑');

    await Future.wait([notifier.startExport(), notifier.startExport()]);

    final state = container.read(exportProvider);
    expect(engine.callCount, 1);
    expect(engine.lastClips!.map((c) => c.clipId).toList(), expectedIds);
    expect(engine.lastConfig!.format, ExportFormat.m4a);
    expect(engine.lastConfig!.bitrate, ExportBitrate.kbps192);
    expect(state.exporting, isFalse);
    expect(state.savingToLibrary, isFalse);
    expect(state.progress, 1.0);
    expect(engine.lastOutputPath, contains('.tmp_'));
    expect(destination.libraryCallCount, 1);
    expect(destination.lastLibraryName, '音频剪辑.m4a');
    expect(destination.lastLibraryMime, 'audio/mp4');
    // 不再自动弹系统另存到面板
    expect(destination.pickCallCount, 0);
    expect(state.outputPath, '${tempDir.path}/音频剪辑.m4a');
    expect(File(state.outputPath!).existsSync(), isTrue);
    expect(state.libraryLocation, 'Music/AudioClipper/音频剪辑.m4a');
    expect(
      state.successMessage,
      contains('导出成功：Music/AudioClipper/音频剪辑.m4a'),
    );
    expect(state.successMessage, contains('「导出」Tab'));

    // 导出记录写入「导出」Tab 数据源
    final history = container.read(exportHistoryProvider);
    expect(history, hasLength(1));
    expect(history.first.id, state.workId);
    expect(history.first.fileName, '音频剪辑.m4a');
    expect(history.first.appPath, state.outputPath);
    expect(history.first.libraryLocation, 'Music/AudioClipper/音频剪辑.m4a');
    expect(history.first.libraryUri, 'content://media/1');
    expect(history.first.format, ExportFormat.m4a);
    expect(history.first.bitrate, ExportBitrate.kbps192);
    expect(history.first.sizeBytes, greaterThan(0));
  });

  test('音乐库保存失败时仍导出成功并回退到应用目录提示', () async {
    final container = makeContainer();
    addTearDown(container.dispose);
    container.read(spliceProvider.notifier).addClip(
          source: makeSource('a'),
          startMs: 0,
          endMs: 2000,
        );
    destination.libraryFail = true;
    destination.libraryError = const FileExportException('无法存入音乐库：权限不足');
    container.read(exportProvider.notifier).setOutputName('音频剪辑');

    await container.read(exportProvider.notifier).startExport();

    final state = container.read(exportProvider);
    expect(state.outputPath, '${tempDir.path}/音频剪辑.mp3');
    expect(File(state.outputPath!).existsSync(), isTrue);
    expect(state.libraryLocation, isNull);
    expect(state.errorMessage, isNull);
    expect(state.successMessage, contains('导出成功：${tempDir.path}/音频剪辑.mp3'));
    expect(state.successMessage, contains('无法存入音乐库：权限不足'));
    expect(state.successMessage, contains('「导出」Tab'));
  });

  test('结果页「另存到…」可再次调起系统保存面板', () async {
    final container = makeContainer();
    addTearDown(container.dispose);
    container.read(spliceProvider.notifier).addClip(
          source: makeSource('a'),
          startMs: 0,
          endMs: 2000,
        );
    container.read(exportProvider.notifier).setOutputName('音频剪辑');
    await container.read(exportProvider.notifier).startExport();
    destination.pickResult = const ExportDestination(
      uri: 'file:///Documents/备份.mp3',
      displayName: '备份.mp3',
    );

    await container.read(exportProvider.notifier).saveToChosenDestination();

    final state = container.read(exportProvider);
    expect(destination.pickCallCount, 1);
    expect(destination.lastPickSourcePath, state.outputPath);
    expect(state.savedDestinationName, '备份.mp3');
    expect(state.successMessage, '已另存到：备份.mp3');
    expect(state.libraryLocation, 'Music/AudioClipper/音频剪辑.mp3');
    final work = container.read(exportHistoryProvider).first;
    expect(work.savedDestinationName, '备份.mp3');
  });

  test('手动另存到取消时保留应用内副本且不报错', () async {
    final container = makeContainer();
    addTearDown(container.dispose);
    container.read(spliceProvider.notifier).addClip(
          source: makeSource('a'),
          startMs: 0,
          endMs: 2000,
        );
    await container.read(exportProvider.notifier).startExport();
    destination.pickResult = null;

    await container.read(exportProvider.notifier).saveToChosenDestination();

    final state = container.read(exportProvider);
    expect(destination.pickCallCount, 1);
    expect(state.savedDestinationName, isNull);
    expect(state.errorMessage, isNull);
    expect(File(state.outputPath!).existsSync(), isTrue);
  });

  test('磁盘空间不足时拦截导出且不调用引擎', () async {
    final container = makeContainer();
    addTearDown(container.dispose);
    container.read(spliceProvider.notifier).addClip(
          source: makeSource('a'),
          startMs: 0,
          endMs: 2000,
        );
    storage.free = 8;

    await container.read(exportProvider.notifier).startExport();

    final state = container.read(exportProvider);
    expect(storage.callCount, 1);
    expect(engine.callCount, 0);
    expect(state.exporting, isFalse);
    expect(state.outputPath, isNull);
    expect(state.errorMessage, contains('手机存储空间不足'));
    expect(state.errorMessage, contains('本次导出约需'));
  });

  test('空间查询失败时不阻塞导出', () async {
    final container = makeContainer();
    addTearDown(container.dispose);
    container.read(spliceProvider.notifier).addClip(
          source: makeSource('a'),
          startMs: 0,
          endMs: 2000,
        );
    storage.free = null;

    await container.read(exportProvider.notifier).startExport();

    expect(engine.callCount, 1);
    expect(container.read(exportProvider).outputPath, isNotNull);
  });

  test('导出前清理上次残留的 .tmp_ 临时文件', () async {
    final container = makeContainer();
    addTearDown(container.dispose);
    container.read(spliceProvider.notifier).addClip(
          source: makeSource('a'),
          startMs: 0,
          endMs: 2000,
        );
    final stale = File('${tempDir.path}/.tmp_stale.mp3');
    await stale.writeAsBytes([1, 2, 3]);

    await container.read(exportProvider.notifier).startExport();

    expect(stale.existsSync(), isFalse);
    final leftovers = tempDir
        .listSync()
        .where((e) => e.path.split(Platform.pathSeparator).last.startsWith('.tmp_'));
    expect(leftovers, isEmpty);
  });

  test('分享成功与用户取消均不报错，并传入导出文件路径', () async {
    final container = makeContainer();
    addTearDown(container.dispose);
    container.read(spliceProvider.notifier).addClip(
          source: makeSource('a'),
          startMs: 0,
          endMs: 2000,
        );
    container.read(exportProvider.notifier).setOutputName('音频剪辑');
    await container.read(exportProvider.notifier).startExport();

    await container.read(exportProvider.notifier).shareExport();
    var state = container.read(exportProvider);
    expect(share.callCount, 1);
    expect(share.lastPath, state.outputPath);
    expect(share.lastSubject, '音频剪辑');
    expect(state.sharing, isFalse);
    expect(state.errorMessage, isNull);

    share.outcome = ShareOutcome.dismissed;
    await container.read(exportProvider.notifier).shareExport();
    state = container.read(exportProvider);
    expect(share.callCount, 2);
    expect(state.errorMessage, isNull);
    expect(state.sharing, isFalse);
  });

  test('分享不可用、抛异常或文件缺失时给出中文提示', () async {
    final container = makeContainer();
    addTearDown(container.dispose);
    final notifier = container.read(exportProvider.notifier);

    await notifier.shareExport();
    expect(container.read(exportProvider).errorMessage, '导出文件不存在，请重新导出');
    expect(share.callCount, 0);

    container.read(spliceProvider.notifier).addClip(
          source: makeSource('a'),
          startMs: 0,
          endMs: 2000,
        );
    await notifier.startExport();

    share.outcome = ShareOutcome.unavailable;
    await notifier.shareExport();
    expect(container.read(exportProvider).errorMessage, '当前设备不支持系统分享');

    share.outcome = ShareOutcome.success;
    share.errorToThrow = Exception('share channel failed');
    await notifier.shareExport();
    expect(container.read(exportProvider).errorMessage, contains('分享失败，请重试'));
    expect(container.read(exportProvider).sharing, isFalse);
  });

  test('取消导出时清理状态并提示已取消', () async {
    final container = makeContainer();
    addTearDown(container.dispose);
    container.read(spliceProvider.notifier).addClip(
          source: makeSource('a'),
          startMs: 0,
          endMs: 2000,
        );
    engine.cancelled = true;

    await container.read(exportProvider.notifier).startExport();

    final state = container.read(exportProvider);
    expect(state.exporting, isFalse);
    expect(state.cancelled, isTrue);
    expect(state.progress, 0);
    expect(state.outputPath, isNull);
    expect(state.errorMessage, '已取消导出');
    expect(File('${tempDir.path}/音频剪辑.mp3').existsSync(), isFalse);
    expect(destination.libraryCallCount, 0);
  });

  test('空主轨道或引擎异常给出中文提示', () async {
    final container = makeContainer();
    addTearDown(container.dispose);
    final notifier = container.read(exportProvider.notifier);

    await notifier.startExport();
    expect(container.read(exportProvider).errorMessage, '主轨道还没有片段，请先加入片段');

    container.read(spliceProvider.notifier).addClip(
          source: makeSource('a'),
          startMs: 0,
          endMs: 2000,
        );
    engine.errorToThrow = const AudioEngineException('音频合成失败');
    await notifier.startExport();

    final state = container.read(exportProvider);
    expect(state.exporting, isFalse);
    expect(state.errorMessage, '音频合成失败');
    expect(state.outputPath, isNull);
  });
}
