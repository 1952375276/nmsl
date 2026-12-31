// 波形峰值分桶算法单测（文档 2.5 节 2：低内存流式抽稀）
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:audioclipper/core/utils/waveform_peaks.dart';

void main() {
  test('空 PCM 返回指定数量的零峰值', () {
    expect(computeWaveformPeaks(Int16List(0), 8), List<double>.filled(8, 0.0));
    expect(computeWaveformPeaks(Int16List.fromList([0]), 0), isEmpty);
  });

  test('峰值归一化并施加 pow(peak, 0.75) 压缩', () {
    const barCount = 4;
    final peaks = computeWaveformPeaks(
      Int16List.fromList([16384, 0, -32768, 0]),
      barCount,
    );
    expect(peaks.length, barCount);
    expect(peaks[0], closeTo(math.pow(0.5, 0.75), 1e-6));
    expect(peaks[1], 0.0);
    expect(peaks[2], 1.0);
    expect(peaks[3], 0.0);
  });

  test('按目标柱子数分桶取每桶最大绝对值', () {
    // 10 个样本分 5 桶，每桶 2 个样本
    final samples = Int16List.fromList(
      [100, 8000, 16000, 200, 300, 24000, 12000, 500, 0, 0],
    );
    final peaks = computeWaveformPeaks(samples, 5);
    expect(peaks.length, 5);
    expect(peaks[0], closeTo(math.pow(8000 / 32768, 0.75), 1e-6));
    expect(peaks[1], closeTo(math.pow(16000 / 32768, 0.75), 1e-6));
    expect(peaks[2], closeTo(math.pow(24000 / 32768, 0.75), 1e-6));
    expect(peaks[3], closeTo(math.pow(12000 / 32768, 0.75), 1e-6));
    expect(peaks[4], 0.0);
  });

  test('样本数少于目标柱子数时结果长度仍为 barCount 且值域在 [0,1]', () {
    final peaks = computeWaveformPeaks(Int16List.fromList([1000, 4000, -2000]), 16);
    expect(peaks.length, 16);
    expect(peaks.every((p) => p >= 0 && p <= 1), isTrue);
    expect(peaks.reduce(math.max), greaterThan(0));
  });
}
