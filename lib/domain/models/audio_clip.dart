/// 逻辑裁剪片段模型（对应需求文档 2.6 节、F-06 非破坏性裁剪）
/// 仅记录源文件 ID + 起止时间戳 + 音量/淡入淡出参数，不复制大源文件。
library;

import '../../core/constants/audio_constants.dart';
import '../../core/errors/app_exception.dart';
import 'audio_source.dart';

class AudioClip {
  final String clipId;
  final String sourceId;

  /// 起始裁剪点（>= 0）
  final int startMs;

  /// 结束裁剪点（<= source.durationMs，且区间 >= 500ms）
  final int endMs;

  /// 片段音量（0.0~2.0，1.0 为原音量；M4 导出时以 volume 滤镜应用）
  final double volume;

  /// 片段头部淡入毫秒（默认 20ms 防爆音，0~500ms）
  final int fadeInMs;

  /// 片段尾部淡出毫秒（默认 20ms 防爆音，0~500ms）
  final int fadeOutMs;

  int get durationMs => endMs - startMs;

  const AudioClip({
    required this.clipId,
    required this.sourceId,
    required this.startMs,
    required this.endMs,
    this.volume = kDefaultClipVolume,
    this.fadeInMs = kDefaultFadeDurationMs,
    this.fadeOutMs = kDefaultFadeDurationMs,
  });

  /// 从 AudioSource 与当前选区构造片段，并做领域校验（F-04 / F-06）
  ///
  /// 不合法时抛 [InvalidDurationException] / [InvalidClipException]（中文提示供 UI 展示）。
  factory AudioClip.fromSource({
    required String clipId,
    required AudioSource source,
    required int startMs,
    required int endMs,
    double volume = kDefaultClipVolume,
    int fadeInMs = kDefaultFadeDurationMs,
    int fadeOutMs = kDefaultFadeDurationMs,
  }) {
    if (startMs < 0 || endMs > source.durationMs) {
      throw const InvalidDurationException('裁剪区间超出音频范围，请重新选择');
    }
    if (endMs - startMs < kMinClipDurationMs) {
      throw InvalidDurationException(
        '裁剪区间不能短于 ${kMinClipDurationMs ~/ 1000} 秒',
      );
    }
    if (volume < kMinClipVolume || volume > kMaxClipVolume) {
      throw const InvalidClipException('音量需在 0%~200% 之间');
    }
    if (fadeInMs < 0 ||
        fadeInMs > kMaxClipFadeMs ||
        fadeOutMs < 0 ||
        fadeOutMs > kMaxClipFadeMs) {
      throw const InvalidClipException('淡入淡出时长需在 0~$kMaxClipFadeMs ms 之间');
    }
    if (fadeInMs + fadeOutMs > endMs - startMs) {
      throw const InvalidClipException('淡入淡出总时长不能超过片段时长');
    }
    return AudioClip(
      clipId: clipId,
      sourceId: source.id,
      startMs: startMs,
      endMs: endMs,
      volume: volume,
      fadeInMs: fadeInMs,
      fadeOutMs: fadeOutMs,
    );
  }

  AudioClip copyWith({
    String? clipId,
    String? sourceId,
    int? startMs,
    int? endMs,
    double? volume,
    int? fadeInMs,
    int? fadeOutMs,
  }) => AudioClip(
    clipId: clipId ?? this.clipId,
    sourceId: sourceId ?? this.sourceId,
    startMs: startMs ?? this.startMs,
    endMs: endMs ?? this.endMs,
    volume: volume ?? this.volume,
    fadeInMs: fadeInMs ?? this.fadeInMs,
    fadeOutMs: fadeOutMs ?? this.fadeOutMs,
  );

  Map<String, dynamic> toJson() => {
    'clipId': clipId,
    'sourceId': sourceId,
    'startMs': startMs,
    'endMs': endMs,
    'volume': volume,
    'fadeInMs': fadeInMs,
    'fadeOutMs': fadeOutMs,
  };

  /// 宽松解析（本地持久化恢复用）：字段缺失或区间非法时返回 null 由调用方跳过
  static AudioClip? tryFromJson(Object? raw) {
    if (raw is! Map) return null;
    final clipId = raw['clipId'];
    final sourceId = raw['sourceId'];
    final startMs = raw['startMs'];
    final endMs = raw['endMs'];
    if (clipId is! String ||
        sourceId is! String ||
        startMs is! num ||
        endMs is! num) {
      return null;
    }
    final start = startMs.toInt();
    final end = endMs.toInt();
    if (start < 0 || end <= start) return null;
    final volumeRaw = raw['volume'];
    final fadeInRaw = raw['fadeInMs'];
    final fadeOutRaw = raw['fadeOutMs'];
    final volume = volumeRaw is num ? volumeRaw.toDouble() : kDefaultClipVolume;
    final fadeIn = fadeInRaw is num
        ? fadeInRaw.toInt()
        : kDefaultFadeDurationMs;
    final fadeOut = fadeOutRaw is num
        ? fadeOutRaw.toInt()
        : kDefaultFadeDurationMs;
    if (volume < kMinClipVolume ||
        volume > kMaxClipVolume ||
        fadeIn < 0 ||
        fadeIn > kMaxClipFadeMs ||
        fadeOut < 0 ||
        fadeOut > kMaxClipFadeMs ||
        fadeIn + fadeOut > end - start) {
      return null;
    }
    return AudioClip(
      clipId: clipId,
      sourceId: sourceId,
      startMs: start,
      endMs: end,
      volume: volume,
      fadeInMs: fadeIn,
      fadeOutMs: fadeOut,
    );
  }

  @override
  String toString() =>
      'AudioClip($clipId, $sourceId, $startMs..$endMs, vol=$volume)';
}
