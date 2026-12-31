/// 页面路由配置（对应需求文档 2.2 节）
/// 1.0 主闭环：操作台（波形裁剪）-> 导出与分享
library;

import 'package:material_ui/material_ui.dart';

import '../features/export/export_page.dart';
import '../features/main/main_tab_page.dart';

class AppRoutes {
  AppRoutes._();

  static const String home = '/';
  static const String export = '/export';

  static Map<String, WidgetBuilder> get builder => {
        home: (_) => const MainTabPage(),
        export: (_) => const ExportPage(),
      };
}
