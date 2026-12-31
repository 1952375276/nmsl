/// 授权门禁状态机（Riverpod）
///
/// 负责：设备标识生成与持久化、启动 / 回前台 / 定时联网校验、
/// 激活流程、ACTIVE / LOCKED / DELETED / 网络异常状态切换、
/// 删除授权时触发本机数据清除。
library;

import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../domain/models/license_record.dart';
import '../../infrastructure/license/license_api.dart';
import '../../infrastructure/license/license_storage.dart';
import '../../infrastructure/license/license_wiper.dart';
import '../editor/editor_provider.dart';
import '../export/export_history_provider.dart';
import '../library/audio_library_provider.dart';
import '../splice/splice_provider.dart';

enum LicenseGateStatus {
  /// 正在联网校验
  checking,

  /// 未激活，需要输入激活码
  activate,

  /// 授权有效，可进入主界面
  active,

  /// 授权被后台锁定
  locked,

  /// 授权已过期（管理员续期后重新校验可恢复）
  expired,

  /// 授权被后台删除（已清数据 / 停用页）
  deleted,

  /// 网络异常或服务端异常，无法验证授权
  error,
}

class LicenseState {
  const LicenseState({
    required this.status,
    this.record,
    this.message,
    this.notice,
    this.submitting = false,
  });

  final LicenseGateStatus status;
  final LicenseRecord? record;

  /// 锁定 / 停用 / 无法验证的说明文字
  final String? message;

  /// 激活页错误提示
  final String? notice;

  /// 正在提交激活请求
  final bool submitting;

  LicenseState copyWith({
    LicenseGateStatus? status,
    LicenseRecord? record,
    Object? message = _unset,
    Object? notice = _unset,
    bool? submitting,
  }) =>
      LicenseState(
        status: status ?? this.status,
        record: record ?? this.record,
        message: identical(message, _unset) ? this.message : message as String?,
        notice: identical(notice, _unset) ? this.notice : notice as String?,
        submitting: submitting ?? this.submitting,
      );
}

const Object _unset = Object();

/// 设备平台与型号描述（用于上报后台展示）
class LicenseDeviceDescriptor {
  const LicenseDeviceDescriptor({required this.platform, required this.model});

  final String platform;
  final String model;
}

LicenseDeviceDescriptor _resolveDeviceDescriptor() {
  final platform = switch (defaultTargetPlatform) {
    TargetPlatform.android => 'android',
    TargetPlatform.iOS => 'ios',
    _ => 'other',
  };
  var model = '$platform ${Platform.operatingSystemVersion}'.trim();
  if (model.length > 120) model = model.substring(0, 120);
  return LicenseDeviceDescriptor(platform: platform, model: model);
}

/// 随机生成设备安装实例标识（首次运行生成后持久化在 license.json）
String generateLicenseDeviceId() {
  final random = Random.secure();
  final bytes = List<int>.generate(12, (_) => random.nextInt(256));
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return 'dev_$hex';
}

final licenseApiProvider = Provider<LicenseApi>((ref) => HttpLicenseApi());

final licenseDeviceDescriptorProvider = Provider<LicenseDeviceDescriptor>(
  (ref) => _resolveDeviceDescriptor(),
);

final licenseProvider = NotifierProvider<LicenseNotifier, LicenseState>(
  LicenseNotifier.new,
);

class LicenseNotifier extends Notifier<LicenseState> {
  static const Duration recheckInterval = AppConfig.licenseRecheckInterval;

  Timer? _timer;
  bool _busy = false;

  @override
  LicenseState build() {
    ref.onDispose(() {
      _timer?.cancel();
      _timer = null;
    });
    return const LicenseState(status: LicenseGateStatus.checking);
  }

  LicenseApi get _api => ref.read(licenseApiProvider);
  LicenseStorage get _storage => ref.read(licenseStorageProvider);
  LicenseWiper get _wiper => ref.read(licenseWiperProvider);

  Future<LicenseRecord> _ensureRecord() async {
    final existing = state.record ?? await _storage.load();
    final descriptor = ref.read(licenseDeviceDescriptorProvider);
    if (existing != null && existing.deviceId.isNotEmpty) {
      if (existing.devicePlatform != descriptor.platform ||
          existing.deviceModel != descriptor.model) {
        final updated = existing.copyWith(
          devicePlatform: descriptor.platform,
          deviceModel: descriptor.model,
        );
        await _storage.save(updated);
        return updated;
      }
      return existing;
    }
    final created = LicenseRecord(
      code: '',
      deviceId: generateLicenseDeviceId(),
      devicePlatform: descriptor.platform,
      deviceModel: descriptor.model,
      status: LicenseRecord.statusInactive,
    );
    await _storage.save(created);
    return created;
  }

