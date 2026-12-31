/// 主轨道（剪映式水平单轨时间轴，常驻显示）
///
/// 多个片段按顺序首尾相接排在同一条水平轨道上，宽度按时长比例，
/// 每段使用不同柔和色区分；点击片段从底部弹出操作框编辑，
/// 长按片段拖动排序，拖到左右边缘时时间轴按距离平滑自动滚动。
/// 列表顺序即试听与导出顺序。
library;

import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/hand_drawn.dart';
import '../../../app/palette.dart';
import '../../../app/press_feedback.dart';
import '../../../core/utils/clip_timeline.dart';
import '../../../core/utils/time_formatter.dart';
import '../../../domain/models/audio_clip.dart';
import '../../../domain/models/audio_source.dart';
import '../../../infrastructure/player/timeline_preview_service.dart';
import '../../splice/splice_provider.dart';
import 'clip_edit_panel.dart';
import 'clip_waveform.dart';

class MainTrack extends ConsumerStatefulWidget {
  const MainTrack({super.key});

  @override
  ConsumerState<MainTrack> createState() => _MainTrackState();
}

class _MainTrackState extends ConsumerState<MainTrack> {
  final ScrollController _scrollController = ScrollController();
  final GlobalKey _listKey = GlobalKey();

  /// 拖到距可视区左右边缘该像素范围内开始自动滚动
  static const double kEdgeZone = 64;
  static const Duration kDragDelay = Duration(milliseconds: 220);

  Timer? _autoScrollTimer;
  int? _draggingIndex;
  int? _dropIndex;
  Offset? _pointerPosition;
  Offset? _feedbackPosition;
  OverlayEntry? _dragOverlay;

  @override
  void dispose() {
    _cancelDrag(notify: false);
    _scrollController.dispose();
    super.dispose();
  }

  void _cancelDrag({bool notify = true}) {
    _autoScrollTimer?.cancel();
    _autoScrollTimer = null;
    final overlay = _dragOverlay;
    _dragOverlay = null;
    overlay?.remove();
    _pointerPosition = null;
    _feedbackPosition = null;
    _draggingIndex = null;
    _dropIndex = null;
    if (notify && mounted) setState(() {});
  }

  void _startDrag(
    int index,
    Offset globalPosition,
    List<AudioClip> clips,
    Brightness brightness,
  ) {
    _cancelDrag(notify: false);
    hapticLongPress();
    _draggingIndex = index;
    _dropIndex = index;
    _pointerPosition = globalPosition;
    _feedbackPosition = globalPosition;
    setState(() {});

    final clip = clips[index];
    final source = ref.read(spliceProvider).sourceOf(clip);
    final width = timelineSegmentWidth(clip);
    final entry = OverlayEntry(
      builder: (_) {
        // 松手时 OverlayEntry 的移除在帧末生效，期间可能仍被重建，需避免空指针
        final position = _feedbackPosition;
        if (position == null) return const SizedBox.shrink();
        return Positioned(
          left: position.dx - width / 2,
          top: position.dy - 44,
          child: IgnorePointer(
            child: Material(
              elevation: 8,
              borderRadius: BorderRadius.circular(8),
              child: _TimelineSegment(
                index: index,
                clip: clip,
                sourceName: source?.originalName ?? '源文件已失效',
                peaks: source?.peaks ?? const [],
                durationMs: source?.durationMs ?? clip.endMs,
                width: width,
                brightness: brightness,
                isActive: true,
                isDropTarget: false,
              ),
            ),
          ),
        );
      },
    );
    Overlay.of(context, rootOverlay: true).insert(entry);
    _dragOverlay = entry;

    // 指针停在边缘不动时也要持续平滑滚动并实时更新落点
    _autoScrollTimer = Timer.periodic(const Duration(milliseconds: 16), (_) {
      _tickAutoScroll();
    });
  }

  void _updateDrag(Offset globalPosition) {
    _pointerPosition = globalPosition;
    _feedbackPosition = globalPosition;
    _dragOverlay?.markNeedsBuild();
    _updateDropIndex();
  }

  void _endDrag() {
    final from = _draggingIndex;
    final to = _dropIndex;
    _cancelDrag();
    if (from != null && to != null && from != to) {
      ref.read(spliceProvider.notifier).moveClipTo(from, to);
    }
  }

