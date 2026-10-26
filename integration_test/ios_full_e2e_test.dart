import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:integration_test/integration_test.dart';
import 'package:pillnote/app/app_services.dart';
import 'package:pillnote/config/app_config.dart';
import 'package:pillnote/main.dart';
import 'package:pillnote/models/medication.dart';
import 'package:pillnote/services/api_client.dart';
import 'package:pillnote/services/app_device_service.dart';
import 'package:pillnote/services/session_store.dart';
import 'package:pillnote/widgets/verification_code_field.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Start scripts/ios_e2e_backend.mjs, then run with
// --dart-define=API_BASE_URL=http://127.0.0.1:18080 on a disposable simulator.
// Auth, SQLite, encryption, sync, and guardian rules are real. Only external
// drug/pharmacy/email/FCM providers are fixtures. This does not prove APNs delivery.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setPrefix('pillnote.full.e2e.qa.');
  final run = DateTime.now().microsecondsSinceEpoch;

  setUpAll(() {
    expect(
      Uri.parse(AppConfig.apiBaseUrl).host,
      '127.0.0.1',
      reason: 'Never run destructive test-account flows on production.',
    );
  });
  tearDownAll(() => AppServices.instance.dispose());

  testWidgets(
    'guest search, login, account isolation, guardian lifecycle and deletion',
    (tester) async {
      await _reset(tester);
      final api = ApiClient.instance;
      final ownerEmail = 'ios-owner-$run@example.com';
      final guardianEmail = 'ios-guardian-$run@example.com';
      await _tap(tester, find.text('시작하기'));
      await _tap(tester, find.text('로그인 없이 시작하기'));
      expect(SessionStore.instance.isLoggedIn, isFalse);
      await _tab(tester, '설정');
      await _tap(tester, find.text('보호자 연결'));
      expect(find.text('인증번호 받기'), findsOneWidget);
      await _tap(tester, find.byTooltip('뒤로'));
      await _tap(tester, find.text('내 복용 시간 알림'));
      expect(AppServices.instance.reminders.isSupported, isTrue);
      expect(AppServices.instance.reminders.lastError, isNull);
      await _tap(tester, find.byTooltip('뒤로'));
      await _tap(tester, find.text('놓친 복용 알림'));
      await _tap(tester, find.text('보호자에게 알림 보내기'));
      await _tap(tester, find.text('알림 설정 저장'));
      expect(
        AppServices.instance.getSettings()['guardianAlertsEnabled'],
        isFalse,
      );
      _stage('guest login guard and native reminder status');

      await _tab(tester, '내 약 상자');
      await _tap(tester, find.text('약 추가'));
      await tester.enterText(find.byType(TextField), '없는약');
      await _wait(tester, () => find.text('검색 결과가 없어요').evaluate().isNotEmpty);
      await tester.enterText(find.byType(TextField), 'E2E');
      await _wait(tester, () => find.text('E2E 검색약').evaluate().isNotEmpty);
      await _tap(tester, find.text('약 정보 보기'));
      await _wait(tester, () => find.text('E2E 효능 안내').evaluate().isNotEmpty);
      expect(find.text('E2E 복용 안내'), findsOneWidget);
      await _tap(tester, find.byTooltip('뒤로'));
      await _tap(tester, find.text('E2E 검색약'));
      await _tap(tester, find.text('시간 추가'));
      await _tap(tester, find.text('확인'));
      await _tap(tester, find.text('등록하기'));
      await _tap(tester, find.text('완료'));
      final pillId = AppServices.instance.medications
          .getPills()
          .single['id']
          .toString();
      _stage('empty search, drug detail and guest registration');

      await _tab(tester, '설정');
      await _tap(tester, find.text('이메일로 로그인'));
      await _login(tester, ownerEmail, wrongCode: true);
      final ownerId = SessionStore.instance.session!.userId;
      await SessionStore.instance.initialize();
      expect(SessionStore.instance.session!.email, ownerEmail);
      final backup = await api.fetchSnapshot();
      expect((backup['snapshot']['pills'] as List).single['id'], pillId);
      await _tab(tester, '설정');
      await _tap(tester, find.text('지금 백업하기'));
      await _tap(tester, find.text('기기 정보 제공'));
      await _wait(
        tester,
        () =>
            tester
                .widget<SwitchListTile>(find.byType(SwitchListTile))
                .onChanged !=
            null,
      );
      expect(
        tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isFalse,
      );
      await _tap(tester, find.text('상세 기기 정보 제공 (선택)'));
      expect(await AppDeviceService.instance.detailsConsent(), isTrue);
      await _tap(tester, find.text('상세 기기 정보 제공 (선택)'));
      expect(await AppDeviceService.instance.detailsConsent(), isFalse);
      await _tap(tester, find.byTooltip('뒤로'));
      _stage(
        'OTP rejection, login, Keychain persistence, guest migration, backup and device privacy',
      );

      await _tap(tester, find.text('보호자 연결'));
      await _wait(tester, () => find.text('보호자 초대').evaluate().isNotEmpty);
      await _invite(tester, guardianEmail);
      expect(find.text('초대 수락 기다리는 중'), findsOneWidget);
      await _tap(tester, find.byTooltip('뒤로'));
      await _logout(tester);
      await _login(tester, guardianEmail);
      expect(AppServices.instance.medications.getPills(), isEmpty);
      await _tab(tester, '설정');
      await _tap(tester, find.text('보호자 연결'));
      await _wait(tester, () => find.text('거절').evaluate().isNotEmpty);
      await _tap(tester, find.text('거절'));
      expect(await api.guardianInvitations(), isEmpty);
      await _tap(tester, find.byTooltip('뒤로'));
      await _logout(tester);
      await _login(tester, ownerEmail);
      expect(AppServices.instance.medications.getPills().single['id'], pillId);
      await _tab(tester, '설정');
      await _tap(tester, find.text('보호자 연결'));
      await _wait(tester, () => find.text('초대 거절됨').evaluate().isNotEmpty);
      await _tap(tester, find.text('연결 삭제'));
      await _tap(tester, find.widgetWithText(FilledButton, '삭제'));
      await _wait(tester, () => find.text('보호자 초대').evaluate().isNotEmpty);
      await _invite(tester, guardianEmail);
      await _tap(tester, find.byTooltip('뒤로'));
      await _logout(tester);
      await _login(tester, guardianEmail);
      await _tab(tester, '설정');
      await _tap(tester, find.text('보호자 연결'));
      await _wait(tester, () => find.text('수락').evaluate().isNotEmpty);
      await _tap(tester, find.text('수락'));
      expect(await api.guardianInvitations(), isEmpty);
      final guardian = await _peer(guardianEmail);
      await guardian.registerDevice(
        deviceId: 'ios-guardian-$run',
        platform: 'ios',
        pushToken: 'isolated-ios-e2e-fcm-token-$run',
      );
      await _tap(tester, find.byTooltip('뒤로'));
      await _logout(tester);
      await _login(tester, ownerEmail);
      _stage(
        'account isolation and restore, guardian rejection and acceptance, iOS device API',
      );

      await _tab(tester, '설정');
      await _tap(tester, find.text('보호자 연결'));
      await _wait(tester, () => find.text('연결됨 · 알림 켜짐').evaluate().isNotEmpty);
      await _tap(tester, find.text('이름 수정'));
      await tester.enterText(find.byType(TextFormField), 'E2E 수정 보호자');
      await _tap(tester, find.widgetWithText(FilledButton, '저장'));
      await _wait(tester, () => find.text('E2E 수정 보호자').evaluate().isNotEmpty);
      await _tap(tester, find.text('놓친 복용 알림 보내기'));
      await _wait(tester, () => find.text('연결됨 · 알림 꺼짐').evaluate().isNotEmpty);
      final at = DateTime.now();
      final missedAt = DateTime(at.year, at.month, at.day, 9);
      await AppServices.instance.saveSettings({
        ...AppServices.instance.getSettings(),
        'guardianAlertsEnabled': true,
      });
      await AppServices.instance.alerts.checkAndSend(at: missedAt);
      expect(await _alertsFor(ownerId), isEmpty);
      await _tap(tester, find.text('놓친 복용 알림 보내기'));
      await _wait(tester, () => find.text('연결됨 · 알림 켜짐').evaluate().isNotEmpty);
      await AppServices.instance.alerts.checkAndSend(at: missedAt);
      expect(await _alertsFor(ownerId), hasLength(1));
      await AppServices.instance.alerts.checkAndSend(at: missedAt);
      expect(await _alertsFor(ownerId), hasLength(1));
      final message =
          ((await _control('state'))['deliveries'] as List).last as Map;
      expect(message['notification']['title'], 'PillNote 복약 확인 알림');
      expect((message['data'] as Map).keys.toSet(), {'type', 'eventKey'});
      expect(jsonEncode(message), isNot(contains('E2E 검색약')));
      expect(message['apns']['headers']['apns-priority'], '10');
      _stage(
        'guardian rename, disable, missed-dose FCM payload and deduplication',
      );

      await _tap(tester, find.text('연결 삭제'));
      await _tap(tester, find.widgetWithText(FilledButton, '삭제'));
      await _wait(tester, () => find.text('보호자 초대').evaluate().isNotEmpty);
      await _tap(tester, find.byTooltip('뒤로'));
      await _tap(tester, find.text('클라우드 백업 삭제'));
      await _tap(tester, find.widgetWithText(FilledButton, '백업 삭제'));
      expect((await api.fetchSnapshot())['snapshot'], isNull);
      expect(AppServices.instance.medications.getPills(), hasLength(1));
      await _tap(tester, find.text('계정 삭제'));
      await _wait(
        tester,
        () => find.byType(VerificationCodeField).evaluate().isNotEmpty,
      );
      final deletionCode = _debugCode(tester);
      await tester.enterText(_codeField(), deletionCode);
      await _tap(tester, find.widgetWithText(FilledButton, '계정 삭제'));
      await _wait(tester, () => find.text('인증번호 받기').evaluate().isNotEmpty);
      expect(SessionStore.instance.isLoggedIn, isFalse);
      expect(AppServices.instance.medications.getPills(), isEmpty);
      expect(AppServices.instance.reminders.pendingCount, 0);
      await _login(tester, guardianEmail);
      await _tab(tester, '설정');
      await _tap(tester, find.text('모든 기기에서 로그아웃'));
      await _tap(tester, find.widgetWithText(FilledButton, '로그아웃'));
      await _wait(tester, () => find.text('인증번호 받기').evaluate().isNotEmpty);
      expect(SessionStore.instance.isLoggedIn, isFalse);
      final devices = (await _control('state'))['devices'] as List;
      expect(
        devices.where((d) => d['device_id'] == 'ios-guardian-$run'),
        isEmpty,
      );
      _stage(
        'guardian unlink, cloud-only deletion, account deletion and logout-all cleanup',
      );
      expect(tester.takeException(), isNull);
      await _finish(tester);
    },
    timeout: const Timeout(Duration(minutes: 8)),
  );

  testWidgets(
    'closed-app server scheduler respects grace, intake, undo and disabled settings',
    (tester) async {
      await _reset(tester);
      final api = ApiClient.instance;
      final ownerEmail = 'ios-cron-owner-$run@example.com';
      final guardianEmail = 'ios-cron-guardian-$run@example.com';
      await _tap(tester, find.text('시작하기'));
      await _login(tester, ownerEmail);
      final ownerId = SessionStore.instance.session!.userId;
      final guardian = await _peer(guardianEmail);
      final link = await api.inviteGuardian(email: guardianEmail);
      await guardian.respondToGuardianInvitation(
        link['id'].toString(),
        accept: true,
      );
      await guardian.registerDevice(
        deviceId: 'ios-cron-$run',
        platform: 'ios',
        pushToken: 'isolated-ios-cron-fcm-token-$run',
      );
      final now = DateTime.now();
      final day = DateTime(now.year, now.month, now.day + 1);
      final date = Medication.dateKey(day);
      final pillId = await AppServices.instance.medications.addPill({
        'ITEM_NAME': 'E2E 서버 검사약',
        'times': ['08:00'],
        'startDate': date,
        'endDate': date,
      }, 10);
      await AppServices.instance.saveSettings({
        ...AppServices.instance.getSettings(),
        'reminderMinutes': 30,
        'guardianAlertsEnabled': true,
      });
      await AppServices.instance.sync.reconcileWithServer();
      final original = Map<String, dynamic>.from(
        (await api.fetchSnapshot())['snapshot'],
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      // Remove all Flutter screens/foreground polling; trigger the real scheduler.
      final before = DateTime(day.year, day.month, day.day, 8, 29);
      final due = DateTime(day.year, day.month, day.day, 8, 30);
      expect((await _control('cron', at: before))['sent'], 0);
      final taken = {
        ...original,
        'intakeHistory': {
          date: [
            {
              'pillId': pillId,
              'scheduledTime': '08:00',
              'takenAt': day.toIso8601String(),
            },
          ],
        },
      };
      var revision = (await api.fetchSnapshot())['revision'] as int;
      revision =
          (await api.saveSnapshot(
                baseRevision: revision,
                snapshot: taken,
              ))['revision']
              as int;
      expect((await _control('cron', at: due))['sent'], 0);
      final undone = {
        ...original,
        'intakeHistory': {
          date: [
            {'pillId': pillId, 'scheduledTime': '08:00', 'cancelled': true},
          ],
        },
        'settings': {'reminderMinutes': 30, 'guardianAlertsEnabled': false},
      };
      revision =
          (await api.saveSnapshot(
                baseRevision: revision,
                snapshot: undone,
              ))['revision']
              as int;
      expect((await _control('cron', at: due))['sent'], 0);
      final enabled = {
        ...undone,
        'settings': {'reminderMinutes': 30, 'guardianAlertsEnabled': true},
      };
      await api.saveSnapshot(baseRevision: revision, snapshot: enabled);
      expect((await _control('cron', at: due))['sent'], 1);
      expect(
        (await _control(
          'cron',
          at: due.add(const Duration(minutes: 1)),
        ))['sent'],
        0,
      );
      expect(await _alertsFor(ownerId), hasLength(1));
      await AppServices.instance.alerts.checkAndSend(at: due);
      expect(await _alertsFor(ownerId), hasLength(1));
      _stage(
        'closed-app scheduler, grace boundary, synced intake, cancelled intake, disable and dedup',
      );
      await api.deleteGuardian(link['id'].toString());
      expect(
        (await _control(
          'cron',
          at: due.add(const Duration(minutes: 2)),
        ))['checked'],
        0,
      );
      expect(tester.takeException(), isNull);
      await _finish(tester);
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  testWidgets('guest pharmacy map works without location permission', (
    tester,
  ) async {
    await _reset(tester);
    await _tap(tester, find.text('시작하기'));
    await _tap(tester, find.text('로그인 없이 시작하기'));
    final permission = await Geolocator.checkPermission();
    expect(
      permission,
      anyOf(LocationPermission.denied, LocationPermission.deniedForever),
    );
    await _tab(tester, '약국');
    expect(find.text('서울 시청 중심 지도 · 현재 위치가 아니에요'), findsOneWidget);
    await _tap(tester, find.text('현재 위치'));
    expect(find.text('가까운 약국을 찾아요'), findsOneWidget);
    await _tap(tester, find.text('지도에서 찾기'));
    await _tap(tester, find.text('이 지역 약국 찾기'));
    await _wait(tester, () => find.text('E2E 테스트약국').evaluate().isNotEmpty);
    await _tap(tester, find.text('E2E 테스트약국'));
    expect(find.text('약국 정보'), findsOneWidget);
    expect(find.text('02-0000-0000'), findsOneWidget);
    expect(await Geolocator.checkPermission(), permission);
    expect(SessionStore.instance.isLoggedIn, isFalse);
    _stage(
      'guest pharmacy map, location fallback, search and pharmacy details',
    );
    expect(tester.takeException(), isNull);
    await _finish(tester);
  });
}

Future<void> _reset(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await SessionStore.instance.clear();
  final prefs = await SharedPreferences.getInstance();
  await prefs.clear();
  await AppServices.initialize();
  AppDeviceService.instance.initialize();
  await tester.pumpWidget(const MyApp());
  await tester.pumpAndSettle();
}

Future<void> _finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
  await SessionStore.instance.clear();
  await AppServices.instance.reminders.setEnabled(false);
  await (await SharedPreferences.getInstance()).clear();
}

Future<void> _wait(WidgetTester tester, bool Function() ready) async {
  final deadline = DateTime.now().add(const Duration(seconds: 25));
  while (!ready() && DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(
    ready(),
    isTrue,
    reason: 'Expected UI state did not arrive within 25 seconds',
  );
  // The OTP cells intentionally animate continuously. Wait for the target
  // condition instead of requiring every animation in the app to stop.
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await _wait(tester, () => finder.evaluate().length == 1);
  await tester.ensureVisible(finder);
  await _wait(tester, () => finder.hitTestable().evaluate().length == 1);
  await tester.tap(finder);
  await tester.pump(const Duration(milliseconds: 600));
}

Future<void> _tab(WidgetTester tester, String label) => _tap(
  tester,
  find.descendant(of: find.byType(NavigationBar), matching: find.text(label)),
);

Finder _codeField() => find.descendant(
  of: find.byType(VerificationCodeField),
  matching: find.byType(TextField),
);

String _debugCode(WidgetTester tester) {
  final text = tester.widget<Text>(find.textContaining('개발 환경 인증번호:')).data!;
  return RegExp(r'\d{6}').firstMatch(text)!.group(0)!;
}

Future<void> _login(
  WidgetTester tester,
  String email, {
  bool wrongCode = false,
}) async {
  await tester.enterText(find.byType(TextField), email);
  await _tap(tester, find.text('인증번호 받기'));
  await _wait(
    tester,
    () => find.byType(VerificationCodeField).evaluate().isNotEmpty,
  );
  final code = _debugCode(tester);
  if (wrongCode) {
    await tester.enterText(
      _codeField(),
      code == '000000' ? '111111' : '000000',
    );
    await _wait(tester, () => find.byType(SnackBar).evaluate().isNotEmpty);
    expect(SessionStore.instance.isLoggedIn, isFalse);
  }
  await tester.enterText(_codeField(), code);
  await _wait(tester, () => find.byType(NavigationBar).evaluate().isNotEmpty);
  expect(SessionStore.instance.session!.email, email);
}

Future<void> _logout(WidgetTester tester) async {
  await _tap(tester, find.text('로그아웃'));
  await _wait(tester, () => find.text('인증번호 받기').evaluate().isNotEmpty);
  expect(SessionStore.instance.isLoggedIn, isFalse);
}

Future<void> _invite(WidgetTester tester, String email) async {
  await _tap(tester, find.text('보호자 초대'));
  await tester.enterText(find.widgetWithText(TextFormField, '보호자 이메일'), email);
  await tester.enterText(
    find.widgetWithText(TextFormField, '이름 (선택)'),
    'E2E 보호자',
  );
  await _tap(tester, find.widgetWithText(FilledButton, '초대'));
  await _wait(tester, () => find.text('초대 수락 기다리는 중').evaluate().isNotEmpty);
}

Future<ApiClient> _peer(String email) async {
  final client = ApiClient(sessionStore: SessionStore.inMemory());
  final code = await client.startEmailLogin(email);
  await client.verifyEmail(email, code!);
  return client;
}

Future<Map<String, dynamic>> _control(String action, {DateTime? at}) async {
  final uri = Uri.parse('${AppConfig.apiBaseUrl}/__e2e/$action');
  const headers = {
    'x-e2e-control': 'pillnote-ios-e2e-local',
    'content-type': 'application/json',
  };
  final response = at == null
      ? await http.get(uri, headers: headers)
      : await http.post(
          uri,
          headers: headers,
          body: jsonEncode({'scheduledAt': at.toUtc().toIso8601String()}),
        );
  expect(response.statusCode, 200);
  return Map<String, dynamic>.from(jsonDecode(response.body) as Map);
}

Future<List<dynamic>> _alertsFor(String userId) async =>
    ((await _control('state'))['alerts'] as List)
        .where((a) => a['user_id'] == userId)
        .toList();

void _stage(String message) => debugPrint('PILLNOTE_IOS_E2E_PASS $message');
