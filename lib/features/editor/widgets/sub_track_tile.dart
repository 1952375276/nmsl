/// 单条副轨道组件（主/副轨道模式：一条音乐一行，独立裁剪选区）
///
/// 每条副轨道显示波形、双色边界条选区、起点/终点时间、起止 ±0.1s 微调、
/// 选区试听与「图标 + 文字」的「加入主轨道」按钮；
/// 选区仅记录起止时间戳，加入主轨道时创建非破坏性 AudioClip。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/hand_drawn.dart';
import '../../../app/palette.dart';
import '../../../app/press_feedback.dart';
import '../../../app/theme.dart';
import '../../../core/constants/audio_constants.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/utils/app_toast.dart';
import '../../../core/utils/audio_playback_coordinator.dart';
import '../../../core/utils/time_formatter.dart';
import '../../../domain/models/audio_source.dart';
import '../../../infrastructure/player/preview_player_service.dart';
import '../../splice/splice_provider.dart';
import '../editor_provider.dart';
import 'waveform_trimmer.dart';

class SubTrackTile extends ConsumerWidget {
  const SubTrackTile({super.key, required this.source, required this.index});

  final AudioSource source;
  final int index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final editor = ref.watch(editorProvider);
    final notifier = ref.read(editorProvider.notifier);
    final range = editor.rangeOf(source.id);
    final isActive = editor.activeSubTrackId == source.id;
    final state = isActive
        ? editor.subTrackPlaybackState
        : PreviewPlaybackState.idle;
    final colorScheme = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    final startColor = AppTheme.selectionStartHandle(brightness);
    final endColor = AppTheme.selectionEndHandle(brightness);

    IconData playIcon;
    String playTooltip;
    switch (state) {
      case PreviewPlaybackState.loading:
        playIcon = Icons.hourglass_top;
        playTooltip = '暂停';
      case PreviewPlaybackState.playing:
        playIcon = Icons.pause;
        playTooltip = '暂停试听';
      case PreviewPlaybackState.paused:
        playIcon = Icons.play_arrow;
        playTooltip = '继续试听';
      case PreviewPlaybackState.idle:
        playIcon = Icons.play_arrow;
        playTooltip = '试听选区';
    }

