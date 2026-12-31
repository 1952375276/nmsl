/// 裁剪区间纯 Dart 计算工具（对应需求文档 2.3 / 2.7 节、F-04 / TC-05）
///
/// 约束：
/// - 区间位于 [0, durationMs] 内；
/// - 起点始终 < 终点，最小有效区间 kMinClipDurationMs（500ms）；
/// - 拖动某一侧滑块时只钳制该侧，另一侧保持不动（互相推挤由钳制自然实现）。
/// 纯 Dart、无 Flutter/平台依赖，便于单元测试。
library;

import 'dart:math' as math;

import '../constants/audio_constants.dart';

/// 拖动起点滑块时的合法起点上限
int maxStartMs(int endMs, {int minDurationMs = kMinClipDurationMs}) =>
    math.max(0, endMs - minDurationMs);

/// 拖动终点滑块时的合法终点下限
int minEndMs(
  int durationMs, {
  required int startMs,
  int minDurationMs = kMinClipDurationMs,
}) =>
    math.min(durationMs, startMs + minDurationMs);

/// 钳制起点值，保证 [0, endMs - minDurationMs]
int clampStartMs(
  int value, {
  required int endMs,
  int minDurationMs = kMinClipDurationMs,
}) =>
    value.clamp(0, maxStartMs(endMs, minDurationMs: minDurationMs));

/// 钳制终点值，保证 [startMs + minDurationMs, durationMs]
int clampEndMs(
  int value, {
  required int durationMs,
  required int startMs,
  int minDurationMs = kMinClipDurationMs,
}) =>
    value.clamp(
      minEndMs(durationMs, startMs: startMs, minDurationMs: minDurationMs),
      durationMs,
    );

/// 将任意 (startMs, endMs) 规范化为合法区间；用于初始化或外部入参校验。
({int startMs, int endMs}) normalizeClipRange(
  int startMs,
  int endMs, {
  required int durationMs,
  int minDurationMs = kMinClipDurationMs,
}) {
  final safeDuration = math.max(0, durationMs);
  final safeMin = math.min(minDurationMs, safeDuration);
  final start = startMs.clamp(0, safeDuration - safeMin);
  final end = endMs.clamp(start + safeMin, safeDuration);
  return (startMs: start, endMs: end);
}

/// 将波形横坐标 x 映射为音频绝对毫秒，并钳制到 [0, durationMs]
int msFromWaveformX(
  double x, {
  required double width,
  required int durationMs,
}) {
  if (width <= 0 || durationMs <= 0) return 0;
  final ratio = (x / width).clamp(0.0, 1.0);
  return (ratio * durationMs).round();
}

/// 按固定步长微调（±0.1s = ±100ms），由调用方传入合法上下限
int stepClamped(int value, int deltaMs, {required int min, required int max}) =>
    (value + deltaMs).clamp(min, max);
