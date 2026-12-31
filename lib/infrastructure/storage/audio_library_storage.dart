/// 已导入音频的本地持久化存储（F-01 扩展：重启后保留「所有音频」列表）
///
/// 以 JSON 形式保存在应用私有数据目录 `audioclipper/library.json`，
/// 源文件副本保存在持久目录 `audioclipper/sources/`（由 FileImportService 写入）。
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/file_cache_manager.dart';
import '../../domain/models/audio_source.dart';

abstract class AudioLibraryStorage {
  Future<List<AudioSource>> load();
  Future<void> save(List<AudioSource> sources);
}

class JsonAudioLibraryStorage implements AudioLibraryStorage {
  JsonAudioLibraryStorage({this.dirProvider});

  static const String fileName = 'library.json';
  final Future<Directory> Function()? dirProvider;

  Future<Directory> _dir() async =>
      dirProvider != null ? await dirProvider!() : await FileCacheManager.dataDir;

  @override
  Future<List<AudioSource>> load() async {
    try {
      final dir = await _dir();
      final raw = await FileCacheManager.readJsonList(fileName, dir: dir);
      return raw.map(AudioSource.tryFromJson).whereType<AudioSource>().toList();
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<void> save(List<AudioSource> sources) async {
    final dir = await _dir();
    await FileCacheManager.writeJsonList(
      fileName,
      sources.map((s) => s.toJson()).toList(),
      dir: dir,
    );
  }
}

final audioLibraryStorageProvider = Provider<AudioLibraryStorage>(
  (ref) => JsonAudioLibraryStorage(),
);
