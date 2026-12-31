/// 波形峰值分桶算法（对应需求文档 2.5 节 2：低内存流式抽稀）
///
/// 输入为 FFmpeg 解码出的 1000Hz 单声道 16-bit 小端 PCM（1 小时音频仅约 7MB），
/// 按目标柱子数分桶计算振幅包络，归一化并施加轻量非线性压缩，
/// 仅返回约 16KB 的 `List<double>`，避免整轨 PCM 常驻内存。
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

/// 从临时 PCM 文件读取并计算波形峰值。
/// 设计为顶层函数，可直接传给 `Isolate.run` 在后台线程执行。
Future<List<double>> computeWaveformPeaksFromFile(String pcmPath, int barCount) async {
  final bytes = await File(pcmPath).readAsBytes();
  final sampleCount = bytes.lengthInBytes ~/ 2;
  final samples = Int16List.view(bytes.buffer, bytes.offsetInBytes, sampleCount);
  return computeWaveformPeaks(samples, barCount);
}

/// 将 [samples]（16-bit 有符号 PCM）按 [barCount] 等分桶：
/// - 每桶取最大绝对值 peak，除以 32768.0 归一化到 [0.0, 1.0]
/// - 施加 pow(peak, 0.75) 非线性压缩，让轻柔乐段波形也清晰可见
List<double> computeWaveformPeaks(Int16List samples, int barCount) {
  if (barCount <= 0) return <double>[];
  final peaks = List<double>.filled(barCount, 0.0);
  final sampleCount = samples.length;
  if (sampleCount == 0) return peaks;

  for (var i = 0; i < sampleCount; i++) {
    // -32768 的绝对值在 int 中为 32768，除以 32768.0 后正好为 1.0
    final normalized = samples[i].abs() / 32768.0;
    final bucket = math.min(barCount - 1, (i * barCount) ~/ sampleCount);
    if (normalized > peaks[bucket]) {
      peaks[bucket] = normalized;
    }
  }

  for (var i = 0; i < barCount; i++) {
    peaks[i] = math.pow(peaks[i], 0.75).toDouble().clamp(0.0, 1.0);
  }
  return peaks;
}