  void _tickAutoScroll() {
    final position = _pointerPosition;
    final renderObject = _listKey.currentContext?.findRenderObject();
    if (position == null ||
        renderObject is! RenderBox ||
        !renderObject.hasSize ||
        !_scrollController.hasClients) {
      return;
    }
    final local = renderObject.globalToLocal(position);
    final scroll = _scrollController.position;
    final delta = timelineAutoScrollDelta(
      localDx: local.dx,
      viewportWidth: renderObject.size.width,
      edgeZone: kEdgeZone,
    );
    if (delta != null) {
      final next = (scroll.pixels + delta).clamp(
        scroll.minScrollExtent,
        scroll.maxScrollExtent,
      );
      if (next != scroll.pixels) {
        _scrollController.jumpTo(next);
      }
    }
    _updateDropIndex();
  }

  /// 根据指针全局坐标与当前滚动偏移，解析光标落在哪一段上
  void _updateDropIndex() {
    if (!mounted) return;
    final position = _pointerPosition;
    if (position == null) return;
    final renderObject = _listKey.currentContext?.findRenderObject();
    if (renderObject is! RenderBox || !renderObject.hasSize) return;
    final clips = ref.read(spliceProvider).clips;
    if (clips.isEmpty) return;

    final local = renderObject.globalToLocal(position);
    final target = timelineDropIndex(
      clips: clips,
      contentX: local.dx + _scrollController.offset,
    );
    if (target != _dropIndex) {
      setState(() => _dropIndex = target);
    }
  }

