/// 主轨道片段波形缩略图：仅绘制 [startMs, endMs] 对应的 peaks 切片
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

class ClipWaveform extends StatelessWidget {
  const ClipWaveform({
    super.key,
    required this.peaks,
    required this.startMs,
    required this.endMs,
    required this.durationMs,
    this.color,
  });

  final List<double> peaks;
  final int startMs;
  final int endMs;
  final int durationMs;
  /// 覆盖颜色（片段柔和色块内使用深色振幅）；为空时取主题主色
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return CustomPaint(
      painter: _ClipWaveformPainter(
        peaks: peaks,
        startMs: startMs,
        endMs: endMs,
        durationMs: durationMs,
        color: color ?? colorScheme.primary,
        muted: colorScheme.outlineVariant.withValues(alpha: 0.45),
      ),
      size: Size.infinite,
    );
  }
}

class _ClipWaveformPainter extends CustomPainter {
  const _ClipWaveformPainter({
    required this.peaks,
    required this.startMs,
    required this.endMs,
    required this.durationMs,
    required this.color,
    required this.muted,
  });

  final List<double> peaks;
  final int startMs;
  final int endMs;
  final int durationMs;
  final Color color;
  final Color muted;

  @override
  void paint(Canvas canvas, Size size) {
    if (peaks.isEmpty || durationMs <= 0) return;
    final startIndex = (startMs / durationMs * peaks.length).floor();
    final endIndex = (endMs / durationMs * peaks.length).ceil().clamp(
          startIndex + 1,
          peaks.length,
        );
    final count = endIndex - startIndex;
    final barWidth = size.width / count;
    final centerY = size.height / 2;
    final paint = Paint()..color = color..style = PaintingStyle.fill;
    for (var i = 0; i < count; i++) {
      final amplitude = peaks[startIndex + i].clamp(0.0, 1.0);
      final half = amplitude * size.height * 0.45;
      if (half < 0.5) continue;
      final left = i * barWidth;
      canvas.drawRect(
        Rect.fromLTRB(
          left,
          centerY - half,
          left + math.max(0.8, barWidth - 0.6),
          centerY + half,
        ),
        paint,
      );
    }
    canvas.drawLine(
      Offset(0, centerY),
      Offset(size.width, centerY),
      Paint()..color = muted..strokeWidth = 0.5,
    );
  }

  @override
  bool shouldRepaint(covariant _ClipWaveformPainter old) =>
      old.peaks != peaks ||
      old.startMs != startMs ||
      old.endMs != endMs ||
      old.durationMs != durationMs ||
      old.color != color ||
      old.muted != muted;
}