  /// 启动入口：读取本地记录，无记录进入激活页；有记录强制联网校验
  Future<void> bootstrap() async {
    if (_busy) return;
    _busy = true;
    try {
      final record = await _ensureRecord();
      if (!record.hasCode) {
        _stopTimer();
        state = LicenseState(
          status: LicenseGateStatus.activate,
          record: record,
        );
        return;
      }
      // 拉黑墓碑也仍联网校验：管理员在后台恢复启用后可直接重新进入主界面
      await _verify(record);
    } catch (_) {
      _stopTimer();
      state = LicenseState(
        status: LicenseGateStatus.error,
        record: state.record,
        message: '授权初始化失败，请检查网络后重试',
      );
    } finally {
      _busy = false;
    }
  }

  /// 重新向服务器校验当前授权（回前台 / 定时 / 手动重试共用）
  /// [silent] 为 true 时不切到「正在验证」页，等结果直接生效
  Future<void> recheck({bool silent = false}) async {
    if (_busy) return;
    final record = state.record;
    if (record == null || !record.hasCode) {
      await bootstrap();
      return;
    }
    _busy = true;
    if (!silent) {
      state = state.copyWith(
        status: LicenseGateStatus.checking,
        message: null,
        notice: null,
        submitting: false,
      );
    } else {
      state = state.copyWith(submitting: true, notice: null);
    }
    try {
      await _verify(record);
    } finally {
      _busy = false;
    }
  }

  /// 提交激活码进行激活
  Future<void> activate(String rawCode) async {
    if (_busy) return;
    final code = normalizeLicenseCode(rawCode);
    if (code.isEmpty) {
      state = state.copyWith(notice: '请输入激活码');
      return;
    }
    _busy = true;
    try {
      final record = await _ensureRecord();
      state = LicenseState(
        status: LicenseGateStatus.activate,
        record: record,
        submitting: true,
      );
      final result = await _api.activate(
        code: code,
        deviceId: record.deviceId,
        devicePlatform: record.devicePlatform,
        deviceModel: record.deviceModel,
      );
      await _applyResult(result, record, code: code, fromActivate: true);
    } on LicenseNetworkException catch (e) {
      state = LicenseState(
        status: LicenseGateStatus.activate,
        record: state.record,
        notice: e.message,
      );
    } catch (_) {
      state = LicenseState(
        status: LicenseGateStatus.activate,
        record: state.record,
        notice: '激活失败，请稍后重试',
      );
    } finally {
      _busy = false;
    }
  }


  /// 在「授权码」Tab 更换当前授权码：成功返回 null，失败返回错误提示（不改变当前授权）
  Future<String?> changeCode(String rawCode) async {
    final code = normalizeLicenseCode(rawCode);
    if (code.isEmpty) return '请输入激活码';
    if (_busy) return '正在校验，请稍候重试';
    _busy = true;
    try {
      final record = await _ensureRecord();
      final result = await _api.activate(
        code: code,
        deviceId: record.deviceId,
        devicePlatform: record.devicePlatform,
        deviceModel: record.deviceModel,
      );
      final effectiveCode =
          (result.code != null && result.code!.isNotEmpty) ? result.code! : code;
      // 更换授权码失败时不改动当前门禁状态，只把服务端错误返回给弹框
      final error = await _applyResult(
        result,
        record,
        code: effectiveCode,
        fromActivate: false,
        mutateStateOnError: false,
      );
      return error == null || error.isEmpty ? null : error;
    } on LicenseNetworkException catch (e) {
      return e.message;
    } catch (_) {
      return '更换失败，请稍后重试';
    } finally {
      _busy = false;
    }
  }

  Future<void> _verify(LicenseRecord record) async {
    try {
      final result = await _api.check(
        code: record.code,
        deviceId: record.deviceId,
        devicePlatform: record.devicePlatform,
      );
      await _applyResult(result, record, code: record.code, fromActivate: false);
    } on LicenseNetworkException catch (e) {
      _stopTimer();
      state = LicenseState(
        status: LicenseGateStatus.error,
        record: record,
        message: e.message,
      );
    } catch (_) {
      _stopTimer();
      state = LicenseState(
        status: LicenseGateStatus.error,
        record: record,
        message: '无法验证授权，请检查网络后重试',
      );
    }
  }

