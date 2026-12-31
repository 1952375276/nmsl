/// 设备存储空间查询服务（F-15 导出前磁盘空间校验）
///
/// 通过原生通道 `audioclipper/device_storage` 的 `getFreeDiskSpace` 查询可用字节数：
/// Android 使用 StatFs，iOS 使用 FileManager attributesOfFileSystem。
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

abstract class DeviceStorageService {
  /// 返回当前可用于导出文件的剩余字节数；查询失败时返回 null（不阻塞主流程）
  Future<int?> freeBytes();
}

class MethodChannelDeviceStorageService implements DeviceStorageService {
  static const MethodChannel _channel =
      MethodChannel('audioclipper/device_storage');

  @override
  Future<int?> freeBytes() async {
    try {
      final bytes = await _channel.invokeMethod<int>('getFreeDiskSpace');
      return bytes;
    } catch (_) {
      return null;
    }
  }
}

final deviceStorageServiceProvider = Provider<DeviceStorageService>(
  (ref) => MethodChannelDeviceStorageService(),
);
