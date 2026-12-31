/// 主框架页：底部 Tab（操作台 / 所有音频 / 导出 / 授权码）
/// 替换原 HomePage 作为首页入口（路由 '/'）。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/utils/audio_playback_coordinator.dart';
import '../editor/editor_provider.dart';
import '../export/exported_works_page.dart';
import '../home/home_page.dart';
import '../library/all_audio_page.dart';
import '../license/license_info_page.dart';
import '../license/license_provider.dart';
import '../splice/splice_provider.dart';
import 'main_tab_index_provider.dart';
import 'widgets/app_bottom_bar.dart';

class MainTabPage extends ConsumerStatefulWidget {
  const MainTabPage({super.key});

  @override
  ConsumerState<MainTabPage> createState() => _MainTabPageState();
}

class _MainTabPageState extends ConsumerState<MainTabPage>
    with WidgetsBindingObserver {
  static const Duration _tabRecheckDebounce = Duration(milliseconds: 300);
  Timer? _tabRecheckTimer;

  static const List<Widget> _pages = [
    HomePage(),
    AllAudioPage(),
    ExportedWorksPage(),
    LicenseInfoPage(),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      // 切后台/离开应用前强制写入尚在防抖中的操作台与主轨道数据
      unawaited(ref.read(editorProvider.notifier).flush());
      unawaited(ref.read(spliceProvider.notifier).flush());
    }
  }

  void _onTabSelected(int index) {
    if (index == ref.read(mainTabIndexProvider)) return;
    unawaited(ref.read(audioPlaybackCoordinatorProvider).stopAll());
    ref.read(mainTabIndexProvider.notifier).select(index);
    _scheduleLicenseRecheck();
  }

  /// 切换 Tab 时防抖静默校验授权状态：连续切换只在最后一次切换后请求一次
  /// 不切到「正在验证授权…」页，校验结果（锁定/过期/拉黑/断网）直接生效
  void _scheduleLicenseRecheck() {
    _tabRecheckTimer?.cancel();
    _tabRecheckTimer = Timer(_tabRecheckDebounce, () {
      if (!mounted) return;
      if (ref.read(licenseProvider).status != LicenseGateStatus.active) {
        return;
      }
      unawaited(ref.read(licenseProvider.notifier).recheck(silent: true));
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tabRecheckTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final currentIndex = ref.watch(mainTabIndexProvider);
    return Scaffold(
      body: IndexedStack(
        index: currentIndex,
        children: _pages,
      ),
      bottomNavigationBar: AppBottomBar(
        currentIndex: currentIndex,
        onTabSelected: _onTabSelected,
      ),
    );
  }
}
