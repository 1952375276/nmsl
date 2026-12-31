/// 导出作品记录的本地持久化存储
///
/// 以 JSON 形式保存在应用私有数据目录 `audioclipper/exports.json`，
/// 重启 App 后「导出」Tab 仍可列出历史导出并执行分享 / 另存到 / 打开目录 / 删除。
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/file_cache_manager.dart';
import '../../domain/models/exported_work.dart';

abstract class ExportHistoryStorage {
  Future<List<ExportedWork>> load();
  Future<void> save(List<ExportedWork> items);
}

class JsonExportHistoryStorage implements ExportHistoryStorage {
  JsonExportHistoryStorage({this.dirProvider});

  static const String fileName = 'exports.json';
  final Future<Directory> Function()? dirProvider;

  Future<Directory> _dir() async =>
      dirProvider != null ? await dirProvider!() : await FileCacheManager.dataDir;

  @override
  Future<List<ExportedWork>> load() async {
    try {
      final dir = await _dir();
      final raw = await FileCacheManager.readJsonList(fileName, dir: dir);
      return raw.map(ExportedWork.tryFromJson).whereType<ExportedWork>().toList();
    } catch (_) {
      return const [];
    }
  }

  @override
  Future<void> save(List<ExportedWork> items) async {
    final dir = await _dir();
    await FileCacheManager.writeJsonList(
      fileName,
      items.map((w) => w.toJson()).toList(),
      dir: dir,
    );
  }
}

final exportHistoryStorageProvider = Provider<ExportHistoryStorage>(
  (ref) => JsonExportHistoryStorage(),
);
