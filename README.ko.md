<div align="center">

[English](README.md) · **한국어**

# PillNote

**내 약과 복용 기록은 내 기기에, 필요한 연결은 계정으로.**

오늘의 복약 · 내 약 상자 · 복용 시간 알림 · 주변 약국 · 기기 간 동기화 · 보호자 알림

![Flutter](https://img.shields.io/badge/Flutter-3.47.2-02569B?logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-%5E3.12.1-0175C2?logo=dart&logoColor=white)
![Android](https://img.shields.io/badge/Android-3DDC84?logo=android&logoColor=white)
![iOS](https://img.shields.io/badge/iOS-000000?logo=apple&logoColor=white)
![Local first](https://img.shields.io/badge/Storage-Local--first-2563EB)

[빠른 시작](#quick-start) · [주요 기능](#highlights) · [아키텍처](#architecture) · [사용 흐름](#usage) · [개발](#development) · [릴리스](#release)

</div>

> [!NOTE]
> PillNote는 **로컬 우선(local-first)** 복약 관리 앱입니다. 로그인 없이 약, 일정, 복용 기록을 기기에 저장합니다. 이메일 로그인은 기기 간 동기화와 보호자 연결에 사용하며, 의약품 검색과 약국 조회에는 인터넷 연결이 필요합니다.

<a id="highlights"></a>
## 주요 기능

| 기능 | 동작 | 로그인 |
|---|---|:---:|
| **오늘의 복약** | 날짜와 시간대별 일정을 확인하고 개별 약이나 약 묶음의 복용을 기록합니다. | 불필요 |
| **내 약 상자** | 복용 기간, 시각, 1회 복용량, 보유 수량을 관리하고 종료한 약은 보관합니다. | 불필요 |
| **약 묶음** | 함께 먹는 여러 약에 공통 일정을 지정하고 한 번에 복용을 기록합니다. | 불필요 |
| **복용 시간 알림** | 기기에 일정을 예약해 앱을 열지 않아도 복용 시각에 알려줍니다. | 불필요 |
| **의약품 검색** | 식약처 낱알식별 정보와 e약은요 상세 정보를 확인하거나 직접 입력합니다. | 불필요 |
| **주변 약국** | 지도에서 현재 위치 또는 선택한 지역의 약국을 찾습니다. | 불필요 |
| **데이터 동기화** | 계정에 복약 스냅샷을 저장하고 다른 기기에서 이어서 사용합니다. | 필요 |
| **보호자 알림** | 보호자를 초대하고 복용 기록이 확인되지 않을 때 보호자 기기로 Push 알림을 보냅니다. | 필요 |

<a id="architecture"></a>
## 아키텍처

화면과 서비스는 로컬 저장소를 중심으로 동작합니다. 약과 복용 기록의 변경을 **먼저 기기에 저장한 뒤** 로그인 상태에 따라 동기화를 예약합니다. 본인의 복용 시간 알림은 기기의 네이티브 예약을 사용하고, 보호자 알림은 API와 Push 경로를 사용합니다.

```mermaid
flowchart LR
    subgraph Device["사용자 기기 · Flutter"]
        UI["홈 · 내 약 상자<br/>약국 · 설정"]
        APP["AppServices<br/>의존성 연결"]
        MED["MedicationRepository<br/>약 · 묶음 관리"]
        INTAKE["IntakeService<br/>복용 기록 · 재고"]
        STORE[("LocalMedicationStore<br/>SharedPreferences")]
        SYNC["SnapshotSyncService<br/>계정 스냅샷 동기화"]
        REMINDER["DoseReminderService<br/>복용 시간 알림"]
        SESSION["SessionStore<br/>보안 저장소"]
        NATIVE["Android / iOS<br/>로컬 알림 예약"]
        UI --> APP
        APP --> MED
        APP --> INTAKE
        APP --> SYNC
        APP --> REMINDER
        MED --> STORE
        INTAKE --> STORE
        SYNC <--> STORE
        SYNC --> SESSION
        REMINDER --> STORE
        REMINDER --> NATIVE
    end

    API["PillNote API<br/>인증 · 스냅샷 · 보호자 연결"]
    LOOKUP["의약품 · 약국 조회"]
    PUSH["보호자 기기<br/>Push 알림"]
    SYNC <-->|HTTPS| API
    APP -->|"검색 · 조회"| LOOKUP
    API -. "미복용 알림" .-> PUSH
```

### 구성 요소

| 모듈 | 책임 | 위치 |
|---|---|---|
| **AppServices** | 저장소와 서비스를 구성하고 화면에 진입점을 제공합니다. | [`lib/app/`](lib/app/) |
| **Domain** | 복용 일정, 알림 계획, 미복용 판정, 스냅샷 병합을 계산합니다. | [`lib/domain/`](lib/domain/) |
| **MedicationRepository** | 약과 묶음을 수정하고 저장 후 변경을 알립니다. | [`lib/repositories/`](lib/repositories/) |
| **LocalMedicationStore** | 설정과 복약 데이터의 JSON 형식, 저장 키, 소유 계정을 관리합니다. | [`lib/data/`](lib/data/) |
| **IntakeService** | 복용 기록, 취소, 실제 차감 수량의 복구를 처리합니다. | [`lib/services/intake_service.dart`](lib/services/intake_service.dart) |
| **SnapshotSyncService** | 업로드 대기열, 서버 리비전, 충돌 병합, 계정 전환을 처리합니다. | [`lib/services/snapshot_sync_service.dart`](lib/services/snapshot_sync_service.dart) |
| **DoseReminderService** | 복용 알림 계획과 네이티브 예약 상태를 맞춥니다. | [`lib/services/dose_reminder_service.dart`](lib/services/dose_reminder_service.dart) |
| **API / Session / Push** | HTTP 통신, 토큰 갱신, 보안 세션 저장, 보호자 알림을 담당합니다. | [`lib/services/`](lib/services/) |

### 저장과 동기화

```mermaid
sequenceDiagram
    actor User as 사용자
    participant App as 앱
    participant Store as 로컬 저장소
    participant Reminder as 복용 알림
    participant Sync as 동기화 서비스
    participant API as API
    User->>App: 약 수정 또는 복용 기록
    App->>Store: 변경 저장
    Store-->>App: 저장 완료
    App->>Reminder: 기기 알림 예약 갱신
    opt 로그인 상태
        App->>Sync: 동기화 예약
        Sync->>API: 스냅샷 업로드
        API-->>Sync: 리비전 응답
    end
```

- **오프라인 사용:** 저장된 약, 일정, 기록과 재고 관리는 네트워크 없이 사용할 수 있습니다.
- **충돌 병합:** 수정 시각을 기준으로 병합하며 같은 시각이면 로컬 값을 우선합니다. 복용 취소와 묶음 삭제 기록도 유지합니다.
- **최초 로그인:** 비회원 데이터를 처음 로그인한 계정으로 이전합니다.
- **계정 전환:** 다른 계정으로 로그인하면 이전 계정의 로컬 데이터와 알림 예약을 지운 뒤 새 계정 데이터를 가져옵니다. 새 계정 조회에 실패해도 이전 계정 데이터를 표시하지 않습니다.
- **세션 보관:** 로그인 정보는 운영체제 보안 저장소에 보관합니다. iOS Keychain 정보는 다른 기기로 이전되지 않도록 하고, Android 앱 데이터는 OS 백업에서 제외합니다.

<a id="quick-start"></a>
## 빠른 시작

### 준비 환경

| 항목 | 기준 |
|---|---|
| Flutter | CI 기준 `3.47.2 stable` |
| Dart | `^3.12.1` |
| Android | Android SDK, 에뮬레이터 또는 실기기 · Java 17 |
| iOS | macOS, Xcode, 시뮬레이터 또는 실기기 |

프로젝트 루트에서 실행합니다.

```bash
flutter doctor
flutter pub get
flutter devices
flutter run -d <device-id>
```

기기가 하나만 연결되어 있다면 `flutter run`으로 실행할 수 있습니다.

### API 설정

기본 API 주소는 [`AppConfig`](lib/config/app_config.dart)에 정의되어 있습니다. 별도 백엔드에 연결하려면 빌드 시 `API_BASE_URL`을 지정합니다.

```bash
flutter run -d <device-id> \
  --dart-define=API_BASE_URL=https://your-api.example.com
```

릴리스 빌드는 HTTPS 주소만 허용합니다. 이 저장소는 모바일 앱 저장소이며 백엔드 소스는 포함하지 않습니다.

<a id="usage"></a>
## 사용 흐름

### 약 등록부터 복용 기록까지

1. **내 약 상자 → 약 추가**에서 의약품을 검색하거나 **검색 없이 직접 입력**을 선택합니다.
2. 복용 시각, 기간, 1회 복용량과 단위를 지정합니다. 시간은 나중에 설정할 수도 있습니다.
3. 필요하면 추가 설정에서 함량 메모와 보유 수량을 입력합니다.
4. **등록하기**를 누르고 완료 화면에서 약 저장 결과와 실제 다음 알림 예약 상태를 확인합니다.
5. **홈**에서 예정된 약을 확인하고 체크 버튼으로 복용을 기록합니다.

복용 기록 시 보유 수량을 차감하며, 취소할 때는 **실제로 차감했던 양만** 복구합니다. 수량이 부족해도 복용 기록을 남길 수 있습니다. 함께 먹는 약은 약 묶음으로 관리합니다.

### 네 개의 탭

| 탭 | 할 수 있는 일 |
|---|---|
| **홈** | 날짜별 예정·완료 목록, 복약 진행률, 복용 기록과 취소 |
| **내 약 상자** | 약 검색·등록·수정, 약 묶음 관리, 보관·종료 목록 확인 |
| **약국** | 현재 위치와 지도에서 선택한 지역의 약국 검색 |
| **설정** | 이메일 로그인, 동기화, 본인 알림, 보호자 연결, 기기 정보 제공 설정 |

### 보호자 연결

1. 환자와 보호자 모두 이메일과 6자리 인증번호로 로그인합니다.
2. 환자 앱의 **보호자 및 Push 알림**에서 보호자 이메일을 초대합니다.
3. 보호자가 자신의 앱에서 초대를 수락합니다.
4. 보호자 기기에서 **이 기기 등록·갱신**으로 Push 토큰을 등록합니다.
5. 환자 앱에서 **미복용 판정 시간**과 보호자 알림 사용 여부를 설정합니다.

### 두 종류의 알림

| 구분 | 본인 복용 시간 알림 | 보호자 미복용 알림 |
|---|---|---|
| 목적 | 예정된 복용 시각 안내 | 복용 기록 확인 요청 |
| 처리 경로 | Android / iOS 로컬 예약 | 서버 정기 검사와 앱 전경 검사, Push 전송 |
| 로그인 | 불필요 | 필요 |
| 필요한 설정 | 복용 일정, 기기 알림 권한 | 초대 수락, 연결 활성화, 보호자 기기 등록, 환자 알림 설정 |
| 오프라인 영향 | 이미 예약된 기기 알림은 동작 | 동기화 전의 복용 기록은 서버가 알 수 없음 |

> [!IMPORTANT]
> 보호자 알림은 **실제 미복용 확정이 아니라 복용 기록 확인 요청**입니다. 환자 앱이 종료된 상태의 검사는 서버 측 미복용 검사 기능이 배포되어 있어야 하며, Push 도착 시각은 OS와 네트워크 상황에 따라 달라집니다.

### 권한과 개인정보

첫 실행에 권한을 한꺼번에 요청하지 않습니다. 알림은 약 등록이나 알림 설정의 기능 버튼에서, 위치는 약국 화면의 **현재 위치 사용**에서 요청합니다.

| 권한 / 설정 | 사용처 | 허용하지 않을 때 |
|---|---|---|
| **위치** | 현재 위치 주변 약국 조회 | 서울시청 주변을 기본 지도로 표시하며 지도 이동으로 지역 검색 가능 |
| **알림** | 본인 복용 알림, 보호자 Push 수신 | 약과 일정은 저장 가능하며 알림 준비 상태를 별도 안내 |
| **알람 및 리마인더 · Android** | 정확한 시각의 복용 알림 | 일반 예약 사용, 절전 상태에서 지연될 수 있음 |
| **기기 정보 제공 · 선택** | 기종, OS, 앱 버전 제공 | 기본 꺼짐, Push 기기 등록과 별도로 관리 |

<a id="development"></a>
## 개발

### 프로젝트 구조

```text
pillnote/
├── lib/
│   ├── app/            # AppServices · 의존성 연결
│   ├── config/         # API 주소와 실행 설정
│   ├── data/           # 저장소 계약 · SharedPreferences 구현
│   ├── domain/         # 일정 · 알림 계획 · 판정 · 병합
│   ├── models/         # 약 정보와 복용 일정 모델
│   ├── repositories/   # 약과 묶음 변경
│   ├── controller/     # 기존 호출을 위한 위임 진입점
│   ├── services/       # 복용 · 세션 · 동기화 · 알림 · API
│   ├── screen/         # 온보딩과 각 기능 화면
│   ├── widgets/        # 공통 UI · PageScrollView
│   └── main.dart       # 앱 시작과 생명주기
├── assets/             # 이미지와 아이콘
├── test/               # 단위 · 위젯 · 백엔드 연동 테스트
├── integration_test/   # 기기 / 시뮬레이터 QA
├── android/            # 네이티브 알람 · 백업 정책 · 서명
├── ios/                # 네이티브 알림과 기기 설정
└── .github/workflows/  # 모바일 QA · APK 릴리스
```

### 설계 원칙

- 화면은 `AppServices`로 필요한 모듈에 접근하고, `Controller`에는 호환 위임만 둡니다.
- 일정과 병합 계산은 저장소, 네트워크, Flutter UI에 의존하지 않는 도메인에 둡니다.
- 저장 키와 JSON 인코딩은 `LocalMedicationStore`에 두고 소비자는 `MedicationStore` 계약을 사용합니다.
- 서비스에는 저장소, API, 세션과 시계를 주입해 전역 앱 없이 테스트합니다.
- 원격 스냅샷 적용은 새 업로드를 유발하지 않으며, 계정 세대 검증으로 이전 요청이 다른 계정에 반영되지 않게 합니다.

### 검사와 테스트

앱 저장소만으로 실행할 수 있는 기본 검사입니다.

```bash
flutter analyze
flutter test --exclude-tags backend-e2e
flutter build apk --debug
flutter build ios --simulator --debug
```

마지막 명령은 macOS와 Xcode가 필요합니다.

<details>
<summary><b>백엔드를 포함한 전체 테스트</b></summary>

```bash
flutter test
```

`backend-e2e` 테스트는 Node.js 24와 형제 폴더의 `../pillnotebackend/src/server.js`를 사용합니다. 앱 저장소만 체크아웃한 환경에서는 해당 태그를 제외합니다.

</details>

<details>
<summary><b>Android / iOS 네이티브 QA</b></summary>

```bash
flutter devices
flutter test integration_test/mobile_qa_test.dart -d <device-id>
```

별도 `pillnote.qa.` 저장 영역을 사용하며 운영 API에는 상태, 의약품, 약국 조회를 요청합니다. 인터넷 연결이 필요합니다. 실제 이메일 발송, APNs/FCM 수신과 백그라운드 알림 전달은 실기기에서 별도로 확인합니다.

</details>

### CI/CD

| 워크플로 | 실행 조건 | 검사 / 산출물 |
|---|---|---|
| [`ci.yml`](.github/workflows/ci.yml) | Push, Pull request | 정적 분석, `backend-e2e` 제외 테스트, Android debug APK, iOS simulator 빌드 |
| [`release.yml`](.github/workflows/release.yml) | `v*` 태그 Push | 정적 분석과 앱 테스트 후 서명 APK 빌드, GitHub Release 게시 |

<a id="release"></a>
## 릴리스

Android 릴리스에는 아래 서명 설정이 필요하며 **디버그 키로 대체하지 않습니다.**

| 설정 | 로컬 빌드 | GitHub Actions |
|---|---|---|
| Keystore | `android/app/upload-keystore.jks` | Secret `KEYSTORE_BASE64`에서 복원 |
| Keystore 암호 | `KEYSTORE_PASSWORD` 환경 변수 | 같은 이름의 Secret |
| Key alias | `KEY_ALIAS` 환경 변수 | 같은 이름의 Secret |
| Key 암호 | `KEY_PASSWORD` 환경 변수 | 같은 이름의 Secret |

설정을 준비한 환경에서 빌드합니다.

```bash
flutter build apk --release
```

태그 릴리스는 태그의 버전을 앱 버전으로, 워크플로 실행 번호를 빌드 번호로 사용합니다. iOS CI는 시뮬레이터 빌드 검증이며 App Store 배포 워크플로는 아닙니다.

<a id="troubleshooting"></a>
## 문제 해결

<details>
<summary><b>Flutter 실행 또는 빌드 환경을 찾을 수 없습니다</b></summary>

Flutter SDK의 `bin`이 `PATH`에 포함되어 있는지 확인하고 `flutter doctor`로 Android SDK 또는 Xcode 설정의 누락 항목을 확인합니다. SDK 기준은 위의 준비 환경 표를 참고합니다.

</details>

<details>
<summary><b>약 검색이나 주변 약국이 표시되지 않습니다</b></summary>

인터넷 연결과 API 설정을 확인합니다. 현재 위치 검색은 기기의 위치 서비스와 위치 권한이 필요합니다. 권한을 사용할 수 없으면 지도를 이동한 뒤 **이 지역 약국 찾기**로 검색할 수 있습니다.

</details>

<details>
<summary><b>내 복용 시간 알림이 오지 않습니다</b></summary>

- **설정 → 내 복용 시간 알림 → 복용 시간에 알림 받기**와 시스템 알림 권한을 확인합니다. 본인 알림은 기본 켜짐이며 직접 끈 설정은 유지합니다.
- 약 또는 묶음에 복용 시각과 기간이 있는지 확인합니다. 이미 지난 시각이나 복용 완료한 일정은 예약하지 않습니다.
- Android의 정확한 알람 권한을 허용하지 않으면 일반 예약으로 동작합니다.
- iOS는 가까운 60건, Android는 최대 400건을 앞으로 366일 범위에서 예약합니다. 같은 시각의 약은 한 알림으로 묶습니다. 예약된 마지막 날짜 전에 앱을 열어 이후 일정을 채웁니다.
- 일정 변경, 복용 기록과 취소, 동기화, 앱 시작·재개 시 예약을 갱신합니다. Android는 재부팅과 앱 업데이트 뒤에도 저장된 예약을 복원하지만, 강제 중지하거나 절전 제한을 적용한 경우 앱을 다시 열어 확인합니다.

</details>

<details>
<summary><b>보호자 Push 알림이 오지 않습니다</b></summary>

환자와 보호자의 로그인, 초대 수락과 연결 활성화, 보호자 기기 등록, 환자의 미복용 알림 설정을 확인합니다. 보호자 기기의 시스템 알림 권한도 필요합니다. 오프라인에서 기록한 복용은 동기화 전까지 서버 판정에 반영되지 않습니다.

</details>

<details>
<summary><b>계정을 바꾸니 내 약 상자가 비어 있습니다</b></summary>

다른 계정으로 전환하면 이전 계정 데이터가 섞이지 않도록 로컬 데이터와 알림 예약을 먼저 정리합니다. 새 계정에 백업이 없거나 조회에 실패하면 빈 상태를 유지합니다. 인터넷 연결과 현재 로그인한 계정을 확인합니다.

</details>
