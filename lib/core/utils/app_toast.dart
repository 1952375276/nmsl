/// 屏幕顶部 1/5 处的浮层提示，带淡入淡出与轻微滑动过渡动画。
///
/// 替代底部 SnackBar：不占用底部操作区，同一时刻只显示一条，
/// 新提示会立即替换旧提示。
library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/hand_drawn.dart';

class AppToast {
  AppToast._();

  static OverlayEntry? _entry;

  /// 在屏幕顶部约 1/5 处显示提示；调用前需保证 [context] mounted。
  static void show(
    BuildContext context,
    String message, {
    Duration duration = const Duration(seconds: 2),
  }) {
    final overlay = Overlay.of(context, rootOverlay: true);
    _entry?.remove();
    _entry = null;

    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (_) => _ToastOverlay(
        message: message,
        duration: duration,
        onDismiss: () {
          if (identical(_entry, entry)) {
            _entry = null;
          }
          if (entry.mounted) entry.remove();
        },
      ),
    );
    _entry = entry;
    overlay.insert(entry);
  }
}

class _ToastOverlay extends StatefulWidget {
  const _ToastOverlay({
    required this.message,
    required this.duration,
    required this.onDismiss,
  });

  final String message;
  final Duration duration;
  final VoidCallback onDismiss;

  @override
  State<_ToastOverlay> createState() => _ToastOverlayState();
}

class _ToastOverlayState extends State<_ToastOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<Offset> _offset;
  Timer? _dismissTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
    _opacity = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _offset = Tween<Offset>(
      begin: const Offset(0, -0.06),
      end: Offset.zero,
    ).animate(_opacity);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_controller.forward());
      _dismissTimer = Timer(
        const Duration(milliseconds: 220) + widget.duration,
        () async {
          if (!mounted) return;
          await _controller.reverse();
          if (mounted) widget.onDismiss();
        },
      );
    });
  }

  @override
  void dispose() {
    _dismissTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Positioned.fill(
      child: IgnorePointer(
        child: Align(
          // y = -0.6 对应距屏幕顶部约 1/5 高度处
          alignment: const Alignment(0, -0.6),
          child: FadeTransition(
            opacity: _opacity,
            child: SlideTransition(
              position: _offset,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: SketchBox(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  // 高对比：浅色为深墨底 + 米白字（便签黄描边），深色为便签黄底 + 深墨字
                  fill: isDark ? HandDrawn.noteYellow : HandDrawn.lightInk,
                  borderColor:
                      isDark ? HandDrawn.noteInk : HandDrawn.noteYellow,
                  child: Text(
                    widget.message,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontFamily: HandDrawn.fontFamily,
                      color: isDark
                          ? HandDrawn.noteInk
                          : const Color(0xFFFFF8EE),
                      fontSize: 14,
                      height: 1.35,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
