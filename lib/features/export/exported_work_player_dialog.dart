/// 导出作品播放器弹框：复古磁带随身听样式
///
/// 磁带窗内双卷轴随播放进度旋转；机身提供磁带计数屏进度条（可拖动）、
/// 当前/总时长与实体机键播放/暂停/继续；仅点击关闭按钮才能关闭（点弹窗外、
/// 系统返回键/手势均不关闭），关闭时立即停止播放。
library;

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/hand_drawn.dart';
import '../../app/press_feedback.dart';
import '../../core/errors/app_exception.dart';
import '../../core/utils/app_toast.dart';
import '../../core/utils/time_formatter.dart';
import '../../domain/models/exported_work.dart';
import 'exported_work_playback_provider.dart';

/// 弹出播放器弹框并自动播放；仅点击关闭按钮关闭，关闭后停止播放
Future<void> showExportedWorkPlayerDialog(
  BuildContext context,
  WidgetRef ref,
  ExportedWork work,
) async {
  if (!File(work.appPath).existsSync()) {
    if (context.mounted) AppToast.show(context, '导出文件已不存在');
    return;
  }
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ExportedWorkPlayerDialog(work: work),
  );
  await ref.read(exportedWorkPlaybackProvider.notifier).stop();
}

class ExportedWorkPlayerDialog extends ConsumerStatefulWidget {
  const ExportedWorkPlayerDialog({super.key, required this.work});

  final ExportedWork work;

  @override
  ConsumerState<ExportedWorkPlayerDialog> createState() =>
      _ExportedWorkPlayerDialogState();
}

