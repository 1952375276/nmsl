/// 导出配置 / 进度 / 取消页（对应需求文档 2.2 节、F-10 / F-11 / F-12 / F-13）
///
/// 导出完成后顶部 Toast 提示导出路径并引导前往「导出」Tab 查看与管理；
/// 本页不再保留底部结果卡片，分享 / 另存到 / 打开目录 / 删除统一在「导出」Tab 长按作品操作。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/hand_drawn.dart';
import '../../core/utils/app_toast.dart';
import '../../core/utils/time_formatter.dart';
import '../../domain/models/audio_clip.dart';
import '../../domain/models/export_config.dart';
import '../splice/splice_provider.dart';
import 'export_provider.dart';

class ExportPage extends ConsumerStatefulWidget {
  const ExportPage({super.key});

  @override
  ConsumerState<ExportPage> createState() => _ExportPageState();
}

class _ExportPageState extends ConsumerState<ExportPage> {
  late final TextEditingController _nameController;
  final FocusNode _nameFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController();
    // 首帧前生成智能默认名（源文件名_拼接日期 / vN）
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(exportProvider.notifier).refreshSuggestedName();
      _nameController.text = ref.read(exportProvider).outputName;
    });
  }

  @override
  void dispose() {
    _nameController.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final export = ref.watch(exportProvider);
    final splice = ref.watch(spliceProvider);
    final notifier = ref.read(exportProvider.notifier);
    final brightness = Theme.of(context).brightness;
    final ink = HandDrawn.inkOf(brightness);
    final noteYellow =
        brightness == Brightness.dark ? HandDrawn.darkNotes[0] : HandDrawn.noteYellow;
    final noteGreen =
        brightness == Brightness.dark ? HandDrawn.darkNotes[2] : HandDrawn.noteGreen;

    ref.listen<List<AudioClip>>(
      spliceProvider.select((s) => s.clips),
      (previous, current) {
        if (previous != null && previous.length != current.length) {
          notifier.refreshSuggestedName();
        }
      },
    );

    if (_nameController.text != export.outputName &&
        !_nameFocus.hasFocus) {
      _nameController.text = export.outputName;
    }

    ref.listen<String?>(
      exportProvider.select((s) => s.errorMessage),
      (_, error) {
        if (error != null && context.mounted) AppToast.show(context, error);
      },
    );
    ref.listen<String?>(
      exportProvider.select((s) => s.successMessage),
      (_, message) {
        if (message != null && context.mounted) {
          AppToast.show(
            context,
            message,
            duration: const Duration(seconds: 3),
          );
          notifier.clearSuccessMessage();
        }
      },
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('导出与分享'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(2),
          child: Container(height: 2, color: ink),
        ),
      ),
      body: PaperBackground(
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    SketchBox(
                      fill: noteYellow,
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            '导出内容',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(color: HandDrawn.noteInk),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '${splice.clips.length} 段 · ${formatMillis(splice.totalDurationMs)}',
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(color: HandDrawn.noteInk),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '预计大小约 ${_formatSize(export.estimateBytes(splice.totalDurationMs))}（按码率 × 时长 × 2.5 预留）',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(
                                  color: HandDrawn.noteInk.withValues(alpha: 0.75),
                                ),
                          ),
                        ],
                      ),
                    ),
                    const Positioned(top: -11, left: 24, child: PushPin(size: 18)),
                  ],
                ),
                const SizedBox(height: 14),
                Text('输出格式', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('MP3'),
                      selected: export.format == ExportFormat.mp3,
                      onSelected: export.busy
                          ? null
                          : (_) => notifier.setFormat(ExportFormat.mp3),
                    ),
                    ChoiceChip(
                      label: const Text('M4A (AAC)'),
                      selected: export.format == ExportFormat.m4a,
                      onSelected: export.busy
                          ? null
                          : (_) => notifier.setFormat(ExportFormat.m4a),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text('码率', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final bitrate in ExportBitrate.values)
                      ChoiceChip(
                        label: Text('${bitrate.value} kbps'),
                        selected: export.bitrate == bitrate,
                        onSelected: export.busy
                            ? null
                            : (_) => notifier.setBitrate(bitrate),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Text('文件名', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 8),
                TextField(
                  controller: _nameController,
                  focusNode: _nameFocus,
                  enabled: !export.busy,
                  onChanged: notifier.setOutputName,
                  decoration: InputDecoration(
                    hintText: '请输入导出文件名',
                    suffixText: '.${export.config.extension}',
                    helperText:
                        '非法字符自动替换：${export.sanitizedName}.${export.config.extension}',
                  ),
                ),
                const SizedBox(height: 18),
                if (export.exporting) ...[
                  LinearProgressIndicator(value: export.progress),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Text('导出中 ${(export.progress * 100).round()}%'),
                      const Spacer(),
                      OutlinedButton.icon(
                        onPressed: notifier.cancelExport,
                        icon: const Icon(Icons.close),
                        label: const Text('取消'),
                      ),
                    ],
                  ),
                ] else if (export.savingToLibrary) ...[
                  const LinearProgressIndicator(),
                  const SizedBox(height: 8),
                  Text('正在存入音乐库…',
                      style: Theme.of(context).textTheme.bodyMedium),
                ] else if (export.savingToDestination) ...[
                  const LinearProgressIndicator(),
                  const SizedBox(height: 8),
                  Text('正在选择保存位置…',
                      style: Theme.of(context).textTheme.bodyMedium),
                ] else ...[
                  FilledButton.icon(
                    onPressed: splice.clips.isEmpty
                        ? null
                        : () => notifier.startExport(),
                    icon: const Icon(Icons.file_download),
                    label: const Text('开始导出'),
                  ),
                ],
                if (export.interruptedExport != null &&
                    !export.busy &&
                    export.outputPath == null) ...[
                  const SizedBox(height: 14),
                  SketchBox(
                    fill: noteYellow,
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '上次导出未完成',
                          style: Theme.of(context)
                              .textTheme
                              .titleSmall
                              ?.copyWith(color: HandDrawn.noteInk),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${export.interruptedExport!.name} · '
                          '${(export.interruptedExport!.progress * 100).round()}% · '
                          '${_formatTime(export.interruptedExport!.startedAtMs)}',
                          style: Theme.of(context)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: HandDrawn.noteInk),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            OutlinedButton.icon(
                              key: const ValueKey('export_retry_interrupted_button'),
                              onPressed: () async {
                                await notifier.clearInterruptedExport();
                                await notifier.startExport();
                              },
                              icon: const Icon(Icons.replay, size: 18),
                              label: const Text('重新导出'),
                            ),
                            TextButton(
                              onPressed: notifier.clearInterruptedExport,
                              child: const Text('忽略'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
                if (export.errorMessage != null &&
                    export.canRetryError &&
                    !export.busy) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    key: const ValueKey('export_retry_button'),
                    onPressed: notifier.retryExport,
                    icon: const Icon(Icons.refresh),
                    label: const Text('重试导出'),
                  ),
                ],
                if (export.outputPath != null && !export.busy) ...[
                  const SizedBox(height: 18),
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      SketchBox(
                        fill: noteGreen,
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              '导出完成',
                              style: Theme.of(context)
                                  .textTheme
                                  .titleMedium
                                  ?.copyWith(color: HandDrawn.noteInk),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              export.libraryLocation ?? export.outputPath ?? '',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: HandDrawn.noteInk),
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                OutlinedButton.icon(
                                  key: const ValueKey('export_share_button'),
                                  onPressed: notifier.shareExport,
                                  icon: const Icon(Icons.share, size: 18),
                                  label: const Text('分享'),
                                ),
                                OutlinedButton.icon(
                                  key: const ValueKey('export_save_as_button'),
                                  onPressed: notifier.saveToChosenDestination,
                                  icon: const Icon(Icons.save_alt, size: 18),
                                  label: const Text('另存到…'),
                                ),
                                OutlinedButton.icon(
                                  key: const ValueKey('export_open_dir_button'),
                                  onPressed: notifier.openOutputDirectory,
                                  icon: const Icon(Icons.folder_open, size: 18),
                                  label: const Text('打开目录'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const Positioned(
                        top: -11,
                        left: 24,
                        child: PushPin(size: 18),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _pad(int n) => n.toString().padLeft(2, '0');

  static String _formatTime(int millis) {
    final date = DateTime.fromMillisecondsSinceEpoch(millis);
    return '${date.month}月${date.day}日 ${_pad(date.hour)}:${_pad(date.minute)}';
  }

  static String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}
