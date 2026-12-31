/// 进入波形裁剪（操作台 Tab）前的统一确认：主轨道已有片段时让用户选择保留或清空。
///
/// 「开始创作」时一次性把勾选写入 editorProvider 副轨道，之后两页选择互不联动。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/utils/audio_playback_coordinator.dart';
import '../main/main_tab_index_provider.dart';
import '../splice/splice_provider.dart';
import 'editor_provider.dart';

/// [replaceSubTracks] 为 true 时用 [sourceIds] 替换副轨道（所有音频页多选进入）；
/// 为 false 时仅把 [sourceIds] 追加到现有副轨道（详情框点击「裁剪」）。
/// 返回 true 表示已带入并切回操作台，返回 false 表示用户在确认框取消。
Future<bool> openEditorWithSources(
  BuildContext context,
  WidgetRef ref,
  List<String> sourceIds, {
  required bool replaceSubTracks,
}) async {
  final clipCount = ref.read(spliceProvider).clips.length;
  var clearMain = false;
  if (clipCount > 0) {
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('主轨道已有 $clipCount 段片段'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'clear'),
            child: const Text('清空'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'keep'),
            child: const Text('保留'),
          ),
        ],
      ),
    );
    if (choice == null || !context.mounted) return false;
    clearMain = choice == 'clear';
  }

  if (clearMain) {
    await ref.read(spliceProvider.notifier).clear();
  }
  final editorNotifier = ref.read(editorProvider.notifier);
  if (replaceSubTracks) {
    editorNotifier.setSelectedSubTracks(sourceIds);
  } else {
    for (final id in sourceIds) {
      editorNotifier.ensureSubTrack(id);
    }
  }
  await ref.read(audioPlaybackCoordinatorProvider).stopAll();
  ref.read(mainTabIndexProvider.notifier).select(0);
  return true;
}
