/// 主轨道片段底部操作框（点击时间轴片段弹出）
///
/// 支持试听、前移/后移、删除，以及重新调整起止点（滑块 + ±0.1s）、
/// 音量（0%~200%）、淡入/淡出（0~5000ms，默认 20ms 防爆音）。
library;

import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/hand_drawn.dart';
import '../../../core/constants/audio_constants.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/utils/app_toast.dart';
import '../../../core/utils/clip_range.dart';
import '../../../core/utils/time_formatter.dart';
import '../../../domain/models/audio_clip.dart';
import '../../../infrastructure/player/preview_player_service.dart';
import '../../splice/splice_provider.dart';
import 'clip_waveform.dart';
import 'waveform_trimmer.dart';

/// 弹出片段底部操作框
Future<void> showClipEditSheet(
  BuildContext context,
  WidgetRef ref,
  String clipId,
) {
  final brightness = Theme.of(context).brightness;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: HandDrawn.cardOf(brightness),
    shape: RoundedRectangleBorder(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
      side: BorderSide(color: HandDrawn.inkOf(brightness), width: 2),
    ),
    builder: (_) => ClipEditSheetContent(clipId: clipId),
  );
}

class ClipEditSheetContent extends ConsumerStatefulWidget {
  const ClipEditSheetContent({super.key, required this.clipId});

  final String clipId;

  @override
  ConsumerState<ClipEditSheetContent> createState() =>
      _ClipEditSheetContentState();
}

class _ClipEditSheetContentState extends ConsumerState<ClipEditSheetContent> {
  /// 删除中段选区（绝对毫秒，位于当前片段内部）；为空时按片段中间 1/3 生成默认值
  int? _deleteStartMs;
  int? _deleteEndMs;

  ({int start, int end}) _resolveDeleteSelection(AudioClip clip) {
    final clipDuration = clip.endMs - clip.startMs;
    final defaultStart =
        clip.startMs + ((clipDuration ~/ 3) ~/ 100) * 100;
    final defaultEnd = clip.endMs - ((clipDuration ~/ 3) ~/ 100) * 100;
    var start = _deleteStartMs ?? defaultStart;
    var end = _deleteEndMs ?? defaultEnd;
    start = start.clamp(clip.startMs, clip.endMs - kMinClipDurationMs);
    end = end.clamp(clip.startMs + kMinClipDurationMs, clip.endMs);
    if (end - start < kMinClipDurationMs) {
      start = clip.startMs;
      end = clip.endMs;
    }
    return (start: start, end: end);
  }

