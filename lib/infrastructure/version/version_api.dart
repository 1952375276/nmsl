/// 客户端版本校验与下载安装基础设施
///
/// 后台地址与超时统一在 `lib/core/config/app_config.dart` 的 [AppConfig] 中配置。
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/config/app_config.dart';

/// 服务器当前生效版本信息
class RemoteVersion {
  const RemoteVersion({
    required this.available,
    required this.platform,
    this.versionName,
    this.buildNumber,
    this.releaseNote,
    this.fileSize,
    this.downloadUrl,
  });

  final bool available;
  final String platform;
  final String? versionName;
  final String? buildNumber;
  final String? releaseNote;
  final int? fileSize;
  final String? downloadUrl;

  /// 与本机版本严格比对：版本号 + 构建号都一致才算最新
  bool matches(String localVersion, String localBuildNumber) {
    return available &&
        versionName == localVersion &&
        buildNumber == localBuildNumber;
  }

  factory RemoteVersion.fromJson(Map<String, dynamic> json) {
    return RemoteVersion(
      available: json['available'] == true,
      platform: (json['platform'] as String?) ?? '',
      versionName: json['versionName'] as String?,
      buildNumber: json['buildNumber'] as String?,
      releaseNote: json['releaseNote'] as String?,
      fileSize: json['fileSize'] is num ? (json['fileSize'] as num).toInt() : null,
      downloadUrl: json['downloadUrl'] as String?,
    );
  }
}

/// 版本校验或下载过程中的网络异常
class VersionNetworkException implements Exception {
  const VersionNetworkException(this.message);

  final String message;

  @override
  String toString() => message;
}

abstract class VersionApi {
  Future<RemoteVersion> fetchVersion(String platform);

  /// 流式下载安装包，返回保存后的本地文件；[onProgress] 回调（已下载字节 / 总字节，总字节未知时为 -1）
  Future<File> downloadPackage(
    String downloadUrl, {
    required void Function(int received, int total) onProgress,
    required void Function() onCancel,
  });
}

class HttpVersionApi implements VersionApi {
  HttpVersionApi({
    String? baseUrl,
    this.timeout = AppConfig.licenseApiTimeout,
    this.httpClient,
    Future<String> Function()? cacheDirProvider,
  })  : baseUrl = _normalizeBase(baseUrl ?? AppConfig.licenseApiBaseUrl),
        _cacheDirProvider = cacheDirProvider ?? _defaultCacheDir;

  final String baseUrl;
  final Duration timeout;
  final HttpClient? httpClient;
  final Future<String> Function() _cacheDirProvider;

  static String _normalizeBase(String value) {
    var normalized = value.trim();
    while (normalized.endsWith('/')) {
      normalized = normalized.substring(0, normalized.length - 1);
    }
    return normalized;
  }

  static Future<String> _defaultCacheDir() async {
    final dir = await getTemporaryDirectory();
    return dir.path;
  }

  String resolveUrl(String pathOrUrl) {
    if (pathOrUrl.startsWith('http://') || pathOrUrl.startsWith('https://')) {
      return pathOrUrl;
    }
    final path = pathOrUrl.startsWith('/') ? pathOrUrl : '/$pathOrUrl';
    return '$baseUrl$path';
  }

  @override
  Future<RemoteVersion> fetchVersion(String platform) async {
    final client = httpClient ?? HttpClient();
    final ownsClient = httpClient == null;
    try {
      final uri = Uri.parse(
        '$baseUrl/admin/api/public/version?platform=${Uri.encodeQueryComponent(platform)}',
      );
      final request = await client.getUrl(uri).timeout(timeout);
      final response = await request.close().timeout(timeout);
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode != 200) {
        throw VersionNetworkException('版本校验失败（${response.statusCode}）');
      }
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        throw const VersionNetworkException('版本校验返回格式错误');
      }
      return RemoteVersion.fromJson(decoded);
    } on SocketException {
      throw const VersionNetworkException('无法连接版本服务器');
    } on TimeoutException {
      throw const VersionNetworkException('版本校验超时');
    } on FormatException {
      throw const VersionNetworkException('版本校验返回格式错误');
    } finally {
      if (ownsClient) client.close(force: true);
    }
  }

  @override
  Future<File> downloadPackage(
    String downloadUrl, {
    required void Function(int received, int total) onProgress,
    required void Function() onCancel,
  }) async {
    final client = httpClient ?? HttpClient();
    final ownsClient = httpClient == null;
    final cacheDir = await _cacheDirProvider();
    final target = File('$cacheDir${Platform.pathSeparator}audioclipper-update.apk');
    try {
      if (target.existsSync()) target.deleteSync();
      final request = await client.getUrl(Uri.parse(resolveUrl(downloadUrl))).timeout(timeout);
      final response = await request.close().timeout(timeout);
      if (response.statusCode != 200) {
        throw VersionNetworkException('下载安装包失败（${response.statusCode}）');
      }
      final total = response.contentLength;
      var received = 0;
      onProgress(0, total);
      final sink = target.openWrite();
      try {
        await for (final chunk in response) {
          onCancel();
          sink.add(chunk);
          received += chunk.length;
          onProgress(received, total);
          await sink.flush();
        }
      } finally {
        await sink.close();
      }
      if (received == 0 || (total > 0 && received != total)) {
        throw const VersionNetworkException('安装包下载不完整，请重新下载');
      }
      return target;
    } on SocketException {
      _safeDelete(target);
      throw const VersionNetworkException('无法连接下载服务器');
    } on TimeoutException {
      _safeDelete(target);
      throw const VersionNetworkException('下载超时，请检查网络后重试');
    } catch (e) {
      _safeDelete(target);
      if (e is VersionNetworkException) rethrow;
      throw VersionNetworkException('下载失败：$e');
    } finally {
      if (ownsClient) client.close(force: true);
    }
  }

  void _safeDelete(File file) {
    try {
      if (file.existsSync()) file.deleteSync();
    } catch (_) {}
  }
}

/// 读取本机应用版本号与构建号
abstract class AppVersionReader {
  Future<({String version, String buildNumber})> read();
}

class PackageInfoVersionReader implements AppVersionReader {
  @override
  Future<({String version, String buildNumber})> read() async {
    final info = await PackageInfo.fromPlatform();
    return (version: info.version, buildNumber: info.buildNumber);
  }
}

/// 拉起系统安装 APK（Android）；iOS 不支持自安装
abstract class AppInstaller {
  bool get isSupported;

  /// 返回 true 表示已成功拉起安装；false 表示需先开启「安装未知应用」权限后重试
  Future<bool> installApk(String path);
}

class MethodChannelAppInstaller implements AppInstaller {
  MethodChannelAppInstaller({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('audioclipper/app_update');

  final MethodChannel _channel;

  @override
  bool get isSupported => Platform.isAndroid;

  @override
  Future<bool> installApk(String path) async {
    if (!isSupported) return false;
    final result = await _channel.invokeMethod<bool>('installApk', {'path': path});
    return result == true;
  }
}
