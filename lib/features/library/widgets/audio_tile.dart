/// 音频文件图标卡片（所有音频页使用）
///
/// 横向排列、不足换行；便签色块 + 粗墨线描边 + 硬边阴影，
/// 上方为文件图标，下方为文件名；右上角显示勾选标志，长按由调用方弹出详情框。
library;

import 'package:material_ui/material_ui.dart';

import '../../../app/hand_drawn.dart';
import '../../../app/palette.dart';
import '../../../app/press_feedback.dart';
import '../../../domain/models/audio_source.dart';

class AudioTile extends StatelessWidget {
  const AudioTile({
    super.key,
    required this.source,
    this.colorIndex = 0,
    this.selected = false,
    this.showSelection = false,
    this.onTap,
    this.onLongPress,
  });

  static const double width = 88;

  final AudioSource source;

  /// 便签配色下标（按网格顺序轮换粉彩六色）
  final int colorIndex;
  final bool selected;
  final bool showSelection;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final bodySmall = Theme.of(context).textTheme.bodySmall;

    return PressFeedback(
      child: SizedBox(
        width: width,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: BorderRadius.circular(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.topRight,
                children: [
                  SketchBox(
                    width: 64,
                    height: 64,
                    radius: 12,
                    borderWidth: selected ? 2.4 : 1.8,
                    shadowOffset: selected
                        ? const Offset(3, 3)
                        : const Offset(2, 2),
                    fill: ClipPalette.fill(
                      colorIndex,
                      brightness,
                    ).withValues(alpha: selected ? 1 : 0.88),
                    child: const Icon(
                      Icons.audio_file_rounded,
                      size: 30,
                      color: HandDrawn.noteInk,
                    ),
                  ),
                  if (showSelection && selected)
                    Positioned(
                      top: -6,
                      right: -6,
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: HandDrawn.noteRed,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: HandDrawn.noteInk,
                            width: 1.8,
                          ),
                          boxShadow: HandDrawn.hardShadow(
                            brightness,
                            offset: const Offset(1.5, 1.5),
                          ),
                        ),
                        child: const Icon(
                          Icons.check,
                          size: 14,
                          color: Color(0xFFFFF8EE),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                source.originalName,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurface,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
