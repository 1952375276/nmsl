/// 导出进度/完成系统通知的原生通道抽象（Android 前台服务通知、iOS 本地完成通知）
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 导出通知服务 Provider，测试可 override 为 [NoopExportNotificationService]

abstract class ExportNotificationController {
  Future<bool> requestPermission();
  Future<void> start(String title);
  Future<void> update(int progress, String title);
  Future<void> complete({
    required String title,
    required String body,
    required bool failed,
  });
}

class MethodChannelExportNotificationService
    implements ExportNotificationController {
  static const MethodChannel _channel =
      MethodChannel('audioclipper/export_notification');

  @override
  Future<bool> requestPermission() async {
    try {
      final result = await _channel.invokeMethod<bool>('requestPermission');
      return result ?? false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<void> start(String title) async {
    try {
      await _channel.invokeMethod<void>('start', {'name': title});
    } catch (_) {
      // 通知失败不应中断导出
    }
  }

  @override
  Future<void> update(int progress, String title) async {
    try {
      await _channel.invokeMethod<void>('update', {
        'progress': progress.clamp(0, 100),
        'name': title,
      });
    } catch (_) {
      // 通知失败不应中断导出
    }
  }

  @override
  Future<void> complete({
    required String title,
    required String body,
    required bool failed,
  }) async {
    try {
      await _channel.invokeMethod<void>('complete', {
        'title': title,
        'body': body,
        'failed': failed,
      });
    } catch (_) {
      // 通知失败不应影响导出结果页展示
    }
  }
}

class NoopExportNotificationService implements ExportNotificationController {
  const NoopExportNotificationService();

  @override
  Future<bool> requestPermission() async => false;

  @override
  Future<void> start(String title) async {}

  @override
  Future<void> update(int progress, String title) async {}

  @override
  Future<void> complete({
    required String title,
    required String body,
    required bool failed,
  }) async {}
}

final exportNotificationControllerProvider =
    Provider<ExportNotificationController>(
  (ref) => MethodChannelExportNotificationService(),
);
