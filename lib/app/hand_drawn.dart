/// 手绘便利贴主题设计令牌与基础绘制组件（F-16 视觉风格）
///
/// 米色方格纸底 + 粗墨线描边 + 硬边偏移阴影 + 粉彩便签色块 + 图钉装饰；
/// 深色模式为深棕方格纸 + 米白墨线 + 同系粉彩，两套由 [Theme] 亮度自动选择。
library;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// 手绘便利贴主题色板与造型工具
class HandDrawn {
  HandDrawn._();

  /// 打包在 assets 的中文手写体（站酷快乐体，OFL 1.1）
  static const String fontFamily = 'ZCOOLKuaiLe';

  // ---------- 浅色：米色方格纸 ----------
  static const Color lightPaper = Color(0xFFF2E8D5);
  static const Color lightGrid = Color(0xFFE2D4B8);
  static const Color lightCard = Color(0xFFFFFDF6);
  static const Color lightInk = Color(0xFF2E2A24);
  static const Color lightInkSoft = Color(0xFF6A5F4D);

  // ---------- 深色：深棕方格纸 ----------
  static const Color darkPaper = Color(0xFF221D18);
  static const Color darkGrid = Color(0xFF352E26);
  static const Color darkCard = Color(0xFF302A23);
  static const Color darkInk = Color(0xFFF3E9D6);
  static const Color darkInkSoft = Color(0xFFB9AB94);

  // ---------- 便签粉彩色（便签上始终用深墨字） ----------
  static const Color noteInk = Color(0xFF2E2A24);
  static const Color noteYellow = Color(0xFFF7DE7C);
  static const Color notePink = Color(0xFFF5B6D2);
  static const Color noteGreen = Color(0xFFBCE3A5);
  static const Color noteBlue = Color(0xFFA9D8EC);
  static const Color noteLavender = Color(0xFFCBB8F1);
  static const Color noteOrange = Color(0xFFF4B97C);
  static const Color noteRed = Color(0xFFEA6A5B);

  static const List<Color> lightNotes = [
    noteYellow,
    notePink,
    noteGreen,
    noteBlue,
    noteLavender,
    noteOrange,
  ];

  /// 深色模式下便签略压暗，避免夜间刺眼
  static const List<Color> darkNotes = [
    Color(0xFFE3CA6B),
    Color(0xFFE0A6BE),
    Color(0xFFA9CD93),
    Color(0xFF96C2D6),
    Color(0xFFB7A4DF),
    Color(0xFFDFA76F),
  ];

  static Color inkOf(Brightness brightness) =>
      brightness == Brightness.dark ? darkInk : lightInk;

  static Color inkSoftOf(Brightness brightness) =>
      brightness == Brightness.dark ? darkInkSoft : lightInkSoft;

  static Color paperOf(Brightness brightness) =>
      brightness == Brightness.dark ? darkPaper : lightPaper;

  static Color gridOf(Brightness brightness) =>
      brightness == Brightness.dark ? darkGrid : lightGrid;

  static Color cardOf(Brightness brightness) =>
      brightness == Brightness.dark ? darkCard : lightCard;

  static Color note(int index, Brightness brightness) {
    final notes = brightness == Brightness.dark ? darkNotes : lightNotes;
    return notes[index % notes.length];
  }

  /// 便签卡片通用描边半径
  static const double radius = 12;

  /// 硬边偏移阴影（无模糊），营造手绘贴纸层次
  static List<BoxShadow> hardShadow(
    Brightness brightness, {
    Offset offset = const Offset(3, 3),
  }) =>
      [
        BoxShadow(
          color: inkOf(brightness),
          offset: offset,
          blurRadius: 0,
          spreadRadius: 0,
        ),
      ];
}

/// 手绘描边容器：粗墨线描边 + 圆角 + 可选硬边阴影
class SketchBox extends StatelessWidget {
  const SketchBox({
    super.key,
    required this.child,
    this.fill,
    this.padding,
    this.margin,
    this.width,
    this.height,
    this.radius = HandDrawn.radius,
    this.borderWidth = 2,
    this.hardShadow = true,
    this.shadowOffset = const Offset(3, 3),
    this.borderColor,
  });

  final Widget child;
  final Color? fill;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double? width;
  final double? height;
  final double radius;
  final double borderWidth;
  final bool hardShadow;
  final Offset shadowOffset;
  final Color? borderColor;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final ink = borderColor ?? HandDrawn.inkOf(brightness);
    return Container(
      width: width,
      height: height,
      margin: margin,
      padding: padding,
      decoration: BoxDecoration(
        color: fill ?? HandDrawn.cardOf(brightness),
        borderRadius: BorderRadius.circular(radius),
        border: borderWidth > 0
            ? Border.all(color: ink, width: borderWidth)
            : null,
        boxShadow: hardShadow
            ? HandDrawn.hardShadow(brightness, offset: shadowOffset)
            : null,
      ),
      child: child,
    );
  }
}

/// 米色/深棕方格纸背景：铺满父级可用区域
class PaperBackground extends StatelessWidget {
  const PaperBackground({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    return CustomPaint(
      painter: _GridPainter(
        background: HandDrawn.paperOf(brightness),
        line: HandDrawn.gridOf(brightness),
      ),
      child: child,
    );
  }
}

class _GridPainter extends CustomPainter {
  const _GridPainter({required this.background, required this.line});

  final Color background;
  final Color line;

  static const double _cell = 28;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = background);
    final paint = Paint()
      ..color = line
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    for (double x = 0; x <= size.width; x += _cell) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
    }
    for (double y = 0; y <= size.height; y += _cell) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _GridPainter oldDelegate) =>
      oldDelegate.background != background || oldDelegate.line != line;
}

/// 便签顶部的小图钉装饰（红色钉帽 + 墨线针脚）
class PushPin extends StatelessWidget {
  const PushPin({super.key, this.size = 20});

  final double size;

  @override
  Widget build(BuildContext context) {
    final ink = HandDrawn.inkOf(Theme.of(context).brightness);
    return SizedBox(
      width: size,
      height: size * 1.4,
      child: CustomPaint(painter: _PushPinPainter(ink: ink)),
    );
  }
}

class _PushPinPainter extends CustomPainter {
  const _PushPinPainter({required this.ink});

  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(1.4, size.width * 0.09)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final head = Paint()
      ..color = HandDrawn.noteRed
      ..style = PaintingStyle.fill;
    final grip = Paint()
      ..color = const Color(0xFFC94F3C)
      ..style = PaintingStyle.fill;

    canvas.save();
    canvas.translate(size.width / 2, size.height * 0.44);
    canvas.rotate(-0.35);

    // 针脚
    canvas.drawLine(
      Offset.zero,
      Offset(0, size.height * 0.5),
      stroke,
    );
    // 钉身
    final gripRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(0, -size.height * 0.02),
        width: size.width * 0.34,
        height: size.height * 0.3,
      ),
      Radius.circular(size.width * 0.1),
    );
    canvas.drawRRect(gripRect, grip);
    canvas.drawRRect(gripRect, stroke);
    // 钉帽
    final cap = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: Offset(0, -size.height * 0.24),
        width: size.width * 0.86,
        height: size.height * 0.4,
      ),
      Radius.circular(size.width * 0.28),
    );
    canvas.drawRRect(cap, head);
    canvas.drawRRect(cap, stroke);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _PushPinPainter oldDelegate) =>
      oldDelegate.ink != ink;
}
