// M2 裁剪区间纯 Dart 逻辑单测（对应 F-04 / TC-05）
import 'package:audioclipper/core/constants/audio_constants.dart';
import 'package:audioclipper/core/utils/clip_range.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('clip_range 区间钳制', () {
    test('起点不能越过终点，且保留最小 500ms 区间', () {
      expect(clampStartMs(9000, endMs: 8000), 7500);
      expect(clampStartMs(-100, endMs: 8000), 0);
      expect(clampStartMs(3000, endMs: 8000), 3000);
    });

    test('终点不能越过起点，且保留最小 500ms 区间', () {
      expect(clampEndMs(1000, durationMs: 10000, startMs: 2000), 2500);
      expect(clampEndMs(20000, durationMs: 10000, startMs: 2000), 10000);
      expect(clampEndMs(6000, durationMs: 10000, startMs: 2000), 6000);
    });

    test('normalizeClipRange 规范化交叉与越界区间', () {
      final range = normalizeClipRange(12000, 3000, durationMs: 15000);
      expect(range.startMs, 12000);
      expect(range.endMs, 12500);
      expect(range.endMs - range.startMs, kMinClipDurationMs);

      final overflow = normalizeClipRange(99999, 88888, durationMs: 15000);
      expect(overflow.startMs, 14500);
      expect(overflow.endMs, 15000);
    });

    test('msFromWaveformX 映射横坐标并钳制到音频时长', () {
      expect(msFromWaveformX(50, width: 200, durationMs: 10000), 2500);
      expect(msFromWaveformX(-20, width: 200, durationMs: 10000), 0);
      expect(msFromWaveformX(999, width: 200, durationMs: 10000), 10000);
      expect(msFromWaveformX(10, width: 0, durationMs: 10000), 0);
    });

    test('stepClamped 微调受上下限约束', () {
      expect(stepClamped(1500, 100, min: 0, max: 7500), 1600);
      expect(stepClamped(1500, -100, min: 0, max: 7500), 1400);
      expect(stepClamped(0, -100, min: 0, max: 7500), 0);
      expect(stepClamped(7500, 100, min: 0, max: 7500), 7500);
    });
  });
}
