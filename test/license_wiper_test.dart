import 'dart:convert';
import 'dart:io';

import 'package:audioclipper/infrastructure/export/export_destination_service.dart';
import 'package:audioclipper/infrastructure/license/license_wiper.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeExportDestination implements ExportDestinationService {
  final List<String> deletedUris = [];
  int clearAllCalls = 0;

  @override
  Future<void> clearAllLibraryExports() async {
    clearAllCalls++;
  }

  @override
  Future<void> deleteFromMusicLibrary({required String uri}) async {
    deletedUris.add(uri);
  }

  @override
  Future<void> openDirectory({
    required String relativeDirectory,
    String? fileUri,
  }) async {}

  @override
  Future<ExportDestination?> pickAndSave({
    required String sourcePath,
    required String suggestedName,
    required String mimeType,
  }) async =>
      null;

  @override
  Future<ExportDestination> saveToMusicLibrary({
    required String sourcePath,
    required String suggestedName,
    required String mimeType,
  }) async =>
      throw UnimplementedError();
}

void main() {
  test('wipeData 清除本机数据与导出副本，保留 license.json 并删除音乐库条目',
      () async {
    final root = await Directory.systemTemp.createTemp('license_wiper_test_');
    addTearDown(() async {
      if (await root.exists()) {
        await root.delete(recursive: true);
      }
    });

    final dataDir = Directory('${root.path}/data')..createSync(recursive: true);
    final exportDir = Directory('${root.path}/docs/AudioClipper')
      ..createSync(recursive: true);
    final workDir = Directory('${root.path}/work/audioclipper_work')
      ..createSync(recursive: true);
    final sourcesDir = Directory('${dataDir.path}/sources')
      ..createSync(recursive: true);

    File('${dataDir.path}/license.json').writeAsStringSync(
      '{"code":"AAAA-BBBB-CCCC","deviceId":"dev_1","status":"DELETED"}',
    );
    File('${dataDir.path}/library.json').writeAsStringSync('[]');
    File('${dataDir.path}/splice.json').writeAsStringSync('{}');
    File('${dataDir.path}/editor.json').writeAsStringSync('{}');
    File('${dataDir.path}/timeline_preview.m4a').writeAsStringSync('preview');
    File('${dataDir.path}/timeline_preview.sig').writeAsStringSync('sig');
    File('${sourcesDir.path}/src_1.mp3').writeAsStringSync('source');

    final workCopy = File('${exportDir.path}/song.mp3')
      ..writeAsStringSync('export');
    final workOutside = File('${exportDir.path}/other.mp3')
      ..writeAsStringSync('export2');
    File('${dataDir.path}/exports.json').writeAsStringSync(
      jsonEncode([
        {
          'id': 'w1',
          'fileName': 'song.mp3',
          'appPath': workCopy.path,
          'libraryUri': 'content://media/external/audio/media/42',
          'format': 'mp3',
          'bitrate': 192,
          'durationMs': 1000,
          'sizeBytes': 10,
          'createdAtMs': 1,
        },
      ]),
    );
    File('${workDir.path}/waveform.pcm').writeAsStringSync('pcm');

    final destination = _FakeExportDestination();
    final wiper = DefaultLicenseWiper(
      exportDestination: destination,
      dataDirProvider: () async => dataDir,
      exportDirProvider: () async => exportDir,
      workDirProvider: () async => workDir,
    );

    await wiper.wipeData();

    // 数据目录仅保留 license.json 墓碑
    final remaining =
        dataDir.listSync().map((e) => e.path.split(Platform.pathSeparator).last).toSet();
    expect(remaining, {'license.json'});
    expect(await sourcesDir.exists(), isFalse);
    expect(await workCopy.exists(), isFalse);
    expect(await workOutside.exists(), isFalse);
    expect(await exportDir.exists(), isFalse);
    expect(await workDir.exists(), isFalse);

    // 音乐库条目按记录的 URI 删除，并触发清空 App 全部音乐库导出条目
    expect(destination.deletedUris, ['content://media/external/audio/media/42']);
    expect(destination.clearAllCalls, 1);
  });

  test('wipeData 在目录不存在或记录损坏时也能安全完成', () async {
    final root = await Directory.systemTemp.createTemp('license_wiper_empty_');
    addTearDown(() async {
      if (await root.exists()) {
        await root.delete(recursive: true);
      }
    });
    final dataDir = Directory('${root.path}/data')..createSync(recursive: true);
    final exportDir = Directory('${root.path}/missing_docs');
    final workDir = Directory('${root.path}/missing_work');
    // 损坏的 exports.json 不应抛异常
    File('${dataDir.path}/exports.json').writeAsStringSync('{broken');
    File('${dataDir.path}/license.json').writeAsStringSync('{}');

    final wiper = DefaultLicenseWiper(
      dataDirProvider: () async => dataDir,
      exportDirProvider: () async => exportDir,
      workDirProvider: () async => workDir,
    );

    await wiper.wipeData();

    expect(File('${dataDir.path}/license.json').existsSync(), isTrue);
    expect(File('${dataDir.path}/exports.json').existsSync(), isFalse);
    expect(exportDir.existsSync(), isFalse);
    expect(workDir.existsSync(), isFalse);
  });
}