  /// 统一处理服务端返回的授权状态：更新本地记录、定时器与门禁状态。
  ///
  /// 返回 null 表示已按返回状态处理；返回非空字符串表示服务端返回 ERROR。
  /// [mutateStateOnError] 为 false 时 ERROR 不改动当前门禁状态（更换授权码弹框场景），
  /// [fromActivate] 为 true 时 ERROR 回到激活页并展示提示，否则进入无法验证授权页。
  Future<String?> _applyResult(
    LicenseApiResult result,
    LicenseRecord record, {
    required String code,
    required bool fromActivate,
    bool mutateStateOnError = true,
  }) async {
    final effectiveCode =
        (result.code != null && result.code!.isNotEmpty) ? result.code! : code;
    final status = result.status;
    if (status == LicenseRecord.statusActive) {
      final updated = record.copyWith(
        code: effectiveCode,
        status: LicenseRecord.statusActive,
        expiresAt: result.expiresAt,
      );
      await _storage.save(updated);
      _startTimer();
      state = LicenseState(
        status: LicenseGateStatus.active,
        record: updated,
      );
      return null;
    }
    if (status == LicenseRecord.statusLocked) {
      final updated = record.copyWith(
        code: effectiveCode,
        status: LicenseRecord.statusLocked,
        expiresAt: result.expiresAt,
      );
      await _storage.save(updated);
      _stopTimer();
      state = LicenseState(
        status: LicenseGateStatus.locked,
        record: updated,
        message: result.message.isEmpty
            ? '授权已被锁定，暂时无法使用，请联系管理员'
            : result.message,
      );
      return null;
    }
    if (status == LicenseRecord.statusExpired) {
      final updated = record.copyWith(
        code: effectiveCode,
        status: LicenseRecord.statusExpired,
        expiresAt: result.expiresAt,
      );
      await _storage.save(updated);
      _stopTimer();
      state = LicenseState(
        status: LicenseGateStatus.expired,
        record: updated,
        message: result.message.isEmpty ? '授权已过期，请联系管理员续期' : result.message,
      );
      return null;
    }
    if (status == LicenseRecord.statusBlacklisted ||
        status == LicenseRecord.statusDeleted) {
      // 拉黑 / 已删除的激活码统一按拉黑处理：写墓碑、清空本机数据、进入停用页
      final alreadyTombstoned =
          record.status == LicenseRecord.statusBlacklisted ||
          record.status == LicenseRecord.statusDeleted;
      final updated = record.copyWith(
        code: effectiveCode,
        status: LicenseRecord.statusBlacklisted,
        expiresAt: result.expiresAt,
      );
      await _storage.save(updated);
      _stopTimer();
      // 已写入墓碑（本地数据此前已清空）时不重复清理，避免每次启动都重写文件
      if (!alreadyTombstoned) {
        await _wipeAndReset();
      }
      state = LicenseState(
        status: LicenseGateStatus.deleted,
        record: updated,
        message: result.message.isEmpty ? '该授权已被拉黑，应用已停用' : result.message,
      );
      return null;
    }
    // 服务端返回 ERROR
    final message = result.message.isEmpty ? '请求失败，请稍后重试' : result.message;
    if (!mutateStateOnError) return message;
    if (fromActivate) {
      state = LicenseState(
        status: LicenseGateStatus.activate,
        record: record,
        notice: message,
      );
    } else {
      _stopTimer();
      state = LicenseState(
        status: LicenseGateStatus.error,
        record: record,
        message: message,
      );
    }
    return message;
  }

  Future<void> _wipeSafely() async {
    try {
      await _wiper.wipeData();
    } catch (_) {
      // 清理失败时仍进入停用页，不允许继续使用
    }
  }

  /// 拉黑 / 删除授权后重置本地数据相关的 Riverpod 状态，
  /// 避免内存旧数据在文件清理后被再次写回（例如导出记录、操作台与音频库）。
  void _resetAppDataState() {
    ref.invalidate(audioLibraryProvider);
    ref.invalidate(spliceProvider);
    ref.invalidate(editorProvider);
    ref.invalidate(exportHistoryProvider);
  }

  /// 清空本机文件 + 清空内存 Provider 状态 + 二次清理，彻底清除用户本地数据
  Future<void> _wipeAndReset() async {
    await _wipeSafely();
    _resetAppDataState();
    await Future<void>.delayed(const Duration(milliseconds: 60));
    await _wipeSafely();
    _resetAppDataState();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(recheckInterval, (_) {
      if (state.status == LicenseGateStatus.active) {
        unawaited(recheck(silent: true));
      }
    });
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }
}
