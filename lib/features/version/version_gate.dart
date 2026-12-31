/// 启动版本门禁：包在 `MaterialApp.builder` 最外层，先于授权门禁执行
///
/// 与服务器「当前生效版本」严格比对（版本号 + 构建号）；不一致时强制更新，
/// 不下载（iOS 为不前往更新）只能退出；网络异常时放行进入原授权流程。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/hand_drawn.dart';
import '../../app/press_feedback.dart';
import '../../core/utils/app_toast.dart';
import '../../infrastructure/version/version_api.dart';
import 'version_provider.dart';

class VersionGate extends ConsumerStatefulWidget {
  const VersionGate({super.key, this.child});

  final Widget? child;

  @override
  ConsumerState<VersionGate> createState() => _VersionGateState();
}

class _VersionGateState extends ConsumerState<VersionGate> {
  bool _downloading = false;
  int _received = 0;
  int _total = -1;
  String? _hint;
  String? _downloadedPath;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(ref.read(versionProvider.notifier).bootstrap());
    });
  }

  Future<void> _startDownload(RemoteVersion remote) async {
    if (_downloading || remote.downloadUrl == null || !mounted) return;
    final installer = ref.read(appInstallerProvider);
    if (!installer.isSupported) {
      setState(() {
        _hint = 'iOS 不支持在应用内直接安装，请前往 TestFlight 或官方分发渠道更新后重新打开应用';
      });
      return;
    }
    setState(() {
      _downloading = true;
      _received = 0;
      _total = -1;
      _hint = null;
    });
    try {
      final file = await ref.read(versionApiProvider).downloadPackage(
            remote.downloadUrl!,
            onProgress: (received, total) {
              if (!mounted) return;
              setState(() {
                _received = received;
                _total = total;
              });
            },
            onCancel: () => !mounted,
          );
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _downloadedPath = file.path;
      });
      final started = await installer.installApk(file.path);
      if (!mounted) return;
      if (!started) {
        setState(() {
          _hint = '已打开系统「安装未知应用」权限设置，请允许本应用安装后返回点「重新安装」';
        });
      } else {
        AppToast.show(context, '下载完成，请在系统弹窗中确认安装');
      }
    } on VersionNetworkException catch (e) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _hint = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _hint = '下载失败：$e';
      });
    }
  }

  void _exit() {
    ref.read(appExiterProvider)();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(versionProvider);
    if (state.status == VersionGateStatus.upToDate ||
        state.status == VersionGateStatus.skipped) {
      return widget.child ?? const SizedBox.shrink();
    }
    final brightness = Theme.of(context).brightness;
    final gatePage = Material(
      color: HandDrawn.paperOf(brightness),
      child: PaperBackground(
        child: SizedBox.expand(
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      SketchBox(
                        padding: const EdgeInsets.fromLTRB(22, 32, 22, 22),
                        child: state.status == VersionGateStatus.checking
                            ? const _CheckingView()
                            : _UpdateView(
                                remote: state.remote,
                                isAndroid: ref.read(appInstallerProvider).isSupported,
                                downloading: _downloading,
                                received: _received,
                                total: _total,
                                hint: _hint,
                                hasDownloaded: _downloadedPath != null,
                                onDownload: () => _startDownload(state.remote!),
                                onExit: _exit,
                              ),
                      ),
                      const Positioned(top: -13, left: 28, child: PushPin(size: 20)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return Navigator(
      pages: [
        MaterialPage<void>(
          key: const ValueKey('version_gate_page'),
          child: gatePage,
        ),
      ],
      onDidRemovePage: (page) {},
    );
  }
}

class _CheckingView extends StatelessWidget {
  const _CheckingView();

  @override
  Widget build(BuildContext context) {
    return const Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 34,
          height: 34,
          child: CircularProgressIndicator(strokeWidth: 3),
        ),
        SizedBox(height: 18),
        Text(
          '正在校验版本…',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }
}

class _UpdateView extends StatelessWidget {
  const _UpdateView({
    required this.remote,
    required this.isAndroid,
    required this.downloading,
    required this.received,
    required this.total,
    required this.hint,
    required this.hasDownloaded,
    required this.onDownload,
    required this.onExit,
  });

  final RemoteVersion? remote;
  final bool isAndroid;
  final bool downloading;
  final int received;
  final int total;
  final String? hint;
  final bool hasDownloaded;
  final VoidCallback onDownload;
  final VoidCallback onExit;

  String _versionLabel() {
    final value = remote?.versionName ?? '新版本';
    final build = remote?.buildNumber;
    return build == null || build.isEmpty ? value : '$value ($build)';
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final progress = total > 0
        ? (received / total).clamp(0.0, 1.0)
        : null;
    final primaryLabel = downloading
        ? '下载中…'
        : hasDownloaded
            ? '重新安装'
            : isAndroid
                ? '下载'
                : '前往更新';
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '发现新版本',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 10),
        Text(
          '当前版本与服务器不一致，请更新至 ${_versionLabel()} 后继续使用',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 14, height: 1.6),
        ),
        if (remote?.releaseNote != null && remote!.releaseNote!.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: HandDrawn.noteYellow,
              border: Border.all(color: HandDrawn.noteInk, width: 2),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              '更新说明：${remote!.releaseNote}',
              style: const TextStyle(fontSize: 13, height: 1.6),
            ),
          ),
        ],
        if (downloading) ...[
          const SizedBox(height: 18),
          LinearProgressIndicator(
            value: progress,
            minHeight: 10,
            backgroundColor: HandDrawn.noteBlue,
            color: HandDrawn.noteInk,
          ),
          const SizedBox(height: 8),
          Text(
            progress == null
                ? '已下载 ${_formatBytes(received)}'
                : '已下载 ${_formatBytes(received)} / ${_formatBytes(total)}（${(progress * 100).toInt()}%）',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13),
          ),
        ],
        if (hint != null) ...[
          const SizedBox(height: 14),
          Text(
            hint!,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, color: HandDrawn.noteRed),
          ),
        ],
        const SizedBox(height: 22),
        Row(
          children: [
            Expanded(
              child: PressFeedback(
                enabled: !downloading,
                child: FilledButton(
                  key: const ValueKey('version_update_download_button'),
                  onPressed: downloading ? null : onDownload,
                  style: FilledButton.styleFrom(
                    backgroundColor: HandDrawn.noteGreen,
                    foregroundColor: HandDrawn.noteInk,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: Text(primaryLabel),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: PressFeedback(
                child: OutlinedButton(
                  key: const ValueKey('version_update_exit_button'),
                  onPressed: onExit,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: HandDrawn.noteInk,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: const Text('退出'),
                ),
              ),
            ),
          ],
        ),
        if (!isAndroid) ...[
          const SizedBox(height: 12),
          const Text(
            'iOS 请在 TestFlight 或官方分发渠道更新后重新打开',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12),
          ),
        ],
      ],
    );
  }
}
