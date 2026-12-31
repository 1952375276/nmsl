/// 「所有音频」页独立多选状态（与波形裁剪页副轨道选择互不影响）
///
/// 所有音频页的勾选仅属于本页；点击「开始创作」时把当次勾选一次性
/// 作为副轨道初始值传给 editorProvider，此后两边任何增删都彼此独立。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'audio_library_provider.dart';

class AudioSelectionNotifier extends Notifier<List<String>> {
  final List<String> _selected = [];

  @override
  List<String> build() {
    // 源文件被删除时仅清理本页勾选，不影响编辑页副轨道
    ref.listen(audioLibraryProvider.select((s) => s.sources), (_, sources) {
      final valid = sources.map((s) => s.id).toSet();
      _selected.removeWhere((id) => !valid.contains(id));
      state = List.unmodifiable(_selected);
    });
    return List.unmodifiable(_selected);
  }

  void toggle(String id) {
    if (_selected.contains(id)) {
      _selected.remove(id);
    } else {
      _selected.add(id);
    }
    state = List.unmodifiable(_selected);
  }

  void setAll(Iterable<String> ids) {
    _selected
      ..clear()
      ..addAll(ids);
    state = List.unmodifiable(_selected);
  }

  void clear() {
    _selected.clear();
    state = const [];
  }
}

final audioSelectionProvider =
    NotifierProvider<AudioSelectionNotifier, List<String>>(
  AudioSelectionNotifier.new,
);
