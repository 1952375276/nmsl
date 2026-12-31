/// 授权删除后的本机数据清除器
///
/// 后台把激活码状态改为 `DELETED` 时调用：清空导出作品记录与 App 内副本、
/// 已记录的音乐库条目（Android MediaStore）、导入音频副本、操作台缓存与
/// 试听合成缓存、导出目录与临时工作目录；`license.json` 墓碑不在此处删除。
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/file_cache_manager.dart';
import '../export/export_destination_service.dart';
import 'license_storage.dart';

abstract class LicenseWiper {
  Future<void> wipeData();
}

class DefaultLicenseWiper implements LicenseWiper {
  DefaultLicenseWiper({
    this.exportDestination,
    this.dataDirProvider,
    this.exportDirProvider,
    this.workDirProvider,
  });

  final ExportDestinationService? exportDestination;
  final Future<Directory> Function()? dataDirProvider;
  final Future<Directory> Function()? exportDirProvider;
  final Future<Directory> Function()? workDirProvider;

  @override
  Future<void> wipeData() async {
    final dataDir = dataDirProvider != null
        ? await dataDirProvider!()
        : await FileCacheManager.dataDir;
    final exportDir = exportDirProvider != null
        ? await exportDirProvider!()
        : await FileCacheManager.exportDir;
    final workDir = workDirProvider != null
        ? await workDirProvider!()
        : await FileCacheManager.workDir;

    await _wipeExportedWorks(dataDir);
    await _clearAllPlatformExports();

    // 清空数据目录（保留 license.json 墓碑）与导出/临时目录（目录本身一并删除）
    await _deleteDirectoryContent(
      dataDir,
      keepNames: const {JsonLicenseStorage.fileName},
    );
    await _deleteDirectoryTree(exportDir);
    await _deleteDirectoryTree(workDir);
  }

  Future<void> _clearAllPlatformExports() async {
    try {
      await exportDestination?.clearAllLibraryExports();
    } catch (_) {
      // 平台音乐库清理失败不阻塞本地清理
    }
  }

  Future<void> _deleteDirectoryTree(Directory dir) async {
    if (!await dir.exists()) return;
    try {
      await dir.delete(recursive: true);
    } catch (_) {
      await _deleteDirectoryContent(dir);
    }
  }

  /// 按 exports.json 记录删除 App 内导出副本与音乐库条目
  Future<void> _wipeExportedWorks(Directory dataDir) async {
    final records = await FileCacheManager.readJsonList(
      'exports.json',
      dir: dataDir,
    );
    for (final record in records) {
      final appPath = record['appPath'];
      if (appPath is String && appPath.isNotEmpty) {
        try {
          await FileCacheManager.deleteIfExists(appPath);
        } catch (_) {
          // 单个文件删除失败不阻塞整体清理
        }
      }
      final libraryUri = record['libraryUri'];
      if (libraryUri is String && libraryUri.isNotEmpty) {
        try {
          await exportDestination?.deleteFromMusicLibrary(uri: libraryUri);
        } catch (_) {
          // 音乐库条目删除失败不阻塞整体清理
        }
      }
    }
  }

  Future<void> _deleteDirectoryContent(
    Directory dir, {
    Set<String> keepNames = const {},
  }) async {
    if (!await dir.exists()) return;
    try {
      await for (final entity in dir.list(followLinks: false)) {
        final name = entity.path.split(Platform.pathSeparator).last;
        if (keepNames.contains(name)) continue;
        try {
          await entity.delete(recursive: true);
        } catch (_) {
          // 忽略单个条目删除失败，继续清理其余数据
        }
      }
    } catch (_) {
      // 目录不可读时忽略
    }
  }
}

final licenseWiperProvider = Provider<LicenseWiper>(
  (ref) => DefaultLicenseWiper(
    exportDestination: ref.read(exportDestinationServiceProvider),
  ),
);