  @override
  Widget build(BuildContext context) {
    final splice = ref.watch(spliceProvider);
    final notifier = ref.read(spliceProvider.notifier);
    final clips = splice.clips;
    final brightness = Theme.of(context).brightness;
    final timelineState = splice.timelineState;

    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 18),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          SketchBox(
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text('主轨道', style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(width: 8),
                    Text(
                      '${clips.length} 段 · ${formatMillis(splice.totalDurationMs)}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    const Spacer(),
                    if (clips.isNotEmpty) ...[
                      TextButton.icon(
                        onPressed: notifier.toggleTimelinePlayback,
                        icon: Icon(_playIcon(timelineState)),
                        label: Text(_playLabel(timelineState)),
                      ),
                      if (timelineState == TimelinePlaybackState.loading)
                        Text(
                          '${(splice.timelineRenderProgress * 100).round()}%',
                          style: Theme.of(context).textTheme.labelSmall,
                        ),
                      TextButton(
                        onPressed: notifier.clear,
                        child: const Text('清空'),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                if (clips.isEmpty)
                  Container(
                    height: 76,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      border: Border.all(color: Color(0x662E2A24), width: 1.6),
                      borderRadius: BorderRadius.circular(8),
                    ),
                  )
                else
                  SizedBox(
                    height: 100,
                    child: ListView.separated(
                      key: _listKey,
                      controller: _scrollController,
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      itemCount: clips.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 4),
                      itemBuilder: (context, index) {
                        final clip = clips[index];
                        final source = splice.sourceOf(clip);
                        final isActive =
                            splice.isPlayingClip(clip.clipId) ||
                            splice.isTimelineClipActive(clip.clipId);
                        final isDropTarget =
                            _draggingIndex != null &&
                            _draggingIndex != index &&
                            _dropIndex == index;
                        final body = _TimelineSegment(
                          index: index,
                          clip: clip,
                          sourceName: source?.originalName ?? '源文件已失效',
                          peaks: source?.peaks ?? const [],
                          durationMs: source?.durationMs ?? clip.endMs,
                          width: timelineSegmentWidth(clip),
                          brightness: brightness,
                          isActive: isActive,
                          isDropTarget: isDropTarget,
                        );
                        return PressFeedback(
                          enabled: _draggingIndex == null,
                          scale: 0.96,
                          child: RawGestureDetector(
                            gestures: <Type, GestureRecognizerFactory>{
                              TapGestureRecognizer:
                                  GestureRecognizerFactoryWithHandlers<
                                    TapGestureRecognizer
                                  >(
                                    () => TapGestureRecognizer(),
                                    (instance) => instance.onTap = () =>
                                        showClipEditSheet(
                                          context,
                                          ref,
                                          clip.clipId,
                                        ),
                                  ),
                              LongPressGestureRecognizer:
                                  GestureRecognizerFactoryWithHandlers<
                                    LongPressGestureRecognizer
                                  >(
                                    () => LongPressGestureRecognizer(
                                      duration: kDragDelay,
                                    ),
                                    (instance) {
                                      instance.onLongPressStart = (details) =>
                                          _startDrag(
                                            index,
                                            details.globalPosition,
                                            clips,
                                            brightness,
                                          );
                                      instance.onLongPressMoveUpdate = (
                                        details,
                                      ) => _updateDrag(details.globalPosition);
                                      instance.onLongPressEnd = (_) =>
                                          _endDrag();
                                      instance.onLongPressCancel = () =>
                                          _cancelDrag();
                                    },
                                  ),
                            },
                            child: Opacity(
                              opacity: _draggingIndex == index ? 0.35 : 1,
                              child: body,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                if (clips.isNotEmpty && splice.timelineSynthesized) ...[
                  const SizedBox(height: 10),
                  _TimelineIntegratedBar(
                    key: const ValueKey('timeline_integrated_bar'),
                    clips: clips,
                    sources: splice.sources,
                    positionMs: splice.timelinePositionMs,
                    totalDurationMs: splice.totalDurationMs,
                    onSeek: (ms) => unawaited(notifier.seekTimeline(ms)),
                  ),
                ],
              ],
            ),
          ),
          const Positioned(top: -12, left: 26, child: PushPin(size: 18)),
        ],
      ),
    );
  }

  static IconData _playIcon(TimelinePlaybackState state) {
    switch (state) {
      case TimelinePlaybackState.loading:
        return Icons.hourglass_top;
      case TimelinePlaybackState.playing:
        return Icons.pause;
      case TimelinePlaybackState.paused:
      case TimelinePlaybackState.idle:
        return Icons.play_arrow;
    }
  }

  static String _playLabel(TimelinePlaybackState state) {
    switch (state) {
      case TimelinePlaybackState.loading:
        return '合成中';
      case TimelinePlaybackState.playing:
        return '暂停';
      case TimelinePlaybackState.paused:
        return '继续';
      case TimelinePlaybackState.idle:
        return '试听';
    }
  }
}

/// 主轨道整合条：把分隔的片段波形按时长拼成一条连续波形，
/// 仅主轨道试听合成完成后显示；片段发生改变时隐藏，重新试听合成后再次显示。
/// 叠加播放进度与可拖动游标，拖动到哪就定位（播放中继续播放）到哪。
class _TimelineIntegratedBar extends StatefulWidget {
  const _TimelineIntegratedBar({
    super.key,
    required this.clips,
    required this.sources,
    required this.positionMs,
    required this.totalDurationMs,
    required this.onSeek,
  });

  final List<AudioClip> clips;
  final Map<String, AudioSource> sources;
  final int positionMs;
  final int totalDurationMs;
  final ValueChanged<int> onSeek;

  @override
  State<_TimelineIntegratedBar> createState() => _TimelineIntegratedBarState();
}

class _TimelineIntegratedBarState extends State<_TimelineIntegratedBar> {
  double? _dragMs;
  double _barWidth = 1;

  int get _shownMs => (_dragMs ?? widget.positionMs.toDouble()).round().clamp(
    0,
    widget.totalDurationMs <= 0 ? 0 : widget.totalDurationMs,
  );

  void _updateDrag(double localDx) {
    if (widget.totalDurationMs <= 0 || _barWidth <= 0) return;
    final fraction = (localDx / _barWidth).clamp(0.0, 1.0);
    setState(() {
      _dragMs = fraction * widget.totalDurationMs;
    });
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final ink = HandDrawn.inkOf(brightness);
    final colorScheme = Theme.of(context).colorScheme;
    final total = widget.totalDurationMs;
    final position = _shownMs;
    final progress = total <= 0 ? 0.0 : position / total;
    final peaks = mergeTimelinePeaks(widget.clips, widget.sources);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          label: '主轨道合成整合条，拖动可定位播放进度',
          child: LayoutBuilder(
            builder: (context, constraints) {
              _barWidth = constraints.maxWidth;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: (details) =>
                    _updateDrag(details.localPosition.dx),
                onHorizontalDragUpdate: (details) =>
                    _updateDrag(details.localPosition.dx),
                onHorizontalDragEnd: (_) {
                  final target = _shownMs;
                  setState(() => _dragMs = null);
                  widget.onSeek(target);
                },
                onHorizontalDragCancel: () {
                  if (_dragMs != null) setState(() => _dragMs = null);
                },
                child: Container(
                  height: 46,
                  decoration: BoxDecoration(
                    color: brightness == Brightness.dark
                        ? Colors.black.withValues(alpha: 0.24)
                        : Colors.white.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: ink, width: 1.6),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: CustomPaint(
                    painter: _IntegratedBarPainter(
                      peaks: peaks,
                      progress: progress.toDouble(),
                      barColor: ink.withValues(alpha: 0.72),
                      playedColor: colorScheme.primary,
                      cursorColor: ink,
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            Text(
              '合成进度',
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: ink.withValues(alpha: 0.7)),
            ),
            const Spacer(),
            Text(
              '${formatMillis(position)} / ${formatMillis(total)}',
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: ink.withValues(alpha: 0.8)),
            ),
          ],
        ),
      ],
    );
  }
}

class _IntegratedBarPainter extends CustomPainter {
  const _IntegratedBarPainter({
    required this.peaks,
    required this.progress,
    required this.barColor,
    required this.playedColor,
    required this.cursorColor,
  });

