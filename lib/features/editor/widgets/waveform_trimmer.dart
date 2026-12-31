/// 自研波形图与双滑块裁剪组件（对应需求文档 2.3 / 2.5 节、F-03 / F-04 / F-05）
///
/// 技术要点：
/// - CustomPainter 绘制波形柱、选区遮罩、左右滑块手柄与播放游标（避免第三方库与手势冲突）
/// - RepaintBoundary 隔离局部重绘，保证 >= 55fps（文档 5.3 性能指标）
/// - 手势：只有按住左右边界条（带加宽触摸区）才能调整选区；点击/拖动波形其他位置不改动选区；
///   播放游标（cursorMs 非空且提供 onCursorChanged）可按住拖动 seek，拖动到哪就定位/播放到哪
/// - 手势坐标 x → 毫秒映射后由 clip_range 钳制（start < end，最小 500ms）
library;

import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme.dart';
import '../../../core/constants/audio_constants.dart';
import '../../../core/utils/clip_range.dart';

enum _Handle { start, end }

class WaveformTrimmer extends StatefulWidget {
  /// 归一化波形振幅数组 [0.0 .. 1.0]
  final List<double> peaks;
  final int startMs;
  final int endMs;

  /// 音频总时长，用于把选区映射到柱子下标与滑块位置
  final int durationMs;

  /// 播放游标绝对位置（毫秒）；为 null 时不绘制游标
  final int? cursorMs;

  /// 波形区域高度（副轨道可传更小值）
  final double height;
  final ValueChanged<int>? onStartChanged;
  final ValueChanged<int>? onEndChanged;

  /// 拖动播放游标时回调目标位置（绝对毫秒）；为 null 时游标不可拖动
  final ValueChanged<int>? onCursorChanged;

  /// 左/右边界条颜色，默认起点暖橙、终点青绿以便区分
  final Color? startHandleColor;
  final Color? endHandleColor;

  const WaveformTrimmer({
    super.key,
    required this.peaks,
    required this.startMs,
    required this.endMs,
    required this.durationMs,
    this.cursorMs,
    this.height = 160,
    this.onStartChanged,
    this.onEndChanged,
    this.onCursorChanged,
    this.startHandleColor,
    this.endHandleColor,
  });

  @override
  State<WaveformTrimmer> createState() => _WaveformTrimmerState();
}

class _WaveformTrimmerState extends State<WaveformTrimmer> {
  /// 边界条触摸半宽（视觉宽 5px，加宽到 16px 便于按住）
  static const double _handleHitHalfWidth = 16.0;

  /// 播放游标触摸半宽（与边界条同为 16px，重叠时按落点距离就近响应）
  static const double _cursorHitHalfWidth = 16.0;

  /// 拖动游标时 seek 节流间隔
  static const Duration _seekThrottle = Duration(milliseconds: 60);

  _Handle? _activeHandle;
  bool _cursorActive = false;
  int? _dragCursorMs;
  DateTime? _lastSeekAt;

  /// 手指按下瞬间的横坐标与组件宽度（拖动识别时游标可能已移动，命中判定用按下位置）
  double? _downDx;
  double _downWidth = 0;

  double _xOf(int ms, double width) =>
      widget.durationMs <= 0 ? 0 : (ms / widget.durationMs) * width;

  int _msAt(double dx, double width) =>
      msFromWaveformX(dx, width: width, durationMs: widget.durationMs);

  void _updateHandle(double dx, double width) {
    final active = _activeHandle;
    if (active == null || widget.durationMs <= 0) return;
    final ms = _msAt(dx, width);
    if (active == _Handle.start) {
      final clamped = clampStartMs(ms, endMs: widget.endMs);
      if (clamped != widget.startMs) widget.onStartChanged?.call(clamped);
    } else {
      final clamped = clampEndMs(
        ms,
        durationMs: widget.durationMs,
        startMs: widget.startMs,
      );
      if (clamped != widget.endMs) widget.onEndChanged?.call(clamped);
    }
  }

  void _emitCursorSeek(int ms, {bool force = false}) {
    final callback = widget.onCursorChanged;
    if (callback == null) return;
    final now = DateTime.now();
    if (!force &&
        _lastSeekAt != null &&
        now.difference(_lastSeekAt!) < _seekThrottle) {
      return;
    }
    _lastSeekAt = now;
    callback(ms);
  }

  void _onDragDown(DragDownDetails details) {
    _downDx = details.localPosition.dx;
    _downWidth = context.size?.width ?? 0;
  }

