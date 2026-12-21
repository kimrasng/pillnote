import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pillnote/app/app_services.dart';
import 'package:pillnote/data/local_medication_store.dart';
import 'package:pillnote/domain/dose_schedule.dart';
import 'package:pillnote/domain/prescription_parser.dart';
import 'package:pillnote/repositories/medication_repository.dart';
import 'package:pillnote/screen/features/pillsearch.dart';
import 'package:pillnote/screen/features/prescription_review.dart';
import 'package:pillnote/services/api/public_api_cache.dart';
import 'package:pillnote/services/api_client.dart';
import 'package:pillnote/services/dose_reminder_service.dart';
import 'package:pillnote/services/prescription_ocr_service.dart';
import 'package:pillnote/services/session_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _path = '/fake/prescription.jpg';

class _Picker implements PrescriptionImagePicker {
  final sources = <PrescriptionImageSource>[];

  @override
  Future<String?> pickImage(PrescriptionImageSource source) async {
    sources.add(source);
    return _path;
  }
}

class _Ocr implements PrescriptionOcrGateway {
  _Ocr(this.scan);

  final FutureOr<List<OcrTextLine>> Function() scan;

  @override
  Future<List<OcrTextLine>> recognizeText(String imagePath) async {
    expect(imagePath, _path);
    return scan();
  }
}

OcrTextLine _line(String text, double top) =>
    OcrTextLine(text: text, left: .1, top: top, right: .9, bottom: top + .03);

http.Response _json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json; charset=utf-8'},
);

ApiClient _api(FutureOr<http.Response> Function(http.Request) respond) =>
    ApiClient(
      baseUrl: 'https://api.pillnote.test',
      sessionStore: SessionStore.inMemory(),
      cache: PublicApiCache.inMemory(),
      client: MockClient((request) async => respond(request)),
    );

Map<String, dynamic> _match(
  Object? normalizedName, {
  String status = 'not_found',
  List<Map<String, dynamic>> candidates = const [],
}) => {
  'normalizedName': normalizedName,
  'status': status,
  'bestMatch': candidates.firstOrNull,
  'candidates': candidates,
};

