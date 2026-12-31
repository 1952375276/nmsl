/// 导入音频进度弹出框
///
/// 波形裁剪页与所有音频页导入音频时统一调用 [importAudioWithProgressDialog]：
/// 弹出不可关闭的进度对话框（实时显示导入进度条与百分比），导入结束自动关闭。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../domain/models/audio_source.dart';
import '../audio_library_provider.dart';

/// 弹出导入进度对话框并执行导入；返回导入成功的音频，用户取消或失败返回 null。
Future<AudioSource?> importAudioWithProgressDialog(
  BuildContext context,
  WidgetRef ref,
) async {
  if (ref.read(audioLibraryProvider).importing) return null;
  final future = ref.read(audioLibraryProvider.notifier).importAudio();
  if (context.mounted) {
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const ImportProgressDialog(),
      ),
    );
  }
  return future;
}

class ImportProgressDialog extends ConsumerStatefulWidget {
  const ImportProgressDialog({super.key});

  @override
  ConsumerState<ImportProgressDialog> createState() =>
      _ImportProgressDialogState();
}

class _ImportProgressDialogState extends ConsumerState<ImportProgressDialog> {
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!ref.read(audioLibraryProvider).importing) _closeDialog();
    });
  }

  void _closeDialog() {
    if (_closed || !mounted) return;
    _closed = true;
    final navigator = Navigator.of(context);
    if (navigator.canPop()) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final importing = ref.watch(
      audioLibraryProvider.select((s) => s.importing),
    );
    final progress = ref.watch(
      audioLibraryProvider.select((s) => s.importProgress),
    );
    if (!importing) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _closeDialog());
    }
    final value = progress?.clamp(0.0, 1.0);
    final percent = ((value ?? 0) * 100).round();
    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: const Text('正在导入音频'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LinearProgressIndicator(value: value),
            const SizedBox(height: 12),
            Text(
              value == null ? '准备中…' : '导入进度 $percent%',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
