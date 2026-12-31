/// 自定义底部导航栏：操作台 | 所有音频 | 导出 | 授权码
///
/// 手绘便利贴风格：米白/深棕纸底 + 顶部粗墨线，选中态为便签黄小标签（粗描边 + 硬边阴影）。
/// 便签黄高亮为共享滑块：切换 Tab 时平滑左右滑动；滑块位置驱动各 Tab 图标/文字颜色连续渐变、
/// 图标交叉淡入缩放，并在每个 Tab 下方以手绘波浪下划线随权重逐笔绘制；滑块本身带手绘排线底纹
/// 与扫过光笔。点击 Tab 不显示水波纹/高亮背景，改为按压缩放 + 轻震反馈。
library;

import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../../../app/hand_drawn.dart';
import '../../../app/press_feedback.dart';

class AppBottomBar extends StatefulWidget {
  const AppBottomBar({
    super.key,
    required this.currentIndex,
    required this.onTabSelected,
  });

  /// 当前选中的 Tab 下标：0 = 操作台，1 = 所有音频，2 = 导出，3 = 授权码
  final int currentIndex;

  /// Tab 点击回调
  final ValueChanged<int> onTabSelected;

  @override
  State<AppBottomBar> createState() => _AppBottomBarState();
}

class _AppBottomBarState extends State<AppBottomBar>
    with SingleTickerProviderStateMixin {
  static const double _barHeight = 66;
  static const double _indicatorWidth = 96;
  static const double _indicatorHeight = 52;
  static const Duration _slideDuration = Duration(milliseconds: 280);

  late final AnimationController _controller;
  late double _fromIndex;
  late double _toIndex;

  @override
  void initState() {
    super.initState();
    _fromIndex = widget.currentIndex.toDouble();
    _toIndex = _fromIndex;
    _controller = AnimationController(
      vsync: this,
      duration: _slideDuration,
      value: 1,
    );
  }

  @override
  void didUpdateWidget(covariant AppBottomBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentIndex != widget.currentIndex) {
      _fromIndex = _currentPosition;
      _toIndex = widget.currentIndex.toDouble();
      _controller.forward(from: 0);
    }
  }

  double get _currentPosition {
    final t = Curves.easeOutCubic.transform(_controller.value);
    return lerpDouble(_fromIndex, _toIndex, t) ?? _toIndex;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final ink = HandDrawn.inkOf(brightness);
    final soft = HandDrawn.inkSoftOf(brightness);
    final noteYellow = brightness == Brightness.dark
        ? HandDrawn.darkNotes[0]
        : HandDrawn.noteYellow;

    return Material(
      color: HandDrawn.cardOf(brightness),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: ink, width: 2)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: _barHeight,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final cellWidth = constraints.maxWidth / 4;
                final indicatorWidth =
                    (cellWidth - 10).clamp(56.0, _indicatorWidth);
                return AnimatedBuilder(
                  animation: _controller,
                  builder: (context, _) {
                    final position = _currentPosition;
                    final indicatorLeft =
                        cellWidth * (position + 0.5) - indicatorWidth / 2;
                    final moving =
                        _controller.isAnimating &&
                        _controller.value > 0 &&
                        _controller.value < 1;
                    final sweep = Curves.easeOutCubic.transform(
                      _controller.value,
                    );
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        // 共享高亮滑块：位置来自连续动画值，切换 Tab 时左右滑动
                        Positioned(
                          left: indicatorLeft,
                          top: (_barHeight - _indicatorHeight) / 2,
                          width: indicatorWidth,
                          height: _indicatorHeight,
                          child: IgnorePointer(
                            child: Container(
                              key: const ValueKey('app_bottom_bar_indicator'),
                              decoration: BoxDecoration(
                                color: noteYellow,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: ink, width: 1.8),
                                boxShadow: HandDrawn.hardShadow(
                                  brightness,
                                  offset: const Offset(2, 2),
                                ),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(8.2),
                                child: CustomPaint(
                                  painter: _IndicatorSketchPainter(
                                    ink: ink,
                                    accent: HandDrawn.noteRed,
                                    sweep: sweep,
                                    moving: moving,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        Positioned.fill(
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(
                                child: _TabItem(
                                  index: 0,
                                  position: position,
                                  icon: Icons.dashboard_outlined,
                                  activeIcon: Icons.dashboard,
                                  label: '操作台',
                                  selected: widget.currentIndex == 0,
                                  ink: ink,
                                  soft: soft,
                                  onTap: () => widget.onTabSelected(0),
                                ),
                              ),
                              Expanded(
                                child: _TabItem(
                                  index: 1,
                                  position: position,
                                  icon: Icons.library_music_outlined,
                                  activeIcon: Icons.library_music,
                                  label: '所有音频',
                                  selected: widget.currentIndex == 1,
                                  ink: ink,
                                  soft: soft,
                                  onTap: () => widget.onTabSelected(1),
                                ),
                              ),
                              Expanded(
                                child: _TabItem(
                                  index: 2,
                                  position: position,
                                  icon: Icons.file_download_outlined,
                                  activeIcon: Icons.file_download,
                                  label: '导出',
                                  selected: widget.currentIndex == 2,
                                  ink: ink,
                                  soft: soft,
                                  onTap: () => widget.onTabSelected(2),
                                ),
                              ),
                              Expanded(
                                child: _TabItem(
                                  index: 3,
                                  position: position,
                                  icon: Icons.vpn_key_outlined,
                                  activeIcon: Icons.vpn_key,
                                  label: '授权码',
                                  selected: widget.currentIndex == 3,
                                  ink: ink,
                                  soft: soft,
                                  onTap: () => widget.onTabSelected(3),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _TabItem extends StatelessWidget {
  const _TabItem({
    required this.index,
    required this.position,
    required this.icon,
    required this.activeIcon,
    required this.label,
    required this.selected,
    required this.ink,
    required this.soft,
    required this.onTap,
  });

  /// Tab 下标（0..3）
  final int index;

  /// 滑块当前连续位置（可为小数，如 0.5 表示处于前两个 Tab 中间）
  final double position;

  final IconData icon;
  final IconData activeIcon;
  final String label;
  final bool selected;
  final Color ink;
  final Color soft;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // 滑块越靠近该 Tab，权重越接近 1：驱动颜色渐变、图标切换与手绘下划线进度
    final weight = (1.0 - (position - index).abs()).clamp(0.0, 1.0);
    final color = Color.lerp(soft, ink, weight)!;
    final fontWeight =
        FontWeight.lerp(FontWeight.w400, FontWeight.w600, weight) ??
        FontWeight.w400;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        // 去掉点击高亮/水波纹（主题水波纹为粉色，点击 Tab 会出现粉色背景）
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        child: PressFeedback(
          scale: 0.92,
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 24,
                  height: 24,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Opacity(
                        opacity: (1 - weight).clamp(0.0, 1.0),
                        child: Icon(icon, size: 22, color: color),
                      ),
                      Opacity(
                        opacity: weight.clamp(0.0, 1.0),
                        child: Transform.scale(
                          scale: 0.88 + 0.12 * weight,
                          child: Icon(activeIcon, size: 22, color: color),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  style: TextStyle(
                    fontFamily: HandDrawn.fontFamily,
                    fontSize: 12 + 0.4 * weight,
                    height: 1.15,
                    color: color,
                    fontWeight: fontWeight,
                  ),
                ),
                const SizedBox(height: 2),
                // 手绘波浪下划线：随滑块靠近逐笔画出，离开时逐笔收回
                CustomPaint(
                  size: const Size(30, 4),
                  painter: _TabUnderlinePainter(progress: weight, color: ink),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Tab 下方手绘波浪下划线，按 [progress] (0..1) 从左到右逐笔绘制
class _TabUnderlinePainter extends CustomPainter {
  const _TabUnderlinePainter({required this.progress, required this.color});

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0.01) return;
    final width = size.width * progress.clamp(0.0, 1.0);
    final path = Path()..moveTo(0, size.height * 0.62);
    final segments = 6;
    const amplitude = 1.6;
    for (var i = 1; i <= segments; i++) {
      final x = width * i / segments;
      final y = size.height * 0.62 + (i.isEven ? -amplitude : amplitude);
      final midX = width * (i - 0.5) / segments;
      path.quadraticBezierTo(
        midX,
        size.height * 0.62 + (i.isOdd ? amplitude : -amplitude),
        x,
        y,
      );
    }
    final paint = Paint()
      ..color = color.withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    canvas.drawPath(path, paint);
    // 笔尖小圆点，强化「正在绘制」的感觉
    if (progress < 0.98) {
      final bounds = path.computeMetrics().isEmpty
          ? null
          : path.computeMetrics().first;
      if (bounds != null) {
        final tangent = bounds.getTangentForOffset(
          width.clamp(0, bounds.length),
        );
        if (tangent != null) {
          canvas.drawCircle(
            tangent.position,
            1.6,
            Paint()..color = HandDrawn.noteRed,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TabUnderlinePainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

/// 便签黄滑块内部手绘装饰：静态斜向铅笔排线 + 切换时左右扫过的红色手绘波线
class _IndicatorSketchPainter extends CustomPainter {
  const _IndicatorSketchPainter({
    required this.ink,
    required this.accent,
    required this.sweep,
    required this.moving,
  });

  final Color ink;
  final Color accent;
  final double sweep;
  final bool moving;

  @override
  void paint(Canvas canvas, Size size) {
    // 静态手绘排线底纹
    final hatchPaint = Paint()
      ..color = ink.withValues(alpha: 0.12)
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    for (var i = -2; i < 8; i++) {
      final offset = i * 14.0;
      canvas.drawLine(
        Offset(offset, size.height),
        Offset(offset + 12, size.height - 12),
        hatchPaint,
      );
    }
    if (!moving) return;
    // 切换时从左到右扫过的手绘波线
    final x = size.width * sweep.clamp(0.0, 1.0);
    final wave = Path()..moveTo(x, 0);
    const segments = 5;
    final step = size.height / segments;
    for (var i = 1; i <= segments; i++) {
      final y = step * i;
      final dir = i.isOdd ? 1.0 : -1.0;
      wave.quadraticBezierTo(x + 4.5 * dir, y - step / 2, x, y);
    }
    canvas.drawPath(
      wave,
      Paint()
        ..color = accent.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(
      Offset(x, size.height * 0.5),
      2.2,
      Paint()..color = accent.withValues(alpha: 0.7),
    );
  }

  @override
  bool shouldRepaint(covariant _IndicatorSketchPainter oldDelegate) =>
      oldDelegate.sweep != sweep ||
      oldDelegate.moving != moving ||
      oldDelegate.ink != ink ||
      oldDelegate.accent != accent;
}
