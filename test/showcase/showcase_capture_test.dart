import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:pillnote/app/app_services.dart';
import 'package:pillnote/domain/prescription_parser.dart';
import 'package:pillnote/main.dart';
import 'package:pillnote/screen/features/pillinfo.dart';
import 'package:pillnote/screen/features/pillsearch.dart';
import 'package:pillnote/screen/management/medication_form.dart';
import 'package:pillnote/screen/management/pill_groups.dart';
import 'package:pillnote/screen/management/pilmanagement.dart';
import 'package:pillnote/screen/pages/distanc.dart';
import 'package:pillnote/screen/pages/pill.dart';
import 'package:pillnote/screen/pages/submenu/dose_reminders.dart';
import 'package:pillnote/screen/pages/submenu/pushalarm.dart';
import 'package:pillnote/services/api/public_api_cache.dart';
import 'package:pillnote/services/api_client.dart';
import 'package:pillnote/services/prescription_ocr_service.dart';
import 'package:pillnote/services/push_notification_service.dart';
import 'package:pillnote/services/session_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../helpers/fake_dose_reminder_gateway.dart';
import 'showcase_spec.dart';

const _captureKey = ValueKey('pillnote-showcase-capture');
const _seoulStation = LatLng(37.5547, 126.9707);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tz_data.initializeTimeZones();

  testWidgets('render and export all PillNote website showcase screens', (
    tester,
  ) async {
    final outputDir = Platform.environment['SHOWCASE_OUT_DIR']?.trim() ?? '';
    final shouldExport = outputDir.isNotEmpty;
    final captured = <String>{};

    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    tester.view.physicalSize = const Size(
      showcaseViewportWidth * 1.0,
      showcaseViewportHeight * 1.0,
    );
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 54, bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(top: 54, bottom: 34);
    addTearDown(() {
      debugDefaultTargetPlatformOverride = null;
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.view.resetPadding();
      tester.view.resetViewPadding();
    });
    try {
      await _loadShowcaseFonts(tester);

      final tylenolSearch = await _loadJson(
        tester,
        'test/showcase/fixtures/tylenol-search.json',
      );
      final tylenolDetail = await _loadJson(
        tester,
        'test/showcase/fixtures/tylenol-detail.json',
      );
      final pharmacyData = await _loadJson(
        tester,
        'test/showcase/fixtures/seoul-station-pharmacies.json',
      );
      final prescriptionLines = await _loadOcrLines(
        tester,
        'test/fixtures/pharmacy_bag_2.json',
      );
      final mapTileImages = await _loadDecodedMapTiles(
        tester,
        'test/showcase/fixtures/map-tiles',
      );
      addTearDown(() {
        for (final image in mapTileImages.values) {
          image.dispose();
        }
      });
      await _preloadCatalogueImages(tester, tylenolSearch);

      final reminderGateway = FakeDoseReminderGateway(
        tz.getLocation('Asia/Seoul'),
      )..granted = true;

      Future<void> resetLocalState({bool takenMorning = false}) async {
        final initialPills = [
          {
            'id': 'morning',
            'ITEM_NAME': '아침 처방약',
            'times': ['08:00'],
            'dosage': 1,
            'unit': '정',
            'stock': 14,
            'trackStock': true,
          },
          {
            'id': 'vitamin-d',
            'ITEM_NAME': '비타민 D',
            'times': ['13:00'],
            'dosage': 1,
            'unit': '정',
            'stock': 30,
            'trackStock': true,
          },
          {
            'id': 'evening',
            'ITEM_NAME': '저녁 처방약',
            'times': ['20:00'],
            'dosage': 1,
            'unit': '정',
            'stock': 14,
            'trackStock': true,
          },
        ];
        SharedPreferences.setMockInitialValues({
          'onboarding_completed': true,
          'startup_permissions_requested': true,
          'user_pills': jsonEncode(initialPills),
        });
        await AppServices.initialize(reminderGateway: reminderGateway);
        await AppServices.instance.reminders.refresh();
        if (takenMorning) {
          await AppServices.instance.intakes.recordIntake('morning', '08:00');
        }
      }

      Future<void> captureScreen(String id, {bool settle = true}) async {
        for (final element in find.byType(ScaffoldMessenger).evaluate()) {
          ((element as StatefulElement).state as ScaffoldMessengerState)
              .removeCurrentSnackBar();
        }
        if (settle) {
          await tester.pumpAndSettle();
        } else {
          await tester.pump(const Duration(milliseconds: 250));
        }
        captured.add(id);
        if (!shouldExport) return;
        final boundary =
            tester.renderObject(find.byKey(_captureKey))
                as RenderRepaintBoundary;
        final bytes = await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2.0);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          return data!.buffer.asUint8List();
        });
        final file = File('$outputDir/screens/$id.png');
        await tester.runAsync(() async {
          await file.parent.create(recursive: true);
          await file.writeAsBytes(bytes!);
        });
      }

      // 1. Today's doses + Record before/after + Box list/detail
      await resetLocalState();
      addTearDown(() => AppServices.instance.dispose());

      await tester.pumpWidget(
        const RepaintBoundary(key: _captureKey, child: MyApp()),
      );
      await tester.pumpAndSettle();
      final theme = Theme.of(tester.element(find.byType(NavigationBar)));

      expect(find.text('아침 처방약'), findsWidgets);
      await captureScreen('today-home');
      await captureScreen('record-before');

      await tester.tap(find.byKey(const ValueKey('dose-morning|08:00')));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
      expect(AppServices.instance.medications.getPills().first['stock'], 13);
      await captureScreen('record-after');

      await _tapNavigationTab(tester, '내 약 상자');
      expect(find.text('아침 처방약'), findsOneWidget);
      await captureScreen('box-list');

      await _pumpPage(tester, theme, const Pilmanagement(pillId: 'morning'));
      expect(find.text('13정 남았어요'), findsOneWidget);
      await captureScreen('box-detail');

      // 2. Prescription scan (entry -> review -> saved prescription group)
      final tylenolEr =
          (tylenolSearch['data'] as List).first as Map<String, dynamic>;
      final prescriptionApi = ApiClient(
        baseUrl: 'https://showcase.invalid',
        sessionStore: SessionStore.inMemory(),
        cache: PublicApiCache.inMemory(),
        client: MockClient((request) async {
          if (request.url.path == '/v1/drugs/match') {
            return _jsonResponse({
              'data': [
                {
                  'normalizedName': '룩펠정',
                  'status': 'not_found',
                  'candidates': [],
                },
                {
                  'normalizedName': '미오페닐정',
                  'status': 'not_found',
                  'candidates': [],
                },
                {
                  'normalizedName': '타이레놀8시간이알',
                  'status': 'matched',
                  'bestMatch': tylenolEr,
                  'candidates': [tylenolEr],
                },
              ],
            });
          }
          if (request.url.path == '/v1/drugs/202106092') {
            return _jsonResponse(tylenolDetail);
          }
          if (request.url.path == '/v1/drugs/search') {
            return _jsonResponse(tylenolSearch);
          }
          return _jsonResponse({'error': 'not found'}, status: 404);
        }),
      );
      final prescriptionService = PrescriptionScanService(
        api: prescriptionApi,
        picker: _ShowcaseImagePicker(),
        gateway: _ShowcaseOcrGateway(prescriptionLines),
      );

      await _pumpPage(tester, theme, const Pill());
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .push<void>(
            MaterialPageRoute(
              builder: (_) => Pillsearch(
                apiClient: prescriptionApi,
                ocrService: prescriptionService,
              ),
            ),
          );
      await tester.pumpAndSettle();
      final scanEntry = find.text('처방전 · 약봉투로 한 번에 추가');
      expect(scanEntry, findsOneWidget);
      await captureScreen('prescription-entry');

      await tester.tap(scanEntry);
      await tester.pumpAndSettle();
      await tester.tap(find.text('앨범에서 사진 선택'));
      await tester.pumpAndSettle();
      expect(find.text('3개 약을 찾았어요'), findsOneWidget);
      expect(find.text('3개 약 한 번에 등록'), findsOneWidget);
      await captureScreen('prescription-review');

      await tester.tap(find.text('3개 약 한 번에 등록'));
      await tester.pumpAndSettle();

      final savedGroup = AppServices.instance.medications.getGroups().single;
      expect(savedGroup['pillIds'], hasLength(3));
      await _pumpPage(tester, theme, const PillGroups());
      expect(find.text(savedGroup['name'] as String), findsOneWidget);
      await captureScreen('prescription-saved');

      // 3. Search & add (search results -> drug detail -> schedule form)
      await resetLocalState();
      await _pumpPage(tester, theme, Pillsearch(apiClient: prescriptionApi));
      await tester.enterText(find.byType(TextField).first, '타이레놀');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.textContaining('타이레놀정500밀리그람'), findsOneWidget);
      await captureScreen('add-search');

      await _pumpPage(
        tester,
        theme,
        Pillinfo(
          pillSEQ: '202106092',
          isLocal: false,
          canSelect: true,
          apiClient: prescriptionApi,
        ),
      );
      expect(find.textContaining('타이레놀정500밀리그람'), findsWidgets);
      await captureScreen('add-drug-info');

      await _pumpPage(
        tester,
        theme,
        MedicationForm(
          startWithSchedule: true,
          pill: const {
            'ITEM_SEQ': '202106092',
            'ITEM_NAME': '타이레놀정500밀리그람(아세트아미노펜)',
            'ENTP_NAME': '켄뷰코리아판매유한회사',
            'times': ['08:00', '20:00'],
            'dosage': 1,
            'unit': '정',
            'stock': 14,
            'trackStock': true,
          },
        ),
        settle: false,
      );
      expect(find.text('등록하기'), findsOneWidget);
      await captureScreen('add-schedule', settle: false);

      // 4. Dose reminders settings
      await _pumpPage(tester, theme, const DoseReminders());
      expect(find.text('내 복용 시간 알림'), findsOneWidget);
      await captureScreen('alarm-settings');

      // 5. Caregiver link (real Pushalarm widget with isolated mocks)
      final ownerSession = SessionStore.inMemory();
      await ownerSession.save(
        const UserSession(
          userId: 'showcase-owner',
          email: 'user@example.com',
          accessToken: 'showcase-token',
          refreshToken: 'showcase-refresh',
          accessTokenExpiresIn: 3600,
          refreshTokenExpiresIn: 86400,
        ),
      );
      final guardianApi = ApiClient(
        baseUrl: 'https://showcase.invalid',
        sessionStore: ownerSession,
        client: MockClient((request) async {
          if (request.url.path == '/v1/guardians') {
            return _jsonResponse({
              'data': [
                {
                  'id': 'guardian-1',
                  'name': '김보호',
                  'email': 'guardian@example.com',
                  'status': 'accepted',
                  'enabled': true,
                },
              ],
            });
          }
          if (request.url.path == '/v1/guardian-invitations') {
            return _jsonResponse({'data': []});
          }
          return _jsonResponse({'data': {}});
        }),
      );
      final guardianPush = PushNotificationService(
        messaging: _ShowcasePushGateway(),
        api: guardianApi,
        sessions: ownerSession,
        deviceId: () => 'showcase-device',
        configured: true,
      )..isRegistered = true;
      addTearDown(guardianPush.dispose);

      await _pumpPage(
        tester,
        theme,
        Pushalarm(
          apiClient: guardianApi,
          sessionStore: ownerSession,
          notifications: guardianPush,
        ),
      );
      expect(find.textContaining('연결됨'), findsOneWidget);
      await captureScreen('guardian-linked');

      // 6. Nearby pharmacies (real Distanc widget with offline Seoul Station tiles)
      final pharmacyApi = ApiClient(
        baseUrl: 'https://showcase.invalid',
        sessionStore: SessionStore.inMemory(),
        cache: PublicApiCache.inMemory(),
        client: MockClient((request) async {
          expect(request.url.path, '/v1/pharmacies/search');
          return _jsonResponse(pharmacyData);
        }),
      );
      await _pumpPage(
        tester,
        theme,
        Distanc(
          apiClient: pharmacyApi,
          initialCenter: _seoulStation,
          tileProvider: _FixtureTileProvider(mapTileImages),
        ),
      );
      await tester.tap(find.text('이 지역 약국 찾기'));
      await tester.pumpAndSettle();
      expect(find.text('센츄럴팜약국'), findsOneWidget);
      await captureScreen('pharmacy-map');

      await tester.ensureVisible(find.text('센츄럴팜약국').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('센츄럴팜약국').last);
      await tester.pumpAndSettle();
      expect(find.text('02-393-5505'), findsOneWidget);
      await captureScreen('pharmacy-detail');

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
    expect(tester.takeException(), isNull);

    final expectedImages = {
      for (final feature in showcaseFeatures)
        for (final step in feature.steps)
          if (step.kind == ShowcaseStepKind.image) step.id,
    };
    expect(captured, equals(expectedImages));

    if (shouldExport) {
      final appVersion =
          Platform.environment['SHOWCASE_APP_VERSION']?.trim() ??
          _readPubspecVersion();
      final sourceCommit =
          Platform.environment['SHOWCASE_SOURCE_COMMIT']?.trim() ?? 'local';
      final imageExt =
          Platform.environment['SHOWCASE_IMAGE_EXT']?.trim() ?? 'png';
      final manifest = buildShowcaseManifest(
        appVersion: appVersion.isEmpty ? _readPubspecVersion() : appVersion,
        sourceCommit: sourceCommit.isEmpty ? 'local' : sourceCommit,
        generatedAt: DateTime.now().toUtc(),
        imageExt: imageExt.isEmpty ? 'png' : imageExt,
      );
      await tester.runAsync(() async {
        final file = File('$outputDir/showcase.json');
        await file.parent.create(recursive: true);
        await file.writeAsString(
          '${const JsonEncoder.withIndent('  ').convert(manifest)}\n',
        );
      });
    }
  });
}

