import 'dart:io';

import 'package:audioclipper/app/theme.dart';
import 'package:audioclipper/features/version/version_gate.dart';
import 'package:audioclipper/features/version/version_provider.dart';
import 'package:audioclipper/infrastructure/version/version_api.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _FakeVersionApi implements VersionApi {
  _FakeVersionApi({this.remote, this.error, this.failDownload = false});

  RemoteVersion? remote;
  Object? error;
  bool failDownload;
  int downloadCalls = 0;
  String? lastDownloadUrl;

  @override
  Future<RemoteVersion> fetchVersion(String platform) async {
    if (error != null) throw error!;
    return remote ??
        const RemoteVersion(available: false, platform: 'android');
  }

  @override
  Future<File> downloadPackage(
    String downloadUrl, {
    required void Function(int received, int total) onProgress,
    required void Function() onCancel,
  }) async {
    downloadCalls++;
    lastDownloadUrl = downloadUrl;
    if (failDownload) throw const VersionNetworkException('下载失败');
    onProgress(50, 100);
    onProgress(100, 100);
    return File('fake-update.apk');
  }
}

class _FakeReader implements AppVersionReader {
  _FakeReader(this.version, this.buildNumber);

  final String version;
  final String buildNumber;

  @override
  Future<({String version, String buildNumber})> read() async =>
      (version: version, buildNumber: buildNumber);
}

class _FakeInstaller implements AppInstaller {
  _FakeInstaller({required this.isSupported, this.result = true});

  @override
  final bool isSupported;
  final bool result;
  String? lastPath;

  @override
  Future<bool> installApk(String path) async {
    lastPath = path;
    return result;
  }
}

Widget _buildApp({
  required _FakeVersionApi api,
  required _FakeReader reader,
  required _FakeInstaller installer,
  required void Function() onExit,
  bool attachGate = true,
}) {
  final container = ProviderContainer(
    overrides: [
      versionApiProvider.overrideWithValue(api),
      appVersionReaderProvider.overrideWithValue(reader),
      appInstallerProvider.overrideWithValue(installer),
      appExiterProvider.overrideWithValue(onExit),
    ],
  );
  addTearDown(container.dispose);
  Widget child = const Center(child: Text('主界面'));
  if (attachGate) {
    child = VersionGate(child: child);
  }
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(theme: AppTheme.light(), home: child),
  );
}

RemoteVersion _remote({
  String version = '1.0.1',
  String build = '2',
  bool available = true,
}) =>
    RemoteVersion(
      available: available,
      platform: 'android',
      versionName: version,
      buildNumber: build,
      releaseNote: '修复已知问题',
      downloadUrl: '/admin/api/public/download/android',
    );

