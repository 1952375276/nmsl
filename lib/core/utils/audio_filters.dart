/// 片段级 FFmpeg 音频滤镜链构造（纯 Dart，便于单测）
///
/// 顺序：归一化 → 音量 → 人声清理（高通/降噪/限幅）→ 变调（asetrate+aresample+atempo 补偿）
/// → 变速不变调（atempo）→ 淡入 → 淡出（按变速后的有效时长定位）。
library;

import '../../domain/models/audio_clip.dart';

/// 构造单个片段的滤镜节点（不含标签前缀），返回滤镜字符串列表。
List<String> buildClipFilters(
  AudioClip clip, {
  int sampleRate = 44100,
}) {
  final chain = <String>[
    'aresample=$sampleRate',
    'aformat=sample_fmts=fltp:channel_layouts=stereo',
    'asetpts=PTS-STARTPTS',
    'volume=${clip.volume.toStringAsFixed(3)}',
  ];

  switch (clip.voiceCleanup) {
    case VoiceCleanupLevel.off:
      break;
    case VoiceCleanupLevel.light:
      chain.addAll([
        'highpass=f=80',
        'afftdn=nf=-25',
        'alimiter=limit=0.95',
      ]);
      break;
    case VoiceCleanupLevel.strong:
      chain.addAll([
        'highpass=f=100',
        'afftdn=nf=-30',
        'alimiter=limit=0.9',
        'dynaudnorm=f=150:g=15',
      ]);
      break;
  }

  // 变调不变速：asetrate 改变音高同时改变速率，再用 atempo 反向补偿恢复原速率
  if (clip.pitchSemitones != 0) {
    final ratio = clip.pitchRatio;
    final baseRate = (sampleRate * ratio).round();
    final compensate = 1 / ratio;
    chain
      ..add('asetrate=$baseRate')
      ..add('aresample=$sampleRate')
      ..add('atempo=${_format(compensate)}');
  }

  // 变速不变调
  if (clip.speed != 1.0) {
    chain.add('atempo=${_format(clip.speed)}');
  }

  final outputDurationMs = clip.durationMs;
  if (clip.fadeInMs > 0) {
    chain.add('afade=t=in:st=0:d=${_seconds(clip.fadeInMs)}');
  }
  if (clip.fadeOutMs > 0) {
    final startMs = outputDurationMs - clip.fadeOutMs;
    chain.add(
      'afade=t=out:st=${_seconds(startMs > 0 ? startMs : 0)}'
      ':d=${_seconds(clip.fadeOutMs)}',
    );
  }
  return chain;
}

/// 片段是否需要预合成立体试听（启用变速/变调/人声清理时）
bool clipNeedsPreviewRender(AudioClip clip) => clip.hasAudioEffects;

String _format(double value) {
  var text = value.toStringAsFixed(4);
  if (text.contains('.')) {
    text = text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }
  return text;
}

String _seconds(int ms) => (ms / 1000).toStringAsFixed(3);
