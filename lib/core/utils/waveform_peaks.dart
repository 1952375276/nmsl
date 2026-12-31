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

/// 将长音频按时间窗口分段解码得到的局部峰值合并为全局 [barCount] 峰值。
///
/// 每个分段携带绝对时间范围 [startMs, endMs) 与局部峰值数组；按全局时间轴比例
/// 把局部峰值映射到对应目标柱子并取最大值，窗口间即使有取整误差也不会出现断层。
List<double> mergeSegmentPeaks(
  List<({int startMs, int endMs, List<double> peaks})> segments,
  int totalDurationMs,
  int barCount,
) {
  if (barCount <= 0) return <double>[];
  final merged = List<double>.filled(barCount, 0.0);
  if (totalDurationMs <= 0) return merged;
  for (final segment in segments) {
    final segmentPeaks = segment.peaks;
    if (segmentPeaks.isEmpty) continue;
    final segStart = segment.startMs.clamp(0, totalDurationMs);
    final segEnd = segment.endMs.clamp(segStart, totalDurationMs);
    final segDuration = segEnd - segStart;
    if (segDuration <= 0) continue;
    final firstBucket = ((segStart / totalDurationMs) * barCount).floor();
    final lastBucket =
        ((segEnd / totalDurationMs) * barCount).ceil().clamp(1, barCount);
    for (var bucket = firstBucket; bucket < lastBucket; bucket++) {
      final bucketCenterMs = (bucket + 0.5) * totalDurationMs / barCount;
      if (bucketCenterMs < segStart || bucketCenterMs >= segEnd) continue;
      final localIndex = (((bucketCenterMs - segStart) / segDuration) *
              segmentPeaks.length)
          .floor()
          .clamp(0, segmentPeaks.length - 1);
      final value = segmentPeaks[localIndex].clamp(0.0, 1.0).toDouble();
      if (value > merged[bucket]) merged[bucket] = value;
    }
  }
  return merged;
}

/// 将高分辨率峰值降采样到 [targetBarCount]（取每个目标桶内最大值），
/// 供多级缩略波形缓存复用同一份高分辨率数据。
List<double> downsamplePeaks(
  List<double> peaks,
  int targetBarCount,
) {
  if (targetBarCount <= 0) return <double>[];
  if (peaks.isEmpty) return List<double>.filled(targetBarCount, 0.0);
  if (peaks.length == targetBarCount) return List<double>.from(peaks);
  if (peaks.length < targetBarCount) {
    // 源峰值过少时线性插值补齐
    final result = List<double>.filled(targetBarCount, 0.0);
    for (var i = 0; i < targetBarCount; i++) {
      final sourceIndex = i * (peaks.length - 1) / (targetBarCount - 1);
      final low = sourceIndex.floor();
      final high = sourceIndex.ceil().clamp(0, peaks.length - 1);
      final t = sourceIndex - low;
      result[i] = (peaks[low] * (1 - t) + peaks[high] * t).clamp(0.0, 1.0);
    }
    return result;
  }
  final result = List<double>.filled(targetBarCount, 0.0);
  for (var i = 0; i < targetBarCount; i++) {
    final start = (i * peaks.length / targetBarCount).floor();
    final end = math.max(start + 1, ((i + 1) * peaks.length / targetBarCount).ceil());
    var maxValue = 0.0;
    for (var j = start; j < end && j < peaks.length; j++) {
      if (peaks[j] > maxValue) maxValue = peaks[j];
    }
    result[i] = maxValue.clamp(0.0, 1.0);
  }
  return result;
}
