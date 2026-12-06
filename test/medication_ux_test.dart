import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pillnote/controller/controller.dart';
import 'package:pillnote/screen/features/pillsearch.dart';
import 'package:pillnote/screen/management/pilmanagement.dart';
import 'package:pillnote/screen/management/pill_group_edit.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Controller.init();
  });

  testWidgets('ended group is labelled on medication details', (tester) async {
    await Controller.addPill({
      'ITEM_NAME': '테스트약',
      'times': ['08:00'],
    }, null);
    final pill = Controller.getPills().single;
    await Controller.saveGroup({
      'name': '종료 묶음',
      'pillIds': [pill['id']],
      'times': ['08:00'],
      'startDate': '2020-01-01',
      'endDate': '2020-01-02',
    });
    await tester.pumpWidget(
      MaterialApp(home: Pilmanagement(pillId: '${pill['id']}')),
    );
    expect(find.textContaining('종료됨'), findsOneWidget);
    expect(find.textContaining('묶음 일정도 홈에 표시돼요.'), findsNothing);
  });

  testWidgets('empty group editor offers medication addition', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: PillGroupEdit()));
    expect(find.text('약 추가'), findsOneWidget);
  });

  testWidgets('group editor shows selection error', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: PillGroupEdit()));
    await tester.enterText(find.widgetWithText(TextFormField, '묶음 이름'), '아침');
    await tester.tap(find.text('약 묶음 저장'));
    await tester.pumpAndSettle();
    expect(find.text('함께 복용할 약을 하나 이상 골라 주세요.'), findsOneWidget);
  });

  testWidgets('one search character shows helper', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Pillsearch()));
    await tester.enterText(find.byType(TextField), '약');
    await tester.pump();
    expect(find.text('한 글자 더 입력해 주세요.'), findsOneWidget);
  });
}
