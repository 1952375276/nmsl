// 自定义 1/5 屏幕位置 Toast 单测
import 'package:audioclipper/core/utils/app_toast.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('AppToast 显示在屏幕顶部 1/5 处并带过渡动画', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox())));

    AppToast.show(tester.element(find.byType(Scaffold)), '测试提示');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));

    expect(find.text('测试提示'), findsOneWidget);
    expect(
      find.ancestor(
        of: find.text('测试提示'),
        matching: find.byType(FadeTransition),
      ),
      findsOneWidget,
    );
    expect(
      find.ancestor(
        of: find.text('测试提示'),
        matching: find.byType(SlideTransition),
      ),
      findsOneWidget,
    );
    final align = tester.widget<Align>(find.ancestor(
      of: find.text('测试提示'),
      matching: find.byType(Align),
    ));
    expect(align.alignment, const Alignment(0, -0.6));

    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    await tester.pump();
    expect(find.text('测试提示'), findsNothing);
  });
}
