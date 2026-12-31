// 点击/长按反馈组件单测：按下缩放、抬起恢复，且不遮挡内部点击事件
import 'package:audioclipper/app/press_feedback.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('PressFeedback 按下缩放、抬起恢复', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: PressFeedback(
              child: SizedBox(
                width: 100,
                height: 100,
                child: ColoredBox(color: Colors.amber),
              ),
            ),
          ),
        ),
      ),
    );

    AnimatedScale scaleWidget() =>
        tester.widget<AnimatedScale>(find.byType(AnimatedScale));
    expect(scaleWidget().scale, 1);

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(PressFeedback)),
    );
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump();
    expect(scaleWidget().scale, closeTo(0.94, 0.001));

    await gesture.up();
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump();
    expect(scaleWidget().scale, 1);
  });

  testWidgets('PressFeedback 不拦截内部点击', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: PressFeedback(
              child: InkWell(
                onTap: () => taps++,
                child: const SizedBox(
                  width: 100,
                  height: 100,
                  child: ColoredBox(color: Colors.amber),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(PressFeedback));
    await tester.pumpAndSettle();
    expect(taps, 1);
  });

  testWidgets('PressFeedback enabled=false 时不缩放', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: PressFeedback(
              enabled: false,
              child: SizedBox(
                width: 100,
                height: 100,
                child: ColoredBox(color: Colors.amber),
              ),
            ),
          ),
        ),
      ),
    );
    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(PressFeedback)),
    );
    await tester.pump(const Duration(milliseconds: 120));
    final scale = tester.widget<AnimatedScale>(find.byType(AnimatedScale));
    expect(scale.scale, 1);
    await gesture.up();
  });
}
