import 'dart:async';

import 'package:audioclipper/domain/models/license_record.dart';
import 'package:audioclipper/features/license/license_provider.dart';
import 'package:audioclipper/infrastructure/license/license_api.dart';
import 'package:audioclipper/infrastructure/license/license_storage.dart';
import 'package:audioclipper/infrastructure/license/license_wiper.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemStorage implements LicenseStorage {
  LicenseRecord? record;
  int saveCount = 0;

  @override
  Future<LicenseRecord?> load() async => record;

  @override
  Future<void> save(LicenseRecord value) async {
    record = value;
    saveCount++;
  }
}

class _FakeApi implements LicenseApi {
  int checkCalls = 0;
  int activateCalls = 0;
  String? lastActivateCode;
  String? lastDeviceId;
  String? lastPlatform;
  String? lastModel;
  String? lastCheckCode;
  LicenseApiResult? checkResult;
  LicenseApiResult? activateResult;
  Object? checkError;
  Object? activateError;
  Completer<LicenseApiResult>? checkCompleter;

  @override
  Future<LicenseApiResult> activate({
    required String code,
    required String deviceId,
    required String devicePlatform,
    required String deviceModel,
  }) async {
    activateCalls++;
    lastActivateCode = code;
    lastDeviceId = deviceId;
    lastPlatform = devicePlatform;
    lastModel = deviceModel;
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
    lastCheckCode = code;
    if (checkError != null) throw checkError!;
    if (checkCompleter != null) return checkCompleter!.future;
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

class _Harness {
  _Harness({LicenseRecord? storedRecord})
      : storage = _MemStorage()..record = storedRecord;

  final _MemStorage storage;
  final _FakeApi api = _FakeApi();
  final _FakeWiper wiper = _FakeWiper();
  late final ProviderContainer container = ProviderContainer(
    overrides: [
      licenseStorageProvider.overrideWithValue(storage),
      licenseApiProvider.overrideWithValue(api),
      licenseWiperProvider.overrideWithValue(wiper),
      licenseDeviceDescriptorProvider.overrideWithValue(
        const LicenseDeviceDescriptor(platform: 'android', model: 'Test Phone'),
      ),
    ],
  );

  LicenseNotifier get notifier => container.read(licenseProvider.notifier);
  LicenseState get state => container.read(licenseProvider);
}

LicenseRecord _record({
  String code = 'AAAA-BBBB-CCCC',
  String status = LicenseRecord.statusActive,
}) =>
    LicenseRecord(
      code: code,
      deviceId: 'dev_existing',
      devicePlatform: 'android',
      deviceModel: 'Test Phone',
      status: status,
    );

void main() {
  group('normalizeLicenseCode', () {
    test('12 位连续字符补回连字符并转大写', () {
      expect(normalizeLicenseCode('abcd efgh jklm'), 'ABCD-EFGH-JKLM');
      expect(normalizeLicenseCode('  ab-cd-ef-gh-jk-lm '), 'ABCD-EFGH-JKLM');
    });

    test('保留原格式并去除首尾空白', () {
      expect(normalizeLicenseCode('  abcd-efgh-jk1m '), 'ABCD-EFGH-JK1M');
      expect(normalizeLicenseCode('短码'), '短码');
    });
  });

  group('LicenseNotifier', () {
    test('首次启动生成并持久化设备标识，进入激活页', () async {
      final h = _Harness();
      addTearDown(h.container.dispose);

      await h.notifier.bootstrap();

      expect(h.state.status, LicenseGateStatus.activate);
      expect(h.storage.record, isNotNull);
      expect(h.storage.record!.code, '');
      expect(h.storage.record!.status, LicenseRecord.statusInactive);
      expect(h.storage.record!.deviceId, startsWith('dev_'));
      expect(h.storage.record!.deviceId.length, greaterThan(12));
      expect(h.storage.record!.devicePlatform, 'android');
      expect(h.api.checkCalls, 0);
    });

    test('激活成功进入主界面并保存激活码', () async {
      final h = _Harness();
      addTearDown(h.container.dispose);

      await h.notifier.bootstrap();
      await h.notifier.activate('abcd efgh jklm');

      expect(h.api.activateCalls, 1);
      expect(h.api.lastActivateCode, 'ABCD-EFGH-JKLM');
      expect(h.api.lastDeviceId, h.storage.record!.deviceId);
      expect(h.api.lastPlatform, 'android');
      expect(h.api.lastModel, 'Test Phone');
      expect(h.state.status, LicenseGateStatus.active);
      expect(h.storage.record!.code, 'ABCD-EFGH-JKLM');
      expect(h.storage.record!.status, LicenseRecord.statusActive);
    });

    test('激活码为空时提示且不请求接口', () async {
      final h = _Harness();
      addTearDown(h.container.dispose);

      await h.notifier.bootstrap();
      await h.notifier.activate('   ');

      expect(h.api.activateCalls, 0);
      expect(h.state.status, LicenseGateStatus.activate);
      expect(h.state.notice, '请输入激活码');
    });

    test('激活被拒绝或锁定展示服务端提示', () async {
      final h = _Harness();
      addTearDown(h.container.dispose);
      await h.notifier.bootstrap();

      h.api.activateResult = const LicenseApiResult(
        status: 'ERROR',
        message: '该激活码已绑定其他设备，不能重复使用；如需换机请联系管理员解绑',
      );
      await h.notifier.activate('AAAA-BBBB-CCCC');
      expect(h.state.status, LicenseGateStatus.activate);
      expect(h.state.notice, contains('已绑定其他设备'));
      expect(h.storage.record!.code, '');

      h.api.activateResult = const LicenseApiResult(
        status: 'LOCKED',
        message: '授权已被锁定，暂时无法使用，请联系管理员',
      );
      await h.notifier.activate('AAAA-BBBB-CCCC');
      expect(h.state.status, LicenseGateStatus.locked);
      expect(h.storage.record!.status, LicenseRecord.statusLocked);
      expect(h.storage.record!.code, 'AAAA-BBBB-CCCC');
    });

    test('激活时网络异常保留激活页并提示', () async {
      final h = _Harness();
      addTearDown(h.container.dispose);
      await h.notifier.bootstrap();

      h.api.activateError =
          const LicenseNetworkException('无法连接授权服务器，请检查网络后重试');
      await h.notifier.activate('AAAA-BBBB-CCCC');

      expect(h.state.status, LicenseGateStatus.activate);
      expect(h.state.notice, '无法连接授权服务器，请检查网络后重试');
      expect(h.state.submitting, isFalse);
    });

    test('已有激活记录时启动强制联网校验，返回 ACTIVE 进入主界面', () async {
      final h = _Harness(storedRecord: _record());
      addTearDown(h.container.dispose);

      await h.notifier.bootstrap();

      expect(h.api.checkCalls, 1);
      expect(h.api.lastCheckCode, 'AAAA-BBBB-CCCC');
      expect(h.state.status, LicenseGateStatus.active);
    });

    test('校验返回 LOCKED 显示锁定页，管理员恢复启用后重新校验恢复', () async {
      final h = _Harness(storedRecord: _record());
      addTearDown(h.container.dispose);
      h.api.checkResult = const LicenseApiResult(
        status: 'LOCKED',
        message: '授权已被锁定，暂时无法使用，请联系管理员',
      );

      await h.notifier.bootstrap();
      expect(h.state.status, LicenseGateStatus.locked);
      expect(h.state.message, contains('锁定'));
      expect(h.storage.record!.status, LicenseRecord.statusLocked);

      h.api.checkResult = null;
      await h.notifier.recheck();
      expect(h.state.status, LicenseGateStatus.active);
      expect(h.storage.record!.status, LicenseRecord.statusActive);
    });

    test('校验返回 BLACKLISTED 时清除本机数据并写拉黑墓碑', () async {
      final h = _Harness(storedRecord: _record());
      addTearDown(h.container.dispose);
      h.api.checkResult = const LicenseApiResult(
        status: 'BLACKLISTED',
        message: '该授权已被加入拉黑，应用已停用',
      );

      await h.notifier.bootstrap();

      expect(h.state.status, LicenseGateStatus.deleted);
      expect(h.state.message, contains('拉黑'));
      expect(h.storage.record!.status, LicenseRecord.statusBlacklisted);
      expect(h.wiper.wipeCalls, 2);
    });

    test('更换授权码成功保存新码与到期时间，失败保留原授权', () async {
      final h = _Harness(storedRecord: _record());
      addTearDown(h.container.dispose);
      await h.notifier.bootstrap();
      expect(h.state.status, LicenseGateStatus.active);

      h.api.activateResult = const LicenseApiResult(
        status: 'ERROR',
        message: '该激活码已绑定其他设备，不能重复使用；如需换机请联系管理员解绑',
      );
      final error = await h.notifier.changeCode('NEW1-NEW2-NEW3');
      expect(error, contains('已绑定其他设备'));
      expect(h.state.status, LicenseGateStatus.active);
      expect(h.state.record!.code, 'AAAA-BBBB-CCCC');

      h.api.activateResult = const LicenseApiResult(
        status: 'ACTIVE',
        message: '激活成功',
        code: 'NEW1-NEW2-NEW3',
        expiresAt: '2027-01-01T06:41:04Z',
      );
      final ok = await h.notifier.changeCode('new1 new2 new3');
      expect(ok, isNull);
      expect(h.api.lastActivateCode, 'NEW1-NEW2-NEW3');
      expect(h.state.status, LicenseGateStatus.active);
      expect(h.state.record!.code, 'NEW1-NEW2-NEW3');
      expect(h.state.record!.expiresAt, '2027-01-01T06:41:04Z');
      expect(h.storage.record!.code, 'NEW1-NEW2-NEW3');
      expect(h.storage.record!.expiresAt, '2027-01-01T06:41:04Z');
    });

    test('已激活状态重新校验遇到网络异常时进入无法验证授权', () async {
      final h = _Harness(storedRecord: _record());
      addTearDown(h.container.dispose);
      await h.notifier.bootstrap();
      expect(h.state.status, LicenseGateStatus.active);

      h.api.checkError =
          const LicenseNetworkException('无法连接授权服务器，请检查网络后重试');
      await h.notifier.recheck();

      expect(h.state.status, LicenseGateStatus.error);
      expect(h.state.message, '无法连接授权服务器，请检查网络后重试');
    });

    test('旧版 DELETED 状态仍按拉黑处理', () async {
      final h = _Harness(storedRecord: _record());
      addTearDown(h.container.dispose);
      h.api.checkResult = const LicenseApiResult(
        status: 'DELETED',
        message: '该授权已被删除，应用已停用',
      );

      await h.notifier.bootstrap();

      expect(h.state.status, LicenseGateStatus.deleted);
      expect(h.storage.record!.status, LicenseRecord.statusBlacklisted);
      expect(h.wiper.wipeCalls, 2);
    });

    test('拉黑墓碑重启仍联网校验，服务端仍拉黑时保持停用且不重复清数据', () async {
      final h = _Harness(
        storedRecord: _record(status: LicenseRecord.statusBlacklisted),
      );
      addTearDown(h.container.dispose);
      h.api.checkResult = const LicenseApiResult(
        status: 'BLACKLISTED',
        message: '该授权已被拉黑，应用已停用',
      );

      await h.notifier.bootstrap();

      expect(h.state.status, LicenseGateStatus.deleted);
      expect(h.api.checkCalls, 1);
      expect(h.wiper.wipeCalls, 0);
    });

    test('拉黑墓碑重启校验返回 ACTIVE 时恢复进入主界面', () async {
      final h = _Harness(
        storedRecord: _record(status: LicenseRecord.statusBlacklisted),
      );
      addTearDown(h.container.dispose);

      await h.notifier.bootstrap();

      expect(h.state.status, LicenseGateStatus.active);
      expect(h.api.checkCalls, 1);
      expect(h.wiper.wipeCalls, 0);
      expect(h.storage.record!.status, LicenseRecord.statusActive);
    });

    test('停用页重新校验，管理员恢复启用后恢复为有效授权', () async {
      final h = _Harness(
        storedRecord: _record(status: LicenseRecord.statusBlacklisted),
      );
      addTearDown(h.container.dispose);
      h.api.checkResult = const LicenseApiResult(
        status: 'BLACKLISTED',
        message: '该授权已被拉黑，应用已停用',
      );
      await h.notifier.bootstrap();
      expect(h.state.status, LicenseGateStatus.deleted);

      h.api.checkResult = null;
      await h.notifier.recheck();

      expect(h.state.status, LicenseGateStatus.active);
      expect(h.api.checkCalls, 2);
      expect(h.wiper.wipeCalls, 0);
      expect(h.storage.record!.status, LicenseRecord.statusActive);
    });

    test('校验网络异常显示无法验证，重试成功后进入主界面', () async {
      final h = _Harness(storedRecord: _record());
      addTearDown(h.container.dispose);
      h.api.checkError =
          const LicenseNetworkException('无法连接授权服务器，请检查网络后重试');

      await h.notifier.bootstrap();
      expect(h.state.status, LicenseGateStatus.error);
      expect(h.state.message, '无法连接授权服务器，请检查网络后重试');

      h.api.checkError = null;
      await h.notifier.recheck();
      expect(h.state.status, LicenseGateStatus.active);
    });

    test('静默校验期间保持主界面，不切换到校验中状态', () async {
      final h = _Harness(storedRecord: _record());
      addTearDown(h.container.dispose);
      await h.notifier.bootstrap();
      expect(h.state.status, LicenseGateStatus.active);

      final completer = Completer<LicenseApiResult>();
      h.api.checkCompleter = completer;
      final pending = h.notifier.recheck(silent: true);
      await Future<void>.delayed(Duration.zero);

      expect(h.state.status, LicenseGateStatus.active);
      expect(h.state.submitting, isTrue);

      completer.complete(
        const LicenseApiResult(status: 'ACTIVE', message: '授权有效'),
      );
      await pending;
      expect(h.state.status, LicenseGateStatus.active);
      expect(h.state.submitting, isFalse);
    });

    test('静默校验即使不切校验中页，失败仍进入无法验证授权页', () async {
      final h = _Harness(storedRecord: _record());
      addTearDown(h.container.dispose);
      await h.notifier.bootstrap();

      h.api.checkError =
          const LicenseNetworkException('无法连接授权服务器，请检查网络后重试');
      await h.notifier.recheck(silent: true);

      expect(h.state.status, LicenseGateStatus.error);
      expect(h.state.message, '无法连接授权服务器，请检查网络后重试');
      expect(h.state.submitting, isFalse);
    });

    test('校验返回 EXPIRED 显示过期页且不清数据，续期后重新校验恢复', () async {
      final h = _Harness(storedRecord: _record());
      addTearDown(h.container.dispose);
      h.api.checkResult = const LicenseApiResult(
        status: 'EXPIRED',
        message: '授权已过期，请联系管理员续期',
      );

      await h.notifier.bootstrap();
      expect(h.state.status, LicenseGateStatus.expired);
      expect(h.state.message, contains('已过期'));
      expect(h.storage.record!.status, LicenseRecord.statusExpired);
      expect(h.wiper.wipeCalls, 0);

      h.api.checkResult = null;
      await h.notifier.recheck();
      expect(h.state.status, LicenseGateStatus.active);
      expect(h.storage.record!.status, LicenseRecord.statusActive);
    });

    test('服务端返回 ERROR 时不放行', () async {
      final h = _Harness(storedRecord: _record());
      addTearDown(h.container.dispose);
      h.api.checkResult = const LicenseApiResult(
        status: 'ERROR',
        message: '授权不存在或已失效，请联系管理员',
      );

      await h.notifier.bootstrap();

      expect(h.state.status, LicenseGateStatus.error);
      expect(h.state.message, contains('授权不存在'));
    });
  });
}
