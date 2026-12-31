/// 首次上手「3 步试玩」便签卡片：内置 20 秒示例音频引导，可跳过
library;

import 'package:material_ui/material_ui.dart';

import '../../../app/hand_drawn.dart';

class FirstRunGuideCard extends StatelessWidget {
  const FirstRunGuideCard({
    super.key,
    required this.loading,
    required this.onStart,
    required this.onSkip,
  });

  final bool loading;
  final VoidCallback onStart;
  final VoidCallback onSkip;

  static const List<String> steps = [
    '① 点「开始试玩」，导入一段 20 秒示例音频',
    '② 拖动波形两端选区裁剪，点播放试听效果',
    '③ 点右上角「导出」，把作品保存到手机或分享',
  ];

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final noteYellow = brightness == Brightness.dark
        ? HandDrawn.darkNotes[0]
        : HandDrawn.noteYellow;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        SketchBox(
          fill: noteYellow,
          padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '3 步试玩',
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(color: HandDrawn.noteInk),
              ),
              const SizedBox(height: 6),
              Text(
                '先用一段内置示例音频熟悉裁剪与导出，随时可跳过。',
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: HandDrawn.noteInk),
              ),
              const SizedBox(height: 12),
              for (final step in steps) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                    step,
                    style: Theme.of(context)
                        .textTheme
                        .bodyMedium
                        ?.copyWith(color: HandDrawn.noteInk),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              if (loading) ...[
                const LinearProgressIndicator(),
                const SizedBox(height: 8),
                const Center(child: Text('正在准备示例音频…')),
              ] else ...[
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      key: const ValueKey('demo_start_button'),
                      onPressed: onStart,
                      icon: const Icon(Icons.play_arrow),
                      label: const Text('开始试玩'),
                    ),
                    TextButton(
                      key: const ValueKey('demo_skip_button'),
                      onPressed: onSkip,
                      child: const Text('跳过'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const Positioned(top: -11, left: 24, child: PushPin(size: 18)),
      ],
    );
  }
}