    final noteFill = ClipPalette.fill(index, brightness);
    const noteInk = HandDrawn.noteInk;

    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 6),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          SketchBox(
            fill: noteFill,
            radius: 14,
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
            child: IconTheme(
              data: const IconThemeData(color: noteInk),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: noteInk.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(
                            color: noteInk.withValues(alpha: 0.45),
                            width: 1.2,
                          ),
                        ),
                        child: Text(
                          '副轨道 ${index + 1}',
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: noteInk,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          source.originalName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleSmall
                              ?.copyWith(color: noteInk),
                        ),
                      ),
                      PressFeedback(
                        scale: 0.88,
                        child: IconButton(
                          onPressed: () =>
                              notifier.togglePlaySubTrack(source.id),
                          icon: Icon(playIcon),
                          color: noteInk,
                          tooltip: playTooltip,
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                      PressFeedback(
                        scale: 0.88,
                        child: IconButton(
                          onPressed: () => notifier.toggleSubTrack(source.id),
                          icon: const Icon(Icons.close),
                          color: noteInk,
                          tooltip: '移出副轨道',
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${formatMillis(source.durationMs)} · ${source.sampleRate}Hz · ${source.channels}声道',
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: noteInk.withValues(alpha: 0.7)),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: brightness == Brightness.dark
                          ? Colors.black.withValues(alpha: 0.18)
                          : Colors.white.withValues(alpha: 0.35),
                      border: Border.all(color: noteInk, width: 1.6),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: WaveformTrimmer(
                      peaks: source.peaks,
                      startMs: range.startMs,
                      endMs: range.endMs,
                      durationMs: source.durationMs,
                      height: 96,
                      cursorMs: isActive ? editor.subTrackCursorMs : null,
                      startHandleColor: startColor,
                      endHandleColor: endColor,
                      onStartChanged: (ms) =>
                          notifier.setSubTrackRange(source.id, startMs: ms),
                      onEndChanged: (ms) =>
                          notifier.setSubTrackRange(source.id, endMs: ms),
                      onCursorChanged: isActive
                          ? (ms) => notifier.seekSubTrack(
                              source.id,
                              ms - range.startMs,
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _TimeTag(
                          label: '起点',
                          value: formatMillis(range.startMs),
                          color: startColor,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _TimeTag(
                          label: '终点',
                          value: formatMillis(range.endMs),
                          color: endColor,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _TimeTag(
                          label: '选中',
                          value: formatMillis(range.endMs - range.startMs),
                          color: colorScheme.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Text(
                        '起点',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: startColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      _NudgeButton(
                        icon: Icons.remove,
                        tooltip: '起点 -0.1s',
                        onPressed: () =>
                            notifier.nudgeSubTrackStart(source.id, -100),
                      ),
                      _NudgeButton(
                        icon: Icons.add,
                        tooltip: '起点 +0.1s',
                        onPressed: () =>
                            notifier.nudgeSubTrackStart(source.id, 100),
                      ),
                      const Spacer(),
                      Text(
                        '终点',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: endColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      _NudgeButton(
                        icon: Icons.remove,
                        tooltip: '终点 -0.1s',
                        onPressed: () =>
                            notifier.nudgeSubTrackEnd(source.id, -100),
                      ),
                      _NudgeButton(
                        icon: Icons.add,
                        tooltip: '终点 +0.1s',
                        onPressed: () =>
                            notifier.nudgeSubTrackEnd(source.id, 100),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  PressFeedback(
                    scale: 0.96,
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () =>
                            _addToMainTrack(context, ref, source.id),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 40),
                          backgroundColor: noteInk,
                          foregroundColor: HandDrawn.noteYellow,
                          side: const BorderSide(color: noteInk, width: 2),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.add, size: 18),
                            SizedBox(width: 8),
                            Text('加入主轨道'),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const Positioned(top: -11, left: 24, child: PushPin(size: 18)),
        ],
      ),
    );
  }

  /// 将当前副轨道裁剪选区作为片段加入主轨道（复用 spliceProvider）
  Future<void> _addToMainTrack(
    BuildContext context,
    WidgetRef ref,
    String sourceId,
  ) async {
    final editor = ref.read(editorProvider);
    final source = editor.sourceOf(sourceId);
    if (source == null) return;
    final range = editor.rangeOf(sourceId);
    try {
      ref.read(audioPlaybackCoordinatorProvider).end(kEditorSubTrackOwner);
      await ref.read(previewPlayerServiceProvider).stop();
      ref
          .read(spliceProvider.notifier)
          .addClip(source: source, startMs: range.startMs, endMs: range.endMs);
      final count = ref.read(spliceProvider).clips.length;
      if (context.mounted) {
        AppToast.show(context, '已加入主轨道（$count/$kMaxSpliceClips 段）');
      }
    } on AppException catch (e) {
      if (context.mounted) {
        AppToast.show(context, e.message);
      }
    }
  }
}

class _TimeTag extends StatelessWidget {
  const _TimeTag({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              const SizedBox(width: 4),
              Text(
                label,
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: color, fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: HandDrawn.noteInk,
            ),
          ),
        ],
      ),
    );
  }
}

class _NudgeButton extends StatelessWidget {
  const _NudgeButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return PressFeedback(
      scale: 0.88,
      child: IconButton.outlined(
        onPressed: onPressed,
        icon: Icon(icon, size: 16),
        tooltip: tooltip,
        visualDensity: VisualDensity.compact,
        constraints: const BoxConstraints.tightFor(width: 32, height: 32),
        style: IconButton.styleFrom(
          foregroundColor: HandDrawn.noteInk,
          side: const BorderSide(color: HandDrawn.noteInk, width: 1.5),
          backgroundColor: Colors.white.withValues(alpha: 0.45),
        ),
      ),
    );
  }
}