  void _onDragStart(DragStartDetails details) {
    final width = _downWidth > 0 ? _downWidth : (context.size?.width ?? 0);
    if (width <= 0) return;
    final dx = _downDx ?? details.localPosition.dx;
    final startX = _xOf(widget.startMs, width);
    final endX = _xOf(widget.endMs, width);
    final startDist = (dx - startX).abs();
    final endDist = (dx - endX).abs();
    final cursor = widget.cursorMs;
    final cursorDraggable =
        cursor != null &&
        widget.onCursorChanged != null &&
        widget.durationMs > 0;
    final cursorDist = cursorDraggable
        ? (dx - _xOf(cursor, width)).abs()
        : null;

    // 就近优先：边界条与播放游标同在命中范围时，谁离手指落点更近就响应谁
    double? bestDist;
    _Handle? handle;
    var cursorTarget = false;
    if (startDist <= _handleHitHalfWidth) {
      bestDist = startDist;
      handle = _Handle.start;
    }
    if (endDist <= _handleHitHalfWidth &&
        (bestDist == null || endDist < bestDist)) {
      bestDist = endDist;
      handle = _Handle.end;
    }
    if (cursorDraggable &&
        cursorDist! <= _cursorHitHalfWidth &&
        (bestDist == null || cursorDist < bestDist)) {
      bestDist = cursorDist;
      handle = null;
      cursorTarget = true;
    }

    if (handle != null) {
      _activeHandle = handle;
      _cursorActive = false;
      _dragCursorMs = null;
      setState(() {});
      return;
    }
    if (cursorTarget) {
      _cursorActive = true;
      _activeHandle = null;
      final target = _msAt(dx, width).clamp(0, widget.durationMs);
      _dragCursorMs = target;
      setState(() {});
      _emitCursorSeek(target, force: true);
      return;
    }
    // 点击/拖动波形其他位置不产生任何选区或游标变化
    _activeHandle = null;
    _cursorActive = false;
    _dragCursorMs = null;
  }

  void _onDragUpdate(DragUpdateDetails details) {
    final width = context.size?.width ?? 0;
    if (width <= 0 || widget.durationMs <= 0) return;
    if (_activeHandle != null) {
      _updateHandle(details.localPosition.dx, width);
      return;
    }
    if (!_cursorActive) return;
    final target = _msAt(
      details.localPosition.dx,
      width,
    ).clamp(0, widget.durationMs);
    if (target != _dragCursorMs) {
      setState(() => _dragCursorMs = target);
    }
    _emitCursorSeek(target);
  }

  void _endDrag() {
    if (_cursorActive) {
      final target = _dragCursorMs;
      if (target != null) _emitCursorSeek(target, force: true);
    }
    if (_activeHandle != null || _cursorActive || _dragCursorMs != null) {
      setState(() {
        _activeHandle = null;
        _cursorActive = false;
        _dragCursorMs = null;
      });
    }
    _lastSeekAt = null;
    _downDx = null;
    _downWidth = 0;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    final startHandleColor =
        widget.startHandleColor ?? AppTheme.selectionStartHandle(brightness);
    final endHandleColor =
        widget.endHandleColor ?? AppTheme.selectionEndHandle(brightness);
    final effectiveCursor = _dragCursorMs ?? widget.cursorMs;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      dragStartBehavior: DragStartBehavior.down,
      onHorizontalDragDown: _onDragDown,
      onHorizontalDragStart: _onDragStart,
      onHorizontalDragUpdate: _onDragUpdate,
      onHorizontalDragEnd: (_) => _endDrag(),
      onHorizontalDragCancel: _endDrag,
      child: Semantics(
        label:
            '波形裁剪，起点 ${widget.startMs} 毫秒，终点 ${widget.endMs} 毫秒，'
            '最小区间 $kMinClipDurationMs 毫秒',
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _WaveformPainter(
              peaks: widget.peaks,
              startMs: widget.startMs,
              endMs: widget.endMs,
              durationMs: widget.durationMs,
              cursorMs: effectiveCursor,
              activeHandle: _activeHandle,
              selectedColor: colorScheme.primary,
              startHandleColor: startHandleColor,
              endHandleColor: endHandleColor,
              mutedColor: colorScheme.outlineVariant,
              maskColor: colorScheme.surface,
              handleColor: colorScheme.onPrimary,
              borderColor: colorScheme.outline,
              cursorColor: colorScheme.surface,
              cursorBorderColor: colorScheme.onSurface,
            ),
            size: Size(double.infinity, widget.height),
          ),
        ),
      ),
    );
  }
}

class _WaveformPainter extends CustomPainter {
  final List<double> peaks;
  final int startMs;
  final int endMs;
  final int durationMs;
  final int? cursorMs;
  final _Handle? activeHandle;
  final Color selectedColor;
  final Color startHandleColor;
  final Color endHandleColor;
  final Color mutedColor;
  final Color maskColor;
  final Color handleColor;
  final Color borderColor;
  final Color cursorColor;
  final Color cursorBorderColor;

