// 「导出」Tab 导出作品页单测：持久化列表展示、长按操作（播放/分享/另存到/打开目录/删除）
import 'dart:async';
import 'dart:io';

import 'package:audioclipper/domain/models/export_config.dart';
import 'package:audioclipper/domain/models/exported_work.dart';
import 'package:audioclipper/features/editor/editor_provider.dart';
import 'package:audioclipper/features/export/exported_work_playback_provider.dart';
import 'package:audioclipper/features/export/exported_work_player_dialog.dart';
import 'package:audioclipper/features/export/exported_works_page.dart';
import 'package:audioclipper/infrastructure/export/export_destination_service.dart';
import 'package:audioclipper/infrastructure/export/share_service.dart';
import 'package:audioclipper/infrastructure/player/preview_player_service.dart';
import 'package:audioclipper/infrastructure/storage/export_history_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakePlayer implements PreviewPlayerController {
  final _controller = StreamController<PreviewPlayerSnapshot>.broadcast();
  @override
  Stream<PreviewPlayerSnapshot> get snapshotStream => _controller.stream;
  @override
  PreviewPlayerSnapshot snapshot = const PreviewPlayerSnapshot();
  final List<String> playedPaths = [];
  int? lastStartMs;
  int? lastEndMs;
  int stopCount = 0;
  int pauseCount = 0;
  int resumeCount = 0;
  int seekCount = 0;
  int? lastSeekMs;
  int _positionMs = 0;

  void _emit(PreviewPlayerSnapshot snap) {
    snapshot = snap;
    _controller.add(snap);
  }

  @override
  Future<void> play(
    String path, {
    required int startMs,
    required int endMs,
  }) async {
    playedPaths.add(path);
    lastStartMs = startMs;
    lastEndMs = endMs;
    _positionMs = 0;
    _emit(
      const PreviewPlayerSnapshot(
        state: PreviewPlaybackState.playing,
        positionMs: 0,
      ),
    );
  }

  @override
  Future<void> pause() async {
    pauseCount++;
    _emit(
      PreviewPlayerSnapshot(
        state: PreviewPlaybackState.paused,
        positionMs: _positionMs,
      ),
    );
  }

  @override
  Future<void> resume() async {
    resumeCount++;
    _emit(
      PreviewPlayerSnapshot(
        state: PreviewPlaybackState.playing,
        positionMs: _positionMs,
      ),
    );
  }

  @override
  Future<void> stop() async {
    stopCount++;
    _positionMs = 0;
    _emit(const PreviewPlayerSnapshot());
  }

  @override
  Future<void> seekTo(int positionMs) async {
    seekCount++;
    lastSeekMs = positionMs;
    _positionMs = positionMs;
    _emit(PreviewPlayerSnapshot(state: snapshot.state, positionMs: positionMs));
  }

  @override
  void scheduleRangeUpdate({
    required String path,
    required int startMs,
    required int endMs,
  }) {}

  void emitIdle() {
    _positionMs = 0;
    _emit(const PreviewPlayerSnapshot());
  }

  @override
  Future<void> dispose() async => _controller.close();
}

class _MemoryHistoryStorage implements ExportHistoryStorage {
  List<ExportedWork> stored;

  _MemoryHistoryStorage(this.stored);

  @override
  Future<List<ExportedWork>> load() async => stored;

  @override
  Future<void> save(List<ExportedWork> items) async {
    stored = List.of(items);
  }
}

class _FakeDestinationService implements ExportDestinationService {
  ExportDestination? pickResult;
  final List<String> openDirectoryCalls = [];
  final List<String?> openDirectoryFileUris = [];
  final List<String> deletedLibraryUris = [];

  @override
  Future<ExportDestination?> pickAndSave({
    required String sourcePath,
    required String suggestedName,
    required String mimeType,
  }) async => pickResult;

  @override
  Future<ExportDestination> saveToMusicLibrary({
    required String sourcePath,
    required String suggestedName,
    required String mimeType,
  }) async =>
      ExportDestination(uri: 'content://media/1', displayName: suggestedName);

  @override
  Future<void> openDirectory({
    required String relativeDirectory,
    String? fileUri,
  }) async {
    openDirectoryCalls.add(relativeDirectory);
    openDirectoryFileUris.add(fileUri);
  }

