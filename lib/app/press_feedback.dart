/// 通用按压反馈组件：按下缩放 + 轻触觉震动
///
/// 放在可点击/长按的卡片、片段与 Tab 外层，让用户按下时立刻看到缩放并感到轻震，
/// 产生「按到了」的明确反馈；不拦截内部 InkWell / GestureDetector 的原有手势。
library;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 轻点击震动
void hapticTap() {
  unawaited(HapticFeedback.selectionClick());
}

/// 长按/拖动开始时的较强震动
void hapticLongPress() {
  unawaited(HapticFeedback.mediumImpact());
}

class PressFeedback extends StatefulWidget {
  const PressFeedback({
    super.key,
    required this.child,
    this.enabled = true,
    this.scale = 0.94,
    this.haptic = true,
  });

  final Widget child;
  final bool enabled;

  /// 按下时缩放比例（1.0 表示不缩放）
  final double scale;

  /// 按下时是否触发轻震动
  final bool haptic;

  @override
  State<PressFeedback> createState() => _PressFeedbackState();
}

class _PressFeedbackState extends State<PressFeedback> {
  bool _pressed = false;
  int _activePointers = 0;

  void _handleDown(PointerDownEvent event) {
    if (!widget.enabled) return;
    _activePointers++;
    if (!_pressed) {
      setState(() => _pressed = true);
      if (widget.haptic) {
        unawaited(HapticFeedback.lightImpact());
      }
    }
  }

  void _handleUpOrCancel(PointerEvent event) {
    _activePointers = _activePointers > 0 ? _activePointers - 1 : 0;
    if (_activePointers == 0 && _pressed) {
      setState(() => _pressed = false);
    }
  }

  @override
  void didUpdateWidget(covariant PressFeedback oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled && _pressed) {
      _pressed = false;
      _activePointers = 0;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: _handleDown,
      onPointerUp: _handleUpOrCancel,
      onPointerCancel: _handleUpOrCancel,
      child: AnimatedScale(
        scale: _pressed && widget.enabled ? widget.scale : 1,
        duration: const Duration(milliseconds: 90),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}
