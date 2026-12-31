/// 临时目录读写、中文文件名清洗、过期缓存清理
/// 对应需求文档 2.2 节、2.7 节避坑规范 1 与 5
library;

import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../constants/audio_constants.dart';

/// 应用安全缓存区管理：
/// - 导入文件第一时间拷贝为纯 ASCII 安全命名（如 `src_<uuid>.mp3`），
///   彻底规避 content:// URI、Security-Scoped 授权过期与中文/空格/引号路径问题。
/// - 启动时清理超过 [kCacheExpireHours] 小时的过期工作文件。
class FileCacheManager {
  FileCacheManager._();

  /// 应用私有临时工作目录（iOS NSTemporaryDirectory / Android cacheDir）
  static Future<Directory> get workDir async {
    final temp = await getTemporaryDirectory();
    final dir = Directory('${temp.path}/audioclipper_work');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// 导出结果持久目录（应用文档目录/AudioClipper，M5 保存/分享从此读取）
  static Future<Directory> get exportDir async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/AudioClipper');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// 应用私有持久数据目录（不对外可见，跨重启保留）：JSON 元数据与导入源缓存
  static Future<Directory> get dataDir async {
    final support = await getApplicationSupportDirectory();
    final dir = Directory('${support.path}/audioclipper');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// 已导入音频的持久缓存目录（重启后仍可读取；不再随 24h 临时缓存清理）
  static Future<Directory> get importedDir async {
    final base = await dataDir;
    final dir = Directory('${base.path}/sources');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// 读取 JSON 列表文件；文件缺失或内容损坏时返回空列表
  static Future<List<Map<String, dynamic>>> readJsonList(
    String fileName, {
    Directory? dir,
  }) async {
    try {
      final base = dir ?? await dataDir;
      final file = File('${base.path}/$fileName');
      if (!await file.exists()) return const [];
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  /// 原子写入 JSON 列表文件（先写临时文件再替换），避免写入中断损坏数据
  static Future<void> writeJsonList(
    String fileName,
    List<Map<String, dynamic>> items, {
    Directory? dir,
  }) => _writeJsonString(fileName, jsonEncode(items), dir: dir);

  /// 读取 JSON 对象文件；缺失或损坏返回 null
  static Future<Map<String, dynamic>?> readJsonObject(
    String fileName, {
    Directory? dir,
  }) async {
    try {
      final base = dir ?? await dataDir;
      final file = File('${base.path}/$fileName');
      if (!await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return null;
      return Map<String, dynamic>.from(decoded);
    } catch (_) {
      return null;
    }
  }

  /// 原子写入 JSON 对象文件
  static Future<void> writeJsonObject(
    String fileName,
    Map<String, dynamic> data, {
    Directory? dir,
  }) => _writeJsonString(fileName, jsonEncode(data), dir: dir);

  static Future<void> _writeJsonString(
    String fileName,
    String encoded, {
    Directory? dir,
  }) async {
    final base = dir ?? await dataDir;
    if (!await base.exists()) {
      await base.create(recursive: true);
    }
    final file = File('${base.path}/$fileName');
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(encoded, flush: true);
    if (await file.exists()) {
      await file.delete();
    }
    await tmp.rename(file.path);
  }

  /// 生成安全 ASCII 缓存文件名，仅用于内部路径；originalName 仅供 UI 展示
  static String safeCacheName({
    required String extension,
    String prefix = 'src',
  }) {
    final safeExt = extension
        .replaceAll(RegExp(r'[^a-zA-Z0-9]'), '')
        .toLowerCase();
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    return '${prefix}_$id.${safeExt.isEmpty ? 'bin' : safeExt}';
  }

  /// 清洗导出文件名的非法路径字符（TC-02）
  static String sanitizeOutputName(String rawName) {
    var name = rawName.trim().replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_');
    name = name
        .replaceAll(RegExp(r'\.{2,}'), '.')
        .replaceAll(RegExp(r'^\.+|\.+$'), '');
    return name.isEmpty ? 'export' : name;
  }

  /// 清理超过 [kCacheExpireHours] 小时的过期缓存文件
  static Future<void> cleanExpiredCache() async {
    final dir = await workDir;
    final cutoff = DateTime.now().subtract(
      const Duration(hours: kCacheExpireHours),
    );
    await for (final entity in dir.list(followLinks: false)) {
      if (entity is File &&
          await entity.lastModified().then((t) => t.isBefore(cutoff))) {
        try {
          await entity.delete();
        } catch (_) {
          // 忽略单个文件删除失败，避免影响启动
        }
      }
    }
  }

  /// 清理导出临时残留（`.tmp_*`）：上次异常退出 / 取消留下的半成品
  static Future<void> cleanExportTempFiles([Directory? dir]) async {
    final target = dir ?? await exportDir;
    if (!await target.exists()) return;
    await for (final entity in target.list(followLinks: false)) {
      if (entity is File &&
          entity.path.split(Platform.pathSeparator).last.startsWith('.tmp_')) {
        try {
          await entity.delete();
        } catch (_) {
          // 忽略单个文件删除失败，避免影响导出流程
        }
      }
    }
  }

  /// 删除指定临时文件（如取消导出后的半成品、波形 .pcm）
  static Future<void> deleteIfExists(String path) async {
    final file = File(path);
    if (await file.exists()) {
      await file.delete();
    }
  }
}
