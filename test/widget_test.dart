// 骨架阶段基础测试：纯 Dart 工具 + 页面占位组件
// 后续按文档第二章补充 Domain 层单元测试与核心用例
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:audioclipper/core/utils/time_formatter.dart';
import 'package:audioclipper/features/home/home_page.dart';
import 'package:audioclipper/features/library/all_audio_page.dart';
import 'package:audioclipper/features/library/audio_library_provider.dart';
import 'package:audioclipper/features/main/main_tab_page.dart';
import 'package:audioclipper/features/main/widgets/app_bottom_bar.dart';

Widget _wrap(Widget child) => ProviderScope(child: MaterialApp(home: child));

class _LoadingLibrary extends AudioLibraryNotifier {
  @override
  AudioLibraryState build() => const AudioLibraryState(restored: false);
}

class _ReadyLibrary extends AudioLibraryNotifier {
  @override
  AudioLibraryState build() => const AudioLibraryState(restored: true);
}

Widget _wrapLoading(Widget child) => ProviderScope(
  overrides: [audioLibraryProvider.overrideWith(_LoadingLibrary.new)],
  child: MaterialApp(home: child),
);

Widget _wrapReady(Widget child) => ProviderScope(
  overrides: [audioLibraryProvider.overrideWith(_ReadyLibrary.new)],
  child: MaterialApp(home: child),
);

void main() {
  test('formatMillis 输出 mm:ss.S', () {
    expect(formatMillis(0), '00:00.0');
    expect(formatMillis(65300), '01:05.3');
    expect(formatMillis(-100), '00:00.0');
  });

  testWidgets('HomePage（操作台）显示波形裁剪内容', (WidgetTester tester) async {
    await tester.pumpWidget(_wrap(const HomePage()));
    expect(find.text('波形裁剪'), findsOneWidget);
    expect(find.byTooltip('添加音频'), findsOneWidget);
    expect(find.byTooltip('导出'), findsOneWidget);
  });

  testWidgets('音频库恢复中操作台与所有音频显示加载态而不是暂无音频', (WidgetTester tester) async {
    await tester.pumpWidget(_wrapLoading(const HomePage()));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('暂无音频'), findsNothing);

    await tester.pumpWidget(_wrapLoading(const AllAudioPage()));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('暂无音频'), findsNothing);
  });

  testWidgets('MainTabPage 第三个 Tab 为导出作品页', (WidgetTester tester) async {
    await tester.pumpWidget(_wrapReady(const MainTabPage()));

    expect(find.text('操作台'), findsOneWidget);
    expect(find.text('所有音频'), findsOneWidget);
    expect(find.text('导出'), findsOneWidget);
    expect(find.text('授权码'), findsOneWidget);

    await tester.tap(find.text('导出'));
    await tester.pumpAndSettle();

    expect(find.text('暂无导出作品'), findsOneWidget);
    expect(find.text('波形裁剪'), findsNothing);
  });

  testWidgets('MainTabPage 默认显示操作台，点击所有音频切换', (WidgetTester tester) async {
    await tester.pumpWidget(_wrapReady(const MainTabPage()));

    expect(find.text('波形裁剪'), findsOneWidget);
    expect(find.byTooltip('添加音频'), findsOneWidget);
    expect(find.byTooltip('导出'), findsOneWidget);
    expect(find.byTooltip('开始创作'), findsNothing);

    await tester.tap(find.text('所有音频'));
    await tester.pumpAndSettle();

    expect(find.text('波形裁剪'), findsNothing);
    expect(find.text('所有音频 (0)'), findsOneWidget);
    expect(find.byTooltip('导入本地音频'), findsOneWidget);
  });

  testWidgets('底部 Tab 高亮滑块切换时左右滑动', (WidgetTester tester) async {
    var index = 0;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) => MaterialApp(
          home: Scaffold(
            bottomNavigationBar: AppBottomBar(
              currentIndex: index,
              onTabSelected: (value) => setState(() => index = value),
            ),
          ),
        ),
      ),
    );
    final indicator = find.byKey(const ValueKey('app_bottom_bar_indicator'));
    expect(indicator, findsOneWidget);
    final startX = tester.getTopLeft(indicator).dx;
    Color? colorOf(String label) =>
        tester.widget<Text>(find.text(label)).style?.color;
    final selectedColor = colorOf('操作台');
    final unselectedColor = colorOf('所有音频');
    expect(selectedColor, isNot(unselectedColor));

    await tester.tap(find.text('所有音频'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    final middleX = tester.getTopLeft(indicator).dx;
    expect(middleX, greaterThan(startX));
    // 滑块移动途中，两个 Tab 的文字颜色都处于渐变中间态
    final midSelected = colorOf('操作台');
    final midTarget = colorOf('所有音频');
    expect(midSelected, isNot(selectedColor));
    expect(midSelected, isNot(unselectedColor));
    expect(midTarget, isNot(selectedColor));
    expect(midTarget, isNot(unselectedColor));

    await tester.pumpAndSettle();
    final endX = tester.getTopLeft(indicator).dx;
    expect(endX, greaterThan(middleX));
    expect(colorOf('操作台'), unselectedColor);
    expect(colorOf('所有音频'), selectedColor);

    await tester.tap(find.text('导出'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.getTopLeft(indicator).dx, greaterThan(endX));
    await tester.pumpAndSettle();
  });

  testWidgets('底部 Tab 点击不显示水波纹/高亮背景', (WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: AppBottomBar(
            currentIndex: 0,
            onTabSelected: (_) {},
          ),
        ),
      ),
    );
    final inkWells = tester.widgetList<InkWell>(find.byType(InkWell)).toList();
    expect(inkWells.length, 4);
    for (final inkWell in inkWells) {
      expect(
        inkWell.overlayColor?.resolve({WidgetState.pressed}),
        Colors.transparent,
      );
      expect(inkWell.splashColor, Colors.transparent);
      expect(inkWell.highlightColor, Colors.transparent);
    }
  });
}
