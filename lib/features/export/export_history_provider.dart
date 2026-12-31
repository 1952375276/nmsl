/// 导出作品历史状态（「导出」Tab 数据源，对应新增的本地持久化需求）
///
/// 启动时从本地 JSON 恢复，导出成功后追加记录，删除 / 另存到后同步更新并回写磁盘。
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/models/exported_work.dart';
import '../../infrastructure/storage/export_history_storage.dart';

class ExportHistoryNotifier extends Notifier<List<ExportedWork>> {
  bool _disposed = false;

  @override
  List<ExportedWork> build() {
    // build 若因依赖变化重跑会触发上一次 onDispose，需重置；仅真正销毁时保持 true
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    unawaited(_restore());
    return const [];
  }

  Future<void> _restore() async {
    try {
      final stored = await ref.read(exportHistoryStorageProvider).load();
      if (_disposed || state.isNotEmpty) return;
      final valid = stored
          .where((w) => File(w.appPath).existsSync())
          .toList()
        ..sort((a, b) => b.createdAtMs.compareTo(a.createdAtMs));
      state = List.unmodifiable(valid);
    } catch (_) {
      // 读取失败保持空列表，不影响使用
    }
  }

  Future<void> add(ExportedWork work) async {
    if (_disposed) return;
    state = List.unmodifiable([work, ...state]);
    await _persist();
  }

  Future<void> update(ExportedWork work) async {
    if (_disposed) return;
    state = List.unmodifiable([
      for (final item in state) item.id == work.id ? work : item,
    ]);
    await _persist();
  }

  Future<void> remove(String id) async {
    if (_disposed) return;
    state = List.unmodifiable(state.where((w) => w.id != id));
    await _persist();
  }

  Future<void> _persist() async {
    try {
      await ref.read(exportHistoryStorageProvider).save(state);
    } catch (_) {
      // 持久化失败不阻塞当前操作
    }
  }
}

final exportHistoryProvider =
    NotifierProvider<ExportHistoryNotifier, List<ExportedWork>>(
  ExportHistoryNotifier.new,
);
