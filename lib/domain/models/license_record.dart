/// 授权记录模型（本地 `license.json` 持久化与状态机使用）
///
/// 纯 Dart，可 JSON 序列化；`status` 取值为
/// `INACTIVE`（未激活）/ `ACTIVE` / `LOCKED` / `EXPIRED` / `BLACKLISTED`（拉黑墓碑）。
library;

const Object _licenseRecordUnset = Object();

class LicenseRecord {
  const LicenseRecord({
    required this.code,
    required this.deviceId,
    required this.devicePlatform,
    required this.deviceModel,
    required this.status,
    this.expiresAt,
  });

  static const String statusInactive = 'INACTIVE';
  static const String statusActive = 'ACTIVE';
  static const String statusLocked = 'LOCKED';
  static const String statusExpired = 'EXPIRED';
  static const String statusBlacklisted = 'BLACKLISTED';

  /// 旧版本状态值，兼容本地历史墓碑与旧接口返回
  static const String statusDeleted = 'DELETED';

  static const Set<String> _knownStatuses = {
    statusInactive,
    statusActive,
    statusLocked,
    statusExpired,
    statusBlacklisted,
    statusDeleted,
  };

  final String code;
  final String deviceId;
  final String devicePlatform;
  final String deviceModel;
  final String status;

  /// 到期时间（ISO 字符串，如 `2027-01-01T06:41:04Z`）；null 表示永久有效或未激活
  final String? expiresAt;

  bool get hasCode => code.isNotEmpty;

  /// 拉黑（含旧版 DELETED 状态）：本机数据已清空，进入停用页
  bool get isBlacklisted =>
      status == statusBlacklisted || status == statusDeleted;

  LicenseRecord copyWith({
    String? code,
    String? deviceId,
    String? devicePlatform,
    String? deviceModel,
    String? status,
    Object? expiresAt = _licenseRecordUnset,
  }) =>
      LicenseRecord(
        code: code ?? this.code,
        deviceId: deviceId ?? this.deviceId,
        devicePlatform: devicePlatform ?? this.devicePlatform,
        deviceModel: deviceModel ?? this.deviceModel,
        status: status ?? this.status,
        expiresAt: identical(expiresAt, _licenseRecordUnset)
            ? this.expiresAt
            : expiresAt as String?,
      );

  Map<String, dynamic> toJson() => {
        'code': code,
        'deviceId': deviceId,
        'devicePlatform': devicePlatform,
        'deviceModel': deviceModel,
        'status': status,
        'expiresAt': expiresAt,
      };

  static LicenseRecord? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final code = raw['code'];
    final deviceId = raw['deviceId'];
    final devicePlatform = raw['devicePlatform'];
    final deviceModel = raw['deviceModel'];
    final status = raw['status'];
    final expiresAt = raw['expiresAt'];
    if (code is! String || deviceId is! String) return null;
    if (status is! String || !_knownStatuses.contains(status)) return null;
    return LicenseRecord(
      code: code,
      deviceId: deviceId,
      devicePlatform: devicePlatform is String ? devicePlatform : '',
      deviceModel: deviceModel is String ? deviceModel : '',
      status: status,
      expiresAt: expiresAt is String ? expiresAt : null,
    );
  }
}

/// 规范化用户输入的激活码：去空格、转大写；若为 12 位连续字符则补回 `XXXX-XXXX-XXXX`
String normalizeLicenseCode(String raw) {
  final cleaned = raw.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
  if (cleaned.length == 12) {
    return '${cleaned.substring(0, 4)}-${cleaned.substring(4, 8)}-'
        '${cleaned.substring(8)}';
  }
  return raw.trim().toUpperCase();
}
