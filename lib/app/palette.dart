/// 主轨道片段 / 便签配色板（手绘便利贴粉彩色，浅深两套；便签上始终用深墨字）
library;

import 'package:material_ui/material_ui.dart';

import 'hand_drawn.dart';

class ClipPalette {
  ClipPalette._();

  /// 浅色模式：参考图同款便签粉彩色（黄 / 粉 / 绿 / 蓝 / 淡紫 / 橙）
  static const List<Color> lightFills = HandDrawn.lightNotes;

  /// 深色模式：同色系略压暗的便签粉彩
  static const List<Color> darkFills = HandDrawn.darkNotes;

  static const Color lightText = HandDrawn.noteInk;
  static const Color darkText = HandDrawn.noteInk;

  static Color fill(int index, Brightness brightness) {
    final fills = brightness == Brightness.dark ? darkFills : lightFills;
    return fills[index % fills.length];
  }

  static Color text(Brightness brightness) =>
      brightness == Brightness.dark ? darkText : lightText;

  static Color wave(int index, Brightness brightness) {
    final base = fill(index, brightness);
    return base.withValues(alpha: brightness == Brightness.dark ? 0.9 : 0.85);
  }
}
