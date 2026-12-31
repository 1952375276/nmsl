/// 所有音频页：图标网格多选后一次性带入波形裁剪（对应需求文档 2.2 节、F-01 / F-06 / F-07）
///
/// 本页勾选由 audioSelectionProvider 独立管理，与波形裁剪页副轨道选择互不影响；
/// 点击「开始创作」时才把当次勾选一次性写入 editorProvider 的副轨道；
/// 长按卡片弹出详情框（含删除）。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/hand_drawn.dart';
import '../../app/press_feedback.dart';
import '../../core/utils/app_toast.dart';
import '../../domain/models/audio_source.dart';
import '../editor/editor_navigation.dart';
import 'audio_library_provider.dart';
import 'audio_selection_provider.dart';
import 'widgets/audio_detail_sheet.dart';
import 'widgets/audio_tile.dart';
import 'widgets/import_progress_dialog.dart';
import 'widgets/import_tile.dart';

class AllAudioPage extends ConsumerStatefulWidget {
  const AllAudioPage({super.key});

  @override
  ConsumerState<AllAudioPage> createState() => _AllAudioPageState();
}

class _AllAudioPageState extends ConsumerState<AllAudioPage> {
  @override
  Widget build(BuildContext context) {
    final sources = ref.watch(audioLibraryProvider.select((s) => s.sources));
    final libraryRestored = ref.watch(
      audioLibraryProvider.select((s) => s.restored),
    );
    final selectedIds = ref.watch(audioSelectionProvider);
    final error = ref.watch(audioLibraryProvider.select((s) => s.errorMessage));
    final importing = ref.watch(
      audioLibraryProvider.select((s) => s.importing),
    );

    if (error != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        AppToast.show(context, error);
        ref.read(audioLibraryProvider.notifier).clearError();
      });
    }

    final brightness = Theme.of(context).brightness;
    final ink = HandDrawn.inkOf(brightness);

    return Scaffold(
      appBar: AppBar(
        title: Text('所有音频 (${sources.length})'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(2),
          child: Container(height: 2, color: ink),
        ),
        actions: [
          if (sources.isNotEmpty) ...[
            TextButton(
              onPressed: () => ref
                  .read(audioSelectionProvider.notifier)
                  .setAll(sources.map((s) => s.id)),
              child: const Text('全选'),
            ),
            if (selectedIds.isNotEmpty)
              TextButton(
                onPressed: () =>
                    ref.read(audioSelectionProvider.notifier).clear(),
                child: const Text('清空'),
              ),
          ],
          IconButton(
            onPressed: () => _importAudio(context, ref),
            icon: const Icon(Icons.add_circle_outline),
            tooltip: '导入本地音频',
          ),
        ],
      ),
      body: PaperBackground(
        child: sources.isEmpty
            ? (!libraryRestored
                  ? const Center(child: CircularProgressIndicator())
                  : const Center(child: Text('暂无音频')))
            : SafeArea(
                child: Column(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: Wrap(
                          spacing: 12,
                          runSpacing: 16,
                          children: [
                            ImportTile(
                              importing: importing,
                              onTap: () => _importAudio(context, ref),
                            ),
                            for (var i = 0; i < sources.length; i++)
                              AudioTile(
                                key: ValueKey(sources[i].id),
                                source: sources[i],
                                colorIndex: i,
                                selected: selectedIds.contains(sources[i].id),
                                showSelection: true,
                                onTap: () => ref
                                    .read(audioSelectionProvider.notifier)
                                    .toggle(sources[i].id),
                                onLongPress: () {
                                  hapticLongPress();
                                  _showDetail(context, sources[i]);
                                },
                              ),
                          ],
                        ),
                      ),
                    ),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: HandDrawn.cardOf(brightness),
                        border: Border(top: BorderSide(color: ink, width: 2)),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                        child: Row(
                          children: [
                            Text(
                              '已选 ${selectedIds.length}',
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                            const Spacer(),
                            FilledButton.icon(
                              onPressed: selectedIds.isEmpty
                                  ? null
                                  : () => _startCreate(selectedIds),
                              icon: const Icon(Icons.cut),
                              label: const Text('开始创作'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  Future<void> _importAudio(BuildContext context, WidgetRef ref) async {
    await importAudioWithProgressDialog(context, ref);
  }

  Future<void> _startCreate(List<String> selectedIds) async {
    final entered = await openEditorWithSources(
      context,
      ref,
      selectedIds,
      replaceSubTracks: true,
    );
    // 一次性带入副轨道后清空本页勾选，保证后续每次编辑都从干净的选择开始
    if (entered) {
      ref.read(audioSelectionProvider.notifier).clear();
    }
  }

  Future<void> _showDetail(BuildContext context, AudioSource source) async {
    final result = await showAudioDetailSheet(context, source);
    if (!context.mounted) return;
    if (result == AudioDetailAction.openEditor) {
      await openEditorWithSources(context, ref, [
        source.id,
      ], replaceSubTracks: false);
    }
  }
}
