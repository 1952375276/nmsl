/// 卸载能力通道（`audioclipper/license` 的 `uninstallApp`）
///
/// Android：优先打开系统卸载确认页（package installer），失败时兜底跳转系统「应用详情」页；
/// iOS：系统不允许 App 自行卸载或跳转卸载页，仅提示用户长按主屏幕图标删除。
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

abstract class LicenseUninstaller {
  /// 当前平台是否支持从 App 内发起卸载（仅 Android）
  bool get isSupported;

  /// 打开系统卸载确认页；返回是否成功唤起
  Future<bool> requestUninstall();
}

class MethodChannelLicenseUninstaller implements LicenseUninstaller {
  static const MethodChannel _channel =
      MethodChannel('audioclipper/license');

  @override
  bool get isSupported => defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<bool> requestUninstall() async {
    if (!isSupported) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('uninstallApp');
      return ok ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}

final licenseUninstallerProvider = Provider<LicenseUninstaller>(
  (ref) => MethodChannelLicenseUninstaller(),
);