  const _WaveformPainter({
    required this.peaks,
    required this.startMs,
    required this.endMs,
    required this.durationMs,
    required this.cursorMs,
    required this.activeHandle,
    required this.selectedColor,
    required this.startHandleColor,
    required this.endHandleColor,
    required this.mutedColor,
    required this.maskColor,
    required this.handleColor,
    required this.borderColor,
    required this.cursorColor,
    required this.cursorBorderColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final centerY = size.height / 2;
    final startX = durationMs <= 0 ? 0.0 : (startMs / durationMs) * size.width;
    final endX = durationMs <= 0
        ? size.width
        : (endMs / durationMs) * size.width;

    // 中线
    canvas.drawLine(
      Offset(0, centerY),
      Offset(size.width, centerY),
      Paint()
        ..color = mutedColor.withValues(alpha: 0.5)
        ..strokeWidth = 1,
    );

    if (peaks.isEmpty) return;
    assert(kMinClipDurationMs == 500);

    final paint = Paint()..style = PaintingStyle.fill;
    final barWidth = size.width / peaks.length;
    final inset = barWidth > 3 ? 0.8 : 0.0;
    final maxHalfHeight = size.height * 0.42;

    for (var i = 0; i < peaks.length; i++) {
      final amplitude = peaks[i].clamp(0.0, 1.0);
      final halfHeight = amplitude * maxHalfHeight;
      if (halfHeight < 0.5) continue;

      final barCenterMs = (i + 0.5) * durationMs / peaks.length;
      final inSelection = barCenterMs >= startMs && barCenterMs <= endMs;
      paint.color = inSelection ? selectedColor : mutedColor;

      final left = i * barWidth;
      final right = math.max(left + 0.8, left + barWidth - inset);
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

    // 非选区半透明遮罩，突出选中范围
    final maskPaint = Paint()..color = maskColor.withValues(alpha: 0.42);
    if (startX > 0) {
      canvas.drawRect(Offset(0, 0) & Size(startX, size.height), maskPaint);
    }
    if (endX < size.width) {
      canvas.drawRect(
        Offset(endX, 0) & Size(size.width - endX, size.height),
        maskPaint,
      );
    }

    // 左右滑块手柄：起点暖橙、终点青绿，拖动时高亮描边
    _drawHandle(
      canvas,
      startX,
      size.height,
      color: startHandleColor,
      isActive: activeHandle == _Handle.start,
    );
    _drawHandle(
      canvas,
      endX,
      size.height,
      color: endHandleColor,
      isActive: activeHandle == _Handle.end,
    );

    // 播放游标（绝对时间）
    final cursor = cursorMs;
    if (cursor != null && durationMs > 0 && cursor >= 0) {
      final cursorX = (cursor / durationMs) * size.width;
      final linePaint = Paint()
        ..color = cursorBorderColor.withValues(alpha: 0.9)
        ..strokeWidth = 3;
      canvas.drawLine(
        Offset(cursorX, 0),
        Offset(cursorX, size.height),
        linePaint,
      );
      canvas.drawLine(
        Offset(cursorX, 0),
        Offset(cursorX, size.height),
        Paint()
          ..color = cursorColor
          ..strokeWidth = 1.5,
      );
    }
  }

  void _drawHandle(
    Canvas canvas,
    double x,
    double height, {
    required Color color,
    required bool isActive,
  }) {
    const handleWidth = 5.0;
    const handleHeight = 48.0;
    final top = (height - handleHeight) / 2;
    final rect = Rect.fromLTWH(
      x - handleWidth / 2,
      top,
      handleWidth,
      handleHeight,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(2.5)),
      Paint()..color = color,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect.deflate(1), const Radius.circular(1.5)),
      Paint()
        ..color = isActive ? handleColor : borderColor.withValues(alpha: 0.3),
    );
  }

  @override
  bool shouldRepaint(covariant _WaveformPainter oldDelegate) =>
      oldDelegate.peaks != peaks ||
      oldDelegate.startMs != startMs ||
      oldDelegate.endMs != endMs ||
      oldDelegate.durationMs != durationMs ||
      oldDelegate.cursorMs != cursorMs ||
      oldDelegate.activeHandle != activeHandle ||
      oldDelegate.selectedColor != selectedColor ||
      oldDelegate.startHandleColor != startHandleColor ||
      oldDelegate.endHandleColor != endHandleColor ||
      oldDelegate.mutedColor != mutedColor ||
      oldDelegate.maskColor != maskColor ||
      oldDelegate.handleColor != handleColor ||
      oldDelegate.borderColor != borderColor ||
      oldDelegate.cursorColor != cursorColor ||
      oldDelegate.cursorBorderColor != cursorBorderColor;
}
