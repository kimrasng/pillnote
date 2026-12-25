// Single source of truth for PillNote website showcase metadata.
// Adding, removing, or reordering a feature here updates pillnoteweb on sync.

class LocalizedText {
  const LocalizedText({required this.ko, required this.en});

  final String ko;
  final String en;

  Map<String, String> toJson() => {'ko': ko, 'en': en};
}

class FeatureCopy {
  const FeatureCopy({
    required this.label,
    required this.title,
    required this.description,
    required this.detail,
  });

  final String label;
  final String title;
  final String description;
  final String detail;

  Map<String, String> toJson() => {
    'label': label,
    'title': title,
    'description': description,
    'detail': detail,
  };
}

class ShowcaseAttribution {
  const ShowcaseAttribution({required this.label, required this.url});

  final String label;
  final String url;

  Map<String, String> toJson() => {'label': label, 'url': url};
}

enum ShowcaseStepKind { image, notification, clip }

class ShowcaseStepSpec {
  const ShowcaseStepSpec.image({
    required this.id,
    required this.caption,
    this.durationMs = 3800,
  }) : kind = ShowcaseStepKind.image,
       notificationVariant = null;

  const ShowcaseStepSpec.clip({required this.id, required this.caption})
    : kind = ShowcaseStepKind.clip,
      notificationVariant = null,
      durationMs = 0;

  const ShowcaseStepSpec.notification({
    required this.id,
    required this.notificationVariant,
    required this.caption,
    this.durationMs = 4200,
  }) : kind = ShowcaseStepKind.notification;

  final String id;
  final ShowcaseStepKind kind;
  final String? notificationVariant;
  final LocalizedText caption;
  final int durationMs;

  Map<String, dynamic> toJson({
    String imageExt = 'png',
    Map<String, int> clipDurationsMs = const {},
  }) => {
    'id': id,
    'kind': kind.name,
    if (kind == ShowcaseStepKind.image)
      'src': '/showcase/screens/$id.$imageExt',
    if (kind == ShowcaseStepKind.clip) ...{
      'src': '/showcase/clips/$id.mp4',
      'poster': '/showcase/clips/$id.jpg',
    },
    if (notificationVariant != null) 'variant': notificationVariant,
    'durationMs': kind == ShowcaseStepKind.clip
        ? (clipDurationsMs[id] ?? 0) + 1200
        : durationMs,
    'caption': caption.toJson(),
  };
}

class ShowcaseFeatureSpec {
  const ShowcaseFeatureSpec({
    required this.id,
    required this.ko,
    required this.en,
    required this.steps,
    this.statusTime = '9:41',
    this.badge,
    this.attribution,
  });

  final String id;
  final FeatureCopy ko;
  final FeatureCopy en;
  final List<ShowcaseStepSpec> steps;
  final String statusTime;
  final LocalizedText? badge;
  final ShowcaseAttribution? attribution;

  Map<String, dynamic> toJson({
    String imageExt = 'png',
    Map<String, int> clipDurationsMs = const {},
  }) => {
    'id': id,
    'statusTime': statusTime,
    if (badge != null) 'badge': badge!.toJson(),
    if (attribution != null) 'attribution': attribution!.toJson(),
    'copy': {'ko': ko.toJson(), 'en': en.toJson()},
    'steps': [
      for (final step in steps)
        step.toJson(imageExt: imageExt, clipDurationsMs: clipDurationsMs),
    ],
  };
}

const showcaseViewportWidth = 390;
const showcaseViewportHeight = 844;

