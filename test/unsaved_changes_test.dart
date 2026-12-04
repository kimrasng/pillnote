import 'package:flutter/cupertino.dart' show CupertinoAlertDialog;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pillnote/app/app_services.dart';
import 'package:pillnote/controller/controller.dart';
import 'package:pillnote/screen/management/medication_form.dart';
import 'package:pillnote/screen/management/pill_group_edit.dart';
import 'package:pillnote/screen/management/pilmanagement.dart';
import 'package:pillnote/screen/pages/submenu/alarmtime.dart';
import 'package:pillnote/widgets/common/unsaved_changes.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Map<String, dynamic> pill;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Controller.init();
    await Controller.addPill({
      'ITEM_NAME': '테스트약',
      'times': ['08:00'],
      'startDate': '2026-10-23',
      'dosage': 1,
      'unit': '정',
    }, 10);
    pill = Controller.getPills().single;
  });

  Future<GlobalKey<NavigatorState>> open(
    WidgetTester tester,
    Widget page, {
    ValueChanged<Object?>? onResult,
    TargetPlatform? platform,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 1400);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigator,
        theme: ThemeData(platform: platform),
        home: const Scaffold(body: Text('root')),
      ),
    );
    navigator.currentState!
        .push<Object?>(MaterialPageRoute(builder: (_) => page))
        .then((value) => onResult?.call(value));
    await tester.pumpAndSettle();
    return navigator;
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> back(WidgetTester tester) async {
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  Future<void> discard(WidgetTester tester) =>
      tap(tester, find.byKey(const ValueKey('discard-changes')));

  Future<void> keep(WidgetTester tester) =>
      tap(tester, find.byKey(const ValueKey('keep-editing')));

  Future<void> expectProtected(WidgetTester tester, Type page) async {
    await back(tester);
    expect(find.byType(AlertDialog), findsOneWidget);
    await keep(tester);
    expect(find.byType(page), findsOneWidget);
    await back(tester);
    await discard(tester);
    expect(find.byType(page), findsNothing);
    expect(Controller.getPills().single, pill);
  }

  testWidgets('unchanged and reverted medication drafts leave immediately', (
    tester,
  ) async {
    await open(tester, MedicationForm(pill: pill, editing: true));
    await tap(tester, find.byTooltip('뒤로'));
    expect(find.byType(MedicationForm), findsNothing);
    await open(tester, MedicationForm(pill: pill, editing: true));
    final name = find.widgetWithText(TextFormField, '약 이름');
    await tester.enterText(name, 'changed');
    await tester.enterText(name, '테스트약');
    await back(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(MedicationForm), findsNothing);
  });

  for (final field in ['약 이름', '한 번에 복용할 수량']) {
    testWidgets('medication $field changes are protected', (tester) async {
      await open(tester, MedicationForm(pill: pill, editing: true));
      await tester.enterText(find.widgetWithText(TextFormField, field), '2');
      await expectProtected(tester, MedicationForm);
    });
  }

  testWidgets('internal time removal is protected', (tester) async {
    await open(tester, MedicationForm(pill: pill, editing: true));
    await tap(tester, find.byTooltip('08:00 삭제'));
    await expectProtected(tester, MedicationForm);
  });

  testWidgets('reverting an internal time edit leaves without prompting', (
    tester,
  ) async {
    await open(tester, MedicationForm(pill: pill, editing: true));
    await tap(tester, find.byTooltip('08:00 삭제'));
    await tap(tester, find.text('시간 추가'));
    await tap(tester, find.text('OK'));
    await back(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(MedicationForm), findsNothing);
  });

  testWidgets('internal period toggle changes are protected', (tester) async {
    await open(tester, MedicationForm(pill: pill, editing: true));
    await tap(tester, find.text('복용 기간'));
    await tap(tester, find.widgetWithText(SwitchListTile, '종료일 없이 계속 복용'));
    await expectProtected(tester, MedicationForm);
  });

  testWidgets('internal date picker changes are protected', (tester) async {
    await open(tester, MedicationForm(pill: pill, editing: true));
    await tap(tester, find.text('복용 기간'));
    await tap(tester, find.text('시작일'));
    await tap(tester, find.text('24'));
    await tap(tester, find.text('OK'));
    await expectProtected(tester, MedicationForm);
  });

  testWidgets('unit and schedule toggle changes are protected', (tester) async {
    await open(tester, MedicationForm(pill: pill, editing: true));
    await tap(tester, find.byType(DropdownButtonFormField<String>));
    await tap(tester, find.text('캡슐').last);
    await expectProtected(tester, MedicationForm);
    await open(tester, MedicationForm(pill: pill, editing: true));
    await tap(tester, find.text('나중에 시간 설정'));
    await expectProtected(tester, MedicationForm);
  });

  testWidgets('medication save exits with its original result and no prompt', (
    tester,
  ) async {
    Object? result;
    await open(
      tester,
      MedicationForm(pill: pill, editing: true),
      onResult: (value) => result = value,
    );
    await tester.enterText(find.widgetWithText(TextFormField, '약 이름'), 'saved');
    await tap(tester, find.text('변경 사항 저장'));
    expect(find.byType(MedicationForm), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    expect(result, MedicationFormResult.saved);
    expect(Controller.getPills().single['ITEM_NAME'], 'saved');
  });

  testWidgets('invalid non-finite dosage still protects the draft', (
    tester,
  ) async {
    await open(tester, MedicationForm(pill: pill, editing: true));
    await tester.enterText(
      find.widgetWithText(TextFormField, '한 번에 복용할 수량'),
      'NaN',
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await expectProtected(tester, MedicationForm);
  });

  testWidgets('extra stock and strength edits are protected', (tester) async {
    for (final field in ['함량 또는 구분 (선택)', '현재 보유 수량']) {
      await open(tester, MedicationForm(pill: pill, editing: true));
      await tap(tester, find.text('추가 설정'));
      await tester.enterText(find.widgetWithText(TextFormField, field), '20');
      await expectProtected(tester, MedicationForm);
    }
  });

  testWidgets(
    'reduce motion jumps to stock validation error without scrolling',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 700);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: MedicationForm(pill: {...pill, 'stock': -1}, editing: true),
        ),
      );
      await tester.tap(find.text('변경 사항 저장'));
      await tester.pump();
      final scroll = tester.widget<CustomScrollView>(
        find.byType(CustomScrollView),
      );
      final position = scroll.controller!.position;
      expect(position.pixels, position.maxScrollExtent);
      expect(position.isScrollingNotifier.value, isFalse);
      expect(Controller.getPills().single, pill);
    },
  );

  testWidgets(
    'iOS swipe leaves clean drafts but cannot discard changed drafts',
    (tester) async {
      await open(
        tester,
        MedicationForm(pill: pill, editing: true),
        platform: TargetPlatform.iOS,
      );
      await tester.dragFrom(const Offset(1, 600), const Offset(700, 0));
      await tester.pumpAndSettle();
      expect(find.byType(MedicationForm), findsNothing);
      await open(
        tester,
        MedicationForm(pill: pill, editing: true),
        platform: TargetPlatform.iOS,
      );
      await tap(tester, find.byTooltip('08:00 삭제'));
      await tester.dragFrom(const Offset(1, 600), const Offset(700, 0));
      await tester.pumpAndSettle();
      expect(find.byType(MedicationForm), findsOneWidget);
      expect(find.byType(CupertinoAlertDialog), findsNothing);
      await tap(tester, find.byTooltip('뒤로'));
      expect(find.byType(CupertinoAlertDialog), findsOneWidget);
      await discard(tester);
      expect(find.byType(MedicationForm), findsNothing);
    },
  );

  testWidgets('group membership edits protect and reverted selection leaves', (
    tester,
  ) async {
    await open(tester, const PillGroupEdit());
    await tap(tester, find.byType(CheckboxListTile));
    await back(tester);
    expect(find.byType(AlertDialog), findsOneWidget);
    await keep(tester);
    await tap(tester, find.byType(CheckboxListTile));
    await back(tester);
    expect(find.byType(PillGroupEdit), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('group schedule edits protect and saving exits without prompt', (
    tester,
  ) async {
    final group = {
      'name': '묶음',
      'pillIds': [pill['id']],
      'times': ['08:00'],
      'startDate': '2026-10-23',
    };
    await AppServices.instance.medications.saveGroup(group);
    await open(
      tester,
      PillGroupEdit(group: AppServices.instance.medications.getGroups().single),
    );
    await tap(tester, find.byTooltip('08:00 삭제'));
    await back(tester);
    expect(find.byType(AlertDialog), findsOneWidget);
    await keep(tester);
    await tap(tester, find.text('시간 추가'));
    await tap(tester, find.text('OK'));
    await tester.enterText(
      find.widgetWithText(TextFormField, '묶음 이름'),
      'saved group',
    );
    await tap(tester, find.text('약 묶음 저장'));
    expect(find.byType(PillGroupEdit), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    expect(
      AppServices.instance.medications.getGroups().single['name'],
      'saved group',
    );
  });

  testWidgets('group deletion uses destructive color and exits changed draft', (
    tester,
  ) async {
    await AppServices.instance.medications.saveGroup({
      'name': '묶음',
      'pillIds': [pill['id']],
      'times': ['08:00'],
    });
    await open(
      tester,
      PillGroupEdit(group: AppServices.instance.medications.getGroups().single),
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, '묶음 이름'),
      'changed',
    );
    await tap(tester, find.byTooltip('묶음 삭제'));
    final delete = find.widgetWithText(FilledButton, '삭제');
    final button = tester.widget<FilledButton>(delete);
    expect(
      button.style!.backgroundColor!.resolve({}),
      Theme.of(tester.element(delete)).colorScheme.error,
    );
    await tap(tester, delete);
    expect(AppServices.instance.medications.getGroups(), isEmpty);
    expect(find.byType(PillGroupEdit), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
  });

  for (final change in ['minutes', 'toggle']) {
    testWidgets('alarm $change changes protect and revert cleanly', (
      tester,
    ) async {
      await open(tester, const Alarmtime());
      final target = change == 'minutes'
          ? find.widgetWithText(ChoiceChip, '60분')
          : find.byType(SwitchListTile);
      await tap(tester, target);
      await back(tester);
      expect(find.byType(AlertDialog), findsOneWidget);
      await keep(tester);
      await tap(
        tester,
        change == 'minutes' ? find.widgetWithText(ChoiceChip, '30분') : target,
      );
      await back(tester);
      expect(find.byType(Alarmtime), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
    });
  }

  testWidgets('alarm save exits changed draft without prompting', (
    tester,
  ) async {
    await open(tester, const Alarmtime());
    await tap(tester, find.widgetWithText(ChoiceChip, '60분'));
    await tap(tester, find.text('알림 설정 저장'));
    expect(find.byType(Alarmtime), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    expect(AppServices.instance.getSettings()['reminderMinutes'], 60);
  });

  for (final change in ['quantity', 'toggle']) {
    testWidgets('stock $change cancel protects and discard never writes', (
      tester,
    ) async {
      await open(tester, Pilmanagement(pillId: '${pill['id']}'));
      await tap(tester, find.text('수량 수정'));
      if (change == 'quantity') {
        await tester.enterText(find.byType(TextFormField), '20');
      } else {
        await tap(tester, find.byType(SwitchListTile));
      }
      await tap(tester, find.text('취소'));
      expect(find.byType(AlertDialog), findsOneWidget);
      await keep(tester);
      expect(Controller.getPills().single, pill);
      await back(tester);
      await discard(tester);
      expect(find.byType(TextFormField), findsNothing);
      expect(Controller.getPills().single, pill);
      expect(find.byType(Pilmanagement), findsOneWidget);
    });
  }

  testWidgets('stock unchanged cancel and reverted cancel do not prompt', (
    tester,
  ) async {
    await open(tester, Pilmanagement(pillId: '${pill['id']}'));
    await tap(tester, find.text('수량 수정'));
    await tap(tester, find.text('취소'));
    expect(find.byType(AlertDialog), findsNothing);
    await tap(tester, find.text('수량 수정'));
    await tester.enterText(find.byType(TextFormField), '20');
    await tester.enterText(find.byType(TextFormField), '10');
    await tap(tester, find.text('취소'));
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(TextFormField), findsNothing);
    expect(Controller.getPills().single, pill);
  });

  testWidgets('stock barrier and drag cannot lose edits and save still works', (
    tester,
  ) async {
    await open(tester, Pilmanagement(pillId: '${pill['id']}'));
    await tap(tester, find.text('수량 수정'));
    await tester.enterText(find.byType(TextFormField), '20');
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(SwitchListTile), const Offset(0, 600));
    await tester.pumpAndSettle();
    expect(find.byType(TextFormField), findsOneWidget);
    expect(Controller.getPills().single, pill);
    await tap(tester, find.text('저장'));
    expect(find.byType(TextFormField), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    expect(Controller.getPills().single['stock'], 20);
  });

  testWidgets('busy guard blocks back and duplicate attempts keep one dialog', (
    tester,
  ) async {
    var busy = true;
    late StateSetter update;
    final navigator = await open(
      tester,
      StatefulBuilder(
        builder: (context, setState) {
          update = setState;
          return UnsavedChanges<void>(
            busy: busy,
            hasChanges: () => true,
            child: const Scaffold(),
          );
        },
      ),
    );
    await back(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(navigator.currentState!.canPop(), isTrue);
    update(() => busy = false);
    await tester.pump();
    final routeContext = tester.element(find.byType(UnsavedChanges<void>));
    Navigator.maybePop(routeContext);
    Navigator.maybePop(routeContext);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await discard(tester);
    expect(navigator.currentState!.canPop(), isFalse);
  });
}
