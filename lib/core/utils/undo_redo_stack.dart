/// 通用撤销 / 重做快照栈（纯 Dart，便于单测）
///
/// 只保存状态元数据快照，不复制音频文件。针对滑块拖动等高频操作提供
/// 时间窗口合并：同一 [coalesceKey] 在窗口内连续记录时只保留最早一次快照，
/// 从而把一次拖动压缩为一步撤销。
library;

class UndoRedoStack<T> {
  UndoRedoStack({
    this.limit = 40,
    this.coalesceWindow = const Duration(milliseconds: 500),
  }) : assert(limit > 0);

  /// 最多保留的撤销步数
  final int limit;

  /// 同一事务的合并窗口
  final Duration coalesceWindow;

  final List<T> _undo = <T>[];
  final List<T> _redo = <T>[];

  String? _lastKey;
  DateTime? _lastRecordedAt;

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;
  int get undoCount => _undo.length;
  int get redoCount => _redo.length;

  /// 在修改状态前调用，记录修改前的快照 [before]。
  ///
  /// 传入相同 [key] 且在 [coalesceWindow] 内连续调用时视为同一次连续操作，
  /// 保留该事务开始时最早的快照，并清空重做栈。
  void record(T before, {String? key, DateTime? now}) {
    final timestamp = now ?? DateTime.now();
    final canCoalesce = key != null &&
        key == _lastKey &&
        _lastRecordedAt != null &&
        timestamp.difference(_lastRecordedAt!) <= coalesceWindow;
    if (canCoalesce) {
      _lastRecordedAt = timestamp;
      return;
    }
    _undo.add(before);
    if (_undo.length > limit) _undo.removeAt(0);
    _redo.clear();
    _lastKey = key;
    _lastRecordedAt = timestamp;
  }

  /// 撤销一步：返回应恢复的快照，并把 [current] 压入重做栈。
  T? undo(T current) {
    if (_undo.isEmpty) return null;
    _redo.add(current);
    final snapshot = _undo.removeLast();
    _lastKey = null;
    _lastRecordedAt = null;
    return snapshot;
  }

  /// 重做一步：返回应恢复的快照，并把 [current] 压回撤销栈。
  T? redo(T current) {
    if (_redo.isEmpty) return null;
    _undo.add(current);
    if (_undo.length > limit) _undo.removeAt(0);
    final snapshot = _redo.removeLast();
    _lastKey = null;
    _lastRecordedAt = null;
    return snapshot;
  }

  void clear() {
    _undo.clear();
    _redo.clear();
    _lastKey = null;
    _lastRecordedAt = null;
  }
}
