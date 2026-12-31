// 本地持久化单测：JSON 读写、导入音频恢复、导出作品历史恢复与更新
import 'dart:convert';
import 'dart:io';

import 'package:audioclipper/domain/models/audio_source.dart';
import 'package:audioclipper/domain/models/export_config.dart';
import 'package:audioclipper/domain/models/exported_work.dart';
import 'package:audioclipper/features/export/export_history_provider.dart';
import 'package:audioclipper/features/library/audio_library_provider.dart';
import 'package:audioclipper/infrastructure/storage/audio_library_storage.dart';
import 'package:audioclipper/infrastructure/storage/export_history_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemoryAudioLibraryStorage implements AudioLibraryStorage {
  List<AudioSource> stored;
  int saveCount = 0;

  _MemoryAudioLibraryStorage(this.stored);

  @override
  Future<List<AudioSource>> load() async => stored;

  @override
  Future<void> save(List<AudioSource> sources) async {
    stored = List.of(sources);
    saveCount++;
  }
}

class _MemoryExportHistoryStorage implements ExportHistoryStorage {
  List<ExportedWork> stored;
  int saveCount = 0;

  _MemoryExportHistoryStorage(this.stored);

  @override
  Future<List<ExportedWork>> load() async => stored;

  @override
  Future<void> save(List<ExportedWork> items) async {
    stored = List.of(items);
    saveCount++;
  }
}

