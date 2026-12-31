/// 授权记录本地存储（应用私有数据目录 `audioclipper/license.json`）
///
/// 保留设备标识与激活码；后台删除授权后写入 `status=DELETED` 墓碑，
/// 其它本地数据被清空时该文件单独保留。
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/file_cache_manager.dart';
import '../../domain/models/license_record.dart';

abstract class LicenseStorage {
  Future<LicenseRecord?> load();
  Future<void> save(LicenseRecord record);
}

class JsonLicenseStorage implements LicenseStorage {
  JsonLicenseStorage({this.dirProvider});

  static const String fileName = 'license.json';
  final Future<Directory> Function()? dirProvider;

  Future<Directory> _dir() async =>
      dirProvider != null ? await dirProvider!() : await FileCacheManager.dataDir;

  @override
  Future<LicenseRecord?> load() async {
    try {
      final raw = await FileCacheManager.readJsonObject(
        fileName,
        dir: await _dir(),
      );
      return LicenseRecord.tryFromJson(raw);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> save(LicenseRecord record) async {
    await FileCacheManager.writeJsonObject(
      fileName,
      record.toJson(),
      dir: await _dir(),
    );
  }
}

final licenseStorageProvider = Provider<LicenseStorage>(
  (ref) => JsonLicenseStorage(),
);
