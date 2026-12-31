/// 本地音频导入服务（对应需求文档 2.3 节、F-01 / F-02）
///
/// 技术要点：
/// - file_picker 配置 FileType.custom(['mp3','aac','wav','m4a'])，
///   部分国产 ROM 过滤失效时兜底 FileType.audio 后二次校验后缀；
/// - 导入后第一时间拷贝至安全 ASCII 缓存目录（FileCacheManager.safeCacheName），
///   仅 UI 展示 originalName（文档 2.7 避坑规范 1）；
/// - 通过 AudioEngine.probe 校验真实音频流与时长，再提取波形；
/// - 不申请全盘存储敏感权限。
library;

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:path/path.dart' as p;

import '../../core/constants/audio_constants.dart';
import '../../core/errors/app_exception.dart';
import '../../core/utils/file_cache_manager.dart';
import '../../domain/models/audio_source.dart';
import '../../domain/repositories/audio_engine.dart';
import '../engine/ffmpeg_audio_engine.dart';

class FileImportService {
  FileImportService({AudioEngine? engine}) : _engine = engine ?? FfmpegAudioEngine();

  final AudioEngine _engine;

  /// 支持格式白名单，供选择器与二次校验共用
  static const List<String> allowedExtensions = kSupportedInputExtensions;

  /// 选择本地音频、校验、拷贝为 ASCII 安全路径并提取波形。
  /// 返回 `null` 表示用户主动取消选择。
  Future<AudioSource?> pickAndCache({void Function(double)? onProgress}) async {
    final picked = await _pickValidFile();
    if (picked.$1 == null) return null;

    final originalName = picked.$2;
    final ext = picked.$3;
    return cachePickedFile(
      picked.$1!,
      originalName: originalName,
      ext: ext,
      onProgress: onProgress,
    );
  }

  /// 把本地已存在的音频文件按与用户导入完全一致的流程缓存并提取波形。
  /// 供内置 20 秒试玩示例复用，确保示例音频与真实导入链路一致。
  Future<AudioSource> cachePickedFile(
    String sourcePath, {
    required String originalName,
    required String ext,
    void Function(double)? onProgress,
  }) async {
    if (await File(sourcePath).length() == 0) {
      throw const UnsupportedAudioException('所选文件为空，请重新选择');
    }

    // 探测真实编码、时长、采样率与声道（文档 2.5 节 1）
    onProgress?.call(0.05);
    final probe = await _engine.probe(sourcePath);

    // 第一时间拷贝为纯 ASCII 安全路径，规避 content:// URI、授权过期与特殊字符路径问题；
    // 存到持久 sources 目录，重启 App 后「所有音频」仍可读取（本地持久化需求）
    onProgress?.call(0.15);
    final importedDir = await FileCacheManager.importedDir;
    final safeName = FileCacheManager.safeCacheName(extension: ext);
    final cachedPath = p.join(importedDir.path, safeName);
    if (p.canonicalize(sourcePath) != p.canonicalize(cachedPath)) {
      await File(sourcePath).copy(cachedPath);
    }

    try {
      // 低内存波形抽稀（文档 2.5 节 2）
      final peaks = await _engine.extractWaveform(
        cachedPath,
        onProgress: (value) => onProgress?.call(0.2 + 0.8 * value),
        durationMs: probe.durationMs,
      );

      return AudioSource(
        id: safeName.replaceFirst(RegExp(r'\.[^.]+$'), ''),
        originalName: originalName,
        cachedPath: cachedPath,
        durationMs: probe.durationMs,
        sampleRate: probe.sampleRate,
        channels: probe.channels,
        peaks: peaks,
      );
    } catch (_) {
      // 波形提取失败时清理缓存副本，避免残留半成品
      await FileCacheManager.deleteIfExists(cachedPath);
      rethrow;
    }
  }

  /// 选择文件并二次校验后缀，返回 (路径, 原始文件名, 小写扩展名)。
  /// 用户取消时路径为 null。
  Future<(String?, String, String)> _pickValidFile() async {
    var file = await _pickFile(
      type: FileType.custom,
      allowedExtensions: allowedExtensions,
    );
    if (file == null) return (null, '', '');

    var ext = _extensionOf(file.name);
    if (!allowedExtensions.contains(ext)) {
      // 国产 ROM 可能忽略 allowedExtensions，兜底 FileType.audio 再二次校验
      file = await _pickFile(type: FileType.audio);
      if (file == null) return (null, '', '');
      ext = _extensionOf(file.name);
      if (!allowedExtensions.contains(ext)) {
        throw UnsupportedAudioException('仅支持 MP3 / AAC / WAV / M4A 格式，当前文件为 ${file.name}');
      }
    }

    final path = file.path;
    if (path == null || path.isEmpty) {
      throw const FileImportException('无法读取所选文件，请重新选择');
    }
    return (path, file.name, ext);
  }

  /// file_picker 13.x 静态 API：取消返回 null，无需 withData（仅按需读取文件路径）
  static Future<PlatformFile?> _pickFile({
    required FileType type,
    List<String>? allowedExtensions,
  }) =>
      FilePicker.pickFile(
        type: type,
        allowedExtensions: allowedExtensions,
      );

  static String _extensionOf(String fileName) =>
      p.extension(fileName).replaceFirst('.', '').toLowerCase();
}
