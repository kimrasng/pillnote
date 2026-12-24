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
import 'package:pillnote/screen/features/pillinfo.dart';
import 'package:pillnote/screen/features/pillsearch.dart';
import 'package:pillnote/screen/features/prescription_review.dart';
import 'package:pillnote/services/api/public_api_cache.dart';
import 'package:pillnote/services/api_client.dart';
import 'package:pillnote/services/dose_reminder_service.dart';
import 'package:pillnote/services/prescription_ocr_service.dart';
import 'package:pillnote/services/session_store.dart';
import 'package:pillnote/widgets/app_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _path = '/fake/prescription.jpg';
const _consumerInfo = {
  'efficacy': '해열 및 진통',
  'usage': '물과 함께 복용',
  'precautions': '복용 전 전문가와 상의',
  'sideEffects': '발진이 나타날 수 있음',
  'storage': '실온 보관',
};

class _Picker implements PrescriptionImagePicker {
  _Picker([this._pick]);

  final FutureOr<String?> Function(PrescriptionImageSource source)? _pick;
  final sources = <PrescriptionImageSource>[];

  @override
  Future<String?> pickImage(PrescriptionImageSource source) async {
    sources.add(source);
    return _pick == null ? _path : _pick(source);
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

http.Response _detail(int itemSeq, String name, String manufacturer) => _json({
  'data': {
    'itemSeq': itemSeq,
    'name': name,
    'manufacturer': manufacturer,
    'consumerInfo': _consumerInfo,
    'identification': {'shape': '타원형', 'colorFront': '흰색'},
  },
});

Future<void> _tap(WidgetTester tester, String text) async {
  final target = find.text(text);
  if (target.hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
  }
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  final now = DateTime(2026, 12, 21);

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'parse response accepts an unknown unit and maps catalog candidates',
    () async {
      final api = _api(
        (request) => _json({
          'data': {
            'documentType': 'prescription',
            'prescribedDate': '2026-12-21',
            'items': [
              {
                'rawName': '아목시실린캡슐',
                'normalizedName': '아목시실린캡슐',
                'form': '경질캡슐',
                'unit': null,
                'match': {
                  'status': 'ambiguous',
                  'candidates': [
                    {
                      'itemSeq': 123,
                      'name': '아목시실린캡슐',
                      'manufacturer': '제조사 A',
                      'imageUrl': 'https://img.test/pill.jpg',
                    },
                  ],
                },
              },
            ],
          },
        }),
      );

      final parsed = await api.parsePrescription([_line('아목시실린캡슐', .2)]);
      expect(parsed.documentType, 'prescription');
      expect(parsed.prescribedDate, now);
      expect(parsed.items.single.parsed.unit, '캡슐');
      expect(parsed.items.single.match.status, DrugMatchStatus.ambiguous);
      expect(
        parsed.items.single.match.candidates.single,
        containsPair('ITEM_SEQ', '123'),
      );
      expect(
        parsed.items.single.match.candidates.single,
        containsPair('ITEM_NAME', '아목시실린캡슐'),
      );
      expect(
        parsed.items.single.match.candidates.single,
        containsPair('ENTP_NAME', '제조사 A'),
      );
      expect(
        parsed.items.single.match.candidates.single,
        containsPair('ITEM_IMAGE', 'https://img.test/pill.jpg'),
      );
    },
  );

  testWidgets('AI scan sends redacted OCR and batch saves enriched results', (
    tester,
  ) async {
    final store = LocalMedicationStore(await SharedPreferences.getInstance());
    final requests = <String>[];
    const drug = {
      'itemSeq': 3,
      'name': '타이레놀정500밀리그램',
      'manufacturer': '제조사 C',
    };
    final service = PrescriptionScanService(
      picker: _Picker(),
      gateway: _Ocr(
        () => [
          _line('환자성명: 홍길동', .05),
          _line('921203-1234567', .1),
          _line('010-1234-5678 patient@example.com', .15),
          _line('질병분류기호 J06.9', .2),
          _line('타이레놀정500mg', .25),
          _line('식후 30분 성명: 홍길동', .3),
        ],
      ),
      api: _api((request) {
        requests.add('${request.method} ${request.url.path}');
        switch (request.url.path) {
          case '/v1/prescriptions/parse':
            expect(jsonDecode(request.body), {
              'lines': [
                {
                  'text': '타이레놀정500mg',
                  'left': .1,
                  'top': .25,
                  'right': .9,
                  'bottom': .25 + .03,
                },
                {
                  'text': '식후 30분 성명: [환자]',
                  'left': .1,
                  'top': .3,
                  'right': .9,
                  'bottom': .3 + .03,
                },
              ],
            });
            return _json({
              'data': {
                'documentType': 'pharmacy_bag',
                'prescribedDate': '2026-12-21',
                'items': [
                  {
                    'rawName': '타이레놀정500mg',
                    'normalizedName': '타이레놀정500mg',
                    'fallbackName': '타이레놀정',
                    'strength': '500mg',
                    'form': '정',
                    'unit': '정',
                    'dosage': .5,
                    'timesPerDay': 3,
                    'days': 5,
                    'suggestedTimes': ['08:00', '13:00', '19:00'],
                    'directions': '식후 30분',
                    'match': {
                      'status': 'matched',
                      'matchedQuery': '타이레놀정500mg',
                      'bestMatch': drug,
                      'candidates': [drug],
                    },
                  },
                ],
              },
              'meta': {'provider': 'workers-ai', 'total': 1, 'matchedCount': 1},
            });
          case '/v1/drugs/3':
            return _detail(3, '타이레놀정500밀리그램', '제조사 C');
          default:
            throw StateError('Unexpected request ${request.url}');
        }
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: PrescriptionReview(
          service: service,
          source: PrescriptionImageSource.gallery,
          repository: MedicationRepository(store: store, onChanged: () {}),
          now: () => now,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('복약안내: 식후 30분'), findsOneWidget);
    expect(find.text('식약처 매칭'), findsOneWidget);
    expect(find.text('제조사 C'), findsOneWidget);
    await _tap(tester, '1개 약 한 번에 등록');
    expect(requests, ['POST /v1/prescriptions/parse', 'GET /v1/drugs/3']);
    expect(store.readPills().single, containsPair('ITEM_SEQ', '3'));
    expect(
      store.readPills().single,
      containsPair('consumerInfo', _consumerInfo),
    );
    expect(store.readPills().single, containsPair('strength', '500mg'));
    expect(store.readPills().single, containsPair('dosage', .5));
    expect(store.readPills().single, containsPair('stock', 7.5));
    expect(store.readPills().single, containsPair('endDate', '2026-12-25'));
    expect(
      store.readPills().single,
      containsPair('times', ['08:00', '13:00', '19:00']),
    );
  });

  testWidgets(
    'high-confidence local scan skips AI and saves selected medications with one shared schedule',
    (tester) async {
      tester.view.physicalSize = const Size(500, 1400);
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
      final detailRequests = <String>[];
      final postRequests = <String>[];
      final service = PrescriptionScanService(
        picker: picker,
        gateway: _Ocr(() => ocr.future),
        api: _api((request) {
          if (request.method == 'GET') {
            final path = request.url.path;
            detailRequests.add(path);
            if (path == '/v1/drugs/3') {
              return _detail(3, '타이레놀정500밀리그램', '제조사 C');
            }
            expect(path, '/v1/drugs/2');
            if (detailRequests.where((path) => path.endsWith('/2')).length ==
                1) {
              return _json({}, 404);
            }
            return _detail(2, '제조사 B 아목시실린캡슐', '제조사 B');
          }
          expect(request.method, 'POST');
          postRequests.add(request.url.path);
          if (request.url.path == '/v1/prescriptions/parse') {
            return _json({
              'error': {'code': 'PRESCRIPTION_AI_UNAVAILABLE'},
            }, 503);
          }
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
      expect(find.text('처방전에서 약과 복약안내를 분석하고 있어요...'), findsOneWidget);
      ocr.complete([
        _line('주민등록번호 921203-1******', .05),
        _line('아목시실린캡슐500mg 1 2 5', .2),
        _line('타이레놀정500mg 0.5 2 5', .3),
        _line('소화효소정 1 3 5', .4),
      ]);
      await tester.pumpAndSettle();
      expect(picker.sources, [PrescriptionImageSource.gallery]);
      expect(postRequests, ['/v1/drugs/match']);
      expect(find.text('후보 확인 필요'), findsOneWidget);
      expect(find.text('식약처 매칭'), findsOneWidget);
      expect(find.text('직접 입력 등록'), findsOneWidget);
      expect(detailRequests, ['/v1/drugs/3']);
      expect(find.text('제조사 C'), findsOneWidget);
      await _tap(tester, '약 정보 보기');
      expect(find.byType(Pillinfo), findsOneWidget);
      expect(find.text('이 약 선택 · 일정 설정'), findsNothing);
      for (final guidance in _consumerInfo.values) {
        expect(find.text(guidance), findsOneWidget);
      }
      expect(find.text('타원형'), findsOneWidget);
      await tester.tap(find.byTooltip('뒤로'));
      await tester.pumpAndSettle();
      await _tap(tester, '아목시실린캡슐500mg');
      await _tap(tester, '제조사 B 아목시실린캡슐');
      expect(detailRequests, ['/v1/drugs/3', '/v1/drugs/2']);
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
      expect(detailRequests, ['/v1/drugs/3', '/v1/drugs/2', '/v1/drugs/2']);
      expect(pills.map((pill) => pill['consumerInfo']), [
        _consumerInfo,
        _consumerInfo,
      ]);
      expect(pills.map((pill) => pill['DRUG_SHAPE']), ['타원형', '타원형']);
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

  testWidgets(
    'AI 404 falls back and allows selecting a drug from its details',
    (tester) async {
      final store = LocalMedicationStore(await SharedPreferences.getInstance());
      final service = PrescriptionScanService(
        picker: _Picker(),
        gateway: _Ocr(
          () => [_line('타이레놀정 1 2 5', .2), _line('복약안내: 아침·저녁 식후 30분', .3)],
        ),
        api: _api((request) {
          switch (request.url.path) {
            case '/v1/prescriptions/parse':
              return _json({}, 404);
            case '/v1/drugs/match':
              return _json({
                'data': [_match('타이레놀정')],
              });
            case '/v1/drugs/search':
              expect(request.url.queryParameters['name'], '타이레놀정');
              return _json({
                'data': [
                  {'itemSeq': 3, 'name': '타이레놀정500밀리그램'},
                ],
              });
            case '/v1/drugs/3':
              expect(request.method, 'GET');
              return _detail(3, '타이레놀정500밀리그램', '제조사 C');
            default:
              throw StateError('Unexpected request ${request.url}');
          }
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: PrescriptionReview(
            service: service,
            source: PrescriptionImageSource.gallery,
            repository: MedicationRepository(store: store, onChanged: () {}),
            now: () => now,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('복약안내: 아침·저녁 식후 30분'), findsOneWidget);
      expect(find.text('남은 약 수량 관리'), findsNothing);
      await _tap(tester, '타이레놀정');
      await _tap(tester, '식약처에서 검색');
      final info = find.byTooltip('약 정보 보기');
      await tester.ensureVisible(info);
      await tester.tap(info);
      await tester.pumpAndSettle();
      expect(find.byType(Pillinfo), findsOneWidget);
      expect(find.text('해열 및 진통'), findsOneWidget);
      await _tap(tester, '이 약으로 선택');
      expect(find.byType(Pillinfo), findsNothing);
      expect(find.text('약 정보 확인'), findsNothing);
      expect(find.text('타이레놀정500밀리그램'), findsOneWidget);
      expect(find.text('제조사 C'), findsOneWidget);
      await _tap(tester, '1개 약 한 번에 등록');
      expect(store.readPills().single['consumerInfo'], _consumerInfo);
    },
  );

  testWidgets(
    'unknown OCR duration defaults to three days and can be cleared',
    (tester) async {
      tester.view.physicalSize = const Size(500, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = LocalMedicationStore(await SharedPreferences.getInstance());
      final service = PrescriptionScanService(
        picker: _Picker(),
        gateway: _Ocr(() => [_line('타이레놀정', .2)]),
        api: _api((request) {
          if (request.url.path == '/v1/prescriptions/parse') {
            return _json({}, 404);
          }
          expect(request.url.path, '/v1/drugs/match');
          return _json({
            'data': [_match('타이레놀정')],
          });
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: PrescriptionReview(
            service: service,
            source: PrescriptionImageSource.gallery,
            repository: MedicationRepository(store: store, onChanged: () {}),
            now: () => now,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final endTile = find.widgetWithText(ListTile, '종료일');
      final ongoingButton = find.widgetWithText(TextButton, '종료일 없이 계속 복용');
      expect(find.textContaining('인식된 투약 일수'), findsNothing);
      expect(endTile, findsOneWidget);
      expect(
        tester.widget<ListTile>(endTile).subtitle,
        isA<Text>().having(
          (text) => text.data,
          'date label',
          medicationDateLabel('2026-12-23'),
        ),
      );
      expect(ongoingButton, findsOneWidget);
      expect(
        tester.getTopLeft(ongoingButton).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(endTile).dy),
      );
      await tester.tap(ongoingButton);
      await tester.pumpAndSettle();
      expect(endTile, findsOneWidget);
      expect(find.text('종료일 없이 계속 복용'), findsOneWidget);
      await _tap(tester, '복용 종료일 선택');
      expect(find.byType(DatePickerDialog), findsOneWidget);
      await _tap(tester, 'Cancel');
      await _tap(tester, '1개 약 한 번에 등록');
      expect(store.readPills().single, containsPair('endDate', null));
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
      api: _api((request) {
        if (request.url.path == '/v1/prescriptions/parse') {
          return _json({
            'data': {
              'documentType': 'pharmacy_bag',
              'items': [false],
            },
          });
        }
        expect(request.url.path, '/v1/drugs/match');
        return _json({
          'data': [
            for (final query in (jsonDecode(request.body) as Map)['queries'])
              _match(query['normalizedName']),
          ],
        });
      }),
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
      expect(find.text('AI 정밀 분석 다시 시도'), findsNothing);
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

  testWidgets(
    'low-confidence OCR calls AI first and falls back to catalog match on 503',
    (tester) async {
      final postRequests = <String>[];
      final service = PrescriptionScanService(
        picker: _Picker(),
        gateway: _Ocr(() => [_line('타이레놀정500mg', .2)]),
        api: _api((request) {
          postRequests.add(request.url.path);
          if (request.url.path == '/v1/prescriptions/parse') {
            return _json({
              'error': {'code': 'PRESCRIPTION_AI_UNAVAILABLE'},
            }, 503);
          }
          expect(request.url.path, '/v1/drugs/match');
          return _json({
            'data': [_match('타이레놀정500mg')],
          });
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: PrescriptionReview(
            service: service,
            source: PrescriptionImageSource.gallery,
            now: () => now,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(postRequests, ['/v1/prescriptions/parse', '/v1/drugs/match']);
      expect(find.text('타이레놀정500mg'), findsOneWidget);
    },
  );

  testWidgets(
    'shows local results immediately while catalog match and detail fetch run',
    (tester) async {
      final matchCompleter = Completer<http.Response>();
      final detailCompleter = Completer<http.Response>();
      final service = PrescriptionScanService(
        picker: _Picker(),
        gateway: _Ocr(
          () => [_line('타이레놀정500mg 1 3 3', .2), _line('아목시실린캡슐 1 3 3', .3)],
        ),
        api: _api((request) {
          if (request.url.path == '/v1/drugs/match') {
            return matchCompleter.future;
          }
          if (request.url.path == '/v1/drugs/3') {
            return detailCompleter.future;
          }
          throw StateError('Unexpected request ${request.url}');
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: PrescriptionReview(
            service: service,
            source: PrescriptionImageSource.gallery,
            now: () => now,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      // Preliminary items appear right away before /v1/drugs/match resolves.
      expect(find.text('2개 약을 찾았어요'), findsOneWidget);
      expect(find.text('타이레놀정500mg'), findsOneWidget);
      expect(find.text('식약처 정보 확인 중...'), findsNWidgets(2));

      matchCompleter.complete(
        _json({
          'data': [
            _match(
              '타이레놀정500mg',
              status: 'matched',
              candidates: [
                {'itemSeq': 3, 'name': '타이레놀정500밀리그램', 'manufacturer': '제조사 C'},
              ],
            ),
            _match('아목시실린캡슐'),
          ],
        }),
      );
      await tester.pump();
      await tester.pump();

      // Review screen shows matched drug without blocking on GET /v1/drugs/3.
      expect(find.text('타이레놀정500밀리그램'), findsOneWidget);
      expect(find.text('식약처 매칭'), findsOneWidget);
      expect(find.text('제조사 C'), findsOneWidget);
      expect(find.text('2개 약 한 번에 등록'), findsOneWidget);
      expect(find.text('AI 정밀 분석'), findsOneWidget);

      detailCompleter.complete(_detail(3, '타이레놀정500밀리그램', '제조사 C'));
      await tester.pumpAndSettle();
    },
  );

  test(
    'single-drug local parse still calls AI so missed prescription drugs are recovered',
    () async {
      final postRequests = <String>[];
      final service = PrescriptionScanService(
        picker: _Picker(),
        gateway: _Ocr(() => [_line('타이레놀정500mg 1 3 3', .2)]),
        api: _api((request) {
          postRequests.add(request.url.path);
          expect(request.url.path, '/v1/prescriptions/parse');
          return _json({
            'data': {
              'documentType': 'prescription',
              'prescribedDate': null,
              'items': [
                {
                  'rawName': '타이레놀정500mg',
                  'normalizedName': '타이레놀정500mg',
                  'dosage': 1,
                  'timesPerDay': 3,
                  'days': 3,
                  'suggestedTimes': ['08:00', '13:00', '19:00'],
                  'match': _match('타이레놀정500mg'),
                },
                {
                  'rawName': '룩펠정',
                  'normalizedName': '룩펠정',
                  'dosage': 1,
                  'timesPerDay': 3,
                  'days': 3,
                  'suggestedTimes': ['08:00', '13:00', '19:00'],
                  'match': _match('룩펠정'),
                },
                {
                  'rawName': '미오페닐정',
                  'normalizedName': '미오페닐정',
                  'dosage': 1,
                  'timesPerDay': 3,
                  'days': 3,
                  'suggestedTimes': ['08:00', '13:00', '19:00'],
                  'match': _match('미오페닐정'),
                },
              ],
            },
          });
        }),
      );

      final items = await service.scan(_path);
      expect(postRequests, ['/v1/prescriptions/parse']);
      expect(items, hasLength(3));
    },
  );

  test(
    'high-confidence local scan rescues via AI when all catalog queries are not_found',
    () async {
      final postRequests = <String>[];
      final service = PrescriptionScanService(
        picker: _Picker(),
        gateway: _Ocr(
          () => [_line('이상한약정 1 3 3', .2), _line('다른이상약정 1 3 3', .3)],
        ),
        api: _api((request) {
          postRequests.add(request.url.path);
          if (request.url.path == '/v1/drugs/match') {
            return _json({
              'data': [
                _match('이상한약정', status: 'not_found'),
                _match('다른이상약정', status: 'not_found'),
              ],
            });
          }
          expect(request.url.path, '/v1/prescriptions/parse');
          return _json({
            'data': {
              'documentType': 'pharmacy_bag',
              'prescribedDate': null,
              'items': [
                {
                  'rawName': '이상한약정',
                  'normalizedName': '타이레놀정500mg',
                  'dosage': 1,
                  'timesPerDay': 3,
                  'days': 3,
                  'suggestedTimes': ['08:00', '13:00', '19:00'],
                  'match': _match(
                    '타이레놀정500mg',
                    status: 'ambiguous',
                    candidates: [
                      {'itemSeq': 3, 'name': '타이레놀정500밀리그램'},
                    ],
                  ),
                },
              ],
            },
          });
        }),
      );

      final items = await service.scan(_path);
      expect(postRequests, ['/v1/drugs/match', '/v1/prescriptions/parse']);
      expect(items.single.parsed.normalizedName, '타이레놀정500mg');
      expect(items.single.match.status, DrugMatchStatus.ambiguous);
    },
  );

  testWidgets(
    'failed automatic AI with no local results can retry AI directly',
    (tester) async {
      var attempts = 0;
      final picker = _Picker();
      final service = PrescriptionScanService(
        picker: picker,
        gateway: _Ocr(() => [_line('처방전', .2)]),
        api: _api((request) {
          expect(request.url.path, '/v1/prescriptions/parse');
          attempts++;
          return _json({
            'error': {'code': 'PRESCRIPTION_AI_UNAVAILABLE'},
          }, 503);
        }),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: PrescriptionReview(
            service: service,
            source: PrescriptionImageSource.gallery,
            now: () => now,
          ),
        ),
      );
      await tester.pumpAndSettle();

      const retry = 'AI 정밀 분석 다시 시도';
      expect(attempts, 1);
      expect(find.text('현재 AI 분석 기능을 사용할 수 없어요.'), findsOneWidget);
      await _tap(tester, retry);
      expect(attempts, 2);
      expect(picker.sources, [PrescriptionImageSource.gallery]);
      expect(find.text(retry), findsOneWidget);
    },
  );

  testWidgets(
    'manual AI re-analysis failure preserves existing items, explains why, and allows retry',
    (tester) async {
      expect(
        ApiClient.prescriptionParseTimeout,
        greaterThanOrEqualTo(const Duration(seconds: 35)),
      );
      var parseAttempts = 0;
      final postRequests = <String>[];
      final service = PrescriptionScanService(
        picker: _Picker(),
        gateway: _Ocr(
          () => [_line('타이레놀정500mg 1 3 3', .2), _line('아목시실린캡슐 1 3 3', .3)],
        ),
        api: _api((request) {
          if (request.method == 'GET') return _json({}, 404);
          postRequests.add(request.url.path);
          if (request.url.path == '/v1/drugs/match') {
            return _json({
              'data': [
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
                _match('아목시실린캡슐'),
              ],
            });
          }
          parseAttempts++;
          if (parseAttempts == 1) {
            return _json({
              'error': {
                'code': 'RATE_LIMITED',
                'message': '처방전 AI 분석 요청이 너무 많습니다.',
              },
            }, 429);
          }
          return _json({
            'data': {
              'documentType': 'prescription',
              'prescribedDate': null,
              'items': [
                {
                  'rawName': '타이레놀정500mg',
                  'normalizedName': '타이레놀정500mg',
                  'dosage': 1,
                  'timesPerDay': 3,
                  'days': 3,
                  'suggestedTimes': ['08:00', '13:00', '19:00'],
                  'directions': '식후 30분',
                  'match': _match('타이레놀정500mg'),
                },
              ],
            },
          });
        }),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: PrescriptionReview(
            service: service,
            source: PrescriptionImageSource.gallery,
            now: () => now,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(postRequests, ['/v1/drugs/match']);
      expect(find.text('2개 약을 찾았어요'), findsOneWidget);
      expect(find.text('AI 정밀 분석'), findsOneWidget);

      await _tap(tester, 'AI 정밀 분석');
      expect(postRequests, ['/v1/drugs/match', '/v1/prescriptions/parse']);
      expect(find.text('2개 약을 찾았어요'), findsOneWidget);
      expect(find.text('AI 분석 요청이 많아요. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
      expect(find.text('AI 정밀 분석'), findsOneWidget);

      await _tap(tester, 'AI 정밀 분석');
      expect(postRequests, [
        '/v1/drugs/match',
        '/v1/prescriptions/parse',
        '/v1/prescriptions/parse',
      ]);
      expect(find.text('1개 약을 찾았어요'), findsOneWidget);
      expect(find.text('복약안내: 식후 30분'), findsOneWidget);
      expect(find.text('AI 분석 요청이 많아요. 잠시 후 다시 시도해 주세요.'), findsNothing);
      expect(find.text('AI 정밀 분석'), findsNothing);
    },
  );

  testWidgets(
    'canceling retake preserves completed AI state and in-flight catalog matching',
    (tester) async {
      var pickCount = 0;
      var parseCalls = 0;
      final service = PrescriptionScanService(
        picker: _Picker((_) => ++pickCount == 1 ? _path : null),
        gateway: _Ocr(() => [_line('처방전', .2)]),
        api: _api((request) {
          if (request.method == 'GET') return _json({}, 404);
          expect(request.url.path, '/v1/prescriptions/parse');
          parseCalls++;
          return _json({
            'data': {
              'documentType': 'prescription',
              'prescribedDate': null,
              'items': [
                {
                  'rawName': '타이레놀정500mg',
                  'normalizedName': '타이레놀정500mg',
                  'dosage': 1,
                  'timesPerDay': 3,
                  'days': 3,
                  'suggestedTimes': ['08:00', '13:00', '19:00'],
                  'match': _match('타이레놀정500mg'),
                },
              ],
            },
          });
        }),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: PrescriptionReview(
            service: service,
            source: PrescriptionImageSource.gallery,
            now: () => now,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(parseCalls, 1);
      expect(find.text('1개 약을 찾았어요'), findsOneWidget);
      expect(find.text('AI 정밀 분석'), findsNothing);

      await _tap(tester, '다시 찍기');
      await _tap(tester, '앨범에서 사진 선택');
      expect(pickCount, 2);
      expect(parseCalls, 1);
      expect(find.text('1개 약을 찾았어요'), findsOneWidget);
      expect(find.text('AI 정밀 분석'), findsNothing);

      final matchCompleter = Completer<http.Response>();
      var secondPickCount = 0;
      final matchingService = PrescriptionScanService(
        picker: _Picker((_) => ++secondPickCount == 1 ? _path : null),
        gateway: _Ocr(
          () => [_line('타이레놀정500mg 1 3 3', .2), _line('아목시실린캡슐 1 3 3', .3)],
        ),
        api: _api((request) {
          if (request.method == 'GET') return _json({}, 404);
          expect(request.url.path, '/v1/drugs/match');
          return matchCompleter.future;
        }),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: PrescriptionReview(
            key: const ValueKey('matching-retake'),
            service: matchingService,
            source: PrescriptionImageSource.gallery,
            now: () => now,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('식약처 정보 확인 중...'), findsNWidgets(2));

      await tester.tap(find.text('다시 찍기'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('앨범에서 사진 선택'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(secondPickCount, 2);
      expect(find.text('식약처 정보 확인 중...'), findsNWidgets(2));

      matchCompleter.complete(
        _json({
          'data': [
            _match(
              '타이레놀정500mg',
              status: 'matched',
              candidates: [
                {'itemSeq': 3, 'name': '타이레놀정500밀리그램', 'manufacturer': '제조사 C'},
              ],
            ),
            _match('아목시실린캡슐'),
          ],
        }),
      );
      await tester.pumpAndSettle();
      expect(find.text('식약처 정보 확인 중...'), findsNothing);
      expect(find.text('식약처 매칭'), findsOneWidget);
      expect(find.text('2개 약 한 번에 등록'), findsOneWidget);
    },
  );

  testWidgets(
    'manual AI reanalysis confirms before discarding edits and handles timeout or empty results',
    (tester) async {
      var parseCalls = 0;
      final service = PrescriptionScanService(
        picker: _Picker(),
        gateway: _Ocr(
          () => [_line('타이레놀정500mg 1 3 3', .2), _line('아목시실린캡슐 1 3 3', .3)],
        ),
        api: _api((request) {
          if (request.method == 'GET') return _json({}, 404);
          if (request.url.path == '/v1/drugs/match') {
            return _json({
              'data': [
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
                _match('아목시실린캡슐'),
              ],
            });
          }
          expect(request.url.path, '/v1/prescriptions/parse');
          parseCalls++;
          if (parseCalls == 1) {
            return _json({
              'error': {'code': 'PRESCRIPTION_AI_TIMEOUT'},
            }, 502);
          }
          return _json({
            'data': {
              'documentType': 'prescription',
              'prescribedDate': null,
              'items': const [],
            },
          });
        }),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: PrescriptionReview(
            service: service,
            source: PrescriptionImageSource.gallery,
            now: () => now,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      expect(find.text('1개 약 한 번에 등록'), findsOneWidget);

      await _tap(tester, 'AI 정밀 분석');
      expect(find.text('AI 정밀 분석을 다시 진행할까요?'), findsOneWidget);
      await _tap(tester, '계속 수정');
      expect(parseCalls, 0);
      expect(find.text('1개 약 한 번에 등록'), findsOneWidget);

      await _tap(tester, 'AI 정밀 분석');
      await _tap(tester, '다시 분석');
      expect(parseCalls, 1);
      expect(find.text('AI 분석 응답이 지연되고 있어요. 잠시 후 다시 시도해 주세요.'), findsOneWidget);
      expect(find.byType(InlineError), findsOneWidget);
      expect(find.text('1개 약 한 번에 등록'), findsOneWidget);
      expect(find.text('AI 정밀 분석'), findsOneWidget);

      await _tap(tester, 'AI 정밀 분석');
      await _tap(tester, '다시 분석');
      expect(parseCalls, 2);
      expect(
        find.text('AI 정밀 분석에서 추가로 찾은 약이 없어 기존 인식 결과를 유지했어요.'),
        findsOneWidget,
      );
      expect(find.byType(InlineError), findsNothing);
      expect(
        find.descendant(
          of: find.byType(SoftPanel).first,
          matching: find.byIcon(Icons.info_outline),
        ),
        findsOneWidget,
      );
      expect(find.text('AI 정밀 분석'), findsNothing);
      expect(find.text('1개 약 한 번에 등록'), findsOneWidget);
    },
  );

  testWidgets(
    'manual AI preserves existing rows on OCR exceptions and empty OCR lines',
    (tester) async {
      var ocrCalls = 0;
      final service = PrescriptionScanService(
        picker: _Picker(),
        gateway: _Ocr(() {
          ocrCalls++;
          if (ocrCalls == 1) {
            return [_line('타이레놀정500mg 1 3 3', .2), _line('아목시실린캡슐 1 3 3', .3)];
          }
          if (ocrCalls == 2) {
            throw PlatformException(
              code: 'OCR_FAILED',
              message: '사진을 다시 읽지 못했어요.',
            );
          }
          return const [];
        }),
        api: _api((request) {
          if (request.method == 'GET') return _json({}, 404);
          expect(request.url.path, '/v1/drugs/match');
          return _json({
            'data': [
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
              _match('아목시실린캡슐'),
            ],
          });
        }),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: PrescriptionReview(
            service: service,
            source: PrescriptionImageSource.gallery,
            now: () => now,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('2개 약을 찾았어요'), findsOneWidget);

      await _tap(tester, 'AI 정밀 분석');
      expect(find.text('2개 약을 찾았어요'), findsOneWidget);
      expect(find.byType(ErrorNotice), findsNothing);
      expect(find.text('사진을 다시 읽지 못했어요.'), findsOneWidget);
      expect(find.byType(InlineError), findsOneWidget);
      expect(find.text('AI 정밀 분석'), findsOneWidget);

      await _tap(tester, 'AI 정밀 분석');
      expect(find.text('2개 약을 찾았어요'), findsOneWidget);
      expect(find.text('분석할 처방전 문구를 찾지 못해 AI 분석을 진행하지 못했어요.'), findsOneWidget);
      expect(
        find.text('AI 정밀 분석에서 추가로 찾은 약이 없어 기존 인식 결과를 유지했어요.'),
        findsNothing,
      );
      expect(find.text('AI 정밀 분석'), findsNothing);
    },
  );

  testWidgets(
    'fully redacted OCR skips remote AI and hides the AI retry button',
    (tester) async {
      final service = PrescriptionScanService(
        picker: _Picker(),
        gateway: _Ocr(
          () => [_line('환자성명 홍길동', .1), _line('010-1234-5678', .2)],
        ),
        api: _api(
          (_) => throw StateError('Redacted-only OCR must not call the API.'),
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: PrescriptionReview(
            service: service,
            source: PrescriptionImageSource.gallery,
            now: () => now,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('처방전에서 약 이름을 찾지 못했어요.'), findsOneWidget);
      expect(find.text('AI 정밀 분석 다시 시도'), findsNothing);
    },
  );

  testWidgets(
    'retake scan failure clears stale items and dirty state so retry and picker errors behave cleanly',
    (tester) async {
      var pickCalls = 0;
      var ocrCalls = 0;
      final service = PrescriptionScanService(
        picker: _Picker((_) {
          pickCalls++;
          if (pickCalls <= 2) return _path;
          throw PlatformException(code: 'camera_access_denied');
        }),
        gateway: _Ocr(() {
          ocrCalls++;
          if (ocrCalls == 1) {
            return [_line('타이레놀정500mg 1 3 3', .2), _line('아목시실린캡슐 1 3 3', .3)];
          }
          throw PlatformException(
            code: 'OCR_FAILED',
            message: '새 사진을 읽지 못했어요.',
          );
        }),
        api: _api((request) {
          if (request.method == 'GET') return _json({}, 404);
          expect(request.url.path, '/v1/drugs/match');
          return _json({
            'data': [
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
              _match('아목시실린캡슐'),
            ],
          });
        }),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: FilledButton(
                onPressed: () => Navigator.push<bool>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => PrescriptionReview(
                      service: service,
                      source: PrescriptionImageSource.gallery,
                      now: () => now,
                    ),
                  ),
                ),
                child: const Text('처방전 스캔 열기'),
              ),
            ),
          ),
        ),
      );
      await _tap(tester, '처방전 스캔 열기');
      expect(find.text('2개 약을 찾았어요'), findsOneWidget);

      await tester.tap(find.text('복용량 및 일정').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '12');
      await tester.pumpAndSettle();

      await _tap(tester, '다시 찍기');
      await _tap(tester, '앨범에서 사진 선택');
      expect(find.text('새 사진으로 다시 읽을까요?'), findsOneWidget);
      await _tap(tester, '사진 바꾸기');

      expect(find.byType(ErrorNotice), findsOneWidget);
      expect(find.text('새 사진을 읽지 못했어요.'), findsOneWidget);
      expect(find.text('2개 약을 찾았어요'), findsNothing);

      await _tap(tester, '다시 촬영/선택');
      await _tap(tester, '카메라로 촬영');
      expect(find.text('새 사진으로 다시 읽을까요?'), findsNothing);
      expect(
        find.text('카메라 접근을 허용한 뒤 다시 촬영해 주세요. 앨범에서도 사진을 선택할 수 있어요.'),
        findsOneWidget,
      );
      expect(find.text('새 사진을 읽지 못했어요.'), findsNothing);
      expect(find.text('다시 시도'), findsNothing);

      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      final popped = await navigator.maybePop();
      await tester.pumpAndSettle();
      expect(popped, isTrue);
      expect(find.text('변경 사항을 버릴까요?'), findsNothing);
      expect(find.text('처방전 스캔 열기'), findsOneWidget);
    },
  );

  testWidgets(
    'retake picker permission error preserves existing items and shows inline error',
    (tester) async {
      var pickCalls = 0;
      final service = PrescriptionScanService(
        picker: _Picker((_) {
          if (++pickCalls == 1) return _path;
          throw PlatformException(code: 'camera_access_denied');
        }),
        gateway: _Ocr(
          () => [_line('타이레놀정500mg 1 3 3', .2), _line('아목시실린캡슐 1 3 3', .3)],
        ),
        api: _api((request) {
          if (request.method == 'GET') return _json({}, 404);
          expect(request.url.path, '/v1/drugs/match');
          return _json({
            'data': [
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
              _match('아목시실린캡슐'),
            ],
          });
        }),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: PrescriptionReview(
            service: service,
            source: PrescriptionImageSource.gallery,
            now: () => now,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('2개 약을 찾았어요'), findsOneWidget);

      await _tap(tester, '다시 찍기');
      await _tap(tester, '카메라로 촬영');
      expect(find.text('2개 약을 찾았어요'), findsOneWidget);
      expect(find.byType(ErrorNotice), findsNothing);
      expect(find.byType(InlineError), findsOneWidget);
      expect(
        find.text('카메라 접근을 허용한 뒤 다시 촬영해 주세요. 앨범에서도 사진을 선택할 수 있어요.'),
        findsOneWidget,
      );
    },
  );
}
