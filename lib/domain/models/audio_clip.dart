/// 逻辑裁剪片段模型（对应需求文档 2.6 节、F-06 非破坏性裁剪）
/// 仅记录源文件 ID + 起止时间戳 + 音量/淡入淡出/变速变调/人声清理参数，
/// 不复制大源文件，也不修改源文件。
library;

import 'dart:math' as math;

import '../../core/constants/audio_constants.dart';
import '../../core/errors/app_exception.dart';
import 'audio_source.dart';

/// 人声清理强度（B4）：高通去低频轰鸣 + 轻量降噪 + 限制响度
enum VoiceCleanupLevel { off, light, strong }

extension VoiceCleanupLevelX on VoiceCleanupLevel {
  String get label {
    switch (this) {
      case VoiceCleanupLevel.off:
        return '关闭';
      case VoiceCleanupLevel.light:
        return '轻度';
      case VoiceCleanupLevel.strong:
        return '强力';
    }
  }

  static VoiceCleanupLevel parse(Object? raw) {
    if (raw is String) {
      for (final level in VoiceCleanupLevel.values) {
        if (level.name == raw) return level;
      }
    }
    return VoiceCleanupLevel.off;
  }
}

class AudioClip {
  final String clipId;
  final String sourceId;

  /// 起始裁剪点（>= 0）
  final int startMs;

  /// 结束裁剪点（<= source.durationMs，且区间 >= 500ms）
  final int endMs;

  /// 片段音量（0.0~2.0，1.0 为原音量；导出时以 volume 滤镜应用）
  final double volume;

  /// 片段头部淡入毫秒（默认 20ms 防爆音，0~5000ms）
  final int fadeInMs;

  /// 片段尾部淡出毫秒（默认 20ms 防爆音，0~5000ms）
  final int fadeOutMs;

  /// 变速不变调倍率（0.5~2.0，默认 1.0）
  final double speed;

  /// 变调半音数（-12~+12，默认 0，保持原调）
  final int pitchSemitones;

  /// 人声清理强度（默认关闭）
  final VoiceCleanupLevel voiceCleanup;

  /// 源文件时间轴上的选中时长（未应用变速）
  int get sourceDurationMs => endMs - startMs;

  /// 输出时间轴上的有效时长（应用变速后；speed=1 时等于源选区时长）
  int get durationMs {
    if (speed == kDefaultClipSpeed) return sourceDurationMs;
    return math.max(1, (sourceDurationMs / speed).round());
  }

  /// 是否启用了任一音频处理（决定试听是否需要预合成）
  bool get hasAudioEffects =>
      speed != kDefaultClipSpeed ||
      pitchSemitones != kDefaultPitchSemitones ||
      voiceCleanup != VoiceCleanupLevel.off;

  /// 变调倍率（2^(半音/12)）
  double get pitchRatio => math.pow(2, pitchSemitones / 12).toDouble();

  const AudioClip({
    required this.clipId,
    required this.sourceId,
    required this.startMs,
    required this.endMs,
    this.volume = kDefaultClipVolume,
    this.fadeInMs = kDefaultFadeDurationMs,
    this.fadeOutMs = kDefaultFadeDurationMs,
    this.speed = kDefaultClipSpeed,
    this.pitchSemitones = kDefaultPitchSemitones,
    this.voiceCleanup = VoiceCleanupLevel.off,
  });

  /// 从 AudioSource 与当前选区构造片段，并做领域校验（F-04 / F-06 / B3 / B4）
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
    double speed = kDefaultClipSpeed,
    int pitchSemitones = kDefaultPitchSemitones,
    VoiceCleanupLevel voiceCleanup = VoiceCleanupLevel.off,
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
    if (speed < kMinClipSpeed || speed > kMaxClipSpeed) {
      throw const InvalidClipException('变速倍率需在 0.5x~2.0x 之间');
    }
    if (pitchSemitones < kMinPitchSemitones ||
        pitchSemitones > kMaxPitchSemitones) {
      throw const InvalidClipException('变调需在 -12~+12 半音之间');
    }
    final outputDurationMs = math.max(1, ((endMs - startMs) / speed).round());
    if (fadeInMs < 0 ||
        fadeInMs > kMaxClipFadeMs ||
        fadeOutMs < 0 ||
        fadeOutMs > kMaxClipFadeMs) {
      throw const InvalidClipException('淡入淡出时长需在 0~$kMaxClipFadeMs ms 之间');
    }
    if (fadeInMs + fadeOutMs > outputDurationMs) {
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
      speed: speed,
      pitchSemitones: pitchSemitones,
      voiceCleanup: voiceCleanup,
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
    double? speed,
    int? pitchSemitones,
    VoiceCleanupLevel? voiceCleanup,
  }) => AudioClip(
    clipId: clipId ?? this.clipId,
    sourceId: sourceId ?? this.sourceId,
    startMs: startMs ?? this.startMs,
    endMs: endMs ?? this.endMs,
    volume: volume ?? this.volume,
    fadeInMs: fadeInMs ?? this.fadeInMs,
    fadeOutMs: fadeOutMs ?? this.fadeOutMs,
    speed: speed ?? this.speed,
    pitchSemitones: pitchSemitones ?? this.pitchSemitones,
    voiceCleanup: voiceCleanup ?? this.voiceCleanup,
  );

  Map<String, dynamic> toJson() => {
    'clipId': clipId,
    'sourceId': sourceId,
    'startMs': startMs,
    'endMs': endMs,
    'volume': volume,
    'fadeInMs': fadeInMs,
    'fadeOutMs': fadeOutMs,
    'speed': speed,
    'pitchSemitones': pitchSemitones,
    'voiceCleanup': voiceCleanup.name,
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
    final fadeIn = fadeInRaw is num ? fadeInRaw.toInt() : kDefaultFadeDurationMs;
    final fadeOut =
        fadeOutRaw is num ? fadeOutRaw.toInt() : kDefaultFadeDurationMs;
    final speedRaw = raw['speed'];
    final speed = speedRaw is num ? speedRaw.toDouble() : kDefaultClipSpeed;
    final pitchRaw = raw['pitchSemitones'];
    final pitch = pitchRaw is num ? pitchRaw.toInt() : kDefaultPitchSemitones;
    final cleanup = VoiceCleanupLevelX.parse(raw['voiceCleanup']);
    if (volume < kMinClipVolume ||
        volume > kMaxClipVolume ||
        speed < kMinClipSpeed ||
        speed > kMaxClipSpeed ||
        pitch < kMinPitchSemitones ||
        pitch > kMaxPitchSemitones ||
        fadeIn < 0 ||
        fadeIn > kMaxClipFadeMs ||
        fadeOut < 0 ||
        fadeOut > kMaxClipFadeMs) {
      return null;
    }
    final outputDuration = math.max(1, ((end - start) / speed).round());
    if (fadeIn + fadeOut > outputDuration) return null;
    return AudioClip(
      clipId: clipId,
      sourceId: sourceId,
      startMs: start,
      endMs: end,
      volume: volume,
      fadeInMs: fadeIn,
      fadeOutMs: fadeOut,
      speed: speed,
      pitchSemitones: pitch,
      voiceCleanup: cleanup,
    );
  }

  @override
  String toString() =>
      'AudioClip($clipId, $sourceId, $startMs..$endMs, vol=$volume, '
      'speed=$speed, pitch=$pitchSemitones, cleanup=${voiceCleanup.name})';
}