  @override
  Widget build(BuildContext context) {
    final clipId = widget.clipId;
    final splice = ref.watch(spliceProvider);
    final index = splice.clips.indexWhere((c) => c.clipId == clipId);
    if (index < 0) {
      return const SizedBox(height: 120, child: Center(child: Text('该片段已被删除')));
    }
    final clip = splice.clips[index];
    final source = splice.sourceOf(clip);
    final notifier = ref.read(spliceProvider.notifier);
    final colorScheme = Theme.of(context).colorScheme;
    final maxFade = math.min(kMaxClipFadeMs, clip.durationMs ~/ 2);
    final maxStart = maxStartMs(clip.endMs);
    final minEnd = minEndMs(
      source?.durationMs ?? clip.endMs,
      startMs: clip.startMs,
    );
    final isActive = splice.playingClipId == clipId;
    final playState = isActive
        ? splice.playbackState
        : PreviewPlaybackState.idle;

    void showError(Object error) {
      if (!context.mounted) return;
      AppToast.show(context, error is AppException ? error.message : '修改片段失败');
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 14,
                  backgroundColor: colorScheme.primaryContainer,
                  foregroundColor: colorScheme.onPrimaryContainer,
                  child: Text(
                    '${index + 1}',
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    source?.originalName ?? '源文件已失效',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                  tooltip: '关闭',
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: colorScheme.onSurface.withValues(alpha: 0.05),
                border: Border.all(
                  color: colorScheme.onSurface.withValues(alpha: 0.55),
                  width: 1.6,
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              child: ClipWaveform(
                peaks: source?.peaks ?? const [],
                startMs: clip.startMs,
                endMs: clip.endMs,
                durationMs: source?.durationMs ?? 1,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => notifier.togglePlayClip(clip),
                    icon: Icon(_playIcon(playState)),
                    label: Text(_playLabel(playState)),
                  ),
                ),
                IconButton(
                  onPressed: index > 0
                      ? () => notifier.moveClip(index, -1)
                      : null,
                  icon: const Icon(Icons.arrow_back),
                  tooltip: '前移',
                ),
                IconButton(
                  onPressed: index < splice.clips.length - 1
                      ? () => notifier.moveClip(index, 1)
                      : null,
                  icon: const Icon(Icons.arrow_forward),
                  tooltip: '后移',
                ),
                IconButton(
                  onPressed: () async {
                    await notifier.removeClip(clipId);
                    if (context.mounted) Navigator.pop(context);
                  },
                  icon: Icon(Icons.delete_outline, color: colorScheme.error),
                  tooltip: '删除片段',
                ),
              ],
            ),
            const Divider(height: 20),
            _SliderRow(
              label: '起点 ${formatMillis(clip.startMs)}',
              value: clip.startMs.toDouble(),
              min: 0,
              max: maxStart.toDouble(),
              divisions: maxStart ~/ 100 <= 0 ? 1 : maxStart ~/ 100,
              onChanged: (v) {
                try {
                  notifier.updateClipRange(
                    clipId,
                    startMs: v.round(),
                    endMs: clip.endMs,
                  );
                } catch (e) {
                  showError(e);
                }
              },
              onDecrease: () =>
                  notifier.nudgeClipRange(clipId, startDelta: -100),
              onIncrease: () =>
                  notifier.nudgeClipRange(clipId, startDelta: 100),
            ),
            _SliderRow(
              label: '终点 ${formatMillis(clip.endMs)}',
              value: clip.endMs.toDouble(),
              min: minEnd.toDouble(),
              max: (source?.durationMs ?? clip.endMs).toDouble(),
              divisions:
                  ((source?.durationMs ?? clip.endMs) - minEnd) ~/ 100 <= 0
                  ? 1
                  : ((source?.durationMs ?? clip.endMs) - minEnd) ~/ 100,
              onChanged: (v) {
                try {
                  notifier.updateClipRange(
                    clipId,
                    startMs: clip.startMs,
                    endMs: v.round(),
                  );
                } catch (e) {
                  showError(e);
                }
              },
              onDecrease: () => notifier.nudgeClipRange(clipId, endDelta: -100),
              onIncrease: () => notifier.nudgeClipRange(clipId, endDelta: 100),
            ),
            Text(
              '选中时长 ${formatMillis(clip.durationMs)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const Divider(height: 16),
            _SliderRow(
              label: '音量 ${(clip.volume * 100).round()}%',
              value: clip.volume,
              min: kMinClipVolume,
              max: kMaxClipVolume,
              divisions: 40,
              onChanged: (v) => notifier.updateClipParams(clipId, volume: v),
            ),
            _SliderRow(
              label: '淡入 ${clip.fadeInMs} ms',
              value: clip.fadeInMs.toDouble(),
              min: 0,
              max: maxFade.toDouble(),
              divisions: maxFade ~/ 10 <= 0 ? 1 : maxFade ~/ 10,
              onChanged: (v) =>
                  notifier.updateClipParams(clipId, fadeInMs: v.round()),
            ),
            _SliderRow(
              label: '淡出 ${clip.fadeOutMs} ms',
              value: clip.fadeOutMs.toDouble(),
              min: 0,
              max: maxFade.toDouble(),
              divisions: maxFade ~/ 10 <= 0 ? 1 : maxFade ~/ 10,
              onChanged: (v) =>
                  notifier.updateClipParams(clipId, fadeOutMs: v.round()),
            ),
            const Divider(height: 20),
            _SliderRow(
              label: '变速 ${clip.speed.toStringAsFixed(2)}x',
              value: clip.speed,
              min: kMinClipSpeed,
              max: kMaxClipSpeed,
              divisions: 15,
              onChanged: (v) => notifier.updateClipParams(
                clipId,
                speed: double.parse(v.toStringAsFixed(2)),
              ),
            ),
            _SliderRow(
              label:
                  '变调 ${clip.pitchSemitones >= 0 ? '+' : ''}${clip.pitchSemitones} 半音',
              value: clip.pitchSemitones.toDouble(),
              min: kMinPitchSemitones.toDouble(),
              max: kMaxPitchSemitones.toDouble(),
              divisions: kMaxPitchSemitones - kMinPitchSemitones,
              onChanged: (v) =>
                  notifier.updateClipParams(clipId, pitchSemitones: v.round()),
            ),
            Text(
              '变速后播放/导出时长 ${formatMillis(clip.durationMs)}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Text('人声清理', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              children: [
                for (final level in VoiceCleanupLevel.values)
                  ChoiceChip(
                    key: ValueKey('voice_cleanup_${level.name}'),
                    label: Text(level.label),
                    selected: clip.voiceCleanup == level,
                    onSelected: (_) => notifier.updateClipParams(
                      clipId,
                      voiceCleanup: level,
                    ),
                  ),
              ],
            ),
            const Divider(height: 20),
            Text('删除中间一段', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 4),
            Text(
              '拖动两段手柄选出要删除的区间，确认后原片段会拆成前后两段并自动接入撤销。',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            if (clip.sourceDurationMs < kMinClipDurationMs * 2 + 200)
              Text(
                '片段较短，删除区间后至少需保留 0.5 秒',
                style: Theme.of(context).textTheme.bodySmall,
              )
            else
              Builder(
                builder: (context) {
                  final selection = _resolveDeleteSelection(clip);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        height: 72,
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: WaveformTrimmer(
                          peaks: source?.peaks ?? const [],
                          startMs: selection.start,
                          endMs: selection.end,
                          durationMs: source?.durationMs ?? clip.endMs,
                          height: 72,
                          onStartChanged: (v) => setState(() {
                            _deleteStartMs = v.clamp(
                              clip.startMs,
                              selection.end - kMinClipDurationMs,
                            );
                          }),
                          onEndChanged: (v) => setState(() {
                            _deleteEndMs = v.clamp(
                              selection.start + kMinClipDurationMs,
                              clip.endMs,
                            );
                          }),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '将删除 ${formatMillis(selection.end - selection.start)}'
                              '（${formatMillis(selection.start)} ~ ${formatMillis(selection.end)}）',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                          OutlinedButton.icon(
                            key: const ValueKey('split_delete_button'),
                            onPressed: () async {
                              try {
                                final added = await notifier.splitDeleteMiddle(
                                  clipId,
                                  deleteStartMs: selection.start,
                                  deleteEndMs: selection.end,
                                );
                                if (!context.mounted) return;
                                AppToast.show(
                                  context,
                                  added != null
                                      ? '已删除中段并拆分为两段'
                                      : '已删除选中区间',
                                );
                                Navigator.pop(context);
                              } catch (e) {
                                showError(e);
                              }
                            },
                            icon: const Icon(Icons.content_cut, size: 18),
                            label: const Text('删除选中中段'),
                          ),
                        ],
                      ),
                    ],
                  );
                },
              ),
          ],
        ),
      ),
    );
  }

  static IconData _playIcon(PreviewPlaybackState state) {
    switch (state) {
      case PreviewPlaybackState.loading:
        return Icons.hourglass_top;
      case PreviewPlaybackState.playing:
        return Icons.pause;
      case PreviewPlaybackState.paused:
      case PreviewPlaybackState.idle:
        return Icons.play_arrow;
    }
  }

  static String _playLabel(PreviewPlaybackState state) {
    switch (state) {
      case PreviewPlaybackState.loading:
        return '加载中';
      case PreviewPlaybackState.playing:
        return '暂停';
      case PreviewPlaybackState.paused:
        return '继续';
      case PreviewPlaybackState.idle:
        return '试听';
    }
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
    this.onDecrease,
    this.onIncrease,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;
  final VoidCallback? onDecrease;
  final VoidCallback? onIncrease;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(
          width: 126,
          child: Text(label, style: Theme.of(context).textTheme.bodySmall),
        ),
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max <= min ? min + 1 : max,
            divisions: divisions,
            onChanged: onChanged,
          ),
        ),
        if (onDecrease != null)
          IconButton(
            onPressed: onDecrease,
            icon: const Icon(Icons.remove, size: 16),
            tooltip: '-0.1s',
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints.tightFor(width: 30, height: 30),
          ),
        if (onIncrease != null)
          IconButton(
            onPressed: onIncrease,
            icon: const Icon(Icons.add, size: 16),
            tooltip: '+0.1s',
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints.tightFor(width: 30, height: 30),
          ),
      ],
    );
  }
}
