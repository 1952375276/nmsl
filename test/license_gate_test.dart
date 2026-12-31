import 'package:audioclipper/app/theme.dart';
import 'package:audioclipper/domain/models/license_record.dart';
import 'package:audioclipper/features/license/license_gate.dart';
import 'package:audioclipper/features/license/license_provider.dart';
import 'package:audioclipper/infrastructure/license/license_api.dart';
import 'package:audioclipper/infrastructure/license/license_storage.dart';
import 'package:audioclipper/infrastructure/license/license_uninstaller.dart';
import 'package:audioclipper/infrastructure/license/license_wiper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _MemStorage implements LicenseStorage {
  _MemStorage([this.record]);

  LicenseRecord? record;

  @override
  Future<LicenseRecord?> load() async => record;

  @override
  Future<void> save(LicenseRecord value) async {
    record = value;
  }
}

class _FakeApi implements LicenseApi {
  int checkCalls = 0;
  int activateCalls = 0;
  String? lastActivateCode;
  LicenseApiResult? checkResult;
  LicenseApiResult? activateResult;
  Object? checkError;
  Object? activateError;

  @override
  Future<LicenseApiResult> activate({
    required String code,
    required String deviceId,
    required String devicePlatform,
    required String deviceModel,
  }) async {
    activateCalls++;
    lastActivateCode = code;
    if (activateError != null) throw activateError!;
    return activateResult ??
        LicenseApiResult(status: 'ACTIVE', message: '激活成功', code: code);
  }

  @override
  Future<LicenseApiResult> check({
    required String code,
    required String deviceId,
    required String devicePlatform,
  }) async {
    checkCalls++;
    if (checkError != null) throw checkError!;
    return checkResult ??
        LicenseApiResult(status: 'ACTIVE', message: '授权有效', code: code);
  }
}

class _FakeWiper implements LicenseWiper {
  int wipeCalls = 0;

  @override
  Future<void> wipeData() async {
    wipeCalls++;
  }
}

class _FakeUninstaller implements LicenseUninstaller {
  _FakeUninstaller({required this.isSupported});

  @override
  final bool isSupported;
  int calls = 0;

  @override
  Future<bool> requestUninstall() async {
    calls++;
    return true;
  }
}

LicenseRecord _activeRecord() => const LicenseRecord(
      code: 'AAAA-BBBB-CCCC',
      deviceId: 'dev_test',
      devicePlatform: 'android',
      deviceModel: 'Test Phone',
      status: LicenseRecord.statusActive,
    );

Widget _buildApp({
  required _MemStorage storage,
  required _FakeApi api,
  required _FakeWiper wiper,
  LicenseUninstaller? uninstaller,
}) {
  final container = ProviderContainer(
    overrides: [
      licenseStorageProvider.overrideWithValue(storage),
      licenseApiProvider.overrideWithValue(api),
      licenseWiperProvider.overrideWithValue(wiper),
      licenseDeviceDescriptorProvider.overrideWithValue(
        const LicenseDeviceDescriptor(platform: 'android', model: 'Test Phone'),
      ),
      if (uninstaller != null)
        licenseUninstallerProvider.overrideWithValue(uninstaller),
    ],
  );
  addTearDown(container.dispose);
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      theme: AppTheme.light(),
      builder: (context, child) => LicenseGate(child: child),
      home: const Scaffold(body: Center(child: Text('主界面'))),
    ),
  );
}

Future<void> _pumpBootstrap(WidgetTester tester, Widget app) async {
  await tester.pumpWidget(app);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 150));
  await tester.pump(const Duration(milliseconds: 150));
}

