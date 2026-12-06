import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:pillnote/app/app_services.dart';
import 'package:pillnote/screen/main.dart';
import 'package:pillnote/screen/onboarding.dart';
import 'package:pillnote/services/api_client.dart';
import 'package:pillnote/services/app_device_service.dart';
import 'package:pillnote/services/push_notification_service.dart';
import 'package:pillnote/services/session_store.dart';
import 'package:pillnote/widgets/app_ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SessionStore.instance.initialize();
  await AppServices.initialize();
  runApp(const MyApp());
  unawaited(AppServices.instance.reminders.refresh());
  // Network and Firebase initialization must not delay the local first frame.
  unawaited(initializeOnlineServices());
}

Future<void> initializeOnlineServices() async {
  AppDeviceService.instance.initialize();
  await Future.wait([
    AppDeviceService.instance.register(),
    () async {
      if (!SessionStore.instance.isLoggedIn) return;
      try {
        await ApiClient.instance.me();
        await AppServices.instance.sync.reconcileWithServer();
      } catch (_) {
        // Local records remain available while the network is unavailable.
      }
    }(),
    () async {
      await PushNotificationService.instance.initialize();
      if (!SessionStore.instance.isLoggedIn) return;
      await PushNotificationService.instance.refreshPermissionStatus();
      if (PushNotificationService.instance.permissionGranted == true) {
        await PushNotificationService.instance.registerCurrentDevice();
      }
    }(),
  ]);
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> with WidgetsBindingObserver {
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();
  final _navigatorKey = GlobalKey<NavigatorState>();
  StreamSubscription<RemoteMessage>? _messageSubscription;
  StreamSubscription<SessionChange>? _sessionSubscription;
  bool _notificationsAllowed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    AppServices.instance.reminders.addListener(_reminderStatusChanged);
    _messageSubscription = PushNotificationService.instance.foregroundMessages
        .listen((message) {
          final text = PushNotificationService.foregroundMessageText(message);
          _messengerKey.currentState?.showAppSnackBar(text);
        });
    _sessionSubscription = SessionStore.instance.changes.listen((change) {
      if (change.reason != SessionChangeReason.expired) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _navigatorKey.currentState?.pushAndRemoveUntil(
          MaterialPageRoute<void>(builder: (_) => const Main()),
          (_) => false,
        );
        _messengerKey.currentState?.showAppSnackBar(
          '로그인 세션이 만료됐어요. 이 기기의 데이터는 그대로 남아 있고 다시 로그인할 수 있어요.',
        );
      });
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    AppServices.instance.reminders.removeListener(_reminderStatusChanged);
    _messageSubscription?.cancel();
    _sessionSubscription?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(AppServices.instance.reminders.refresh());
      unawaited(AppDeviceService.instance.register());
      _refreshPushPermission();
    }
  }

  void _reminderStatusChanged() {
    final allowed = AppServices.instance.reminders.permissionGranted == true;
    if (allowed && !_notificationsAllowed) _refreshPushPermission();
    _notificationsAllowed = allowed;
  }

  void _refreshPushPermission() {
    unawaited(() async {
      await PushNotificationService.instance.refreshPermissionStatus();
      if (SessionStore.instance.isLoggedIn &&
          PushNotificationService.instance.permissionGranted == true) {
        await PushNotificationService.instance.registerCurrentDevice();
      }
    }());
  }

  @override
  Widget build(BuildContext context) {
    final cupertino =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.iOS ||
            defaultTargetPlatform == TargetPlatform.macOS);
    return MaterialApp(
      scaffoldMessengerKey: _messengerKey,
      navigatorKey: _navigatorKey,
      debugShowCheckedModeBanner: false,
      title: 'PillNote',
      locale: const Locale('ko', 'KR'),
      supportedLocales: const [Locale('ko', 'KR')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => kIsWeb
          ? ColoredBox(
              color: wash,
              child: Center(
                child: SizedBox(
                  width: 480,
                  child: ColoredBox(color: Colors.white, child: child),
                ),
              ),
            )
          : child!,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: blue,
          primary: blue,
          error: danger,
          surface: Colors.white,
        ),
        fontFamily: 'Pretendard',
        scaffoldBackgroundColor: Colors.white,
        // iOS uses a soft press highlight instead of Android's ink ripple.
        splashFactory: cupertino ? NoSplash.splashFactory : null,
        highlightColor: cupertino ? const Color(0x14000000) : null,
        pageTransitionsTheme: const PageTransitionsTheme(
          builders: {
            TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
            TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
            TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          },
        ),
        snackBarTheme: SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          backgroundColor: ink,
          insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          contentTextStyle: const TextStyle(
            fontFamily: 'Pretendard',
            color: Colors.white,
            fontSize: 15,
          ),
          actionTextColor: blueOnDark,
        ),
        dividerTheme: const DividerThemeData(color: line, space: 1),
        textTheme: const TextTheme(
          bodyMedium: TextStyle(color: ink, fontSize: 17, height: 1.45),
          bodyLarge: TextStyle(color: ink, fontSize: 17, height: 1.45),
          bodySmall: TextStyle(color: muted, fontSize: 15, height: 1.45),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 54),
            textStyle: const TextStyle(
              fontFamily: 'Pretendard',
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 48),
            side: const BorderSide(color: controlBorder),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
        ),
        inputDecorationTheme: const InputDecorationTheme(
          contentPadding: EdgeInsets.symmetric(vertical: 16),
          enabledBorder: UnderlineInputBorder(
            borderSide: BorderSide(color: controlBorder),
          ),
          focusedBorder: UnderlineInputBorder(
            borderSide: BorderSide(color: blue, width: 1.5),
          ),
        ),
        cardTheme: CardThemeData(
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          color: wash,
        ),
        appBarTheme: const AppBarTheme(
          centerTitle: false,
          titleTextStyle: TextStyle(
            fontFamily: 'Pretendard',
            color: ink,
            fontSize: 18,
            fontWeight: FontWeight.w600,
          ),
          backgroundColor: Colors.white,
          elevation: 0,
          scrolledUnderElevation: 0,
        ),
      ),
      home:
          AppServices.instance.shouldShowOnboarding &&
              !SessionStore.instance.isLoggedIn
          ? const Onboarding()
          : const Main(),
    );
  }
}
