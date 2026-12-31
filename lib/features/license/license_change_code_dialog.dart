/// 更换授权码弹框：在「授权码」Tab 与门禁页（锁定 / 过期 / 停用 / 无法验证）共用
///
/// 提交后调用 `LicenseNotifier.changeCode`：
/// - 返回 null 表示更换成功（弹框关闭，调用方按需提示）；
/// - 返回错误文案表示失败（弹框内展示错误，当前授权保持不变）。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/press_feedback.dart';
import 'license_provider.dart';

/// 弹出更换授权码弹框；返回 true 表示更换成功
Future<bool?> showLicenseChangeCodeDialog(
  BuildContext context,
  WidgetRef ref,
) {
  final notifier = ref.read(licenseProvider.notifier);
  return showDialog<bool>(
    context: context,
    builder: (_) => ChangeCodeDialog(
      onSubmit: (code) => notifier.changeCode(code),
    ),
  );
}

class ChangeCodeDialog extends StatefulWidget {
  const ChangeCodeDialog({super.key, required this.onSubmit});

  final Future<String?> Function(String code) onSubmit;

  @override
  State<ChangeCodeDialog> createState() => _ChangeCodeDialogState();
}

class _ChangeCodeDialogState extends State<ChangeCodeDialog> {
  final TextEditingController _controller = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    final error = await widget.onSubmit(_controller.text);
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _submitting = false;
      _error = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('更换授权码'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('license_change_input'),
            controller: _controller,
            enabled: !_submitting,
            autofocus: true,
            textAlign: TextAlign.center,
            textCapitalization: TextCapitalization.characters,
            autocorrect: false,
            enableSuggestions: false,
            style: const TextStyle(
              fontSize: 18,
              letterSpacing: 1.6,
              fontWeight: FontWeight.w600,
            ),
            decoration: const InputDecoration(
              hintText: 'XXXX-XXXX-XXXX',
              prefixIcon: Icon(Icons.key_outlined),
            ),
            onSubmitted: _submitting ? null : (_) => _submit(),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(
              _error!,
              key: const ValueKey('license_change_error'),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),
        PressFeedback(
          enabled: !_submitting,
          child: FilledButton(
            key: const ValueKey('license_change_confirm'),
            onPressed: _submitting ? null : _submit,
            child: Text(_submitting ? '更换中…' : '确认更换'),
          ),
        ),
      ],
    );
  }
}
