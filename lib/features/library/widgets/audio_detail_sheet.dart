/// 长按音频卡片弹出的底部详情框：显示文件信息与「裁剪」「删除」。
///
/// 删除时会提醒用户：主轨道中由该音频生成的片段将保留并标记为「源文件已失效」。
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/hand_drawn.dart';
import '../../../core/utils/app_toast.dart';
import '../../../core/utils/time_formatter.dart';
import '../../../domain/models/audio_source.dart';
import '../../splice/splice_provider.dart';
import '../audio_library_provider.dart';

enum AudioDetailAction { openEditor, delete }

/// 弹出音频详情框；返回 [AudioDetailAction.openEditor] 表示打开裁剪页，
/// 返回 [AudioDetailAction.delete] 表示已删除该文件。
Future<AudioDetailAction?> showAudioDetailSheet(
  BuildContext context,
  AudioSource source,
) {
  final brightness = Theme.of(context).brightness;
  return showModalBottomSheet<AudioDetailAction>(
    context: context,
    showDragHandle: true,
    backgroundColor: HandDrawn.cardOf(brightness),
    shape: RoundedRectangleBorder(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
      side: BorderSide(color: HandDrawn.inkOf(brightness), width: 2),
    ),
    builder: (_) => AudioDetailSheetContent(source: source),
  );
}

class AudioDetailSheetContent extends ConsumerWidget {
  const AudioDetailSheetContent({super.key, required this.source});

  final AudioSource source;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colorScheme = Theme.of(context).colorScheme;
    final extension = source.originalName.contains('.')
        ? source.originalName.split('.').last.toUpperCase()
        : '—';
    int? sizeBytes;
    try {
      sizeBytes = File(source.cachedPath).lengthSync();
    } catch (_) {
      sizeBytes = null;
    }

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.audio_file_rounded,
                    color: colorScheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        source.originalName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        formatMillis(source.durationMs),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const Divider(height: 20),
            _InfoRow(label: '时长', value: formatMillis(source.durationMs)),
            _InfoRow(label: '格式', value: extension),
            _InfoRow(label: '采样率', value: '${source.sampleRate} Hz'),
            _InfoRow(label: '声道', value: '${source.channels} 声道'),
            if (sizeBytes != null)
              _InfoRow(label: '大小', value: _formatSize(sizeBytes)),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () =>
                        Navigator.pop(context, AudioDetailAction.openEditor),
                    icon: const Icon(Icons.cut),
                    label: const Text('裁剪'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _confirmDelete(context, ref),
                    icon: Icon(
                      Icons.delete_outline,
                      color: colorScheme.error,
                    ),
                    label: Text(
                      '删除',
                      style: TextStyle(color: colorScheme.error),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除音频'),
        content: const Text(
          '主轨道中由该音频生成的片段将保留并标记为「源文件已失效」，确定删除？',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    await ref.read(spliceProvider.notifier).invalidateSource(source.id);
    await ref.read(audioLibraryProvider.notifier).deleteSource(source.id);
    if (context.mounted) {
      AppToast.show(context, '已删除：${source.originalName}');
      Navigator.pop(context, AudioDetailAction.delete);
    }
  }

  static String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 64,
            child: Text(
              label,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}
