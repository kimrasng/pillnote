import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pillnote/controller/controller.dart';
import 'package:pillnote/models/medication.dart';
import 'package:pillnote/screen/main.dart';
import 'package:pillnote/screen/pages/home.dart';
import 'package:pillnote/screen/register/register.dart';
import 'package:pillnote/screen/register/verification.dart';
import 'package:pillnote/services/api_client.dart';
import 'package:pillnote/widgets/app_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Controller.init();
  });

  testWidgets('email is disabled during a request', (tester) async {
    final response = Completer<http.Response>();
    final api = ApiClient(client: MockClient((_) => response.future));
    await tester.pumpWidget(MaterialApp(home: Register(apiClient: api)));
    await tester.enterText(find.byType(TextField), 'test@example.com');
    await tester.tap(find.text('인증번호 받기'));
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
    response.complete(http.Response('{"error":{"message":"error"}}', 400));
    await tester.pumpAndSettle();
  });

  testWidgets('invalid verification remains inline until edited', (
    tester,
  ) async {
    final api = ApiClient(
      client: MockClient(
        (_) async => http.Response(
          '{"error":{"message":"잘못된 인증번호"}}',
          400,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Verification(email: 'test@example.com', apiClient: api),
      ),
    );
    await tester.enterText(find.byType(TextField), '123456');
    await tester.pumpAndSettle();
    expect(find.byType(InlineError), findsOneWidget);
    expect(find.text('잘못된 인증번호'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '12345');
    await tester.pump();
    expect(find.byType(InlineError), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('past completed dose uses past wording', (tester) async {
    await Controller.addPill({
      'ITEM_NAME': '테스트약',
      'times': ['08:00'],
    }, 10);
    final id = '${Controller.getPills().single['id']}';
    final day = DateUtils.dateOnly(
      DateTime.now(),
    ).subtract(const Duration(days: 1));
    await Controller.recordIntake(id, '08:00', date: Medication.dateKey(day));
    await tester.pumpWidget(const MaterialApp(home: Home()));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byWidgetPredicate(
        (w) =>
            w is Semantics && w.properties.label == '${day.month}월 ${day.day}일',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('이날의 복용을 모두 기록했어요'), findsOneWidget);
  });

  testWidgets('future dose explains disabled check', (tester) async {
    await Controller.addPill({
      'ITEM_NAME': '테스트약',
      'times': ['08:00'],
    }, 10);
    final day = DateUtils.dateOnly(DateTime.now()).add(const Duration(days: 1));
    await tester.pumpWidget(const MaterialApp(home: Home()));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byWidgetPredicate(
        (w) =>
            w is Semantics && w.properties.label == '${day.month}월 ${day.day}일',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('예정일에 체크'), findsOneWidget);
  });

  testWidgets('tab switches retain selected home date', (tester) async {
    final day = DateUtils.dateOnly(
      DateTime.now(),
    ).subtract(const Duration(days: 1));
    await tester.pumpWidget(const MaterialApp(home: Main()));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byWidgetPredicate(
        (w) =>
            w is Semantics && w.properties.label == '${day.month}월 ${day.day}일',
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('설정'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: find.byType(NavigationBar), matching: find.text('홈')),
    );
    await tester.pumpAndSettle();
    expect(find.text('복용 기록'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a kept-alive tab shows data changed on another tab', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: Main()));
    await tester.pumpAndSettle();
    Finder tab(String label) => find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text(label),
    );
    await tester.tap(tab('내 약 상자'));
    await tester.pumpAndSettle();
    expect(find.text('새로 추가한 약'), findsNothing);
    await tester.tap(tab('홈'));
    await tester.pumpAndSettle();
    await Controller.addPill({
      'ITEM_NAME': '새로 추가한 약',
      'times': ['08:00'],
    }, null);
    await tester.tap(tab('내 약 상자'));
    await tester.pumpAndSettle();
    expect(find.text('새로 추가한 약'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
