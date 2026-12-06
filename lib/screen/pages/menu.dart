import 'package:flutter/material.dart';
import 'package:pillnote/app/app_services.dart';
import 'package:pillnote/screen/pages/submenu/alarmtime.dart';
import 'package:pillnote/screen/pages/submenu/dose_reminders.dart';
import 'package:pillnote/screen/pages/submenu/pushalarm.dart';
import 'package:pillnote/screen/pages/submenu/device_privacy.dart';
import 'package:pillnote/screen/register/register.dart';
import 'package:pillnote/screen/register/verification.dart';
import 'package:pillnote/services/api_client.dart';
import 'package:pillnote/services/push_notification_service.dart';
import 'package:pillnote/services/session_store.dart';
import 'package:pillnote/widgets/app_ui.dart' hide PageScrollView;
import 'package:pillnote/widgets/auth_step_route.dart';
import 'package:pillnote/widgets/common/page_scroll_view.dart';
import 'package:pillnote/widgets/tab_visit.dart';

class Menu extends StatefulWidget {
  const Menu({super.key, this.apiClient, this.sessionStore});

  final ApiClient? apiClient;
  final SessionStore? sessionStore;

  @override
  State<Menu> createState() => _MenuState();
}

class _MenuState extends State<Menu> {
  String? _busyAction;
  bool get _isBusy => _busyAction != null;

  ApiClient get _api => widget.apiClient ?? ApiClient.instance;
  SessionStore get _sessions => widget.sessionStore ?? SessionStore.instance;
  bool get _isLoggedIn => _sessions.isLoggedIn;

  Future<void> _sync() async {
    setState(() => _busyAction = 'sync');
    try {
      await AppServices.instance.sync.reconcileWithServer();
      if (!mounted) return;
      _showMessage('복약 데이터를 백업했어요.');
      setState(() {});
    } on ApiException catch (error) {
      if (mounted) _showMessage(error.message, error: true);
    } catch (_) {
      if (mounted) _showMessage('서버에 연결하지 못했어요.', error: true);
    } finally {
      if (mounted) setState(() => _busyAction = null);
    }
  }