Future<void> _loadShowcaseFonts(WidgetTester tester) async {
  await tester.runAsync(() async {
    for (final entry in const [
      ('Pretendard', 'fonts/Pretendard.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
      (
        'packages/cupertino_icons/CupertinoIcons',
        'packages/cupertino_icons/assets/CupertinoIcons.ttf',
      ),
    ]) {
      final data = await rootBundle.load(entry.$2);
      await ui.loadFontFromList(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        fontFamily: entry.$1,
      );
    }
  });
}

Future<Map<String, dynamic>> _loadJson(WidgetTester tester, String path) async {
  final raw = await tester.runAsync(() => File(path).readAsString());
  return jsonDecode(raw!) as Map<String, dynamic>;
}

Future<List<OcrTextLine>> _loadOcrLines(
  WidgetTester tester,
  String path,
) async {
  final raw = await tester.runAsync(() => File(path).readAsString());
  final list = jsonDecode(raw!) as List;
  return [
    for (final line in list)
      OcrTextLine(
        text: line['text'] as String,
        left: (line['left'] as num).toDouble(),
        top: (line['top'] as num).toDouble(),
        right: (line['right'] as num).toDouble(),
        bottom: (line['bottom'] as num).toDouble(),
      ),
  ];
}

Future<Map<String, ui.Image>> _loadDecodedMapTiles(
  WidgetTester tester,
  String directoryPath,
) async {
  final result = <String, ui.Image>{};
  await tester.runAsync(() async {
    final dir = Directory(directoryPath);
    if (!dir.existsSync()) return;
    for (final entity in dir.listSync()) {
      if (entity is! File || !entity.path.endsWith('.png')) continue;
      final key = entity.uri.pathSegments.last.replaceAll('.png', '');
      final bytes = await entity.readAsBytes();
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      codec.dispose();
      result[key] = frame.image;
    }
  });
  return result;
}

Future<void> _preloadCatalogueImages(
  WidgetTester tester,
  Map<String, dynamic> searchJson,
) async {
  for (final item in searchJson['data'] as List) {
    final map = item as Map<String, dynamic>;
    final itemSeq = map['itemSeq'] as String;
    final imageUrl = map['imageUrl'] as String?;
    if (imageUrl == null) continue;
    final path = 'test/showcase/fixtures/catalogue-images/$itemSeq.png';
    final bytes = await tester.runAsync(() async {
      final file = File(path);
      return file.existsSync() ? file.readAsBytes() : null;
    });
    if (bytes == null) continue;
    final codec = await tester.runAsync(() => ui.instantiateImageCodec(bytes));
    final frame = await tester.runAsync(() => codec!.getNextFrame());
    final key = NetworkImage(imageUrl);
    PaintingBinding.instance.imageCache.putIfAbsent(
      key,
      () => OneFrameImageStreamCompleter(
        Future.value(ImageInfo(image: frame!.image)),
      ),
    );
    codec!.dispose();
  }
  await tester.pump();
}

Future<void> _tapNavigationTab(WidgetTester tester, String label) async {
  await tester.tap(
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label)),
  );
  await tester.pumpAndSettle();
}