  final List<double> peaks;
  final double progress;
  final Color barColor;
  final Color playedColor;
  final Color cursorColor;

  @override
  void paint(Canvas canvas, Size size) {
    final centerY = size.height / 2;
    if (peaks.isEmpty) {
      canvas.drawLine(
        Offset(0, centerY),
        Offset(size.width, centerY),
        Paint()
          ..color = barColor.withValues(alpha: 0.4)
          ..strokeWidth = 1,
      );
    } else {
      final barWidth = size.width / peaks.length;
      final inset = barWidth > 3 ? 0.8 : 0.0;
      final maxHalfHeight = size.height * 0.42;
      final paint = Paint()..style = PaintingStyle.fill;
      for (var i = 0; i < peaks.length; i++) {
        final amplitude = peaks[i].clamp(0.0, 1.0);
        final halfHeight = amplitude * maxHalfHeight;
        if (halfHeight < 0.5) continue;
        final fraction = (i + 0.5) / peaks.length;
        paint.color = fraction <= progress
            ? playedColor.withValues(alpha: 0.9)
            : barColor.withValues(alpha: 0.55);
        final left = i * barWidth;
        final right = (left + barWidth - inset)
            .clamp(left + 0.8, size.width)
            .toDouble();
        canvas.drawRRect(
          RRect.fromLTRBR(
            left,
            centerY - halfHeight,
            right,
            centerY + halfHeight,
            const Radius.circular(1),
          ),
          paint,
        );
      }
    }

    final cursorX = progress.clamp(0.0, 1.0) * size.width;
    canvas.drawLine(
      Offset(cursorX, 0),
      Offset(cursorX, size.height),
      Paint()
        ..color = cursorColor
        ..strokeWidth = 2.5,
    );
    canvas.drawCircle(
      Offset(cursorX, centerY),
      5,
      Paint()..color = cursorColor,
    );
    canvas.drawCircle(
      Offset(cursorX, centerY),
      2.2,
      Paint()..color = playedColor,
    );
  }

  @override
  bool shouldRepaint(covariant _IntegratedBarPainter oldDelegate) =>
      oldDelegate.peaks != peaks ||
      oldDelegate.progress != progress ||
      oldDelegate.barColor != barColor ||
      oldDelegate.playedColor != playedColor ||
      oldDelegate.cursorColor != cursorColor;
}

class _TimelineSegment extends StatelessWidget {
  const _TimelineSegment({
    required this.index,
    required this.clip,
    required this.sourceName,
    required this.peaks,
    required this.durationMs,
    required this.width,
    required this.brightness,
    required this.isActive,
    this.isDropTarget = false,
  });

  final int index;
  final AudioClip clip;
  final String sourceName;
  final List<double> peaks;
  final int durationMs;
  final double width;
  final Brightness brightness;
  final bool isActive;
  final bool isDropTarget;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final fill = ClipPalette.fill(index, brightness);
    final textColor = ClipPalette.text(brightness);
    final waveColor = textColor.withValues(alpha: 0.72);
    final highlight = isActive || isDropTarget;
    final ink = HandDrawn.inkOf(brightness);

    return Container(
      width: width,
      height: 88,
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: highlight ? colorScheme.primary : ink,
          width: highlight ? 3 : 2,
        ),
        boxShadow: highlight
            ? HandDrawn.hardShadow(brightness, offset: const Offset(2, 2))
            : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: textColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(3),
                ),
                child: Text(
                  '${index + 1}',
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(color: textColor, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  sourceName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium
                      ?.copyWith(color: textColor, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Expanded(
            child: ClipWaveform(
              peaks: peaks,
              startMs: clip.startMs,
              endMs: clip.endMs,
              durationMs: durationMs,
              color: waveColor,
            ),
          ),
          Text(
            formatMillis(clip.durationMs),
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: textColor),
          ),
        ],
      ),
    );
  }
}
