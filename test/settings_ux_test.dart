import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pillnote/controller/controller.dart';
import 'package:pillnote/screen/pages/submenu/alarmtime.dart';
import 'package:pillnote/screen/pages/submenu/device_privacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Controller.init();
  });

  testWidgets('guardian timing is disabled without losing its value', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const MaterialApp(home: Alarmtime()));
    expect(find.text('대기 없음'), findsOneWidget);
    final initial = tester.widget<Slider>(find.byType(Slider)).value;
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<IgnorePointer>(
            find
                .ancestor(
                  of: find.byType(Slider),
                  matching: find.byType(IgnorePointer),
                )
                .first,
          )
          .ignoring,
      isTrue,
    );
    expect(tester.widget<Slider>(find.byType(Slider)).value, initial);
  });

  testWidgets('device privacy shows loading before consent completes', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: DevicePrivacy()));
    expect(find.text('설정을 확인하고 있어요'), findsOneWidget);
    await tester.pumpAndSettle();
  });
}
