/// 单段片段试听预合成服务（B3/B4）
///
/// 片段启用变速、变调或人声清理时，按与导出相同的 FFmpeg 滤镜链生成临时试听文件，
/// 结果按片段参数签名缓存，保证单段试听与导出听感一致；参数变化自动生成新缓存。
library;

import 'dart:io';

import '../../core/utils/file_cache_manager.dart';
import '../../core/utils/stable_hash.dart';
import '../../domain/models/audio_clip.dart';
import '../../domain/models/audio_source.dart';
import '../../domain/models/export_config.dart';
import '../../domain/repositories/audio_engine.dart';
import '../engine/ffmpeg_audio_engine.dart';

class ClipPreviewRenderService {
  ClipPreviewRenderService({
    AudioEngine? engine,
    Future<Directory> Function()? baseDirProvider,
  })  : _engine = engine ?? FfmpegAudioEngine(),
        _baseDirProvider =
            baseDirProvider ?? (() => FileCacheManager.dataDir);

  final AudioEngine _engine;
  final Future<Directory> Function() _baseDirProvider;

  static String signature(AudioClip clip, AudioSource source) {
    return stableHashHex(
      '${clip.sourceId}|${clip.startMs}|${clip.endMs}|${clip.volume}|'
      '${clip.fadeInMs}|${clip.fadeOutMs}|${clip.speed}|'
      '${clip.pitchSemitones}|${clip.voiceCleanup.name}|'
      '${source.cachedPath}',
    );
  }

  Future<String> render(AudioClip clip, AudioSource source) async {
    final dir = Directory(
      '${(await _baseDirProvider()).path}/clip_preview_cache',
    );
    await dir.create(recursive: true);
    final target = File('${dir.path}/${signature(clip, source)}.m4a');
    if (target.existsSync() && await target.length() > 0) {
      return target.path;
    }
    final tmpPath =
        '${dir.path}/.tmp_${DateTime.now().microsecondsSinceEpoch}.m4a';
    try {
      await _engine.export(
        clips: [clip],
        sources: [source],
        config: const ExportConfig(
          format: ExportFormat.m4a,
          bitrate: ExportBitrate.kbps128,
          outputFileName: 'clip_preview',
        ),
        outputPath: tmpPath,
      );
      if (target.existsSync()) await target.delete();
      await File(tmpPath).rename(target.path);
      return target.path;
    } catch (_) {
      await FileCacheManager.deleteIfExists(tmpPath);
      rethrow;
    }
  }
}
