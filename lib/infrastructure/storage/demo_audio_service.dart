/// 内置 20 秒试玩示例音频生成器
///
/// 不随包携带二进制音频资源，首次使用时由 FFmpeg 在本机生成一段带淡入淡出与
/// 轻节奏起伏的 20 秒 WAV，缓存到导入目录后复用；随后走用户导入同一条链路
/// （探测 → 缓存 → 波形抽稀 → 加入音频库与副轨道）。
library;

import 'dart:io';

import 'package:ffmpeg_kit_flutter_new_audio/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_audio/return_code.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../core/errors/app_exception.dart';
import '../../core/utils/file_cache_manager.dart';

class DemoAudioService {
  static const String demoName = '3步试玩示例.wav';
  static const String demoFileName = 'audioclipper_demo_20s.wav';
  static const int demoDurationSeconds = 20;

  /// 返回可复用的示例音频文件路径；已存在时直接返回
  Future<String> ensureDemoFile() async {
    final dir = await FileCacheManager.importedDir;
    final path = p.join(dir.path, demoFileName);
    final file = File(path);
    if (file.existsSync() && file.lengthSync() > 1024) return path;

    await dir.create(recursive: true);
    final session = await FFmpegKit.executeWithArguments([
      '-y',
      '-f',
      'lavfi',
      '-i',
      'sine=frequency=440:duration=$demoDurationSeconds:sample_rate=22050',
      '-af',
      'tremolo=f=1.2:d=0.35,volume=0.18,afade=t=in:st=0:d=0.6,afade=t=out:st=18.8:d=1.2',
      '-ac',
      '1',
      '-ar',
      '22050',
      '-c:a',
      'pcm_s16le',
      path,
    ]);
    final code = await session.getReturnCode();
    if (!ReturnCode.isSuccess(code)) {
      if (file.existsSync()) await file.delete();
      final logs = await session.getLogsAsString();
      throw AudioEngineException('生成试玩示例失败：$logs');
    }
    return path;
  }
}

final demoAudioServiceProvider = Provider<DemoAudioService>(
  (ref) => DemoAudioService(),
);
