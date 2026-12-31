/// 音频处理引擎抽象接口（对应需求文档 2.2 节 domain/repositories）
/// Domain 层只依赖此抽象，具体实现见 infrastructure/engine/ffmpeg_audio_engine.dart，
/// 便于后续在方案 A(FFmpeg) / 方案 B(原生桥接) 间切换而不改动上层。
library;

import '../../core/constants/audio_constants.dart';
import '../models/audio_clip.dart';
import '../models/audio_source.dart';
import '../models/export_config.dart';

/// 探测结果
class AudioProbeResult {
  final int durationMs;
  final int sampleRate;
  final int channels;
  final String codecName;

  const AudioProbeResult({
    required this.durationMs,
    required this.sampleRate,
    required this.channels,
    required this.codecName,
  });
}

/// 导出进度回调：progress 范围 [0.0, 1.0]
typedef ExportProgressCallback = void Function(double progress);

abstract class AudioEngine {
  /// 探测音频真实编码、时长、采样率与声道（文档 2.5 节 1）
  Future<AudioProbeResult> probe(String filePath);

  /// 流式抽稀波形峰值，返回归一化振幅数组 [0.0 .. 1.0]（文档 2.5 节 2）
  /// [onProgress] 为 0.0~1.0 的加载进度；
  /// 传入 [durationMs] 且为长音频时按时间窗口分段解码，默认单次解码。
  Future<List<double>> extractWaveform(
    String filePath, {
    int barCount = kWaveformBarCount,
    void Function(double)? onProgress,
    int? durationMs,
  });

  /// 按 [clips] 顺序裁剪、跨源归一化、防爆音淡入淡出并编码导出（文档 2.5 节 3）
  /// 返回最终输出文件绝对路径
  Future<String> export({
    required List<AudioClip> clips,
    required List<AudioSource> sources,
    required ExportConfig config,
    required String outputPath,
    ExportProgressCallback? onProgress,
  });

  /// 取消正在执行的导出任务（F-12）
  void cancel();
}
