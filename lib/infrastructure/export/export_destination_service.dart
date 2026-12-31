/// 系统「另存到」与「音乐库」服务（F-13 / F-15）
///
/// Android 使用 SAF ACTION_CREATE_DOCUMENT 另存到用户选择的位置，
/// 并通过 MediaStore 把导出文件自动写入公开 Music/AudioClipper 目录（无需权限，API 29+）；
/// iOS 使用 UIDocumentPickerViewController(forExporting:) 另存到「文件」App，
/// 导出文件位于应用 Documents，已通过 Info.plist 的 UIFileSharingEnabled 在「文件」App 可见。
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/app_exception.dart';

/// 用户选定或系统保存的目标位置
class ExportDestination {
  const ExportDestination({required this.uri, required this.displayName});

  /// 目标 URI（Android content:// 或 iOS file://），仅用于展示与记录
  final String uri;

  /// 目标显示名（含目录位置），用于 UI 提示
  final String displayName;
}

/// 系统保存能力抽象，便于单元测试注入 Fake
abstract class ExportDestinationService {
  /// 把 [sourcePath] 通过系统保存面板写到用户选定的位置。
  /// 返回 null 代表用户主动取消；不支持的平台抛 [UnsupportedError]。
  Future<ExportDestination?> pickAndSave({
    required String sourcePath,
    required String suggestedName,
    required String mimeType,
  });

  /// 把 [sourcePath] 自动保存到系统公开可读的音乐/文件目录：
  /// Android 写入 MediaStore `Music/AudioClipper/`；iOS 返回「文件」App 中可见路径。
  Future<ExportDestination> saveToMusicLibrary({
    required String sourcePath,
    required String suggestedName,
    required String mimeType,
  });

  /// 打开系统文件管理器 /「文件」App 中导出文件所在目录
  /// [fileUri] 为可选兜底：部分 ROM 无法直达目录时用于打开导出文件本身
  Future<void> openDirectory({
    required String relativeDirectory,
    String? fileUri,
  });

  /// 删除音乐库中的对应条目（Android MediaStore URI；iOS 无独立条目时忽略）
  Future<void> deleteFromMusicLibrary({required String uri});

  /// 清空本 App 导出的全部系统音乐库条目（Android MediaStore Music/AudioClipper）
  Future<void> clearAllLibraryExports();
}

class MethodChannelExportDestinationService implements ExportDestinationService {
  static const MethodChannel _channel =
      MethodChannel('audioclipper/export_destination');

  @override
  Future<ExportDestination?> pickAndSave({
    required String sourcePath,
    required String suggestedName,
    required String mimeType,
  }) async {
    try {
      final result = await _channel.invokeMapMethod<String, Object?>(
        'pickAndSave',
        <String, Object?>{
          'sourcePath': sourcePath,
          'suggestedName': suggestedName,
          'mimeType': mimeType,
        },
      );
      if (result == null) return null;
      return ExportDestination(
        uri: result['uri']?.toString() ?? '',
        displayName: result['name']?.toString() ?? suggestedName,
      );
    } on PlatformException catch (e) {
      throw FileExportException('保存失败：${e.message ?? e.code}');
    }
  }

  @override
  Future<ExportDestination> saveToMusicLibrary({
    required String sourcePath,
    required String suggestedName,
    required String mimeType,
  }) async {
    if (defaultTargetPlatform != TargetPlatform.android) {
      // iOS：应用 Documents 目录已通过 UIFileSharingEnabled 在「文件」App 可见
      return ExportDestination(
        uri: Uri.file(sourcePath).toString(),
        displayName: '「文件」App/AudioClipper/$suggestedName',
      );
    }
    try {
      final result = await _channel.invokeMapMethod<String, Object?>(
        'saveToMusicLibrary',
        <String, Object?>{
          'sourcePath': sourcePath,
          'suggestedName': suggestedName,
          'mimeType': mimeType,
        },
      );
      if (result == null) {
        throw const FileExportException('保存到音乐库失败');
      }
      return ExportDestination(
        uri: result['uri']?.toString() ?? '',
        displayName: result['name']?.toString() ?? suggestedName,
      );
    } on PlatformException catch (e) {
      throw FileExportException('无法存入音乐库：${e.message ?? e.code}');
    }
  }

  @override
  Future<void> openDirectory({
    required String relativeDirectory,
    String? fileUri,
  }) async {
    try {
      final ok = await _channel.invokeMethod<bool>(
        'openDirectory',
        <String, Object?>{
          'directory': relativeDirectory,
          'fileUri': fileUri,
        },
      );
      if (ok != true) {
        throw FileExportException('无法打开系统文件管理器，请手动前往：$relativeDirectory');
      }
    } on PlatformException catch (e) {
      throw FileExportException('无法打开目录：${e.message ?? e.code}');
    }
  }

  @override
  Future<void> deleteFromMusicLibrary({required String uri}) async {
    if (uri.isEmpty) return;
    try {
      await _channel.invokeMethod<bool>(
        'deleteFromLibrary',
        <String, Object?>{'uri': uri},
      );
    } on PlatformException {
      // 音乐库条目删除失败不阻塞本地记录删除
    }
  }

  @override
  Future<void> clearAllLibraryExports() async {
    try {
      await _channel.invokeMethod<int>('clearAllLibraryExports');
    } on PlatformException {
      // 清理系统音乐库失败不阻塞本地数据清理
    } on MissingPluginException {
      // 测试或未实现平台忽略
    }
  }
}

final exportDestinationServiceProvider = Provider<ExportDestinationService>(
  (ref) => MethodChannelExportDestinationService(),
);
