/// 底部 Tab 当前下标（0 = 操作台/波形裁剪，1 = 所有音频，2 = 导出作品）。
///
/// 独立成 provider 是为了让「所有音频」页在开始创作时可直接切回操作台，
/// 避免跨页 Navigator 跳转与独立裁剪页。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

class MainTabIndexNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void select(int index) => state = index;
}

final mainTabIndexProvider =
    NotifierProvider<MainTabIndexNotifier, int>(MainTabIndexNotifier.new);