Future<void> _tap(WidgetTester tester, String text) async {
  final target = find.text(text);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  final now = DateTime(2026, 12, 21);

  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'search entry scans, changes candidate, excludes a drug and saves one shared schedule',
    (tester) async {
      tester.view.physicalSize = const Size(500, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await AppServices.initialize(
        reminderGateway: const UnsupportedDoseReminderGateway(),
        now: () => now,
      );
      final store = LocalMedicationStore(await SharedPreferences.getInstance());
      final picker = _Picker();
      final ocr = Completer<List<OcrTextLine>>();
      final service = PrescriptionScanService(
        picker: picker,
        gateway: _Ocr(() => ocr.future),
        api: _api((request) {
          expect(request.method, 'POST');
          expect(request.url.path, '/v1/drugs/match');
          final queries = (jsonDecode(request.body) as Map)['queries'] as List;
          expect(queries.map((query) => query['normalizedName']), [
            '아목시실린캡슐500mg',
            '타이레놀정500mg',
            '소화효소정',
          ]);
          expect(queries.first, containsPair('fallbackName', '아목시실린캡슐'));
          expect(queries.first, containsPair('form', '캡슐'));
          expect(request.body, isNot(contains('921203')));
          expect(request.body, isNot(contains(_path)));
          return _json({
            'data': [
              _match(
                '아목시실린캡슐500mg',
                status: 'ambiguous',
                candidates: [
                  {'itemSeq': 1, 'name': '제조사 A 아목시실린캡슐', 'manufacturer': 'A'},
                  {'itemSeq': 2, 'name': '제조사 B 아목시실린캡슐', 'manufacturer': 'B'},
                ],
              ),
              _match(
                '타이레놀정500mg',
                status: 'matched',
                candidates: [
                  {
                    'itemSeq': 3,
                    'name': '타이레놀정500밀리그램',
                    'manufacturer': '제조사 C',
                  },
                ],
              ),
              _match('소화효소정'),
            ],
          });
        }),
      );
      bool? saved;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                child: const Text('약 추가 열기'),
                onPressed: () async {
                  saved = await Navigator.push<bool>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => Pillsearch(ocrService: service),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await _tap(tester, '약 추가 열기');
      await _tap(tester, '처방전 · 약봉투로 한 번에 추가');
      await tester.tap(find.text('앨범에서 사진 선택'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.text('처방전에서 약을 찾고 있어요...'), findsOneWidget);
      ocr.complete([
        _line('주민등록번호 921203-1******', .05),
        _line('아목시실린캡슐500mg 1 2 5', .2),
        _line('타이레놀정500mg 0.5 2 5', .3),
        _line('소화효소정 1 3 5', .4),
      ]);
      await tester.pumpAndSettle();
      expect(picker.sources, [PrescriptionImageSource.gallery]);
      expect(find.text('후보 확인 필요'), findsOneWidget);
      expect(find.text('식약처 매칭'), findsOneWidget);
      expect(find.text('직접 입력 등록'), findsOneWidget);
      await _tap(tester, '아목시실린캡슐500mg');
      await _tap(tester, '제조사 B 아목시실린캡슐');
      expect(find.text('식약처 매칭'), findsNWidgets(2));
      final exclude = find.bySemanticsLabel('소화효소정 등록 선택');
      await tester.ensureVisible(exclude);
      await tester.tap(exclude);
      await tester.pumpAndSettle();
      await _tap(tester, '2개 약 한 번에 등록');
      expect(saved, true);
      expect(find.text('2개의 약을 등록했어요.'), findsOneWidget);
      final pills = store.readPills();
      final groups = store.readGroups();
      expect(pills.map((pill) => pill['ITEM_SEQ']), ['2', '3']);
      expect(pills.map((pill) => pill['stock']), [10, 5]);
      expect(pills.every((pill) => (pill['times'] as List).isEmpty), isTrue);
      expect(groups.single['times'], ['08:00', '20:00']);
      expect(
        groups.single['pillIds'],
        pills.map((pill) => pill['id']).toList(),
      );
      final start = DateTime.parse(groups.single['startDate'] as String);
      expect(
        DoseSchedule.forDate(date: start, pills: pills, groups: groups),
        hasLength(4),
      );
    },
  );

  testWidgets('different schedules stay on each medication inside the group', (
    tester,
  ) async {
    final store = LocalMedicationStore(await SharedPreferences.getInstance());
    final repository = MedicationRepository(
      store: store,
      onChanged: () {},
      now: () => now,
    );
    final service = PrescriptionScanService(
      picker: _Picker(),
      gateway: _Ocr(
        () => [_line('아목시실린캡슐 1 2 5', .2), _line('타이레놀정 1 3 7', .3)],
      ),
      api: _api(
        (request) => _json({
          'data': [
            for (final query in (jsonDecode(request.body) as Map)['queries'])
              _match(query['normalizedName']),
          ],
        }),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: PrescriptionReview(
          service: service,
          source: PrescriptionImageSource.camera,
          repository: repository,
          now: () => now,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await _tap(tester, '2개 약 한 번에 등록');
    final pills = store.readPills();
    final groups = store.readGroups();
    expect(groups.single['times'], isEmpty);
    expect(pills.map((pill) => pill['times']), [
      ['08:00', '20:00'],
      ['08:00', '13:00', '19:00'],
    ]);
    expect(pills.map((pill) => pill['endDate']), ['2026-12-27', '2026-12-27']);
    expect(
      DoseSchedule.forDate(date: now, pills: pills, groups: groups),
      hasLength(5),
    );
  });

  testWidgets(
    'a native error can be retried and an empty OCR result offers manual entry',
    (tester) async {
      var attempts = 0;
      final service = PrescriptionScanService(
        picker: _Picker(),
        gateway: _Ocr(() {
          if (++attempts == 1) {
            throw PlatformException(
              code: 'OCR_FAILED',
              message: '사진 속 글자를 읽지 못했어요.',
            );
          }
          return [];
        }),
        api: _api(
          (_) => throw StateError('Empty OCR results must not call the API.'),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: PrescriptionReview(
            service: service,
            source: PrescriptionImageSource.camera,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('사진 속 글자를 읽지 못했어요.'), findsOneWidget);
      await _tap(tester, '다시 시도');
      expect(find.text('처방전에서 약 이름을 찾지 못했어요.'), findsOneWidget);
      expect(find.text('직접 추가'), findsOneWidget);
      expect(find.text('재촬영 또는 사진 선택'), findsOneWidget);
    },
  );

  test(
    '404 uses the strength-free search and preserves the existing catalog fields',
    () async {
      final urls = <String>[];
      final api = _api((request) {
        urls.add(request.url.path);
        if (request.url.path.endsWith('/match')) return _json({}, 404);
        final name = request.url.queryParameters['name'];
        if (name == '타이레놀정500mg') return _json({'data': []});
        expect(name, '타이레놀정');
        return _json({
          'data': [
            {
              'itemSeq': 123,
              'name': '타이레놀정',
              'imageUrl': 'https://img.test/pill.jpg',
            },
          ],
        });
      });
      final result = await api.matchDrugs(const [
        DrugMatchQuery(
          rawName: '타이레놀정500mg',
          normalizedName: '타이레놀정500mg',
          fallbackName: '타이레놀정',
        ),
      ]);
      expect(urls, ['/v1/drugs/match', '/v1/drugs/search', '/v1/drugs/search']);
      expect(result.single.status, DrugMatchStatus.ambiguous);
      expect(result.single.candidates.single, containsPair('ITEM_SEQ', '123'));
      expect(
        result.single.candidates.single,
        containsPair('ITEM_IMAGE', 'https://img.test/pill.jpg'),
      );
    },
  );
}
