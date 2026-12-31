/// 主轨道时间轴位置、片段映射与拖动边缘自动滚动（纯 Dart 逻辑，便于单测）
library;

import 'dart:math' as math;

import '../../domain/models/audio_clip.dart';
import '../../domain/models/audio_source.dart';

/// 返回全局时间轴 [positionMs] 所处的片段；超出总时长返回 null。
AudioClip? clipAtPosition(List<AudioClip> clips, int positionMs) {
  if (positionMs < 0) return null;
  var cursor = 0;
  for (final clip in clips) {
    final next = cursor + clip.durationMs;
    if (positionMs < next) return clip;
    cursor = next;
  }
  return null;
}

/// 计算每个片段在时间轴上的绝对起止毫秒（左闭右开）。
List<({String clipId, int startMs, int endMs})> clipTimelineRanges(
  List<AudioClip> clips,
) {
  final ranges = <({String clipId, int startMs, int endMs})>[];
  var cursor = 0;
  for (final clip in clips) {
    ranges.add((
      clipId: clip.clipId,
      startMs: cursor,
      endMs: cursor + clip.durationMs,
    ));
    cursor += clip.durationMs;
  }
  return ranges;
}

/// 把主轨道各片段波形按时长首尾拼成一条连续波形（供主轨道整合条绘制）
List<double> mergeTimelinePeaks(
  List<AudioClip> clips,
  Map<String, AudioSource> sources, {
  int barCount = 120,
}) {
  if (clips.isEmpty || barCount <= 0) return const [];
  final total = clips.fold<int>(0, (sum, clip) => sum + clip.durationMs);
  if (total <= 0) return List<double>.filled(barCount, 0);
  final result = List<double>.filled(barCount, 0);
  final ranges = clipTimelineRanges(clips);
  var clipIndex = 0;
  for (var i = 0; i < barCount; i++) {
    final centerMs = (i + 0.5) * total / barCount;
    while (clipIndex < ranges.length - 1 &&
        centerMs >= ranges[clipIndex].endMs) {
      clipIndex++;
    }
    final range = ranges[clipIndex];
    final clip = clips[clipIndex];
    final source = sources[clip.sourceId];
    if (source == null || source.durationMs <= 0 || source.peaks.isEmpty) {
      continue;
    }
    final localMs = (centerMs - range.startMs).clamp(0, clip.durationMs);
    // 变速后输出时间轴上的 localMs 对应源时间轴 localMs * speed
    final sourceMs = (clip.startMs + localMs * clip.speed)
        .round()
        .clamp(clip.startMs, clip.endMs);
    final index = ((sourceMs / source.durationMs) * source.peaks.length)
        .floor()
        .clamp(0, source.peaks.length - 1);
    result[i] = (source.peaks[index] * clip.volume).clamp(0.0, 1.0).toDouble();
  }
  return result;
}

/// 主轨道试听合成缓存签名：片段顺序、起止、音量、淡入淡出与源路径/时长任一变化都会不同
String timelineSignature(List<AudioClip> clips, List<AudioSource> sources) {
  final sourceMap = {for (final s in sources) s.id: s};
  final buffer = StringBuffer();
  for (final clip in clips) {
    final source = sourceMap[clip.sourceId];
    buffer
      ..write(clip.clipId)
      ..write('|')
      ..write(clip.sourceId)
      ..write('|')
      ..write(clip.startMs)
      ..write('|')
      ..write(clip.endMs)
      ..write('|')
      ..write(clip.volume)
      ..write('|')
      ..write(clip.fadeInMs)
      ..write('|')
      ..write(clip.fadeOutMs)
      ..write('|')
      ..write(clip.speed)
      ..write('|')
      ..write(clip.pitchSemitones)
      ..write('|')
      ..write(clip.voiceCleanup.name)
      ..write('|')
      ..write(source?.cachedPath ?? '')
      ..write('|')
      ..write(source?.durationMs ?? 0)
      ..write(';');
  }
  return buffer.toString();
}

/// 主轨道时间轴片段宽度（与主轨道渲染共用）
double timelineSegmentWidth(AudioClip clip) =>
    math.min(220.0, 88.0 + clip.durationMs / 1000.0 * 6);

/// 拖动到可视区左右边缘时每帧（约 16ms）的滚动像素增量；
/// 越靠近边缘速度越快，不在边缘区域返回 null。
double? timelineAutoScrollDelta({
  required double localDx,
  required double viewportWidth,
  double edgeZone = 64,
  double minStep = 3,
  double maxStep = 16,
}) {
  final rightEdge = viewportWidth - edgeZone;
  if (localDx <= edgeZone) {
    final intensity = ((edgeZone - localDx) / edgeZone).clamp(0.0, 1.0);
    return -(minStep + (maxStep - minStep) * intensity);
  }
  if (localDx >= rightEdge) {
    final intensity = ((localDx - rightEdge) / edgeZone).clamp(0.0, 1.0);
    return minStep + (maxStep - minStep) * intensity;
  }
  return null;
}

/// 根据内容坐标（已包含当前滚动偏移）求指针落在哪一段上。
int timelineDropIndex({
  required List<AudioClip> clips,
  required double contentX,
  double separatorWidth = 4,
  double horizontalPadding = 2,
}) {
  if (clips.isEmpty) return 0;
  var cursor = horizontalPadding;
  var target = clips.length - 1;
  for (var i = 0; i < clips.length; i++) {
    final width = timelineSegmentWidth(clips[i]);
    if (contentX < cursor + width + separatorWidth / 2) {
      target = i;
      break;
    }
    cursor += width + separatorWidth;
  }
  return target;
}
