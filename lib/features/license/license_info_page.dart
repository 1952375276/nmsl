/// 「授权码」Tab：展示当前授权码与到期时间，并支持更换授权码
///
/// 授权信息来自 `licenseProvider` 中的本地记录（每次校验成功后同步最新到期时间）；
/// 更换授权码调用 `LicenseNotifier.changeCode`，失败时保留当前授权并在弹框内提示错误。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/hand_drawn.dart';
import '../../app/press_feedback.dart';
import '../../core/utils/app_toast.dart';
import 'license_change_code_dialog.dart';
import 'license_provider.dart';

/// 将服务端返回的 ISO 到期时间格式化为本地 `yyyy-MM-dd HH:mm`；null/空表示永久有效
String formatLicenseExpiry(String? raw) {
  if (raw == null || raw.trim().isEmpty) return '永久有效';
  final date = DateTime.tryParse(raw)?.toLocal();
  if (date == null) return raw;
  String two(int value) => value.toString().padLeft(2, '0');
  return '${date.year}-${two(date.month)}-${two(date.day)} '
      '${two(date.hour)}:${two(date.minute)}';
}

class LicenseInfoPage extends ConsumerWidget {
  const LicenseInfoPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final ink = HandDrawn.inkOf(brightness);
    final inkSoft = HandDrawn.inkSoftOf(brightness);
    final state = ref.watch(licenseProvider);
    final record = state.record;
    final hasCode = record != null && record.hasCode;
    final codeText = hasCode ? record.code : '—';
    final expiryText = hasCode ? formatLicenseExpiry(record.expiresAt) : '—';

    return Scaffold(
      appBar: AppBar(
        title: const Text('授权码'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(2),
          child: Container(height: 2, color: ink),
        ),
      ),
      body: PaperBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 26, 16, 24),
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  SketchBox(
                    padding: const EdgeInsets.fromLTRB(22, 30, 22, 22),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          '当前授权码',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: inkSoft,
                          ),
                        ),
                        const SizedBox(height: 8),
                        SelectableText(
                          codeText,
                          key: const ValueKey('license_info_code'),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontSize: 22,
                            letterSpacing: 1.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 18),
                        Divider(color: ink.withValues(alpha: 0.25), height: 1),
                        const SizedBox(height: 18),
                        Text(
                          '到期时间',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: inkSoft,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          expiryText,
                          key: const ValueKey('license_info_expiry'),
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 24),
                        PressFeedback(
                          enabled: !state.submitting,
                          child: FilledButton.icon(
                            key: const ValueKey('license_change_button'),
                            onPressed: () => _showChangeDialog(context, ref),
                            icon: const Icon(Icons.autorenew),
                            label: const Text('更换授权码'),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Positioned(
                    top: -13,
                    left: 28,
                    child: PushPin(size: 20),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showChangeDialog(BuildContext context, WidgetRef ref) async {
    final changed = await showLicenseChangeCodeDialog(context, ref);
    if (changed == true && context.mounted) {
      AppToast.show(context, '授权码已更换');
    }
  }
}