Future<void> _pumpPage(
  WidgetTester tester,
  ThemeData theme,
  Widget page, {
  bool settle = true,
}) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
  await tester.pumpWidget(
    RepaintBoundary(
      key: _captureKey,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        locale: const Locale('ko', 'KR'),
        supportedLocales: const [Locale('ko', 'KR')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: page,
      ),
    ),
  );
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
  }
}

http.Response _jsonResponse(Map<String, dynamic> body, {int status = 200}) =>
    http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );

String _readPubspecVersion() {
  final content = File('pubspec.yaml').readAsStringSync();
  final match = RegExp(
    r'^version:\s*([^\s+]+)',
    multiLine: true,
  ).firstMatch(content);
  return match?.group(1) ?? '1.0.0';
}

class _ShowcaseImagePicker implements PrescriptionImagePicker {
  @override
  Future<String?> pickImage(PrescriptionImageSource source) async =>
      '/showcase/prescription-bag.jpg';
}

class _ShowcaseOcrGateway implements PrescriptionOcrGateway {
  const _ShowcaseOcrGateway(this._lines);
  final List<OcrTextLine> _lines;

  @override
  Future<List<OcrTextLine>> recognizeText(String imagePath) async => _lines;
}

class _ShowcasePushGateway implements PushMessagingGateway {
  @override
  bool get isIos => false;
  @override
  String? get platform => 'android';
  @override
  Future<void> initialize() async {}
  @override
  Stream<String> get tokenRefresh => const Stream.empty();
  @override
  Stream<RemoteMessage> get messages => const Stream.empty();
  @override
  Future<AuthorizationStatus> permission({bool request = false}) async =>
      AuthorizationStatus.authorized;
  @override
  Future<String?> token() async => 'showcase-token';
  @override
  Future<String?> apnsToken() async => null;
}

class _FixtureTileProvider extends TileProvider {
  _FixtureTileProvider(this._tiles);
  final Map<String, ui.Image> _tiles;

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    final key = '${coordinates.z}_${coordinates.x}_${coordinates.y}';
    final image = _tiles[key];
    if (image != null) return _DecodedTileImage(key, image);
    return MemoryImage(TileProvider.transparentImage);
  }
}

class _DecodedTileImage extends ImageProvider<_DecodedTileImage> {
  const _DecodedTileImage(this.key, this.image);

  final String key;
  final ui.Image image;

  @override
  Future<_DecodedTileImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<_DecodedTileImage>(this);

  @override
  ImageStreamCompleter loadImage(
    _DecodedTileImage key,
    ImageDecoderCallback decode,
  ) => OneFrameImageStreamCompleter(
    SynchronousFuture<ImageInfo>(ImageInfo(image: image.clone())),
  );

  @override
  bool operator ==(Object other) =>
      other is _DecodedTileImage && other.key == key;

  @override
  int get hashCode => key.hashCode;
}
