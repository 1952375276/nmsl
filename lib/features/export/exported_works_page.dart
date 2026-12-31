/// 「导出」Tab：展示本地持久化的导出作品
///
/// 长按作品卡片弹出操作框：分享 / 另存到… / 打开目录 / 删除。
/// 记录来自 `exportHistoryProvider`（JSON 本地持久化），重启 App 后仍可查看与管理。
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/hand_drawn.dart';
import '../../app/palette.dart';
import '../../app/press_feedback.dart';
import '../../core/errors/app_exception.dart';
import '../../core/utils/app_toast.dart';
import '../../core/utils/file_cache_manager.dart';
import '../../core/utils/time_formatter.dart';
import '../../domain/models/exported_work.dart';
import '../../infrastructure/export/export_destination_service.dart';
import '../../infrastructure/export/share_service.dart';
import 'export_history_provider.dart';
import 'export_provider.dart';
import 'exported_work_player_dialog.dart';

enum ExportedWorkAction { play, share, saveAs, openDirectory, delete }

class ExportedWorksPage extends ConsumerWidget {
  const ExportedWorksPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final works = ref.watch(exportHistoryProvider);
    final ink = HandDrawn.inkOf(Theme.of(context).brightness);

    return Scaffold(
      appBar: AppBar(
        title: Text(works.isEmpty ? '导出作品' : '导出作品（${works.length}）'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(2),
          child: Container(height: 2, color: ink),
        ),
      ),
      body: PaperBackground(
        child: works.isEmpty
            ? const Center(child: Text('暂无导出作品'))
            : SafeArea(
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
                  itemCount: works.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 14),
                  itemBuilder: (context, index) => _ExportedWorkCard(
                    key: ValueKey('exported_work_${works[index].id}'),
                    work: works[index],
                    colorIndex: index,
                    onLongPress: () {
                      hapticLongPress();
                      _handleAction(context, ref, works[index]);
                    },
                  ),
                ),
              ),
      ),
    );
  }

  Future<void> _handleAction(
    BuildContext context,
    WidgetRef ref,
    ExportedWork work,
  ) async {
    final action = await showExportedWorkActions(context, work);
    if (action == null || !context.mounted) return;
    switch (action) {
      case ExportedWorkAction.play:
        await showExportedWorkPlayerDialog(context, ref, work);
      case ExportedWorkAction.share:
        await _share(context, ref, work);
      case ExportedWorkAction.saveAs:
        await _saveAs(context, ref, work);
      case ExportedWorkAction.openDirectory:
        await _openDirectory(context, ref, work);
      case ExportedWorkAction.delete:
        await _delete(context, ref, work);
    }
  }

  Future<void> _share(
    BuildContext context,
    WidgetRef ref,
    ExportedWork work,
  ) async {
    if (!File(work.appPath).existsSync()) {
      AppToast.show(context, '导出文件已不存在');
      return;
    }
    try {
      final outcome = await ref
          .read(shareServiceProvider)
          .shareFile(path: work.appPath, subject: work.fileName);
      if (outcome == ShareOutcome.unavailable && context.mounted) {
        AppToast.show(context, '当前设备不支持系统分享');
      }
    } on AppException catch (e) {
      if (context.mounted) AppToast.show(context, e.message);
    } catch (e) {
      if (context.mounted) AppToast.show(context, '分享失败，请重试：$e');
    }
  }

  Future<void> _saveAs(
    BuildContext context,
    WidgetRef ref,
    ExportedWork work,
  ) async {
    if (!File(work.appPath).existsSync()) {
      AppToast.show(context, '导出文件已不存在');
      return;
    }
    try {
      final destination = await ref
          .read(exportDestinationServiceProvider)
          .pickAndSave(
            sourcePath: work.appPath,
            suggestedName: work.fileName,
            mimeType: exportMimeType(work.format),
          );
      if (destination == null) return;
      await ref
          .read(exportHistoryProvider.notifier)
          .update(work.copyWith(savedDestinationName: destination.displayName));
      if (context.mounted) {
        AppToast.show(context, '已另存到：${destination.displayName}');
      }
    } on AppException catch (e) {
      if (context.mounted) AppToast.show(context, e.message);
    } catch (e) {
      if (context.mounted) AppToast.show(context, '保存失败：$e');
    }
  }

  Future<void> _openDirectory(
    BuildContext context,
    WidgetRef ref,
    ExportedWork work,
  ) async {
    final location = work.libraryLocation;
    var directory = 'Music/AudioClipper';
    if (location != null && location.contains('/')) {
      directory = location.substring(0, location.lastIndexOf('/'));
    }
    try {
      await ref
          .read(exportDestinationServiceProvider)
          .openDirectory(
            relativeDirectory: directory,
            fileUri: work.libraryUri,
          );
    } on AppException catch (e) {
      if (context.mounted) AppToast.show(context, e.message);
    } catch (e) {
      if (context.mounted) AppToast.show(context, '打开目录失败：$e');
    }
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    ExportedWork work,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除导出作品'),
        content: Text('将删除「${work.fileName}」的应用内副本与音乐库记录，确定删除？'),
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

    try {
      await FileCacheManager.deleteIfExists(work.appPath);
    } catch (_) {
      // 文件已不存在时忽略
    }
    final uri = work.libraryUri;
    if (uri != null && uri.isNotEmpty) {
      try {
        await ref
            .read(exportDestinationServiceProvider)
            .deleteFromMusicLibrary(uri: uri);
      } catch (_) {
        // 音乐库条目删除失败不阻塞记录删除
      }
    }
    await ref.read(exportHistoryProvider.notifier).remove(work.id);
    if (context.mounted) {
      AppToast.show(context, '已删除：${work.fileName}');
    }
  }
}

