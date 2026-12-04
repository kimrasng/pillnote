import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pillnote/widgets/common/app_snack_bar.dart';

void main() {
  var undone = 0;

  Future<void> show(
    WidgetTester tester, {
    String? actionLabel,
    String message = '복용을 기록했어요.',
  }) async {
    undone = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => ScaffoldMessenger.of(context).showAppSnackBar(
                message,
                actionLabel: actionLabel,
                onAction: () => undone++,
              ),
              child: const Text('열기'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('열기'));
    await tester.pump();
  }

  double top(WidgetTester tester) =>
      tester.getTopLeft(find.text('복용을 기록했어요.')).dy;

  testWidgets('slides up, stays three seconds, then slides back down', (
    tester,
  ) async {
    await show(tester);
    await tester.pump(const Duration(milliseconds: 400));
    final resting = top(tester);
    expect(find.text('복용을 기록했어요.'), findsOneWidget);

    // Fully visible and still for the whole three seconds after arriving.
    await tester.pump(const Duration(milliseconds: 2900));
    expect(top(tester), resting);

    // Then it eases down rather than vanishing: lower and still on screen.
    await tester.pump(const Duration(milliseconds: 380));
    final midway = top(tester);
    expect(midway, greaterThan(resting));
    expect(find.text('복용을 기록했어요.'), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('복용을 기록했어요.'), findsNothing);
  });

  testWidgets('a message with an action leaves by itself too', (tester) async {
    await show(tester, actionLabel: '실행 취소');
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('실행 취소'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('복용을 기록했어요.'), findsNothing);
    expect(find.text('실행 취소'), findsNothing);
    expect(undone, 0);
  });

  testWidgets('tapping the action runs it and dismisses the message', (
    tester,
  ) async {
    await show(tester, actionLabel: '실행 취소');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('실행 취소'));
    await tester.pumpAndSettle();
    expect(undone, 1);
    expect(find.text('복용을 기록했어요.'), findsNothing);
  });

  testWidgets('a new message replaces the visible one', (tester) async {
    await show(tester);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('열기'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('복용을 기록했어요.'), findsOneWidget);
  });

  testWidgets('reduced motion still removes the message after three seconds', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await show(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('복용을 기록했어요.'), findsNothing);
  });
}