void main() {
  test('RemoteVersion 严格比对版本号与构建号', () {
    expect(_remote().matches('1.0.1', '2'), isTrue);
    expect(_remote().matches('1.0.1', '3'), isFalse);
    expect(_remote().matches('1.0.2', '2'), isFalse);
    expect(_remote(available: false).matches('1.0.1', '2'), isFalse);
  });

  test('VersionNotifier 版本一致放行、不一致强制更新、网络异常放行', () async {
    final api = _FakeVersionApi(remote: _remote());
    final matching = ProviderContainer(overrides: [
      versionApiProvider.overrideWithValue(api),
      appVersionReaderProvider.overrideWithValue(_FakeReader('1.0.1', '2')),
    ]);
    addTearDown(matching.dispose);
    await matching.read(versionProvider.notifier).bootstrap();
    expect(matching.read(versionProvider).status, VersionGateStatus.upToDate);

    final outdated = ProviderContainer(overrides: [
      versionApiProvider.overrideWithValue(api),
      appVersionReaderProvider.overrideWithValue(_FakeReader('1.0.0', '1')),
    ]);
    addTearDown(outdated.dispose);
    await outdated.read(versionProvider.notifier).bootstrap();
    expect(outdated.read(versionProvider).status, VersionGateStatus.outdated);

    final offline = ProviderContainer(overrides: [
      versionApiProvider
          .overrideWithValue(_FakeVersionApi(error: const VersionNetworkException('超时'))),
      appVersionReaderProvider.overrideWithValue(_FakeReader('1.0.0', '1')),
    ]);
    addTearDown(offline.dispose);
    await offline.read(versionProvider.notifier).bootstrap();
    expect(offline.read(versionProvider).status, VersionGateStatus.skipped);
  });

  testWidgets('版本一致时直接进入主界面，不显示更新提示', (tester) async {
    await tester.pumpWidget(_buildApp(
      api: _FakeVersionApi(remote: _remote()),
      reader: _FakeReader('1.0.1', '2'),
      installer: _FakeInstaller(isSupported: true),
      onExit: () {},
    ));
    await tester.pumpAndSettle();
    expect(find.text('主界面'), findsOneWidget);
    expect(find.text('发现新版本'), findsNothing);
  });

  testWidgets('版本不一致时显示下载/退出，点击下载后拉起安装', (tester) async {
    final api = _FakeVersionApi(remote: _remote());
    final installer = _FakeInstaller(isSupported: true);
    var exited = false;
    await tester.pumpWidget(_buildApp(
      api: api,
      reader: _FakeReader('1.0.0', '1'),
      installer: installer,
      onExit: () => exited = true,
    ));
    await tester.pumpAndSettle();
    expect(find.text('发现新版本'), findsOneWidget);
    expect(find.textContaining('更新说明：修复已知问题'), findsOneWidget);
    expect(find.byKey(const ValueKey('version_update_download_button')), findsOneWidget);
    expect(find.byKey(const ValueKey('version_update_exit_button')), findsOneWidget);
    expect(find.text('主界面'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('version_update_download_button')));
    await tester.pumpAndSettle();
    expect(api.downloadCalls, 1);
    expect(api.lastDownloadUrl, '/admin/api/public/download/android');
    expect(installer.lastPath, 'fake-update.apk');
    expect(exited, isFalse);
  });

  testWidgets('版本不一致时点击退出调用退出回调', (tester) async {
    var exited = false;
    await tester.pumpWidget(_buildApp(
      api: _FakeVersionApi(remote: _remote()),
      reader: _FakeReader('1.0.0', '1'),
      installer: _FakeInstaller(isSupported: true),
      onExit: () => exited = true,
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('version_update_exit_button')));
    await tester.pumpAndSettle();
    expect(exited, isTrue);
  });

  testWidgets('iOS 不支持自安装时不调用下载安装，仅提示前往更新', (tester) async {
    final api = _FakeVersionApi(remote: _remote());
    final installer = _FakeInstaller(isSupported: false);
    await tester.pumpWidget(_buildApp(
      api: api,
      reader: _FakeReader('1.0.0', '1'),
      installer: installer,
      onExit: () {},
    ));
    await tester.pumpAndSettle();
    expect(find.text('前往更新'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('version_update_download_button')));
    await tester.pumpAndSettle();
    expect(api.downloadCalls, 0);
    expect(find.textContaining('iOS 不支持在应用内直接安装'), findsOneWidget);
  });

  testWidgets('Android 未授予安装未知应用权限时提示开启后重新安装', (tester) async {
    final api = _FakeVersionApi(remote: _remote());
    final installer = _FakeInstaller(isSupported: true, result: false);
    await tester.pumpWidget(_buildApp(
      api: api,
      reader: _FakeReader('1.0.0', '1'),
      installer: installer,
      onExit: () {},
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('version_update_download_button')));
    await tester.pumpAndSettle();
    expect(find.textContaining('安装未知应用'), findsOneWidget);
    expect(find.text('重新安装'), findsOneWidget);
  });

  testWidgets('下载失败时展示错误提示且不拉起安装', (tester) async {
    final api = _FakeVersionApi(remote: _remote(), failDownload: true);
    final installer = _FakeInstaller(isSupported: true);
    await tester.pumpWidget(_buildApp(
      api: api,
      reader: _FakeReader('1.0.0', '1'),
      installer: installer,
      onExit: () {},
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('version_update_download_button')));
    await tester.pumpAndSettle();
    expect(find.text('下载失败'), findsOneWidget);
    expect(installer.lastPath, isNull);
  });
}