class _ExportedWorkPlayerDialogState
    extends ConsumerState<ExportedWorkPlayerDialog> {
  double? _dragMs;

  int get _durationMs =>
      widget.work.durationMs > 0 ? widget.work.durationMs : 1000;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_startPlayback());
    });
  }

  Future<void> _startPlayback() async {
    try {
      await ref.read(exportedWorkPlaybackProvider.notifier).play(widget.work);
    } on AppException catch (e) {
      if (!mounted) return;
      AppToast.show(context, e.message);
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      AppToast.show(context, '播放失败，请重试：$e');
      Navigator.of(context).pop();
    }
  }

  Future<void> _togglePlay(ExportedWorkPlaybackState playback) async {
    final notifier = ref.read(exportedWorkPlaybackProvider.notifier);
    try {
      if (playback.workId == widget.work.id && playback.isPlaying) {
        await notifier.pause();
      } else if (playback.workId == widget.work.id && playback.isPaused) {
        await notifier.resume();
      } else {
        await notifier.play(widget.work);
      }
    } on AppException catch (e) {
      if (mounted) AppToast.show(context, e.message);
    } catch (e) {
      if (mounted) AppToast.show(context, '播放失败，请重试：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final playback = ref.watch(exportedWorkPlaybackProvider);
    final isCurrent = playback.workId == widget.work.id;
    final isPlaying = isCurrent && playback.isPlaying;
    final isLoading = isCurrent && playback.isLoading;
    final isPaused = isCurrent && playback.isPaused;
    final rawPosition = isCurrent ? playback.positionMs : 0;
    final displayMs = (_dragMs ?? rawPosition.toDouble()).round().clamp(
      0,
      _durationMs,
    );
    final brightness = Theme.of(context).brightness;
    final noteYellow = brightness == Brightness.dark
        ? HandDrawn.darkNotes[0]
        : HandDrawn.noteYellow;
    const noteInk = HandDrawn.noteInk;
    final progress = _durationMs <= 0
        ? 0.0
        : (displayMs / _durationMs).clamp(0.0, 1.0).toDouble();

    return PopScope(
      canPop: false,
      child: Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 22, vertical: 24),
        child: SingleChildScrollView(
          child: SketchBox(
            fill: noteYellow,
            radius: 22,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: noteInk,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'TAPE · SIDE A',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: noteYellow,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '磁带随身听',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: noteInk,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close, color: noteInk),
                      tooltip: '关闭',
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                // 磁带窗：双卷轴随播放进度旋转
                Container(
                  height: 132,
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: noteInk.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: noteInk, width: 2),
                  ),
                  child: CustomPaint(
                    painter: _CassettePainter(progress: progress),
                    child: const SizedBox.expand(),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  widget.work.fileName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(color: noteInk, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  '${widget.work.formatLabel} · ${widget.work.bitrate.value} kbps',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: noteInk.withValues(alpha: 0.72)),
                ),
                const SizedBox(height: 10),
                // 磁带计数屏：进度条 + 当前/总时长
                Container(
                  padding: const EdgeInsets.fromLTRB(10, 2, 10, 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF8E4),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: noteInk, width: 1.8),
                    boxShadow: [
                      BoxShadow(
                        color: noteInk.withValues(alpha: 0.18),
                        offset: const Offset(0, 2),
                        blurRadius: 0,
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 6,
                          thumbShape: const RoundSliderThumbShape(
                            enabledThumbRadius: 9,
                          ),
                        ),
                        child: Slider(
                          value: displayMs.toDouble(),
                          min: 0,
                          max: _durationMs.toDouble(),
                          onChanged: isCurrent
                              ? (value) => setState(() => _dragMs = value)
                              : null,
                          onChangeEnd: isCurrent
                              ? (value) {
                                  final target = value.round();
                                  setState(() => _dragMs = null);
                                  unawaited(
                                    ref
                                        .read(
                                          exportedWorkPlaybackProvider.notifier,
                                        )
                                        .seek(target),
                                  );
                                }
                              : null,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Row(
                          children: [
                            Text(
                              formatMillis(displayMs),
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    color: noteInk,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                            const Spacer(),
                            Text(
                              formatMillis(_durationMs),
                              style: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    color: noteInk,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                // 机键区：主播放键 + 两侧音孔
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _SpeakerGrille(color: noteInk.withValues(alpha: 0.55)),
                    const SizedBox(width: 14),
                    PressFeedback(
                      scale: 0.94,
                      child: FilledButton.icon(
                        onPressed: isLoading
                            ? null
                            : () => _togglePlay(playback),
                        style: FilledButton.styleFrom(
                          backgroundColor: noteInk,
                          foregroundColor: noteYellow,
                          side: const BorderSide(color: noteInk, width: 2),
                          minimumSize: const Size(128, 46),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: const BorderSide(color: noteInk, width: 2),
                          ),
                        ),
                        icon: Icon(
                          isLoading
                              ? Icons.hourglass_top
                              : isPlaying
                              ? Icons.pause
                              : Icons.play_arrow,
                        ),
                        label: Text(
                          isLoading
                              ? '加载中'
                              : isPlaying
                              ? '暂停'
                              : isPaused
                              ? '继续'
                              : '播放',
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    _SpeakerGrille(color: noteInk.withValues(alpha: 0.55)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 机身两侧的小音孔装饰
class _SpeakerGrille extends StatelessWidget {
  const _SpeakerGrille({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(
        4,
        (index) => Container(
          width: 26,
          height: 2.2,
          margin: const EdgeInsets.symmetric(vertical: 2),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(1.1),
          ),
        ),
      ),
    );
  }
}

/// 复古磁带绘制：磁带壳、标签纸、双卷轴（随播放进度旋转）与底部磁头窗
class _CassettePainter extends CustomPainter {
  const _CassettePainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    const ink = HandDrawn.noteInk;
    const shell = Color(0xFF3A332B);
    const labelPaper = Color(0xFFFFF6E0);
    const spoolYellow = HandDrawn.noteYellow;
    final shellRect = Offset.zero & size;
    final shellRRect = RRect.fromRectAndRadius(
      shellRect,
      const Radius.circular(12),
    );
    canvas.drawRRect(shellRRect, Paint()..color = shell);
    canvas.drawRRect(
      shellRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = ink
        ..strokeWidth = 2,
    );

    // 标签纸
    final labelRect = Rect.fromLTRB(
      16,
      12,
      size.width - 16,
      size.height * 0.42,
    );
    final labelRRect = RRect.fromRectAndRadius(
      labelRect,
      const Radius.circular(6),
    );
    canvas.drawRRect(labelRRect, Paint()..color = labelPaper);
    canvas.drawRRect(
      labelRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = ink
        ..strokeWidth = 1.6,
    );
    // 标签上的手绘横线
    final linePaint = Paint()
      ..color = ink.withValues(alpha: 0.35)
      ..strokeWidth = 1.4;
    for (var i = 0; i < 2; i++) {
      final y = labelRect.top + 9 + i * 8.0;
      canvas.drawLine(
        Offset(labelRect.left + 10, y),
        Offset(labelRect.right - 26 - i * 18, y),
        linePaint,
      );
    }
    // 标签右侧手绘圆点装饰
    canvas.drawCircle(
      Offset(labelRect.right - 16, labelRect.top + 12),
      3.2,
      Paint()..color = HandDrawn.noteRed,
    );

    // 磁带窗（卷轴区）
    final windowRect = Rect.fromLTRB(
      30,
      size.height * 0.45,
      size.width - 30,
      size.height - 16,
    );
    final windowRRect = RRect.fromRectAndRadius(
      windowRect,
      const Radius.circular(14),
    );
    canvas.drawRRect(windowRRect, Paint()..color = const Color(0xFF221D18));
    canvas.drawRRect(
      windowRRect,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = ink
        ..strokeWidth = 1.8,
    );

    final centerY = windowRect.center.dy;
    final reelRadius = (windowRect.height * 0.34).clamp(12.0, 26.0).toDouble();
    final leftCenter = Offset(size.width * 0.35, centerY);
    final rightCenter = Offset(size.width * 0.65, centerY);
    final angle = progress * math.pi * 4;

    _drawReel(canvas, leftCenter, reelRadius, angle, ink, spoolYellow);
    _drawReel(canvas, rightCenter, reelRadius, -angle, ink, spoolYellow);

    // 两卷轴间磁带线
    canvas.drawLine(
      Offset(leftCenter.dx + reelRadius * 0.55, centerY),
      Offset(rightCenter.dx - reelRadius * 0.55, centerY),
      Paint()
        ..color = labelPaper.withValues(alpha: 0.35)
        ..strokeWidth = 2,
    );

    // 底部磁头窗小梯形
    final headPath = Path()
      ..moveTo(size.width / 2 - 18, size.height - 2)
      ..lineTo(size.width / 2 - 12, size.height - 12)
      ..lineTo(size.width / 2 + 12, size.height - 12)
      ..lineTo(size.width / 2 + 18, size.height - 2)
      ..close();
    canvas.drawPath(headPath, Paint()..color = ink.withValues(alpha: 0.55));
  }

  void _drawReel(
    Canvas canvas,
    Offset center,
    double radius,
    double angle,
    Color ink,
    Color spoolColor,
  ) {
    canvas.drawCircle(center, radius, Paint()..color = const Color(0xFF4A4033));
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = spoolColor
        ..strokeWidth = 2,
    );
    canvas.drawCircle(center, radius * 0.46, Paint()..color = spoolColor);
    canvas.drawCircle(
      center,
      radius * 0.46,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = ink
        ..strokeWidth = 1.4,
    );
    // 卷轴辐条
    final spokePaint = Paint()
      ..color = ink
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 6; i++) {
      final theta = angle + i * math.pi / 3;
      final inner = radius * 0.2;
      final outer = radius * 0.4;
      canvas.drawLine(
        center + Offset(math.cos(theta) * inner, math.sin(theta) * inner),
        center + Offset(math.cos(theta) * outer, math.sin(theta) * outer),
        spokePaint,
      );
    }
    canvas.drawCircle(center, radius * 0.14, Paint()..color = ink);
  }

  @override
  bool shouldRepaint(covariant _CassettePainter oldDelegate) =>
      oldDelegate.progress != progress;
}
