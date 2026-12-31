/// 图标网格内的「+ 导入本地音频」卡片（便签黄 + 粗墨线描边），与 [AudioTile] 同排自动换行。
/// 导入进度改为弹出框展示，卡片本身不再显示进度圈与百分比。
library;

import 'package:material_ui/material_ui.dart';

import '../../../app/hand_drawn.dart';
import '../../../app/press_feedback.dart';

class ImportTile extends StatelessWidget {
  const ImportTile({super.key, required this.onTap, this.importing = false});

  static const double width = 88;

  final VoidCallback onTap;
  final bool importing;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final noteYellow = brightness == Brightness.dark
        ? HandDrawn.darkNotes[0]
        : HandDrawn.noteYellow;

    return PressFeedback(
      enabled: !importing,
      child: SizedBox(
        width: width,
        child: InkWell(
          onTap: importing ? null : onTap,
          borderRadius: BorderRadius.circular(12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SketchBox(
                width: 64,
                height: 64,
                radius: 12,
                fill: noteYellow,
                child: const Center(
                  child: Icon(Icons.add, size: 30, color: HandDrawn.noteInk),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '导入本地音频',
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