/// 长按作品弹出操作框：播放 / 分享 / 另存到… / 打开目录 / 删除
Future<ExportedWorkAction?> showExportedWorkActions(
  BuildContext context,
  ExportedWork work,
) => showModalBottomSheet<ExportedWorkAction>(
  context: context,
  showDragHandle: true,
  builder: (ctx) {
    final colorScheme = Theme.of(ctx).colorScheme;
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 2, 20, 10),
              child: Text(
                work.fileName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(ctx).textTheme.titleMedium,
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.play_arrow),
              title: const Text('播放'),
              onTap: () => Navigator.pop(ctx, ExportedWorkAction.play),
            ),
            ListTile(
              leading: const Icon(Icons.share),
              title: const Text('分享'),
              onTap: () => Navigator.pop(ctx, ExportedWorkAction.share),
            ),
            ListTile(
              leading: const Icon(Icons.save_as),
              title: const Text('另存到…'),
              onTap: () => Navigator.pop(ctx, ExportedWorkAction.saveAs),
            ),
            ListTile(
              leading: const Icon(Icons.folder_open),
              title: const Text('打开目录'),
              onTap: () => Navigator.pop(ctx, ExportedWorkAction.openDirectory),
            ),
            ListTile(
              leading: Icon(Icons.delete_outline, color: colorScheme.error),
              title: Text('删除', style: TextStyle(color: colorScheme.error)),
              onTap: () => Navigator.pop(ctx, ExportedWorkAction.delete),
            ),
          ],
        ),
      ),
    );
  },
);

class _ExportedWorkCard extends StatelessWidget {
  const _ExportedWorkCard({
    super.key,
    required this.work,
    required this.colorIndex,
    required this.onLongPress,
  });

  final ExportedWork work;
  final int colorIndex;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final fill = ClipPalette.fill(colorIndex, brightness);
    final metaStyle = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: HandDrawn.noteInk.withValues(alpha: 0.8));
    final timeStyle = Theme.of(context).textTheme.labelSmall
        ?.copyWith(color: HandDrawn.noteInk.withValues(alpha: 0.65));

    return PressFeedback(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onLongPress: onLongPress,
        child: SketchBox(
          fill: fill,
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.audio_file_rounded,
                size: 34,
                color: HandDrawn.noteInk,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      work.fileName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall
                          ?.copyWith(color: HandDrawn.noteInk),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${work.formatLabel} · ${work.bitrate.value} kbps · '
                      '${formatMillis(work.durationMs)} · ${_formatSize(work.sizeBytes)}',
                      style: metaStyle,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      work.libraryLocation ?? work.appPath,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: metaStyle,
                    ),
                    if (work.savedDestinationName != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        '已另存到：${work.savedDestinationName}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: metaStyle,
                      ),
                    ],
                    const SizedBox(height: 4),
                    Text(_formatDate(work.createdAtMs), style: timeStyle),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  static String _formatDate(int ms) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int value) => value.toString().padLeft(2, '0');
    return '${dt.year}/${two(dt.month)}/${two(dt.day)} '
        '${two(dt.hour)}:${two(dt.minute)}';
  }
}