ExportedWork makeWork(
  String id, {
  required String appPath,
  int createdAtMs = 1000,
  String fileName = '作品.mp3',
}) =>
    ExportedWork(
      id: id,
      fileName: fileName,
      appPath: appPath,
      libraryLocation: 'Music/AudioClipper/$fileName',
      libraryUri: 'content://media/$id',
      format: ExportFormat.mp3,
      bitrate: ExportBitrate.kbps192,
      durationMs: 3000,
      sizeBytes: 128,
      createdAtMs: createdAtMs,
    );

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('audioclipper_persist_');
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  test('AudioSource JSON 序列化与损坏数据容错', () {
    const source = AudioSource(
      id: 'src_1',
      originalName: '伴奏 (现场版).mp3',
      cachedPath: '/data/sources/src_1.mp3',
      durationMs: 12345,
      sampleRate: 44100,
      channels: 2,
      peaks: [0.25, 0.5, 0.75],
    );
    final decoded = AudioSource.tryFromJson(jsonDecode(jsonEncode(source.toJson())));
    expect(decoded, isNotNull);
    expect(decoded!.id, source.id);
    expect(decoded.originalName, source.originalName);
    expect(decoded.cachedPath, source.cachedPath);
    expect(decoded.durationMs, 12345);
    expect(decoded.sampleRate, 44100);
    expect(decoded.channels, 2);
    expect(decoded.peaks, [0.25, 0.5, 0.75]);

    expect(AudioSource.tryFromJson(null), isNull);
    expect(AudioSource.tryFromJson({'id': 'x'}), isNull);
  });

  test('ExportedWork JSON 序列化与损坏数据容错', () {
    final work = makeWork('w1', appPath: '/docs/作品.mp3', fileName: '作品.mp3')
        .copyWith(savedDestinationName: 'Download/作品.mp3');
    final decoded = ExportedWork.tryFromJson(jsonDecode(jsonEncode(work.toJson())));
    expect(decoded, isNotNull);
    expect(decoded!.id, 'w1');
    expect(decoded.fileName, '作品.mp3');
    expect(decoded.appPath, '/docs/作品.mp3');
    expect(decoded.libraryLocation, 'Music/AudioClipper/作品.mp3');
    expect(decoded.libraryUri, 'content://media/w1');
    expect(decoded.savedDestinationName, 'Download/作品.mp3');
    expect(decoded.format, ExportFormat.mp3);
    expect(decoded.bitrate, ExportBitrate.kbps192);
    expect(decoded.durationMs, 3000);
    expect(decoded.sizeBytes, 128);
    expect(decoded.createdAtMs, 1000);

    expect(ExportedWork.tryFromJson({'id': 'w2'}), isNull);
  });

  test('JSON 文件读写：列表落盘、损坏文件返回空列表', () async {
    final sources = [
      const AudioSource(
        id: 'a',
        originalName: 'A.mp3',
        cachedPath: '/tmp/a.mp3',
        durationMs: 1000,
        sampleRate: 44100,
        channels: 1,
        peaks: [0.1, 0.2],
      ),
    ];
    final store = JsonAudioLibraryStorage(dirProvider: () async => tempDir);
    await store.save(sources);
    final loaded = await store.load();
    expect(loaded, hasLength(1));
    expect(loaded.first.originalName, 'A.mp3');

    // 损坏 JSON 容错
    await File('${tempDir.path}/${JsonAudioLibraryStorage.fileName}')
        .writeAsString('{not-a-list');
    expect(await store.load(), isEmpty);
  });

  test('导出历史 JSON 落盘并跨容器恢复，自动过滤文件已丢失的记录', () async {
    final existing = File('${tempDir.path}/existing.mp3');
    await existing.writeAsBytes([1, 2, 3]);
    final realStorage = JsonExportHistoryStorage(dirProvider: () async => tempDir);
    await realStorage.save([
      makeWork('old', appPath: existing.path, createdAtMs: 100, fileName: 'old.mp3'),
      makeWork(
        'missing',
        appPath: '${tempDir.path}/missing.mp3',
        createdAtMs: 200,
        fileName: 'missing.mp3',
      ),
      makeWork('new', appPath: existing.path, createdAtMs: 300, fileName: 'new.mp3'),
    ]);

    final container = ProviderContainer(
      overrides: [
        exportHistoryStorageProvider.overrideWithValue(realStorage),
      ],
    );
    addTearDown(container.dispose);

    List<ExportedWork> works = [];
    for (var i = 0; i < 50; i++) {
      works = container.read(exportHistoryProvider);
      if (works.isNotEmpty) break;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(works.map((w) => w.id).toList(), ['new', 'old']);

    // 删除并回写磁盘，再次读取不再出现
    await container.read(exportHistoryProvider.notifier).remove('new');
    final reloaded = await realStorage.load();
    expect(reloaded.map((w) => w.id).toList(), ['old']);
  });

  test('导出历史 add / update / remove 同步保存', () async {
    final storage = _MemoryExportHistoryStorage([]);
    final container = ProviderContainer(
      overrides: [exportHistoryStorageProvider.overrideWithValue(storage)],
    );
    addTearDown(container.dispose);
    final notifier = container.read(exportHistoryProvider.notifier);

    final first = makeWork('1', appPath: '/tmp/1.mp3', fileName: '1.mp3');
    await notifier.add(first);
    expect(container.read(exportHistoryProvider).map((w) => w.id), ['1']);
    expect(storage.stored.map((w) => w.id), ['1']);

    await notifier.update(first.copyWith(savedDestinationName: 'Download/1.mp3'));
    expect(
      container.read(exportHistoryProvider).first.savedDestinationName,
      'Download/1.mp3',
    );
    expect(storage.stored.first.savedDestinationName, 'Download/1.mp3');

    await notifier.remove('1');
    expect(container.read(exportHistoryProvider), isEmpty);
    expect(storage.stored, isEmpty);
    expect(storage.saveCount, 3);
  });

  test('已导入音频启动恢复：过滤缺失源文件，删除后更新持久化', () async {
    final existingFile = File('${tempDir.path}/src_ok.wav');
    await existingFile.writeAsBytes([1, 2, 3]);
    final existing = AudioSource(
      id: 'src_ok',
      originalName: '可用音频.wav',
      cachedPath: existingFile.path,
      durationMs: 2000,
      sampleRate: 44100,
      channels: 1,
      peaks: const [0.2, 0.8],
    );
    final missing = const AudioSource(
      id: 'src_missing',
      originalName: '丢失音频.wav',
      cachedPath: '/definitely/missing.wav',
      durationMs: 1000,
      sampleRate: 44100,
      channels: 1,
      peaks: [0.1],
    );
    final storage = _MemoryAudioLibraryStorage([existing, missing]);
    final container = ProviderContainer(
      overrides: [audioLibraryStorageProvider.overrideWithValue(storage)],
    );
    addTearDown(container.dispose);

    List<AudioSource> sources = [];
    for (var i = 0; i < 50; i++) {
      sources = container.read(audioLibraryProvider).sources;
      if (sources.isNotEmpty) break;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(sources.map((s) => s.id).toList(), ['src_ok']);
    expect(storage.stored.map((s) => s.id).toList(), ['src_ok']);

    await container.read(audioLibraryProvider.notifier).deleteSource('src_ok');
    expect(container.read(audioLibraryProvider).sources, isEmpty);
    expect(storage.stored, isEmpty);
    // 删除源文件
    expect(existingFile.existsSync(), isFalse);
  });
}
