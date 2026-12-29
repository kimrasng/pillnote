import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:io';
import 'dart:ui' as ui;

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/cupertino.dart' show CupertinoPicker;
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
import 'package:pillnote/screen/features/pillsearch.dart';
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
    late final _ClipRecorder recorder;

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
      final catalogueDrugs = await _loadJson(
        tester,
        'test/showcase/fixtures/catalogue-drugs.json',
      );
      final catalogueDetails = await _loadJson(
        tester,
        'test/showcase/fixtures/catalogue-details.json',
      );
      Map<String, dynamic> drug(String itemSeq) =>
          (catalogueDrugs['data'] as List)
              .cast<Map<String, dynamic>>()
              .firstWhere((item) => item['itemSeq'] == itemSeq);
      Map<String, dynamic> localPill(
        String id,
        String itemSeq,
        String time,
        int stock,
      ) {
        final item = drug(itemSeq);
        return {
          'id': id,
          'ITEM_SEQ': itemSeq,
          'ITEM_NAME': item['name'],
          'ENTP_NAME': item['manufacturer'],
          'ITEM_IMAGE': item['imageUrl'],
          'times': [time],
          'dosage': 1,
          'unit': '정',
          'stock': stock,
          'trackStock': true,
        };
      }

      final morningName = drug('200610765')['name'] as String;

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
      await _preloadCatalogueImages(tester, catalogueDrugs);
      recorder = _ClipRecorder(
        tester,
        outputDir: shouldExport ? '$outputDir/clips' : null,
      );

      final reminderGateway = FakeDoseReminderGateway(
        tz.getLocation('Asia/Seoul'),
      )..granted = true;

      Future<void> resetLocalState({bool takenMorning = false}) async {
        final initialPills = [
          localPill('morning', '200610765', '08:00', 14),
          localPill('vitamin', '197000037', '13:00', 30),
          localPill('evening', '197400246', '20:00', 14),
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

      // 1. Today's doses, dose check, and box on the real app shell
      await resetLocalState();
      addTearDown(() => AppServices.instance.dispose());

      await tester.pumpWidget(_captureShell(const MyApp()));
      await tester.pumpAndSettle();
      final theme = Theme.of(tester.element(find.byType(NavigationBar)));
      expect(find.text(morningName), findsWidgets);

      await recorder.start('today-home');
      await recorder.hold(const Duration(milliseconds: 2400));
      await recorder.stop();

      await recorder.start('record-check');
      await recorder.hold(const Duration(milliseconds: 700));
      await recorder.tap(find.byKey(const ValueKey('dose-morning|08:00')));
      await recorder.hold(const Duration(milliseconds: 2600));
      expect(AppServices.instance.medications.getPills().first['stock'], 13);
      await recorder.stop();

      await recorder.start('box-list');
      await recorder.hold(const Duration(milliseconds: 500));
      await recorder.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('내 약 상자'),
        ),
      );
      await recorder.hold(const Duration(milliseconds: 1500));
      expect(find.text(morningName), findsOneWidget);
      await recorder.stop();

      await recorder.start('box-detail');
      await recorder.hold(const Duration(milliseconds: 400));
      await recorder.tap(find.text(morningName));
      await recorder.hold(const Duration(milliseconds: 1500));
      expect(find.text('13정 남았어요'), findsOneWidget);
      await recorder.hold(const Duration(milliseconds: 1300));
      await recorder.stop();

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
                  'status': 'matched',
                  'bestMatch': drug('200403089'),
                  'candidates': [drug('200403089')],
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
          final detailSeq = request.url.pathSegments.last;
          if (request.url.path.startsWith('/v1/drugs/') &&
              catalogueDetails.containsKey(detailSeq)) {
            return _jsonResponse(
              catalogueDetails[detailSeq] as Map<String, dynamic>,
            );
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

      await resetLocalState();
      await _pumpPage(tester, theme, const Pill());
      final pillNavigator = tester.state<NavigatorState>(
        find.byType(Navigator),
      );
      final scanEntry = find.text('처방전 · 약봉투로 한 번에 추가');

      await recorder.start('prescription-entry');
      await recorder.hold(const Duration(milliseconds: 600));
      await recorder.tap(
        find.text('약 추가'),
        instead: () => pillNavigator.push<void>(
          MaterialPageRoute(
            builder: (_) => Pillsearch(
              apiClient: prescriptionApi,
              ocrService: prescriptionService,
            ),
          ),
        ),
      );
      await recorder.hold(const Duration(milliseconds: 1800));
      expect(scanEntry, findsOneWidget);
      await recorder.stop();

      await recorder.start('prescription-review');
      await recorder.hold(const Duration(milliseconds: 300));
      await recorder.tap(scanEntry);
      await recorder.hold(const Duration(milliseconds: 1000));
      await recorder.tap(find.text('앨범에서 사진 선택'));
      await recorder.hold(const Duration(milliseconds: 2800));
      expect(find.text('3개 약을 찾았어요'), findsOneWidget);
      expect(find.text('3개 약 한 번에 등록'), findsOneWidget);
      await recorder.scrollDown(_verticalScrollable());
      await recorder.hold(const Duration(milliseconds: 900));
      await recorder.stop();

      await recorder.start('prescription-saved');
      await recorder.hold(const Duration(milliseconds: 300));
      await recorder.tap(find.text('3개 약 한 번에 등록'));
      await recorder.hold(const Duration(milliseconds: 1800));
      tester.element(find.byType(Pill)).markNeedsBuild();
      await recorder.hold(const Duration(milliseconds: 600));
      await recorder.scrollDown(_verticalScrollable());
      await recorder.hold(const Duration(milliseconds: 1200));
      final savedGroup = AppServices.instance.medications.getGroups().single;
      expect(savedGroup['pillIds'], hasLength(3));
      await recorder.stop();

      // 3. Search & add: one continuous, recorded walk-through of the real app
      await resetLocalState();
      await _pumpPage(tester, theme, const Pill());
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      await recorder.start('add-search');
      await recorder.hold(const Duration(milliseconds: 700));
      await recorder.tap(
        find.text('약 추가'),
        instead: () => navigator.push<void>(
          MaterialPageRoute(
            builder: (_) => Pillsearch(apiClient: prescriptionApi),
          ),
        ),
      );
      await recorder.hold(const Duration(milliseconds: 900));
      await recorder.tap(find.byType(TextField).first);
      await recorder.hold(const Duration(milliseconds: 400));
      const query = '타이레놀';
      for (var length = 1; length <= query.length; length++) {
        await tester.enterText(
          find.byType(TextField).first,
          query.substring(0, length),
        );
        await recorder.hold(const Duration(milliseconds: 170));
      }
      FocusManager.instance.primaryFocus?.unfocus();
      await recorder.hold(const Duration(milliseconds: 1800));
      expect(find.textContaining('타이레놀정500밀리그람'), findsOneWidget);
      await recorder.stop();

      await recorder.start('add-drug-info');
      await recorder.hold(const Duration(milliseconds: 500));
      await recorder.tap(find.textContaining('타이레놀정500밀리그람'));
      await recorder.hold(const Duration(milliseconds: 1700));
      expect(find.text('이 약 선택 · 일정 설정'), findsOneWidget);
      await recorder.hold(const Duration(milliseconds: 1500));
      await recorder.stop();

      await recorder.start('add-schedule');
      await recorder.hold(const Duration(milliseconds: 300));
      await recorder.tap(find.text('이 약 선택 · 일정 설정'));
      await recorder.hold(const Duration(milliseconds: 1200));
      await recorder.tap(find.text('시간 추가'));
      await recorder.hold(const Duration(milliseconds: 1000));
      await recorder.drag(
        find.byType(CupertinoPicker).at(1),
        const Offset(0, -52),
        const Duration(milliseconds: 600),
      );
      await recorder.hold(const Duration(milliseconds: 700));
      await recorder.tap(find.text('확인'));
      await recorder.hold(const Duration(milliseconds: 1000));
      await recorder.tap(find.text('등록하기'));
      await recorder.hold(const Duration(milliseconds: 1600));
      expect(find.text('등록 완료'), findsWidgets);
      await recorder.tap(find.text('완료'));
      await recorder.hold(const Duration(milliseconds: 700));
      expect(AppServices.instance.medications.getPills(), hasLength(4));
      tester.element(find.byType(Pill)).markNeedsBuild();
      await recorder.hold(const Duration(milliseconds: 500));
      await recorder.scrollDown(_verticalScrollable());
      expect(find.textContaining('타이레놀정500밀리그람'), findsOneWidget);
      await recorder.hold(const Duration(milliseconds: 1200));
      await recorder.stop();

      // 4. Dose reminders settings
      await _pumpPage(tester, theme, const DoseReminders());
      expect(find.text('내 복용 시간 알림'), findsOneWidget);
      await recorder.start('alarm-settings');
      await recorder.hold(const Duration(milliseconds: 2400));
      await recorder.stop();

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
      await recorder.start('guardian-linked');
      await recorder.hold(const Duration(milliseconds: 2400));
      await recorder.stop();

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
      await recorder.start('pharmacy-map');
      await recorder.hold(const Duration(milliseconds: 800));
      await recorder.tap(find.text('이 지역 약국 찾기'));
      await recorder.hold(const Duration(milliseconds: 2200));
      expect(find.text('센츄럴팜약국'), findsOneWidget);
      await recorder.stop();

      await recorder.start('pharmacy-detail');
      await recorder.hold(const Duration(milliseconds: 300));
      await tester.ensureVisible(find.text('센츄럴팜약국').last);
      await recorder.hold(const Duration(milliseconds: 300));
      await recorder.tap(find.text('센츄럴팜약국').last);
      await recorder.hold(const Duration(milliseconds: 1800));
      expect(find.text('02-393-5505'), findsOneWidget);
      await recorder.stop();

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
    expect(tester.takeException(), isNull);

    final expectedClips = {
      for (final feature in showcaseFeatures)
        for (final step in feature.steps)
          if (step.kind == ShowcaseStepKind.clip) step.id,
    };
    expect(recorder.durationsMs.keys.toSet(), equals(expectedClips));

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
        clipDurationsMs: recorder.durationsMs,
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
      ('CupertinoSystemText', 'fonts/Pretendard.ttf'),
      ('CupertinoSystemDisplay', 'fonts/Pretendard.ttf'),
      ('.SF Pro Text', 'fonts/Pretendard.ttf'),
      ('.SF Pro Display', 'fonts/Pretendard.ttf'),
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

Finder _verticalScrollable() => find
    .byWidgetPredicate(
      (widget) => widget is Scrollable && widget.axis == Axis.vertical,
    )
    .first;

Future<void> _pumpPage(
  WidgetTester tester,
  ThemeData theme,
  Widget page, {
  bool settle = true,
}) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
  await tester.pumpWidget(
    _captureShell(
      MaterialApp(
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

final _touch = ValueNotifier<_Touch?>(null);

class _Touch {
  const _Touch(this.position, this.down, this.age);

  final Offset position;
  final bool down;
  final int age;
}

class _TouchPainter extends CustomPainter {
  _TouchPainter() : super(repaint: _touch);

  static const _radius = 20.0;

  @override
  void paint(Canvas canvas, Size size) {
    final touch = _touch.value;
    if (touch == null) return;
    final double radius;
    final double opacity;
    if (touch.down) {
      final progress = Curves.easeOut.transform(math.min(touch.age / 8, 1));
      radius = _radius * (0.6 + 0.4 * progress);
      opacity = 1;
    } else {
      final progress = Curves.easeOut.transform(math.min(touch.age / 22, 1));
      radius = _radius + 16 * progress;
      opacity = 1 - progress;
    }
    canvas
      ..drawCircle(
        touch.position,
        radius,
        Paint()..color = Color.fromRGBO(0, 0, 0, 0.28 * opacity),
      )
      ..drawCircle(
        touch.position,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = Color.fromRGBO(255, 255, 255, 0.9 * opacity),
      );
  }

  @override
  bool shouldRepaint(_TouchPainter oldDelegate) => false;
}

Widget _captureShell(Widget child) => RepaintBoundary(
  key: _captureKey,
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: Stack(
      fit: StackFit.expand,
      children: [
        child,
        IgnorePointer(
          child: SizedBox.expand(child: CustomPaint(painter: _TouchPainter())),
        ),
      ],
    ),
  ),
);

class _ClipRecorder {
  _ClipRecorder(this.tester, {this.outputDir});

  static const frameInterval = Duration(microseconds: 16667);
  static const framesPerSecond = 60;
  static const pixelRatio = 2.0;
  static const _pressFrames = 8;
  static const _releaseFrames = 22;

  final WidgetTester tester;
  final String? outputDir;
  final Map<String, int> durationsMs = {};
  String? _clip;
  int _frames = 0;
  Process? _encoder;
  Uint8List? _lastFrame;
  Offset? _touchPosition;
  bool _touchDown = false;
  int _touchAge = 0;

  Future<void> start(String id) async {
    expect(_clip, isNull);
    for (final element in find.byType(ScaffoldMessenger).evaluate()) {
      ((element as StatefulElement).state as ScaffoldMessengerState)
          .removeCurrentSnackBar();
    }
    await tester.pumpAndSettle();
    _touchPosition = null;
    _touch.value = null;
    _clip = id;
    _frames = 0;
    _lastFrame = null;
    final dir = outputDir;
    if (dir == null) return;
    await tester.runAsync(() async {
      await Directory(dir).create(recursive: true);
      _encoder = await Process.start('ffmpeg', [
        '-y',
        '-loglevel',
        'error',
        '-f',
        'rawvideo',
        '-pix_fmt',
        'rgba',
        '-s',
        '${(showcaseViewportWidth * pixelRatio).round()}x'
            '${(showcaseViewportHeight * pixelRatio).round()}',
        '-framerate',
        '$framesPerSecond',
        '-i',
        '-',
        '-an',
        '-c:v',
        'libx264',
        '-preset',
        'medium',
        '-crf',
        '21',
        '-pix_fmt',
        'yuv420p',
        '-movflags',
        '+faststart',
        '$dir/$id.mp4',
      ]);
      unawaited(_encoder!.stderr.drain<void>());
    });
  }

  Future<void> stop() async {
    final id = _clip!;
    durationsMs[id] = (_frames * 1000 / framesPerSecond).round();
    _clip = null;
    final encoder = _encoder;
    if (encoder == null) return;
    _encoder = null;
    await tester.runAsync(() async {
      await encoder.stdin.close();
      expect(await encoder.exitCode, 0, reason: 'ffmpeg failed for $id');
      final poster = await Process.run('ffmpeg', [
        '-y',
        '-loglevel',
        'error',
        '-i',
        '$outputDir/$id.mp4',
        '-frames:v',
        '1',
        '-q:v',
        '3',
        '$outputDir/$id.jpg',
      ]);
      expect(poster.exitCode, 0, reason: 'poster failed for ${poster.stderr}');
    });
  }

  void _advanceTouch() {
    final position = _touchPosition;
    if (position == null) return;
    _touchAge++;
    if (!_touchDown && _touchAge > _releaseFrames) {
      _touchPosition = null;
      _touch.value = null;
      return;
    }
    _touch.value = _Touch(position, _touchDown, _touchAge);
  }

  Future<void> frame() async {
    _advanceTouch();
    final pending = tester.binding.hasScheduledFrame;
    await tester.pump(frameInterval);
    final encoder = _encoder;
    if (encoder != null) {
      final changed =
          pending || tester.binding.hasScheduledFrame || _lastFrame == null;
      if (changed) {
        final boundary =
            tester.renderObject(find.byKey(_captureKey))
                as RenderRepaintBoundary;
        _lastFrame = await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: pixelRatio);
          final data = await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          image.dispose();
          return data!.buffer.asUint8List();
        });
      }
      await tester.runAsync(() async {
        encoder.stdin.add(_lastFrame!);
        await encoder.stdin.flush();
      });
    }
    _frames++;
  }

  Future<void> hold(Duration duration) async {
    final count = (duration.inMicroseconds / frameInterval.inMicroseconds)
        .round();
    for (var i = 0; i < count; i++) {
      await frame();
    }
  }

  Future<void> tap(Finder finder, {VoidCallback? instead}) async {
    final position = tester.getCenter(finder);
    _touchPosition = position;
    _touchDown = true;
    _touchAge = 0;
    final gesture = instead == null
        ? await tester.startGesture(position)
        : null;
    for (var i = 0; i < _pressFrames; i++) {
      await frame();
    }
    _touchDown = false;
    _touchAge = 0;
    if (gesture != null) {
      await gesture.up();
    } else {
      instead!();
    }
  }

  Future<void> scrollDown(Finder finder, {double maxDistance = 360}) async {
    final position = tester.state<ScrollableState>(finder).position;
    final remaining = position.maxScrollExtent - position.pixels;
    if (remaining < 24) return;
    final distance = math.min(remaining, maxDistance);
    await drag(
      finder,
      Offset(0, -distance),
      Duration(milliseconds: (450 + distance * 1.4).round()),
    );
    await hold(const Duration(milliseconds: 700));
  }

  Future<void> drag(Finder finder, Offset offset, Duration duration) async {
    final start = tester.getCenter(finder);
    final gesture = await tester.startGesture(start);
    _touchPosition = start;
    _touchDown = true;
    _touchAge = 0;
    for (var i = 0; i < 4; i++) {
      await frame();
    }
    final count = (duration.inMicroseconds / frameInterval.inMicroseconds)
        .round();
    final step = offset / count.toDouble();
    var current = start;
    for (var i = 0; i < count; i++) {
      current += step;
      _touchPosition = current;
      await gesture.moveBy(step);
      await frame();
    }
    _touchDown = false;
    _touchAge = 0;
    await gesture.up();
  }
}
