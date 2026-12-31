/// 「添加音频」底部操作框：从已导入音频中勾选加入副轨道，或导入新音频。
///
/// 波形裁剪页右上角保留添加音频图标，点击后弹出本操作框；
/// 已导入音频点击即可加入/移出副轨道。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/utils/time_formatter.dart';
import '../../../domain/models/audio_source.dart';
import '../../library/audio_library_provider.dart';
import '../editor_provider.dart';

class AddAudioResult {
  const AddAudioResult(this.action, {this.sourceName, this.added});

  final AddAudioAction action;
  final String? sourceName;
  final bool? added;
}

enum AddAudioAction { importNew, toggle }

/// 弹出添加音频操作框；返回 null 表示用户直接关闭。
Future<AddAudioResult?> showAddAudioSheet(BuildContext context) =>
    showModalBottomSheet<AddAudioResult>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => const AddAudioSheetContent(),
    );

class AddAudioSheetContent extends ConsumerWidget {
  const AddAudioSheetContent({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sources = ref.watch(audioLibraryProvider.select((s) => s.sources));
    final libraryRestored = ref.watch(
      audioLibraryProvider.select((s) => s.restored),
    );
    final selectedIds = ref.watch(
      editorProvider.select((s) => s.selectedSourceIds),
    );
    final colorScheme = Theme.of(context).colorScheme;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.72,
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 10),
              child: Text(
                '添加音频',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            ListTile(
              leading: CircleAvatar(
                backgroundColor: colorScheme.primaryContainer,
                child: Icon(
                  Icons.upload_file,
                  color: colorScheme.onPrimaryContainer,
                ),
              ),
              title: const Text('导入新音频'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.pop(
                context,
                const AddAudioResult(AddAudioAction.importNew),
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 6),
              child: Text(
                '已导入音频（${sources.length}）',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            if (sources.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: libraryRestored
                      ? Text(
                          '暂无音频',
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.bodySmall,
                        )
                      : const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2.5),
                        ),
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: sources.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final source = sources[index];
                    final isSelected = selectedIds.contains(source.id);
                    return ListTile(
                      title: Text(
                        source.originalName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${formatMillis(source.durationMs)} · ${source.sampleRate}Hz · ${source.channels}声道',
                      ),
                      trailing: isSelected
                          ? Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.check_circle,
                                  size: 18,
                                  color: colorScheme.primary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '已加入',
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelSmall
                                      ?.copyWith(color: colorScheme.primary),
                                ),
                              ],
                            )
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.add_circle_outline,
                                  size: 18,
                                  color: colorScheme.primary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  '添加',
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelSmall
                                      ?.copyWith(color: colorScheme.primary),
                                ),
                              ],
                            ),
                      onTap: () => _toggleSource(context, ref, source),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _toggleSource(
    BuildContext context,
    WidgetRef ref,
    AudioSource source,
  ) async {
    final editorNotifier = ref.read(editorProvider.notifier);
    final wasSelected = ref
        .read(editorProvider.select((s) => s.selectedSourceIds))
        .contains(source.id);
    await editorNotifier.toggleSubTrack(source.id);

    if (context.mounted) {
      Navigator.pop(
        context,
        AddAudioResult(
          AddAudioAction.toggle,
          sourceName: source.originalName,
          added: !wasSelected,
        ),
      );
    }
  }
}
