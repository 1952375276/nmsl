/// 副轨道手动轮播（一屏一条副轨道，用户左右滑动切换，不自动轮播）
///
/// 避免出现多条副轨道堆叠导致页面杂乱；每条副轨道仍可独立拖动双滑块裁剪、
/// 试听选区、±0.1s 微调与「加入主轨道」。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/models/audio_source.dart';
import 'sub_track_tile.dart';

class SubTrackCarousel extends ConsumerStatefulWidget {
  const SubTrackCarousel({
    super.key,
    required this.subTracks,
  });

  final List<AudioSource> subTracks;

  @override
  ConsumerState<SubTrackCarousel> createState() => _SubTrackCarouselState();
}

class _SubTrackCarouselState extends ConsumerState<SubTrackCarousel> {
  late final PageController _controller;
  int _current = 0;

  @override
  void initState() {
    super.initState();
    _controller = PageController(viewportFraction: 0.94);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tracks = widget.subTracks;
    final colorScheme = Theme.of(context).colorScheme;
    if (_current >= tracks.length) _current = tracks.length - 1;
    if (_current < 0) _current = 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text('副轨道（${tracks.length} 条）',
                style: Theme.of(context).textTheme.titleMedium),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 412,
          child: PageView.builder(
            controller: _controller,
            onPageChanged: (index) => setState(() => _current = index),
            itemCount: tracks.length,
            itemBuilder: (context, index) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: SubTrackTile(
                key: ValueKey(tracks[index].id),
                source: tracks[index],
                index: index,
              ),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(
              onPressed: _current > 0
                  ? () => _controller.previousPage(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOut,
                      )
                  : null,
              icon: const Icon(Icons.chevron_left, size: 20),
              visualDensity: VisualDensity.compact,
            ),
            ...List.generate(
              tracks.length,
              (index) => AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                margin: const EdgeInsets.symmetric(horizontal: 4),
                width: index == _current ? 16 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: index == _current
                      ? colorScheme.primary
                      : colorScheme.outlineVariant,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
            IconButton(
              onPressed: _current < tracks.length - 1
                  ? () => _controller.nextPage(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOut,
                      )
                  : null,
              icon: const Icon(Icons.chevron_right, size: 20),
              visualDensity: VisualDensity.compact,
            ),
          ],
        ),
        Text(
          '第 ${_current + 1} / ${tracks.length} 条',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}
