<div align="center">

**English** · [한국어](README.ko.md)

# PillNote

**Your medications and intake records stay on your device. Connect through an account when you need to.**

Today's doses · Medicine cabinet · Dose reminders · Nearby pharmacies · Cross-device sync · Guardian alerts

![Flutter](https://img.shields.io/badge/Flutter-3.47.2-02569B?logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-%5E3.12.1-0175C2?logo=dart&logoColor=white)
![Android](https://img.shields.io/badge/Android-3DDC84?logo=android&logoColor=white)
![iOS](https://img.shields.io/badge/iOS-000000?logo=apple&logoColor=white)
![Local first](https://img.shields.io/badge/Storage-Local--first-2563EB)

[Quick start](#quick-start) · [Highlights](#highlights) · [Architecture](#architecture) · [Usage](#usage) · [Development](#development) · [Release](#release)

</div>

> [!NOTE]
> PillNote is a **local-first** medication management app. Medications, schedules, and intake records are stored on your device without requiring a login. Email sign-in enables cross-device sync and guardian connections. Medication search and pharmacy lookup require an internet connection.

<a id="highlights"></a>
## Highlights

| Feature | What it does | Login required |
|---|---|:---:|
| **Today's doses** | View schedules by date and time, and record intake for individual medications or medication groups. | No |
| **Medicine cabinet** | Manage treatment periods, dose times, amounts per dose, and stock; archive medications you have finished taking. | No |
| **Medication groups** | Assign a shared schedule to medications taken together and record their intake at once. | No |
| **Dose reminders** | Schedule reminders on your device so you are notified at dose times even when the app is closed. | No |
| **Medication search** | Look up MFDS pill identification data and e약은요 medication details, or enter medications manually. | No |
| **Nearby pharmacies** | Find pharmacies near your current location or in a selected area on the map. | No |
| **Data sync** | Save medication snapshots to your account and continue on another device. | Yes |
| **Guardian alerts** | Invite a guardian and send push notifications to their device when an intake record is missing. | Yes |

<a id="architecture"></a>
## Architecture

Screens and services are built around local storage. Medication and intake changes are **saved on the device first**, then queued for sync when signed in. Personal dose reminders use native device scheduling, while guardian alerts use the API and push notifications.

```mermaid
flowchart LR
    subgraph Device["User device · Flutter"]
        UI["Home · Medicine cabinet<br/>Pharmacies · Settings"]
        APP["AppServices<br/>Dependency wiring"]
        MED["MedicationRepository<br/>Medications · Groups"]
        INTAKE["IntakeService<br/>Intake records · Stock"]
        STORE[("LocalMedicationStore<br/>SharedPreferences")]
        SYNC["SnapshotSyncService<br/>Account snapshot sync"]
        REMINDER["DoseReminderService<br/>Dose reminders"]
        SESSION["SessionStore<br/>Secure storage"]
        NATIVE["Android / iOS<br/>Local notification scheduling"]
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

    API["PillNote API<br/>Auth · Snapshots · Guardian connections"]
    LOOKUP["Medication · Pharmacy lookup"]
    PUSH["Guardian device<br/>Push notifications"]
    SYNC <-->|HTTPS| API
    APP -->|"Search · Lookup"| LOOKUP
    API -. "Missed-dose alert" .-> PUSH
```

### Components

| Module | Responsibility | Location |
|---|---|---|
| **AppServices** | Composes storage and services and provides an entry point for screens. | [`lib/app/`](lib/app/) |
| **Domain** | Calculates dose schedules, reminder plans, missed-dose status, and snapshot merges. | [`lib/domain/`](lib/domain/) |
| **MedicationRepository** | Updates medications and groups, then notifies listeners after saving. | [`lib/repositories/`](lib/repositories/) |
| **LocalMedicationStore** | Manages settings, medication JSON formats, storage keys, and account ownership. | [`lib/data/`](lib/data/) |
| **IntakeService** | Handles intake records, cancellations, and restoration of the stock actually deducted. | [`lib/services/intake_service.dart`](lib/services/intake_service.dart) |
| **SnapshotSyncService** | Handles the upload queue, server revisions, conflict merging, and account switching. | [`lib/services/snapshot_sync_service.dart`](lib/services/snapshot_sync_service.dart) |
| **DoseReminderService** | Reconciles dose reminder plans with native scheduled notifications. | [`lib/services/dose_reminder_service.dart`](lib/services/dose_reminder_service.dart) |
| **API / Session / Push** | Handles HTTP requests, token refresh, secure session storage, and guardian alerts. | [`lib/services/`](lib/services/) |

### Storage and sync

```mermaid
sequenceDiagram
    actor User as User
    participant App as App
    participant Store as Local storage
    participant Reminder as Dose reminders
    participant Sync as Sync service
    participant API as API
    User->>App: Update medication or record intake
    App->>Store: Save changes
    Store-->>App: Saved
    App->>Reminder: Update device reminders
    opt Signed in
        App->>Sync: Queue sync
        Sync->>API: Upload snapshot
        API-->>Sync: Return revision
    end
```

- **Offline use:** Saved medications, schedules, intake records, and stock management work without a network connection.
- **Conflict merging:** Changes are merged by modification time; local values win when timestamps match. Intake cancellations and group deletion records are preserved.
- **First sign-in:** Guest data is transferred to the first account you sign in to.
- **Account switching:** Signing in to a different account clears the previous account's local data and scheduled reminders before fetching the new account's data. The previous account's data is not shown even if the fetch fails.
- **Session storage:** Sign-in credentials are stored in the operating system's secure storage. iOS Keychain data is kept from migrating to another device, and Android app data is excluded from OS backups.

<a id="quick-start"></a>
## Quick start

### Requirements

| Item | Requirement |
|---|---|
| Flutter | `3.47.2 stable`, as used in CI |
| Dart | `^3.12.1` |
| Android | Android SDK, emulator or physical device · Java 17 |
| iOS | macOS, Xcode, simulator or physical device |

Run from the project root:

```bash
flutter doctor
flutter pub get
flutter devices
flutter run -d <device-id>
```

If only one device is connected, you can use `flutter run`.

### API configuration

The default API URL is defined in [`AppConfig`](lib/config/app_config.dart). To connect to a different backend, set `API_BASE_URL` at build time:

```bash
flutter run -d <device-id> \
  --dart-define=API_BASE_URL=https://your-api.example.com
```

Release builds only accept HTTPS URLs. This repository contains the mobile app, not the backend source.

<a id="usage"></a>
## Usage

The app interface is in Korean. UI labels below include their Korean text so you can find them in the app.

### From adding a medication to recording intake

1. Open **Medicine cabinet → Add medication (내 약 상자 → 약 추가)** and search for a medication, or choose **Enter manually without search (검색 없이 직접 입력)**.
2. Set dose times, the treatment period, and the amount and unit per dose. You can also set dose times later.
3. If needed, enter strength notes and stock quantities in the additional settings.
4. Tap **Register (등록하기)**. On the completion screen, check the save result and whether the next reminder was actually scheduled.
5. Open **Home (홈)** to view scheduled medications and tap the check button to record intake.

Recording intake deducts stock. Canceling it restores **only the amount actually deducted**. You can record intake even if stock is insufficient. Use medication groups for medications taken together.

### The four tabs

| Tab | What you can do |
|---|---|
| **Home (홈)** | View scheduled and completed doses by date, track progress, and record or cancel intake. |
| **Medicine cabinet (내 약 상자)** | Search, add, and edit medications; manage groups; view archived and completed medications. |
| **Pharmacies (약국)** | Find pharmacies near your current location or in a selected area on the map. |
| **Settings (설정)** | Manage email sign-in, sync, personal reminders, guardian connections, and optional device information sharing. |

### Connecting a guardian

1. Both the patient and guardian sign in using their email address and a six-digit verification code.
2. In the patient's app, invite the guardian's email under **Guardian and push notifications (보호자 및 Push 알림)**.
3. The guardian accepts the invitation in their own app.
4. On the guardian's device, use **Register/update this device (이 기기 등록·갱신)** to register the push token.
5. In the patient's app, set the **Missed-dose threshold (미복용 판정 시간)** and enable or disable guardian alerts.

### Two types of notifications

| | Personal dose reminders | Guardian missed-dose alerts |
|---|---|---|
| Purpose | Notify you at scheduled dose times | Request confirmation of an intake record |
| Delivery | Android / iOS local scheduling | Periodic server checks and app foreground checks, followed by push delivery |
| Login | Not required | Required |
| Required setup | Dose schedule and device notification permission | Accepted invitation, active connection, registered guardian device, and patient alert settings |
| Offline behavior | Already scheduled device reminders still work | The server cannot see intake records until they are synced |

> [!IMPORTANT]
> Guardian alerts **request confirmation of an intake record; they do not prove a dose was missed**. Checks while the patient's app is closed require the server-side missed-dose checking feature to be deployed. Push delivery times depend on the OS and network conditions.

### Permissions and privacy

Permissions are not requested all at once on first launch. Notification permission is requested through feature buttons when adding medications or configuring reminders. Location permission is requested through **Use current location (현재 위치 사용)** on the pharmacy screen.

| Permission / setting | Used for | If not granted |
|---|---|---|
| **Location** | Finding nearby pharmacies | The map defaults to Seoul City Hall; you can move the map to search another area. |
| **Notifications** | Personal dose reminders and guardian push notifications | Medications and schedules can still be saved; notification readiness is shown separately. |
| **Alarms & reminders · Android** | Dose reminders at exact times | Uses ordinary scheduling, which may be delayed in power-saving modes. |
| **Device information sharing · Optional** | Sharing the device model, OS, and app version | Off by default and managed separately from push device registration. |

<a id="development"></a>
## Development

### Project structure

```text
pillnote/
├── lib/
│   ├── app/            # AppServices · Dependency wiring
│   ├── config/         # API URL and runtime configuration
│   ├── data/           # Storage contract · SharedPreferences implementation
│   ├── domain/         # Schedules · Reminder plans · Policies · Merging
│   ├── models/         # Medication and dose schedule models
│   ├── repositories/   # Medication and group mutations
│   ├── controller/     # Delegation entry point for legacy callers
│   ├── services/       # Intake · Sessions · Sync · Notifications · API
│   ├── screen/         # Onboarding and feature screens
│   ├── widgets/        # Shared UI · PageScrollView
│   └── main.dart       # App startup and lifecycle
├── assets/             # Images and icons
├── test/               # Unit · Widget · Backend integration tests
├── integration_test/   # Device / simulator QA
├── android/            # Native alarms · Backup policy · Signing
├── ios/                # Native notifications and device configuration
└── .github/workflows/  # Mobile QA · APK releases
```

### Design principles

- Screens access modules through `AppServices`; `Controller` only retains compatibility delegation.
- Schedule and merge calculations belong in the domain layer, independent of storage, networking, and Flutter UI.
- Storage keys and JSON encoding belong in `LocalMedicationStore`; consumers use the `MedicationStore` contract.
- Services receive storage, API, session, and clock dependencies so they can be tested without the global app.
- Applying a remote snapshot does not trigger a new upload. Account generation checks prevent earlier requests from affecting another account.

### Checks and tests

These checks can be run with the app repository alone:

```bash
flutter analyze
flutter test --exclude-tags backend-e2e
flutter build apk --debug
flutter build ios --simulator --debug
```

The last command requires macOS and Xcode.

<details>
<summary><b>Full test suite with the backend</b></summary>

```bash
flutter test
```

Tests tagged `backend-e2e` require Node.js 24 and `../pillnotebackend/src/server.js` in a sibling directory. Exclude this tag if you only have the app repository checked out.

</details>

<details>
<summary><b>Android / iOS native QA</b></summary>

```bash
flutter devices
flutter test integration_test/mobile_qa_test.dart -d <device-id>
```

QA uses a separate `pillnote.qa.` storage namespace and makes status, medication, and pharmacy queries against the production API. An internet connection is required. Real email delivery, APNs/FCM reception, and background notification delivery must be verified separately on physical devices.

</details>

### CI/CD

| Workflow | Trigger | Checks / artifacts |
|---|---|---|
| [`ci.yml`](.github/workflows/ci.yml) | Push, pull request | Static analysis, tests excluding `backend-e2e`, Android debug APK, and iOS simulator build |
| [`release.yml`](.github/workflows/release.yml) | Push of a `v*` tag | Static analysis and app tests, followed by a signed APK build and GitHub Release publication |

<a id="release"></a>
## Release

Android releases require the following signing configuration. **Debug signing is never used as a fallback.**

| Setting | Local build | GitHub Actions |
|---|---|---|
| Keystore | `android/app/upload-keystore.jks` | Restored from the `KEYSTORE_BASE64` secret |
| Keystore password | `KEYSTORE_PASSWORD` environment variable | Secret with the same name |
| Key alias | `KEY_ALIAS` environment variable | Secret with the same name |
| Key password | `KEY_PASSWORD` environment variable | Secret with the same name |

Build once the configuration is ready:

```bash
flutter build apk --release
```

Tag releases use the tag version as the app version and the workflow run number as the build number. iOS CI validates simulator builds; it is not an App Store deployment workflow.

<a id="troubleshooting"></a>
## Troubleshooting

<details>
<summary><b>Flutter or the build environment cannot be found</b></summary>

Make sure the Flutter SDK's `bin` directory is on your `PATH`, then run `flutter doctor` to check for missing Android SDK or Xcode configuration. See the requirements table above for SDK versions.

</details>

<details>
<summary><b>Medication search or nearby pharmacies do not appear</b></summary>

Check your internet connection and API configuration. Searching near your current location requires device location services and location permission. If permission is unavailable, move the map and select **Find pharmacies in this area (이 지역 약국 찾기)**.

</details>

<details>
<summary><b>Personal dose reminders are not arriving</b></summary>

- Check **Settings → My dose reminders → Notify me at dose times (설정 → 내 복용 시간 알림 → 복용 시간에 알림 받기)** and the system notification permission. Personal reminders are on by default, and an explicit opt-out is preserved.
- Make sure the medication or group has dose times and a treatment period. Past or already completed doses are not scheduled.
- On Android, reminders use ordinary scheduling if exact alarm permission is not granted.
- iOS schedules the nearest 60 reminders; Android schedules up to 400, within the next 366 days. Medications at the same time are grouped into one notification. Open the app before the last scheduled date to fill in later reminders.
- Schedules are refreshed after schedule changes, intake recording or cancellation, sync, and app startup or resume. Android also restores saved schedules after reboot or app updates. If the app was force-stopped or restricted by power-saving settings, reopen it to check.

</details>

<details>
<summary><b>Guardian push notifications are not arriving</b></summary>

Check that both people are signed in, the invitation is accepted, the connection is active, the guardian's device is registered, and the patient's missed-dose alerts are enabled. The guardian's device also needs system notification permission. Intake recorded offline does not affect server checks until it is synced.

</details>

<details>
<summary><b>The medicine cabinet is empty after switching accounts</b></summary>

When switching accounts, local data and scheduled reminders are cleared first to prevent mixing data from different accounts. The cabinet stays empty if the new account has no backup or the fetch fails. Check your internet connection and the account you are signed in to.

</details>