const showcaseFeatures = <ShowcaseFeatureSpec>[
  ShowcaseFeatureSpec(
    id: 'today',
    ko: FeatureCopy(
      label: '오늘의 복용',
      title: '오늘 먹을 약을,\n시간순으로.',
      description:
          '지금 챙겨야 할 약과 복용 시간을 확인해 보세요. 날짜 다이얼을 넘기며 하루의 일정을 시간순으로 살펴볼 수 있어요.',
      detail: '아침부터 저녁까지, 오늘의 복용을 한눈에.',
    ),
    en: FeatureCopy(
      label: "Today's doses",
      title: 'Your day,\none dose at a time.',
      description:
          "Check which medication is due and when to take it. Today's schedule is listed in time order with a scrollable date dial.",
      detail: "Today's doses, from morning to evening.",
    ),
    steps: [
      ShowcaseStepSpec.clip(
        id: 'today-home',
        caption: LocalizedText(ko: '오늘의 복용 일정', en: "Today's schedule"),
      ),
    ],
  ),
  ShowcaseFeatureSpec(
    id: 'prescription',
    badge: LocalizedText(ko: 'NEW', en: 'NEW'),
    ko: FeatureCopy(
      label: '처방전 스캔',
      title: '처방전·약봉투를 찍으면,\n약과 일정을 한 번에.',
      description:
          '처방전이나 약봉투 사진에서 약 이름, 복용 횟수, 투약 일수를 자동으로 읽어와요. 식약처 의약품 정보와 매칭한 뒤 여러 약을 한 번에 등록할 수 있어요.',
      detail: '기기 내 OCR과 의약품 매칭으로 빠르고 간편하게 등록해요.',
    ),
    en: FeatureCopy(
      label: 'Prescription scan',
      title: 'Scan a prescription.\nRegister everything at once.',
      description:
          'Take or choose a photo of a Korean prescription or pharmacy bag to extract drug names, dosing counts, and duration. Review matched drug details and register them together.',
      detail: 'On-device OCR plus drug matching for fast multi-drug setup.',
    ),
    steps: [
      ShowcaseStepSpec.clip(
        id: 'prescription-entry',
        caption: LocalizedText(
          ko: '약 추가에서 처방전·약봉투 스캔',
          en: 'Start prescription scan from Add medication',
        ),
      ),
      ShowcaseStepSpec.clip(
        id: 'prescription-review',
        caption: LocalizedText(
          ko: '인식된 약과 복용 일정 검토',
          en: 'Review recognized drugs and schedules',
        ),
      ),
      ShowcaseStepSpec.clip(
        id: 'prescription-saved',
        caption: LocalizedText(
          ko: '처방약 그룹으로 한 번에 등록 완료',
          en: 'Saved together as a prescription group',
        ),
      ),
    ],
  ),
  ShowcaseFeatureSpec(
    id: 'add',
    ko: FeatureCopy(
      label: '약 검색·등록',
      title: '약을 찾고,\n시간을 정하면 끝.',
      description:
          '약 이름으로 검색해 의약품 정보를 확인하고 내 약을 등록해 보세요. 복용 시간과 기간을 정해 두면 매일의 일정에 반영돼요.',
      detail: '실제 의약품 검색 결과와 상세 정보에서 내 약을 선택해요.',
    ),
    en: FeatureCopy(
      label: 'Search & add',
      title: 'Find your medication.\nSet your schedule.',
      description:
          'Search by medication name, inspect official drug details, and add it to your schedule with dose times and duration.',
      detail: 'Choose your medication from real catalogue results.',
    ),
    steps: [
      ShowcaseStepSpec.clip(
        id: 'add-search',
        caption: LocalizedText(ko: '의약품 이름으로 검색', en: 'Search by drug name'),
      ),
      ShowcaseStepSpec.clip(
        id: 'add-drug-info',
        caption: LocalizedText(
          ko: '효능·복용법·주의사항 확인',
          en: 'Check drug details and guidance',
        ),
      ),
      ShowcaseStepSpec.clip(
        id: 'add-schedule',
        caption: LocalizedText(
          ko: '복용 시간·기간 설정',
          en: 'Set dose times and duration',
        ),
      ),
    ],
  ),
  ShowcaseFeatureSpec(
    id: 'record',
    ko: FeatureCopy(
      label: '복용 기록',
      title: '먹은 약은,\n체크 한 번으로.',
      description:
          '약을 먹었다면 체크해 주세요. 어떤 약을 언제 먹었는지 기록을 다시 확인하고, 남은 수량도 함께 반영돼요.',
      detail: '체크한 약은 오늘의 복용 기록으로 바로 저장돼요.',
    ),
    en: FeatureCopy(
      label: 'Dose tracking',
      title: 'Taken it?\nOne tap records it.',
      description:
          'Check off each dose after taking it. Your daily history and remaining supply update immediately.',
      detail: 'A simple check keeps your dose history up to date.',
    ),
    steps: [
      ShowcaseStepSpec.clip(
        id: 'record-before',
        caption: LocalizedText(
          ko: '복용 전 오늘의 일정',
          en: 'Scheduled dose before taking',
        ),
      ),
      ShowcaseStepSpec.clip(
        id: 'record-after',
        caption: LocalizedText(
          ko: '체크 한 번으로 복용 완료',
          en: 'Recorded with a single tap',
        ),
      ),
    ],
  ),
  ShowcaseFeatureSpec(
    id: 'box',
    ko: FeatureCopy(
      label: '내 약 상자',
      title: '남은 수량까지,\n함께 관리해요.',
      description:
          '등록한 약과 처방 묶음을 한곳에서 관리해 보세요. 복용 시간과 남은 수량을 확인하고 필요할 때 수정할 수 있어요.',
      detail: '복용 기록과 함께 줄어드는 남은 수량.',
    ),
    en: FeatureCopy(
      label: 'Your medications',
      title: "Keep track of\nwhat's left.",
      description:
          'Keep registered medications and prescription groups together. Review dose times and remaining supply whenever you need.',
      detail: 'Your remaining supply updates with each dose.',
    ),
    steps: [
      ShowcaseStepSpec.clip(
        id: 'box-list',
        caption: LocalizedText(
          ko: '등록된 약과 남은 수량',
          en: 'Registered medications and supply',
        ),
      ),
      ShowcaseStepSpec.clip(
        id: 'box-detail',
        caption: LocalizedText(
          ko: '내 약 상세·수량 관리',
          en: 'Medication detail and supply',
        ),
      ),
    ],
  ),
  ShowcaseFeatureSpec(
    id: 'alarm',
    statusTime: '7:45',
    ko: FeatureCopy(
      label: '복용 시간 알림',
      title: '약 먹을 시간,\n휴대폰이 알려줘요.',
      description:
          '약 먹을 시간이 되면 휴대폰으로 알려드려요. 앱의 복용 시간 알림 설정과 기기 알림 권한을 확인해 두면 일정에 맞춰 알림을 받을 수 있어요.',
      detail: '알림 권한과 기기 설정이 필요한 복용 시간 알림.',
    ),
    en: FeatureCopy(
      label: 'Dose reminders',
      title: 'Time for your dose.\nRight on your phone.',
      description:
          "Your phone reminds you when a dose is due. Check the app's reminder settings and your device notification permissions.",
      detail:
          'Dose reminders require notification permission and device settings.',
    ),
    steps: [
      ShowcaseStepSpec.notification(
        id: 'alarm-notification',
        notificationVariant: 'dose',
        caption: LocalizedText(
          ko: '잠금 화면 복용 알림 예시',
          en: 'Lock-screen dose reminder example',
        ),
        durationMs: 4000,
      ),
      ShowcaseStepSpec.clip(
        id: 'alarm-settings',
        caption: LocalizedText(
          ko: '앱 내 복용 시간 알림 설정',
          en: 'In-app dose reminder settings',
        ),
      ),
    ],
  ),
  ShowcaseFeatureSpec(
    id: 'guardian',
    statusTime: '8:30',
    ko: FeatureCopy(
      label: '보호자 연결',
      title: '기록을 놓친 날엔,\n함께 확인해요.',
      description:
          '보호자와 복약 상태를 함께 확인할 수 있어요. 양쪽에서 로그인하고 초대를 수락한 뒤, 기기 등록·알림·동기화를 설정해 주세요.',
      detail: '로그인·초대 수락·기기 등록·알림 설정 후 확인 알림.',
    ),
    en: FeatureCopy(
      label: 'Caregiver connection',
      title: 'A missed record.\nA shared check-in.',
      description:
          'Connect with a caregiver for medication check-ins. Both people sign in, accept the invitation, and enable device notifications and sync.',
      detail:
          'Check-in alerts require sign-in, accepted invitation, and notifications.',
    ),
    steps: [
      ShowcaseStepSpec.clip(
        id: 'guardian-linked',
        caption: LocalizedText(
          ko: '연결된 보호자 관리',
          en: 'Manage connected caregiver',
        ),
      ),
      ShowcaseStepSpec.notification(
        id: 'guardian-notification',
        notificationVariant: 'guardian',
        caption: LocalizedText(
          ko: '보호자 확인 알림 예시',
          en: 'Caregiver check-in notification example',
        ),
        durationMs: 4000,
      ),
    ],
  ),
  ShowcaseFeatureSpec(
    id: 'pharmacy',
    attribution: ShowcaseAttribution(
      label: '© OpenStreetMap contributors',
      url: 'https://www.openstreetmap.org/copyright',
    ),
    ko: FeatureCopy(
      label: '주변 약국',
      title: '가까운 약국도,\nPillNote에서.',
      description:
          '약국이 필요할 때 지도를 열어 보세요. 현재 위치나 직접 고른 지역에서 약국의 위치와 연락처를 확인하고 바로 전화하거나 지도로 열 수 있어요.',
      detail: '서울역 주변 약국 15곳의 위치와 연락처.',
    ),
    en: FeatureCopy(
      label: 'Nearby pharmacies',
      title: 'A pharmacy nearby.\nRight in PillNote.',
      description:
          'Open the map when you need a pharmacy. Use your current location or explore an area to view locations, call, or open directions.',
      detail: 'Locations and contacts for 15 pharmacies near Seoul Station.',
    ),
    steps: [
      ShowcaseStepSpec.clip(
        id: 'pharmacy-map',
        caption: LocalizedText(
          ko: '지도에서 주변 약국 검색',
          en: 'Search nearby pharmacies on the map',
        ),
      ),
      ShowcaseStepSpec.clip(
        id: 'pharmacy-detail',
        caption: LocalizedText(
          ko: '약국 상세 정보·전화·지도 연결',
          en: 'Pharmacy details, call, and map links',
        ),
      ),
    ],
  ),
];

Map<String, dynamic> buildShowcaseManifest({
  required String appVersion,
  required String sourceCommit,
  required DateTime generatedAt,
  String imageExt = 'png',
  Map<String, int> clipDurationsMs = const {},
}) => {
  'schemaVersion': 1,
  'generatedAt': generatedAt.toUtc().toIso8601String(),
  'appVersion': appVersion,
  'sourceCommit': sourceCommit,
  'viewport': {
    'width': showcaseViewportWidth,
    'height': showcaseViewportHeight,
  },
  'features': [
    for (final feature in showcaseFeatures)
      feature.toJson(imageExt: imageExt, clipDurationsMs: clipDurationsMs),
  ],
};
