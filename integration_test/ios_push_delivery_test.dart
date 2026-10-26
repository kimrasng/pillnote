import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:pillnote/app/app_services.dart';
import 'package:pillnote/main.dart';
import 'package:pillnote/services/dose_reminder_service.dart';
import 'package:pillnote/services/push_notification_service.dart';
import 'package:pillnote/services/session_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

// Run on a disposable iOS simulator; allow its native notification prompt.
// Inject scripts/ios_e2e_guardian.apns using simctl push at the READY markers.
// This exercises native APNs handling; the Apple/FCM network hop is not involved.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setPrefix('pillnote.remote.notifications.qa.');

  setUpAll(() async {
    await SessionStore.instance.clear();
    await (await SharedPreferences.getInstance()).clear();
    await AppServices.initialize();
    await PushNotificationService.instance.initialize();
    expect(PushNotificationService.instance.isInitialized, isTrue);
    final gateway = NativeDoseReminderGateway();
    await gateway.initialize();
    debugPrint('PILLNOTE_IOS_PUSH_PERMISSION_READY');
    expect(await gateway.permission(request: true), isTrue);
  });
  tearDownAll(() async {
    AppServices.instance.dispose();
    await (await SharedPreferences.getInstance()).clear();
  });

  testWidgets('native guardian push reaches the foreground Firebase handler', (
    tester,
  ) async {
    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();
    debugPrint('PILLNOTE_IOS_PUSH_FOREGROUND_READY');
    final deadline = DateTime.now().add(const Duration(seconds: 60));
    final message = find.text('확인이 필요한 복약 알림이 도착했습니다.');
    while (message.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(message, findsOneWidget);
    expect(find.textContaining('E2E 검색약'), findsNothing);
    expect(tester.takeException(), isNull);
    debugPrint('PILLNOTE_IOS_PUSH_FOREGROUND_VERIFIED');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets(
    'native guardian push is shown by iOS while the app is in the background',
    (tester) async {
      await tester.pumpWidget(const MyApp());
      await tester.pumpAndSettle();
      await FlutterLocalNotificationsPlugin().cancelAll();
      debugPrint('PILLNOTE_IOS_PUSH_BACKGROUND_READY');
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 35)),
      );
      final active = await FlutterLocalNotificationsPlugin()
          .getActiveNotifications();
      expect(active.any((item) => item.title == 'PillNote 복약 확인 알림'), isTrue);
      expect(tester.takeException(), isNull);
      debugPrint('PILLNOTE_IOS_PUSH_BACKGROUND_VERIFIED');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}
