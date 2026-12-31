import 'package:audioclipper/app/theme.dart';
import 'package:audioclipper/domain/models/license_record.dart';
import 'package:audioclipper/features/license/license_info_page.dart';
import 'package:audioclipper/features/license/license_provider.dart';
import 'package:audioclipper/infrastructure/license/license_api.dart';
import 'package:audioclipper/infrastructure/license/license_storage.dart';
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
  final List<String> activatedCodes = [];
  LicenseApiResult? activateResult;
  LicenseApiResult? checkResult;
  Object? activateError;

  @override
  Future<LicenseApiResult> activate({
    required String code,
    required String deviceId,
    required String devicePlatform,
    required String deviceModel,
  }) async {
    activatedCodes.add(code);
    if (activateError != null) throw activateError!;
    return activateResult ??
        LicenseApiResult(status: 'ACTIVE', message: '激活成功', code: code);
  }

  @override
  Future<LicenseApiResult> check({
    required String code,
    required String deviceId,
    required String devicePlatform,
  }) async =>
      checkResult ??
      LicenseApiResult(status: 'ACTIVE', message: '授权有效', code: code);
}

class _FakeWiper implements LicenseWiper {
  int wipeCalls = 0;

  @override
  Future<void> wipeData() async {
    wipeCalls++;
  }
}

Future<ProviderContainer> _readyContainer({
  required _MemStorage storage,
  required _FakeApi api,
  _FakeWiper? wiper,
}) async {
  final container = ProviderContainer(
    overrides: [
      licenseStorageProvider.overrideWithValue(storage),
      licenseApiProvider.overrideWithValue(api),
      licenseWiperProvider.overrideWithValue(wiper ?? _FakeWiper()),
      licenseDeviceDescriptorProvider.overrideWithValue(
        const LicenseDeviceDescriptor(platform: 'android', model: 'Test Phone'),
      ),
    ],
  );
  addTearDown(container.dispose);
  await container.read(licenseProvider.notifier).bootstrap();
  return container;
}

Widget _wrap(ProviderContainer container) => UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const LicenseInfoPage(),
      ),
    );

void main() {
  test('formatLicenseExpiry 格式化到期时间与永久有效', () {
    expect(formatLicenseExpiry(null), '永久有效');
    expect(formatLicenseExpiry(''), '永久有效');
    final local = DateTime(2027, 1, 1, 14, 30);
    expect(
      formatLicenseExpiry(local.toUtc().toIso8601String()),
      '2027-01-01 14:30',
    );
  });

  testWidgets('授权码页展示当前授权码与到期时间', (tester) async {
    final storage = _MemStorage(
      const LicenseRecord(
        code: 'AAAA-BBBB-CCCC',
        deviceId: 'dev_test',
        devicePlatform: 'android',
        deviceModel: 'Test Phone',
        status: LicenseRecord.statusActive,
        expiresAt: '2027-01-01T06:41:04Z',
      ),
    );
    final api = _FakeApi()
      ..checkResult = const LicenseApiResult(
        status: 'ACTIVE',
        message: '授权有效',
        code: 'AAAA-BBBB-CCCC',
        expiresAt: '2027-01-01T06:41:04Z',
      );
    final container = await _readyContainer(storage: storage, api: api);

    await tester.pumpWidget(_wrap(container));
    await tester.pump();

    expect(find.text('当前授权码'), findsOneWidget);
    expect(find.text('AAAA-BBBB-CCCC'), findsOneWidget);
    expect(find.text('到期时间'), findsOneWidget);
    expect(
      find.text(formatLicenseExpiry('2027-01-01T06:41:04Z')),
      findsOneWidget,
    );

    // 永久有效时展示「永久有效」
    final permanentStorage = _MemStorage(
      const LicenseRecord(
        code: 'PERM-AAAA-BBBB',
        deviceId: 'dev_test',
        devicePlatform: 'android',
        deviceModel: 'Test Phone',
        status: LicenseRecord.statusActive,
      ),
    );
    final permanentContainer = await _readyContainer(
      storage: permanentStorage,
      api: _FakeApi(),
    );
    await tester.pumpWidget(_wrap(permanentContainer));
    await tester.pump();
    expect(find.text('PERM-AAAA-BBBB'), findsOneWidget);
    expect(find.text('永久有效'), findsOneWidget);
  });

  testWidgets('更换授权码成功更新当前授权码与到期时间', (tester) async {
    final storage = _MemStorage(
      const LicenseRecord(
        code: 'OLD1-OLD2-OLD3',
        deviceId: 'dev_test',
        devicePlatform: 'android',
        deviceModel: 'Test Phone',
        status: LicenseRecord.statusActive,
      ),
    );
    final api = _FakeApi()
      ..activateResult = const LicenseApiResult(
        status: 'ACTIVE',
        message: '激活成功',
        code: 'NEW1-NEW2-NEW3',
        expiresAt: '2027-02-03T04:05:06Z',
      );
    final container = await _readyContainer(storage: storage, api: api);

    await tester.pumpWidget(_wrap(container));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('license_change_button')));
    await tester.pumpAndSettle();
    expect(find.text('更换授权码'), findsWidgets);

    await tester.enterText(
      find.byKey(const ValueKey('license_change_input')),
      'new1 new2 new3',
    );
    await tester.tap(find.byKey(const ValueKey('license_change_confirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(api.activatedCodes, ['NEW1-NEW2-NEW3']);
    expect(storage.record!.code, 'NEW1-NEW2-NEW3');
    expect(storage.record!.expiresAt, '2027-02-03T04:05:06Z');
    expect(find.text('NEW1-NEW2-NEW3'), findsOneWidget);
    expect(
      find.text(formatLicenseExpiry('2027-02-03T04:05:06Z')),
      findsOneWidget,
    );
  });

  testWidgets('更换授权码失败时在弹框内提示错误并保留原授权码', (tester) async {
    final storage = _MemStorage(
      const LicenseRecord(
        code: 'OLD1-OLD2-OLD3',
        deviceId: 'dev_test',
        devicePlatform: 'android',
        deviceModel: 'Test Phone',
        status: LicenseRecord.statusActive,
      ),
    );
    final api = _FakeApi()
      ..activateResult = const LicenseApiResult(
        status: 'ERROR',
        message: '该激活码已绑定其他设备，不能重复使用；如需换机请联系管理员解绑',
      );
    final container = await _readyContainer(storage: storage, api: api);

    await tester.pumpWidget(_wrap(container));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('license_change_button')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('license_change_input')),
      'AAAA-BBBB-CCCC',
    );
    await tester.tap(find.byKey(const ValueKey('license_change_confirm')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byKey(const ValueKey('license_change_error')), findsOneWidget);
    expect(find.textContaining('已绑定其他设备'), findsOneWidget);
    expect(storage.record!.code, 'OLD1-OLD2-OLD3');
    expect(container.read(licenseProvider).status, LicenseGateStatus.active);
  });
}