  Future<void> _logout() async {
    setState(() => _busyAction = 'logout');
    try {
      await PushNotificationService.instance.unregisterCurrentDevice();
    } catch (_) {
      // 로그아웃은 기기 등록 해제 실패와 무관하게 계속합니다.
    }
    try {
      await _api.logout();
    } on ApiException {
      // ApiClient clears the local session even when server revocation fails.
    }
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const Register()),
      (_) => false,
    );
  }

  Future<void> _logoutAll() async {
    final confirmed = await showConfirmDialog(
      context,
      title: '모든 기기에서 로그아웃',
      message: '현재 계정으로 로그인한 모든 기기의 갱신 세션을 종료할까요?',
      confirmLabel: '로그아웃',
      destructive: true,
    );
    if (!confirmed) return;
    setState(() => _busyAction = 'logoutAll');
    try {
      await _api.logoutAll();
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: (_) => const Register()),
        (_) => false,
      );
    } on ApiException catch (error) {
      if (mounted) _showMessage(error.message, error: true);
    } finally {
      if (mounted) setState(() => _busyAction = null);
    }
  }

  Future<void> _deleteCloudBackup() async {
    final confirmed = await showConfirmDialog(
      context,
      title: '클라우드 백업 삭제',
      message: '서버에 저장된 암호화 백업만 삭제해요. 이 기기의 복약 데이터는 그대로 남아요.',
      confirmLabel: '백업 삭제',
      destructive: true,
    );
    if (!confirmed) return;
    setState(() => _busyAction = 'deleteBackup');
    try {
      await AppServices.instance.sync.deleteCloudBackup();
      if (mounted) _showMessage('클라우드 백업을 삭제했어요.');
    } on ApiException catch (error) {
      if (mounted) _showMessage(error.message, error: true);
    } finally {
      if (mounted) setState(() => _busyAction = null);
    }
  }

  Future<void> _deleteAccount() async {
    final email = _sessions.session?.email;
    if (_isBusy || email == null) return;
    setState(() => _busyAction = 'deleteAccount');
    try {
      final debugCode = await _api.requestAccountDeletionCode();
      if (!mounted) return;
      setState(() => _busyAction = null);
      await Navigator.of(context).push(
        AuthStepRoute(
          animate: !MediaQuery.disableAnimationsOf(context),
          builder: (_) => Verification.accountDeletion(
            email: email,
            debugCode: debugCode,
            apiClient: _api,
            resendCooldownSeconds: _api.emailResendCooldownSeconds,
            onDeleteAccount: _confirmAccountDeletion,
          ),
        ),
      );
    } on ApiException catch (error) {
      if (mounted) _showMessage(error.message, error: true);
    } catch (_) {
      if (mounted) _showMessage('서버에 연결하지 못했어요.', error: true);
    } finally {
      if (mounted) setState(() => _busyAction = null);
    }
  }

  Future<void> _confirmAccountDeletion(String code) async {
    try {
      await PushNotificationService.instance.unregisterCurrentDevice();
    } catch (_) {
      // 서버의 계정 삭제가 기기 등록 해제보다 우선입니다.
    }
    final ownerId = _sessions.session?.userId;
    await _api.deleteAccount(code);
    await AppServices.instance.clearLocalData(userId: ownerId);
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const Register()),
      (_) => false,
    );
  }

  void _showMessage(String message, {bool error = false}) {
    ScaffoldMessenger.of(context).showAppSnackBar(message, error: error);
  }

  @override
  Widget build(BuildContext context) {
    TabVisit.watch(context);
    final session = _sessions.session;
    final lastSync = AppServices.instance.sync.lastSyncedAt?.toLocal();
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: PageScrollView(
        title: '설정',
        subtitle: '내 복약 생활을 편하게 맞춰요.',
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SoftPanel(
                  child: _isLoggedIn
                      ? Row(
                          children: [
                            const CircleAvatar(
                              backgroundColor: blueTint,
                              child: Icon(Icons.person_outline, color: blue),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    '내 계정',
                                    style: TextStyle(
                                      color: muted,
                                      fontSize: textSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  SelectableText(
                                    session?.email ?? '',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const KoreanText(
                              '내 기기에 저장하고 있어요',
                              style: TextStyle(
                                fontSize: textSection,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 8),
                            const KoreanText(
                              '로그인하면 약과 기록을 백업하고 보호자를 연결할 수 있어요.',
                              style: TextStyle(color: muted, height: 1.6),
                            ),
                            const SizedBox(height: 16),
                            FilledButton(
                              onPressed: _login,
                              child: const Text('이메일로 로그인'),
                            ),
                          ],
                        ),
                ),
                const SizedBox(height: 20),
                const SectionLabel('내 복용 알림'),
                _tile(
                  Icons.notifications_active_outlined,
                  '내 복용 시간 알림',
                  '앱을 열지 않아도 복용 시간에 알려드려요.',
                  () => _open(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => const DoseReminders(),
                    ),
                  ),
                ),
                const SectionLabel('보호자에게 보내는 알림'),
                _tile(
                  Icons.schedule_outlined,
                  '놓친 복용 알림',
                  !_isLoggedIn
                      ? '로그인하고 보호자를 연결하면 사용할 수 있어요.'
                      : AppServices.instance
                                .getSettings()['guardianAlertsEnabled'] ==
                            false
                      ? '꺼져 있어요'
                      : '기록이 없으면 ${AppServices.instance.getSettings()['reminderMinutes'] ?? 30}분 뒤에 보호자에게 알려요',
                  () => _open(
                    context,
                    MaterialPageRoute<void>(builder: (_) => const Alarmtime()),
                  ),
                ),
                const SectionLabel('보호자 연결'),
                _tile(
                  Icons.family_restroom_outlined,
                  '보호자 연결',
                  _isLoggedIn ? '보호자 초대와 받은 초대를 관리해요' : '로그인 후 보호자를 연결할 수 있어요.',
                  _isLoggedIn
                      ? () => _open(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => const Pushalarm(),
                          ),
                        )
                      : _login,
                ),
                const SizedBox(height: 20),
                const SectionLabel('데이터 백업'),
                if (_isLoggedIn)
                  _tile(
                    Icons.phonelink_outlined,
                    '기기 정보 제공',
                    '로그인 기기 관리와 선택 정보 제공',
                    () => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => const DevicePrivacy(),
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.cloud_outlined, color: blue),
                          const SizedBox(width: 10),
                          Text(
                            _isLoggedIn ? '클라우드 백업' : '기기에 저장됨',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      KoreanText(
                        !_isLoggedIn
                            ? '다른 기기에서도 기록을 보려면 로그인해 주세요.'
                            : lastSync == null
                            ? '아직 백업을 완료하지 않았어요.'
                            : '최근 백업: ${lastSync.month}월 ${lastSync.day}일 ${lastSync.hour.toString().padLeft(2, '0')}:${lastSync.minute.toString().padLeft(2, '0')}',
                        style: const TextStyle(
                          color: muted,
                          fontSize: textSecondary,
                        ),
                      ),
                      if (_isLoggedIn) ...[
                        const SizedBox(height: 16),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _isBusy ? null : _sync,
                            icon: _busyAction == 'sync'
                                ? const AdaptiveSpinner(size: 18)
                                : const Icon(Icons.sync, size: 18),
                            label: const Text('지금 백업하기'),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (_isLoggedIn) ...[
                  const SizedBox(height: 20),
                  const SectionLabel('계정 관리'),
                  _tile(
                    Icons.logout,
                    '로그아웃',
                    null,
                    _isBusy ? null : _logout,
                    busy: _busyAction == 'logout',
                  ),
                  _tile(
                    Icons.devices_outlined,
                    '모든 기기에서 로그아웃',
                    null,
                    _isBusy ? null : _logoutAll,
                    busy: _busyAction == 'logoutAll',
                  ),
                  _tile(
                    Icons.cloud_off_outlined,
                    '클라우드 백업 삭제',
                    '이 기기의 기록은 유지돼요.',
                    _isBusy ? null : _deleteCloudBackup,
                    busy: _busyAction == 'deleteBackup',
                  ),
                  _tile(
                    Icons.delete_forever_outlined,
                    '계정 삭제',
                    '계정과 복약 데이터를 삭제해요.',
                    _isBusy ? null : _deleteAccount,
                    busy: _busyAction == 'deleteAccount',
                    destructive: true,
                  ),
                ],
                const SizedBox(height: 36),
                if (const String.fromEnvironment(
                  'FLUTTER_BUILD_NAME',
                  defaultValue: '',
                ).isNotEmpty)
                  const Center(
                    child: Text(
                      'PillNote ${String.fromEnvironment('FLUTTER_BUILD_NAME')}',
                      style: TextStyle(color: muted, fontSize: textSecondary),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _open(BuildContext context, Route<void> route) async {
    await Navigator.push(context, route);
    if (mounted) setState(() {});
  }

  void _login() {
    Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => const Register()),
    ).then((_) {
      if (mounted) setState(() {});
    });
  }

  Widget _tile(
    IconData icon,
    String title,
    String? subtitle,
    VoidCallback? onTap, {
    bool destructive = false,
    bool busy = false,
  }) => ListRow(
    trailing: busy ? const AdaptiveSpinner(size: 18) : null,
    leading: Icon(icon),
    title: title,
    subtitle: subtitle,
    onTap: onTap,
    destructive: destructive,
    dense: true,
  );
}
