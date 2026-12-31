/// 记录最近一次可撤销操作所属的状态域，供全局撤销/重做按钮决定派发目标
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

abstract final class UndoOwner {
  static const String editor = 'editor';
  static const String splice = 'splice';
}

class UndoFocusNotifier extends Notifier<String> {
  @override
  String build() => UndoOwner.editor;

  void select(String owner) => state = owner;
}

final undoFocusProvider = NotifierProvider<UndoFocusNotifier, String>(
  UndoFocusNotifier.new,
);