  @override
  Future<void> clearAllLibraryExports() async {}

  @override
  Future<void> deleteFromMusicLibrary({required String uri}) async {
    deletedLibraryUris.add(uri);
  }
}

class _FakeShareService implements ShareService {
  final List<String> sharedPaths = [];
  ShareOutcome outcome = ShareOutcome.success;

  @override
  Future<ShareOutcome> shareFile({
    required String path,
    String? subject,
  }) async {
    sharedPaths.add(path);
    return outcome;
  }
}

void main() {
  late Directory tempDir;
  late _FakePlayer player;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('audioclipper_works_');
    player = _FakePlayer();
    addTearDown(player.dispose);
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  ExportedWork makeWork(
    String id, {
    required String appPath,
    String? fileName,
    String? libraryLocation = 'Music/AudioClipper/音频.mp3',
    String? libraryUri,
  }) => ExportedWork(
    id: id,
    fileName: fileName ?? '音频_$id.mp3',
    appPath: appPath,
    libraryLocation: libraryLocation,
    libraryUri: libraryUri ?? 'content://media/$id',
    format: ExportFormat.mp3,
    bitrate: ExportBitrate.kbps192,
    durationMs: 3000,
    sizeBytes: 2048,
    createdAtMs: 1700000000000,
  );

  Future<void> pumpPage(
    WidgetTester tester,
    ProviderContainer container,
  ) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: ExportedWorksPage()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> dismissToast(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
  }

  testWidgets('无导出记录时显示空状态', (tester) async {
    final container = ProviderContainer(
      overrides: [
        previewPlayerServiceProvider.overrideWithValue(player),
        exportHistoryStorageProvider.overrideWithValue(
          _MemoryHistoryStorage([]),
        ),
      ],
    );
    addTearDown(container.dispose);

    await pumpPage(tester, container);
    expect(find.text('导出作品'), findsOneWidget);
    expect(find.text('暂无导出作品'), findsOneWidget);
  });

  testWidgets('导出作品列表展示文件名、格式码率、大小与保存位置', (tester) async {
    final file = File('${tempDir.path}/音频_a.mp3');
    file.writeAsBytesSync(List.filled(64, 1));
    final container = ProviderContainer(
      overrides: [
        previewPlayerServiceProvider.overrideWithValue(player),
        exportHistoryStorageProvider.overrideWithValue(
          _MemoryHistoryStorage([
            makeWork('a', appPath: file.path, fileName: '我的作品.mp3'),
          ]),
        ),
      ],
    );
    addTearDown(container.dispose);

    await pumpPage(tester, container);
    expect(find.text('导出作品（1）'), findsOneWidget);
    expect(find.text('我的作品.mp3'), findsOneWidget);
    expect(find.textContaining('MP3 · 192 kbps'), findsOneWidget);
    expect(find.text('Music/AudioClipper/音频.mp3'), findsOneWidget);
  });

  testWidgets('长按作品弹出播放/分享/另存到/打开目录/删除，分享调用系统分享服务', (tester) async {
    final file = File('${tempDir.path}/音频_a.mp3');
    file.writeAsBytesSync(List.filled(64, 1));
    final storage = _MemoryHistoryStorage([
      makeWork('a', appPath: file.path, fileName: '我的作品.mp3'),
    ]);
    final destination = _FakeDestinationService();
    final share = _FakeShareService();
    final container = ProviderContainer(
      overrides: [
        previewPlayerServiceProvider.overrideWithValue(player),
        exportHistoryStorageProvider.overrideWithValue(storage),
        exportDestinationServiceProvider.overrideWithValue(destination),
        shareServiceProvider.overrideWithValue(share),
      ],
    );
    addTearDown(container.dispose);

    await pumpPage(tester, container);
    await tester.longPress(find.text('我的作品.mp3'));
    await tester.pumpAndSettle();

    expect(find.text('播放'), findsOneWidget);
    expect(find.text('分享'), findsOneWidget);
    expect(find.text('另存到…'), findsOneWidget);
    expect(find.text('打开目录'), findsOneWidget);
    expect(find.text('删除'), findsOneWidget);

    await tester.tap(find.text('分享'));
    await tester.pumpAndSettle();
    expect(share.sharedPaths, [file.path]);
  });

  testWidgets('另存到成功更新记录与页面文案', (tester) async {
    final file = File('${tempDir.path}/音频_a.mp3');
    file.writeAsBytesSync(List.filled(64, 1));
    final storage = _MemoryHistoryStorage([
      makeWork('a', appPath: file.path, fileName: '我的作品.mp3'),
    ]);
    final destination = _FakeDestinationService()
      ..pickResult = const ExportDestination(
        uri: 'content://downloads/1',
        displayName: 'Download/我的作品.mp3',
      );
    final container = ProviderContainer(
      overrides: [
        previewPlayerServiceProvider.overrideWithValue(player),
        exportHistoryStorageProvider.overrideWithValue(storage),
        exportDestinationServiceProvider.overrideWithValue(destination),
        shareServiceProvider.overrideWithValue(_FakeShareService()),
      ],
    );
    addTearDown(container.dispose);

    await pumpPage(tester, container);
    await tester.longPress(find.text('我的作品.mp3'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('另存到…'));
    await tester.pumpAndSettle();

    expect(find.text('已另存到：Download/我的作品.mp3'), findsWidgets);
    expect(storage.stored.first.savedDestinationName, 'Download/我的作品.mp3');
    await dismissToast(tester);
  });

  testWidgets('打开目录调用原生通道并传入音乐目录', (tester) async {
    final file = File('${tempDir.path}/音频_a.mp3');
    file.writeAsBytesSync(List.filled(64, 1));
    final destination = _FakeDestinationService();
    final container = ProviderContainer(
      overrides: [
        previewPlayerServiceProvider.overrideWithValue(player),
        exportHistoryStorageProvider.overrideWithValue(
          _MemoryHistoryStorage([
            makeWork('a', appPath: file.path, fileName: '我的作品.mp3'),
          ]),
        ),
        exportDestinationServiceProvider.overrideWithValue(destination),
        shareServiceProvider.overrideWithValue(_FakeShareService()),
      ],
    );
    addTearDown(container.dispose);

    await pumpPage(tester, container);
    await tester.longPress(find.text('我的作品.mp3'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('打开目录'));
    await tester.pumpAndSettle();

    expect(destination.openDirectoryCalls, ['Music/AudioClipper']);
    expect(destination.openDirectoryFileUris, ['content://media/a']);
  });

  testWidgets('长按播放弹出播放器弹框，自动播放，可暂停/继续/拖动进度，关闭停止', (tester) async {
    final file = File('${tempDir.path}/音频_a.mp3');
    file.writeAsBytesSync(List.filled(64, 1));
    final container = ProviderContainer(
      overrides: [
        previewPlayerServiceProvider.overrideWithValue(player),
        exportHistoryStorageProvider.overrideWithValue(
          _MemoryHistoryStorage([
            makeWork('a', appPath: file.path, fileName: '我的作品.mp3'),
          ]),
        ),
        exportDestinationServiceProvider.overrideWithValue(
          _FakeDestinationService(),
        ),
        shareServiceProvider.overrideWithValue(_FakeShareService()),
      ],
    );
    addTearDown(container.dispose);

    await pumpPage(tester, container);

    await tester.longPress(find.text('我的作品.mp3'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('播放'));
    await tester.pumpAndSettle();

    expect(find.byType(ExportedWorkPlayerDialog), findsOneWidget);
    expect(find.text('磁带随身听'), findsOneWidget);
    expect(container.read(exportedWorkPlaybackProvider).workId, 'a');
    expect(container.read(exportedWorkPlaybackProvider).isPlaying, isTrue);
    expect(player.playedPaths, [file.path]);
    expect(player.lastStartMs, 0);
    expect(player.lastEndMs, 3000);
    expect(find.byIcon(Icons.pause), findsOneWidget);
    expect(find.text('暂停'), findsOneWidget);
    expect(find.text('00:00.0'), findsOneWidget);
    expect(find.text('00:03.0'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, '暂停'));
    await tester.pumpAndSettle();
    expect(player.pauseCount, 1);
    expect(container.read(exportedWorkPlaybackProvider).isPaused, isTrue);
    expect(find.text('继续'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, '继续'));
    await tester.pumpAndSettle();
    expect(player.resumeCount, 1);
    expect(container.read(exportedWorkPlaybackProvider).isPlaying, isTrue);

    final slider = tester.widget<Slider>(find.byType(Slider));
    expect(slider.value, 0);
    slider.onChanged!(1500);
    await tester.pump();
    expect(find.text('00:01.5'), findsOneWidget);
    slider.onChangeEnd!(1500);
    await tester.pumpAndSettle();
    expect(player.seekCount, 1);
    expect(player.lastSeekMs, 1500);
    expect(container.read(exportedWorkPlaybackProvider).positionMs, 1500);

    // 点击弹框外不能关闭，系统返回键也不能关闭，只能点关闭按钮
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
    expect(find.byType(ExportedWorkPlayerDialog), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(ExportedWorkPlayerDialog), findsOneWidget);
    expect(container.read(exportedWorkPlaybackProvider).workId, 'a');

    await tester.tap(find.byTooltip('关闭'));
    await tester.pumpAndSettle();
    expect(find.byType(ExportedWorkPlayerDialog), findsNothing);
    expect(player.stopCount, greaterThanOrEqualTo(1));
    expect(container.read(exportedWorkPlaybackProvider).workId, isNull);
  });

  testWidgets('作品文件缺失时播放提示导出文件已不存在', (tester) async {
    final file = File('${tempDir.path}/音频_a.mp3');
    file.writeAsBytesSync(List.filled(64, 1));
    final container = ProviderContainer(
      overrides: [
        previewPlayerServiceProvider.overrideWithValue(player),
        exportHistoryStorageProvider.overrideWithValue(
          _MemoryHistoryStorage([
            makeWork('a', appPath: file.path, fileName: '我的作品.mp3'),
          ]),
        ),
        exportDestinationServiceProvider.overrideWithValue(
          _FakeDestinationService(),
        ),
        shareServiceProvider.overrideWithValue(_FakeShareService()),
      ],
    );
    addTearDown(container.dispose);

    await pumpPage(tester, container);
    expect(find.text('我的作品.mp3'), findsOneWidget);
    // 页面加载后文件被移除
    file.deleteSync();
    await tester.longPress(find.text('我的作品.mp3'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('播放'));
    await tester.pumpAndSettle();

    expect(find.text('导出文件已不存在'), findsOneWidget);
    expect(find.byType(ExportedWorkPlayerDialog), findsNothing);
    expect(container.read(exportedWorkPlaybackProvider).workId, isNull);
    expect(player.playedPaths, isEmpty);
    await dismissToast(tester);
  });

  testWidgets('删除作品需确认，确认后删除副本、音乐库条目与记录', (tester) async {
    final file = File('${tempDir.path}/音频_a.mp3');
    file.writeAsBytesSync(List.filled(64, 1));
    final storage = _MemoryHistoryStorage([
      makeWork('a', appPath: file.path, fileName: '我的作品.mp3'),
    ]);
    final destination = _FakeDestinationService();
    final container = ProviderContainer(
      overrides: [
        previewPlayerServiceProvider.overrideWithValue(player),
        exportHistoryStorageProvider.overrideWithValue(storage),
        exportDestinationServiceProvider.overrideWithValue(destination),
        shareServiceProvider.overrideWithValue(_FakeShareService()),
      ],
    );
    addTearDown(container.dispose);

    await pumpPage(tester, container);
    await tester.longPress(find.text('我的作品.mp3'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('删除'));
    await tester.pumpAndSettle();

    expect(find.text('删除导出作品'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '删除'));
    await tester.pumpAndSettle();
    // 等待真实文件删除 IO（exists → delete）与状态回写完成
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pumpAndSettle();
      if (!file.existsSync() && storage.stored.isEmpty) break;
    }

    expect(file.existsSync(), isFalse);
    expect(destination.deletedLibraryUris, ['content://media/a']);
    expect(storage.stored, isEmpty);
    expect(find.text('暂无导出作品'), findsOneWidget);
    await dismissToast(tester);
  });
}
