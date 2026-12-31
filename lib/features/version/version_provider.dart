/// 启动版本校验状态机：先于授权门禁执行，版本不一致则强制更新
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../infrastructure/version/version_api.dart';

enum VersionGateStatus {
  /// 校验中（阻塞展示，授权门禁尚未启动）
  checking,

  /// 与服务器生效版本一致，或服务器暂无生效包
  upToDate,

  /// 版本不一致，必须更新后才能使用
  outdated,

  /// 网络异常/超时，放行进入原授权流程，避免断网打不开 App
  skipped,
}

class VersionState {
  const VersionState({required this.status, this.remote});

  final VersionGateStatus status;
  final RemoteVersion? remote;
}

final versionApiProvider = Provider<VersionApi>((_) => HttpVersionApi());
final appVersionReaderProvider = Provider<AppVersionReader>(
  (_) => PackageInfoVersionReader(),
);
final appInstallerProvider = Provider<AppInstaller>(
  (_) => MethodChannelAppInstaller(),
);

/// 退出应用通道（便于测试注入）
final appExiterProvider = Provider<void Function()>((_) => exitApp);

void exitApp() {
  if (Platform.isAndroid || Platform.isIOS) {
    SystemNavigator.pop();
  } else {
    exit(0);
  }
}

final versionProvider = NotifierProvider<VersionNotifier, VersionState>(
  VersionNotifier.new,
);

class VersionNotifier extends Notifier<VersionState> {
  @override
  VersionState build() => const VersionState(status: VersionGateStatus.checking);

  Future<void> bootstrap() async {
    try {
      final local = await ref.read(appVersionReaderProvider).read();
      final remote = await ref.read(versionApiProvider).fetchVersion(
            defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android',
          );
      if (!remote.available || remote.matches(local.version, local.buildNumber)) {
        state = VersionState(status: VersionGateStatus.upToDate, remote: remote);
      } else {
        state = VersionState(status: VersionGateStatus.outdated, remote: remote);
      }
    } catch (_) {
      // 断网/超时不影响进入原授权流程
      state = const VersionState(status: VersionGateStatus.skipped);
    }
  }
}
