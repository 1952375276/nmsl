/// 导出中断标记持久化：应用被系统杀掉后，下次打开导出页提示上次未完成的导出
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/file_cache_manager.dart';

class InterruptedExportInfo {
  const InterruptedExportInfo({
    required this.name,
    required this.progress,
    required this.startedAtMs,
  });

  final String name;
  final double progress;
  final int startedAtMs;

  Map<String, dynamic> toJson() => {
        'name': name,
        'progress': progress,
        'startedAtMs': startedAtMs,
      };

  static InterruptedExportInfo? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final name = raw['name'];
    final progress = raw['progress'];
    final startedAtMs = raw['startedAtMs'];
    if (name is! String || progress is! num || startedAtMs is! num) return null;
    return InterruptedExportInfo(
      name: name,
      progress: progress.toDouble().clamp(0.0, 1.0),
      startedAtMs: startedAtMs.toInt(),
    );
  }
}

class ExportProgressStorage {
  Future<File> get _file async =>
      File('${(await FileCacheManager.dataDir).path}/export_progress.json');

  Future<InterruptedExportInfo?> load() async {
    try {
      final file = await _file;
      if (!file.existsSync()) return null;
      return InterruptedExportInfo.tryFromJson(
        jsonDecode(await file.readAsString()),
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> save(InterruptedExportInfo info) async {
    try {
      final file = await _file;
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode(info.toJson()));
    } catch (_) {
      // 标记写入失败不应阻塞导出
    }
  }

  Future<void> clear() async {
    try {
      final file = await _file;
      if (file.existsSync()) await file.delete();
    } catch (_) {
      // 忽略清理失败
    }
  }
}

final exportProgressStorageProvider = Provider<ExportProgressStorage>(
  (ref) => ExportProgressStorage(),
);