void main() {
  testWidgets('无本地记录时显示激活页，输入激活码后进入主界面', (tester) async {
    final storage = _MemStorage();
    final api = _FakeApi();
    final wiper = _FakeWiper();

    await _pumpBootstrap(
      tester,
      _buildApp(storage: storage, api: api, wiper: wiper),
    );

    expect(find.byKey(const ValueKey('license_activate_view')), findsOneWidget);
    expect(find.text('激活应用'), findsOneWidget);
    expect(find.text('主界面'), findsNothing);

    await tester.enterText(
      find.byKey(const ValueKey('license_code_input')),
      'abcd efgh jklm',
    );
    await tester.tap(find.byKey(const ValueKey('license_activate_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(api.activateCalls, 1);
    expect(api.lastActivateCode, 'ABCD-EFGH-JKLM');
    expect(storage.record!.status, LicenseRecord.statusActive);
    expect(find.text('主界面'), findsOneWidget);
  });

  testWidgets('激活失败时停留在激活页并展示错误提示', (tester) async {
    final storage = _MemStorage();
    final api = _FakeApi()
      ..activateResult = const LicenseApiResult(
        status: 'ERROR',
        message: '该激活码已绑定其他设备，不能重复使用；如需换机请联系管理员解绑',
      );
    final wiper = _FakeWiper();

    await _pumpBootstrap(
      tester,
      _buildApp(storage: storage, api: api, wiper: wiper),
    );

    await tester.enterText(
      find.byKey(const ValueKey('license_code_input')),
      'AAAA-BBBB-CCCC',
    );
    await tester.tap(find.byKey(const ValueKey('license_activate_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(find.byKey(const ValueKey('license_activate_view')), findsOneWidget);
    expect(find.byKey(const ValueKey('license_notice')), findsOneWidget);
    expect(find.textContaining('已绑定其他设备'), findsOneWidget);
    expect(find.text('主界面'), findsNothing);
  });

  testWidgets('锁定页展示提示，管理员恢复后点击重新校验进入主界面', (tester) async {
    final storage = _MemStorage(_activeRecord());
    final api = _FakeApi()
      ..checkResult = const LicenseApiResult(
        status: 'LOCKED',
        message: '授权已被锁定，暂时无法使用，请联系管理员',
      );
    final wiper = _FakeWiper();

    await _pumpBootstrap(
      tester,
      _buildApp(storage: storage, api: api, wiper: wiper),
    );

    expect(find.byKey(const ValueKey('license_locked_view')), findsOneWidget);
    expect(find.text('应用已被锁定'), findsOneWidget);
    expect(find.text('主界面'), findsNothing);

    api.checkResult = null;
    await tester.tap(find.byKey(const ValueKey('license_recheck_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(find.text('主界面'), findsOneWidget);
  });

  testWidgets('删除授权时清空数据并显示停用页，Android 显示卸载按钮', (tester) async {
    final storage = _MemStorage(_activeRecord());
    final api = _FakeApi()
      ..checkResult = const LicenseApiResult(
        status: 'BLACKLISTED',
        message: '该授权已被加入拉黑，应用已停用',
      );
    final wiper = _FakeWiper();
    final uninstaller = _FakeUninstaller(isSupported: true);

    await _pumpBootstrap(
      tester,
      _buildApp(
        storage: storage,
        api: api,
        wiper: wiper,
        uninstaller: uninstaller,
      ),
    );

    expect(find.byKey(const ValueKey('license_deleted_view')), findsOneWidget);
    expect(find.text('应用已停用'), findsOneWidget);
    expect(wiper.wipeCalls, 2);
    expect(storage.record!.status, LicenseRecord.statusBlacklisted);
    expect(find.text('主界面'), findsNothing);
    expect(
      find.byKey(const ValueKey('license_deleted_change_button')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('license_uninstall_button')));
    await tester.pump();
    expect(uninstaller.calls, 1);
  });

  testWidgets('删除授权后 iOS 显示手动删除提示而不是卸载按钮', (tester) async {
    final storage = _MemStorage(_activeRecord());
    final api = _FakeApi()
      ..checkResult = const LicenseApiResult(
        status: 'BLACKLISTED',
        message: '该授权已被加入拉黑，应用已停用',
      );
    final wiper = _FakeWiper();
    final uninstaller = _FakeUninstaller(isSupported: false);

    await _pumpBootstrap(
      tester,
      _buildApp(
        storage: storage,
        api: api,
        wiper: wiper,
        uninstaller: uninstaller,
      ),
    );

    expect(find.byKey(const ValueKey('license_deleted_view')), findsOneWidget);
    expect(find.byKey(const ValueKey('license_ios_uninstall_tip')), findsOneWidget);
    expect(find.byKey(const ValueKey('license_uninstall_button')), findsNothing);
  });

  testWidgets('删除墓碑启动仍联网校验，服务端仍拉黑时保持停用且不重复清数据', (tester) async {
    final storage = _MemStorage(
      const LicenseRecord(
        code: 'AAAA-BBBB-CCCC',
        deviceId: 'dev_test',
        devicePlatform: 'android',
        deviceModel: 'Test Phone',
        status: LicenseRecord.statusBlacklisted,
      ),
    );
    final api = _FakeApi()
      ..checkResult = const LicenseApiResult(
        status: 'BLACKLISTED',
        message: '该授权已被拉黑，应用已停用',
      );
    final wiper = _FakeWiper();
    final uninstaller = _FakeUninstaller(isSupported: true);

    await _pumpBootstrap(
      tester,
      _buildApp(
        storage: storage,
        api: api,
        wiper: wiper,
        uninstaller: uninstaller,
      ),
    );

    expect(find.byKey(const ValueKey('license_deleted_view')), findsOneWidget);
    expect(api.checkCalls, 1);
    expect(wiper.wipeCalls, 0);
  });

  testWidgets('停用页点击重新校验，管理员恢复启用后进入主界面', (tester) async {
    final storage = _MemStorage(
      const LicenseRecord(
        code: 'AAAA-BBBB-CCCC',
        deviceId: 'dev_test',
        devicePlatform: 'android',
        deviceModel: 'Test Phone',
        status: LicenseRecord.statusBlacklisted,
      ),
    );
    final api = _FakeApi()
      ..checkResult = const LicenseApiResult(
        status: 'BLACKLISTED',
        message: '该授权已被拉黑，应用已停用',
      );
    final wiper = _FakeWiper();
    final uninstaller = _FakeUninstaller(isSupported: true);

    await _pumpBootstrap(
      tester,
      _buildApp(
        storage: storage,
        api: api,
        wiper: wiper,
        uninstaller: uninstaller,
      ),
    );
    expect(find.byKey(const ValueKey('license_deleted_view')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('license_deleted_recheck_button')),
      findsOneWidget,
    );

    api.checkResult = null;
    await tester.tap(
      find.byKey(const ValueKey('license_deleted_recheck_button')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(find.text('主界面'), findsOneWidget);
    expect(storage.record!.status, LicenseRecord.statusActive);
  });

  testWidgets('锁定页可更换授权码进入主界面', (tester) async {
    final storage = _MemStorage(_activeRecord());
    final api = _FakeApi()
      ..checkResult = const LicenseApiResult(
        status: 'LOCKED',
        message: '授权已被锁定，暂时无法使用，请联系管理员',
      );
    final wiper = _FakeWiper();

    await _pumpBootstrap(
      tester,
      _buildApp(storage: storage, api: api, wiper: wiper),
    );
    expect(find.byKey(const ValueKey('license_locked_view')), findsOneWidget);

    api.activateResult = const LicenseApiResult(
      status: 'ACTIVE',
      message: '激活成功',
      code: 'NEW1-NEW2-NEW3',
      expiresAt: '2027-03-04T05:06:07Z',
    );
    await tester.tap(
      find.byKey(const ValueKey('license_locked_change_button')),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('license_change_input')),
      'new1 new2 new3',
    );
    await tester.tap(find.byKey(const ValueKey('license_change_confirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(api.lastActivateCode, 'NEW1-NEW2-NEW3');
    expect(storage.record!.code, 'NEW1-NEW2-NEW3');
    expect(storage.record!.status, LicenseRecord.statusActive);
    expect(find.text('主界面'), findsOneWidget);
  });

  testWidgets('过期页展示提示且不清数据，续期后点击重新校验进入主界面', (tester) async {
    final storage = _MemStorage(_activeRecord());
    final api = _FakeApi()
      ..checkResult = const LicenseApiResult(
        status: 'EXPIRED',
        message: '授权已过期，请联系管理员续期',
      );
    final wiper = _FakeWiper();

    await _pumpBootstrap(
      tester,
      _buildApp(storage: storage, api: api, wiper: wiper),
    );

    expect(find.byKey(const ValueKey('license_expired_view')), findsOneWidget);
    expect(find.text('授权已过期'), findsOneWidget);
    expect(wiper.wipeCalls, 0);
    expect(find.text('主界面'), findsNothing);
    expect(
      find.byKey(const ValueKey('license_expired_change_button')),
      findsOneWidget,
    );

    api.checkResult = null;
    await tester.tap(
      find.byKey(const ValueKey('license_expired_recheck_button')),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(find.text('主界面'), findsOneWidget);
  });

  testWidgets('网络异常显示无法验证授权，点击重试成功后进入主界面', (tester) async {
    final storage = _MemStorage(_activeRecord());
    final api = _FakeApi()
      ..checkError = const LicenseNetworkException('无法连接授权服务器，请检查网络后重试');
    final wiper = _FakeWiper();

    await _pumpBootstrap(
      tester,
      _buildApp(storage: storage, api: api, wiper: wiper),
    );

    expect(find.byKey(const ValueKey('license_error_view')), findsOneWidget);
    expect(find.text('无法验证授权'), findsOneWidget);
    expect(find.text('主界面'), findsNothing);
    expect(
      find.byKey(const ValueKey('license_error_change_button')),
      findsOneWidget,
    );

    api.checkError = null;
    await tester.tap(find.byKey(const ValueKey('license_retry_button')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(find.text('主界面'), findsOneWidget);
  });
}
