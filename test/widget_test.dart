import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pillnote/controller/controller.dart';
import 'package:pillnote/main.dart';
import 'package:pillnote/screen/register/register.dart';
import 'package:pillnote/screen/features/pillsearch.dart';
import 'package:pillnote/services/api_client.dart';
import 'package:pillnote/services/api/public_api_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await Controller.init();
  });

  testWidgets('onboarding opens the email-only login flow', (tester) async {
    await tester.pumpWidget(const MyApp());

    expect(find.text('복약 관리의 시작\nPillNote'), findsOneWidget);
    await tester.tap(find.text('시작하기'));
    await tester.pumpAndSettle();

    expect(find.text('로그인'), findsOneWidget);
    expect(find.text('이메일 주소'), findsOneWidget);
    expect(find.text('인증번호 받기'), findsOneWidget);
  });

  testWidgets('login validates an empty email without contacting the server', (
    tester,
  ) async {
    var requests = 0;
    final api = ApiClient(
      client: MockClient((_) async {
        requests++;
        return http.Response('{"data":{}}', 200);
      }),
    );
    await tester.pumpWidget(MaterialApp(home: Register(apiClient: api)));
    await tester.tap(find.text('인증번호 받기'));
    await tester.pump();
    expect(find.text('올바른 이메일 주소를 입력해 주세요.'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).decoration!.errorText,
      isNotNull,
    );
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('로그인 없이 시작하기').hitTestable(), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'hello@example.com');
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).decoration!.errorText,
      isNull,
    );
    expect(requests, 0);
  });

  for (final networkFailure in [false, true]) {
    testWidgets('email request failure is inline ($networkFailure)', (
      tester,
    ) async {
      final response = Completer<http.Response>();
      final api = ApiClient(client: MockClient((_) => response.future));
      final semantics = tester.ensureSemantics();
      await tester.pumpWidget(MaterialApp(home: Register(apiClient: api)));
      await tester.enterText(find.byType(TextField), 'hello@example.com');
      await tester.tap(find.text('인증번호 받기'));
      await tester.pump();
      expect(find.text('인증번호 받기'), findsOneWidget);
      expect(
        tester.getSemantics(find.byType(FilledButton)).getSemanticsData().label,
        contains('인증번호 요청 중'),
      );
      semantics.dispose();
      if (networkFailure) {
        response.completeError(StateError('offline'));
      } else {
        response.complete(
          http.Response('{"error":{"message":"Request rejected"}}', 400),
        );
      }
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(
        field.decoration!.errorText,
        networkFailure ? '서버에 연결하지 못했어요. 다시 시도해 주세요.' : 'Request rejected',
      );
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('로그인 없이 시작하기').hitTestable(), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'corrected@example.com');
      await tester.pump();
      expect(
        tester.widget<TextField>(find.byType(TextField)).decoration!.errorText,
        isNull,
      );
    });
  }

  testWidgets(
    'editing during a request does not attach its error to new email',
    (tester) async {
      final response = Completer<http.Response>();
      final api = ApiClient(client: MockClient((_) => response.future));
      await tester.pumpWidget(MaterialApp(home: Register(apiClient: api)));
      await tester.enterText(find.byType(TextField), 'first@example.com');
      await tester.tap(find.text('인증번호 받기'));
      await tester.pump();
      expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);
      response.complete(
        http.Response('{"error":{"message":"Old error"}}', 400),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).decoration!.errorText,
        'Old error',
      );
      expect(find.byType(SnackBar), findsNothing);
    },
  );

  testWidgets('previous route SnackBars do not cover login actions', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () {
                final messenger = ScaffoldMessenger.of(context);
                messenger.showSnackBar(
                  const SnackBar(content: Text('Previous error')),
                );
                messenger.showSnackBar(
                  const SnackBar(content: Text('Queued error')),
                );
                Navigator.push<void>(
                  context,
                  MaterialPageRoute(builder: (_) => const Register()),
                );
              },
              child: const Text('Open login'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open login'));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    expect(find.text('로그인 없이 시작하기').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('catalogue loading retains visible and accessible description', (
    tester,
  ) async {
    final response = Completer<http.Response>();
    final api = ApiClient(
      cache: PublicApiCache.inMemory(),
      client: MockClient((_) => response.future),
    );
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(MaterialApp(home: Pillsearch(apiClient: api)));
    await tester.enterText(find.byType(TextField), '테스트');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pump();
    expect(find.text('약 검색 중'), findsOneWidget);
    expect(
      tester
          .widget<CircularProgressIndicator>(
            find.byType(CircularProgressIndicator),
          )
          .semanticsLabel,
      '약 검색 중',
    );
    expect(find.bySemanticsLabel('약 검색 중'), findsWidgets);
    semantics.dispose();
    response.complete(http.Response('{"data":[]}', 200));
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
