import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:pillnote/services/api_client.dart';
import 'package:pillnote/services/session_store.dart';

void main() {
  test(
    'mobile client completes the real backend auth, sync, guardian, and push flow',
    () async {
      final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = probe.port;
      await probe.close();
      final databaseDirectory = await Directory.systemTemp.createTemp(
        'pillnote-mobile-e2e-',
      );
      final process = await Process.start(
        'node',
        ['src/server.js'],
        workingDirectory: '${Directory.current.parent.path}/pillnotebackend',
        includeParentEnvironment: false,
        environment: {
          for (final key in const [
            'PATH',
            'HOME',
            'TMPDIR',
            'TEMP',
            'TMP',
            'SystemRoot',
            'COMSPEC',
          ])
            key: ?Platform.environment[key],
          'NODE_ENV': 'test',
          'HOST': '127.0.0.1',
          'TRUST_PROXY': 'false',
          'EMAIL_DEBUG_CODES': 'true',
          'PORT': '$port',
          'DATABASE_PATH': '${databaseDirectory.path}/e2e.sqlite',
          'JWT_SECRET':
              'mobile-e2e-secret-that-is-at-least-thirty-two-characters',
          'DATA_ENCRYPTION_KEY_BASE64':
              'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=',
          'MFDS_SERVICE_KEY': 'test-key',
          'RATE_LIMIT_MAX': '1000',
          'AUTH_RATE_LIMIT_MAX': '1000',
        },
      );
      final output = <String>[];
      final stdoutSubscription = process.stdout
          .transform(const SystemEncoding().decoder)
          .listen(output.add);
      final stderrSubscription = process.stderr
          .transform(const SystemEncoding().decoder)
          .listen(output.add);

      addTearDown(() async {
        process.kill(ProcessSignal.sigterm);
        await process.exitCode.timeout(
          const Duration(seconds: 5),
          onTimeout: () {
            process.kill(ProcessSignal.sigkill);
            return -1;
          },
        );
        await stdoutSubscription.cancel();
        await stderrSubscription.cancel();
        if (databaseDirectory.existsSync()) {
          await databaseDirectory.delete(recursive: true);
        }
      });

      final baseUrl = 'http://127.0.0.1:$port';
      await _waitUntilHealthy(baseUrl, output);

      final ownerSessions = SessionStore.inMemory();
      final guardianSessions = SessionStore.inMemory();
      final owner = ApiClient(baseUrl: baseUrl, sessionStore: ownerSessions);
      final guardian = ApiClient(
        baseUrl: baseUrl,
        sessionStore: guardianSessions,
      );
      await _login(owner, 'mobile-owner@example.com');
      await _login(guardian, 'mobile-guardian@example.com');
      expect((await owner.me())['email'], 'mobile-owner@example.com');

      final session = ownerSessions.session!;
      await ownerSessions.save(
        UserSession(
          userId: session.userId,
          email: session.email,
          accessToken: 'invalid-access-token',
          refreshToken: session.refreshToken,
          accessTokenExpiresIn: session.accessTokenExpiresIn,
          refreshTokenExpiresIn: session.refreshTokenExpiresIn,
        ),
      );
      final users = await Future.wait([owner.me(), owner.me()]);
      expect(users.every((user) => user['id'] == session.userId), isTrue);
      expect(ownerSessions.session!.refreshToken, isNot(session.refreshToken));

      final saved = await owner.saveSnapshot(
        baseRevision: 0,
        snapshot: {
          'schemaVersion': 1,
          'deviceId': 'mobile-e2e-device',
          'pills': [
            {
              'id': 'manual-pill',
              'ITEM_NAME': '직접 등록 테스트약',
              'stock': null,
              'trackStock': false,
              'times': ['08:00'],
              'endDate': null,
            },
          ],
          'groups': [
            {
              'id': 'deleted-group',
              'deleted': true,
              'updatedAt': '2026-10-03T09:00:00.000Z',
            },
          ],
          'intakeHistory': {
            '2026-10-03': [
              {
                'pillId': 'manual-pill',
                'scheduledTime': '08:00',
                'cancelled': true,
                'stockDelta': 0,
                'updatedAt': '2026-10-03T09:00:00.000Z',
              },
            ],
          },
          'settings': {'reminderMinutes': 30},
        },
      );
      expect(saved['revision'], 1);
      expect((await owner.fetchSnapshot())['revision'], 1);
      final restored = (await owner.fetchSnapshot())['snapshot'] as Map;
      expect((restored['pills'] as List).single['stock'], isNull);
      expect((restored['groups'] as List).single['deleted'], isTrue);
      expect(
        ((restored['intakeHistory'] as Map)['2026-10-03'] as List)
            .single['cancelled'],
        isTrue,
      );
      await expectLater(
        owner.saveSnapshot(baseRevision: 0, snapshot: Map.from(restored)),
        throwsA(
          isA<ApiException>()
              .having((error) => error.statusCode, 'status', 409)
              .having((error) => error.code, 'code', 'SYNC_CONFLICT'),
        ),
      );

      for (final platform in ['android', 'ios']) {
        await guardian.registerDevice(
          deviceId: 'guardian-e2e-$platform',
          platform: platform,
          pushToken: 'e2e-fcm-token-for-$platform-that-is-long-enough',
        );
      }
      final invitation = await owner.inviteGuardian(
        email: 'mobile-guardian@example.com',
        name: '보호자',
      );
      final pending = await guardian.guardianInvitations();
      expect(pending.single['id'], invitation['id']);
      await guardian.respondToGuardianInvitation(
        invitation['id'].toString(),
        accept: true,
      );
      expect((await owner.guardians()).single['status'], 'accepted');
      await owner.updateGuardian(invitation['id'].toString(), enabled: false);
      expect((await owner.guardians()).single['enabled'], isFalse);
      await owner.updateGuardian(invitation['id'].toString(), enabled: true);

      await owner.sendMissedDoseAlert(
        eventKey: 'mobile-e2e-missed-dose',
        medicationName: '테스트약',
        scheduledAt: DateTime.parse('2026-09-18T08:00:00+09:00'),
      );
      // A repeated event remains valid and is deduplicated by the backend.
      await owner.sendMissedDoseAlert(
        eventKey: 'mobile-e2e-missed-dose',
        medicationName: '테스트약',
        scheduledAt: DateTime.parse('2026-09-18T08:00:00+09:00'),
      );
      for (final platform in ['android', 'ios']) {
        await guardian.unregisterDevice('guardian-e2e-$platform');
      }
      await owner.deleteGuardian(invitation['id'].toString());
      expect(await owner.guardians(), isEmpty);
      await owner.deleteSnapshot(1);
      expect((await owner.fetchSnapshot())['snapshot'], isNull);

      final deletionCode = await owner.requestAccountDeletionCode();
      expect(deletionCode, matches(RegExp(r'^\d{6}$')));
      await owner.deleteAccount(deletionCode!);
      expect(ownerSessions.isLoggedIn, false);
      await expectLater(owner.me(), throwsA(isA<ApiException>()));
      await guardian.logoutAll();
      expect(guardianSessions.isLoggedIn, false);
    },
    timeout: const Timeout(Duration(seconds: 30)),
    tags: 'backend-e2e',
  );
}

Future<void> _login(ApiClient client, String email) async {
  final code = await client.startEmailLogin(email);
  expect(code, matches(RegExp(r'^\d{6}$')));
  final session = await client.verifyEmail(email, code!);
  expect(session.email, email);
}

Future<void> _waitUntilHealthy(String baseUrl, List<String> output) async {
  for (var attempt = 0; attempt < 50; attempt += 1) {
    try {
      final response = await http.get(Uri.parse('$baseUrl/health'));
      if (response.statusCode == 200) return;
    } catch (_) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
  }
  fail('백엔드가 시작되지 않았습니다.\n${output.join()}');
}
