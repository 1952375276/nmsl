/// 授权服务器 HTTP 客户端（激活 / 校验）
///
/// 后台地址与超时统一在 `lib/core/config/app_config.dart` 的 [AppConfig] 中配置。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../core/config/app_config.dart';

class LicenseApiResult {
  const LicenseApiResult({
    required this.status,
    required this.message,
    this.code,
    this.deviceId,
    this.devicePlatform,
    this.deviceModel,
    this.remark,
    this.expiresAt,
  });

  /// `ACTIVE` / `LOCKED` / `EXPIRED` / `BLACKLISTED` / `ERROR`
  final String status;
  final String message;
  final String? code;
  final String? deviceId;
  final String? devicePlatform;
  final String? deviceModel;
  final String? remark;

  /// 到期时间（ISO 字符串）；null 表示永久有效或未激活
  final String? expiresAt;
}

/// 网络异常 / 超时 / 服务端返回非法内容；调用方统一展示「无法验证授权」
class LicenseNetworkException implements Exception {
  const LicenseNetworkException(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract class LicenseApi {
  Future<LicenseApiResult> activate({
    required String code,
    required String deviceId,
    required String devicePlatform,
    required String deviceModel,
  });

  Future<LicenseApiResult> check({
    required String code,
    required String deviceId,
    required String devicePlatform,
  });
}

class HttpLicenseApi implements LicenseApi {
  HttpLicenseApi({
    String? baseUrl,
    this.timeout = AppConfig.licenseApiTimeout,
  }) : baseUrl = _normalizeBase(baseUrl ?? AppConfig.licenseApiBaseUrl);

  final String baseUrl;
  final Duration timeout;

  static String _normalizeBase(String raw) {
    var value = raw.trim();
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  @override
  Future<LicenseApiResult> activate({
    required String code,
    required String deviceId,
    required String devicePlatform,
    required String deviceModel,
  }) =>
      _post('/api/license/activate', {
        'code': code,
        'deviceId': deviceId,
        'devicePlatform': devicePlatform,
        'deviceModel': deviceModel,
      });

  @override
  Future<LicenseApiResult> check({
    required String code,
    required String deviceId,
    required String devicePlatform,
  }) =>
      _post('/api/license/check', {
        'code': code,
        'deviceId': deviceId,
        'devicePlatform': devicePlatform,
      });

  Future<LicenseApiResult> _post(
    String path,
    Map<String, dynamic> body,
  ) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final uri = Uri.parse('$baseUrl$path');
      final request = await client.postUrl(uri).timeout(timeout);
      request.headers.contentType = ContentType.json;
      request.add(utf8.encode(jsonEncode(body)));
      final response = await request.close().timeout(timeout);
      final text = await response.transform(utf8.decoder).join().timeout(timeout);
      Map<String, dynamic>? map;
      try {
        final decoded = jsonDecode(text);
        if (decoded is Map) map = Map<String, dynamic>.from(decoded);
      } catch (_) {
        map = null;
      }
      if (map == null) {
        throw LicenseNetworkException(
          '授权服务器返回异常（HTTP ${response.statusCode}）',
        );
      }
      final status =
          (map['status']?.toString() ?? 'ERROR').trim().toUpperCase();
      final message = map['message']?.toString() ?? '';
      return LicenseApiResult(
        status: status,
        message: message,
        code: map['code']?.toString(),
        deviceId: map['deviceId']?.toString(),
        devicePlatform: map['devicePlatform']?.toString(),
        deviceModel: map['deviceModel']?.toString(),
        remark: map['remark']?.toString(),
        expiresAt: map['expiresAt']?.toString(),
      );
    } on LicenseNetworkException {
      rethrow;
    } on TimeoutException {
      throw const LicenseNetworkException('连接授权服务器超时，请检查网络后重试');
    } on SocketException {
      throw const LicenseNetworkException('无法连接授权服务器，请检查网络后重试');
    } on HandshakeException {
      throw const LicenseNetworkException('授权服务器安全连接失败，请检查网络后重试');
    } on HttpException {
      throw const LicenseNetworkException('无法连接授权服务器，请检查网络后重试');
    } catch (_) {
      throw const LicenseNetworkException('无法验证授权，请检查网络后重试');
    } finally {
      client.close(force: true);
    }
  }
}
