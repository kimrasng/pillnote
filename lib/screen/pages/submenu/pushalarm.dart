import 'package:flutter/material.dart';
import 'package:pillnote/app/app_services.dart';
import 'package:pillnote/screen/pages/submenu/alarmtime.dart';
import 'package:pillnote/services/api_client.dart';
import 'package:pillnote/services/push_notification_service.dart';
import 'package:pillnote/services/session_store.dart';
import 'package:pillnote/widgets/app_ui.dart';

class Pushalarm extends StatefulWidget {
  const Pushalarm({
    super.key,
    this.apiClient,
    this.sessionStore,
    this.notifications,
  });

  final ApiClient? apiClient;
  final SessionStore? sessionStore;
  final PushNotificationService? notifications;

  @override
  State<Pushalarm> createState() => _PushalarmState();
}

class _PushalarmState extends State<Pushalarm> {
  List<Map<String, dynamic>> _guardians = [];
  List<Map<String, dynamic>> _invitations = [];
  bool _isLoading = true;
  String? _busyAction;
  String? _error;

  ApiClient get _api => widget.apiClient ?? ApiClient.instance;
  SessionStore get _sessions => widget.sessionStore ?? SessionStore.instance;
  PushNotificationService get _notifications =>
      widget.notifications ?? PushNotificationService.instance;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!_sessions.isLoggedIn) {
      setState(() {
        _isLoading = false;
        _error = '로그인이 필요해요.';
      });
      return;
    }
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      await _notifications.refreshPermissionStatus();
      final results = await Future.wait([
        _api.guardians(),
        _api.guardianInvitations(),
      ]);
      if (!mounted) return;
      setState(() {
        _guardians = results[0];
        _invitations = results[1];
      });
    } catch (_) {
      if (mounted) setState(() => _error = '서버에 연결하지 못했어요.');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _run(String action, Future<void> Function() operation) async {
    if (_busyAction != null) return;
    setState(() => _busyAction = action);
    try {
      await operation();
    } catch (_) {
      if (mounted) _message('요청을 처리하지 못했어요. 다시 시도해 주세요.', error: true);
    } finally {
      if (mounted) setState(() => _busyAction = null);
    }
  }

  Future<void> _registerDevice() => _run('device', () async {
    final registered = await _notifications.registerCurrentDevice();
    if (mounted) {
      _message(
        registered ? '이 기기에서 알림을 받을 수 있어요.' : '요청을 처리하지 못했어요. 다시 시도해 주세요.',
        error: !registered,
      );
    }
  });

  Future<void> _inviteGuardian() async {
    if (_busyAction != null) return;
    var email = '';
    var name = '';
    final formKey = GlobalKey<FormState>();
    final values = await showDialog<List<String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('보호자 초대'),
        scrollable: true,
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                validator: (value) {
                  final email = value?.trim() ?? '';
                  if (email.isEmpty) return '이메일을 입력해 주세요.';
                  if (!RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
                    return '올바른 이메일 주소를 입력해 주세요.';
                  }
                  return null;
                },
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                onChanged: (value) => email = value,
                decoration: const InputDecoration(
                  labelText: '보호자 이메일',
                  hintText: 'example@example.com',
                  hintStyle: TextStyle(color: hintGrey),
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                maxLength: 50,
                onChanged: (value) => name = value,
                decoration: const InputDecoration(
                  labelText: '이름 (선택)',
                  hintText: '예: 홍길동',
                  hintStyle: TextStyle(color: hintGrey),
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(dialogContext, [
                  email.trim().toLowerCase(),
                  name.trim(),
                ]);
              }
            },
            child: const Text('초대'),
          ),
        ],
      ),
    );
    if (values == null || values.first.isEmpty) return;
    await _run('invite', () async {
      await _api.inviteGuardian(
        email: values[0],
        name: values[1],
      );
      if (!mounted) return;
      _message('초대했어요. 보호자가 앱에서 수락하면 연결돼요.');
      await _load();
    });
  }

  Future<void> _respond(String id, bool accept) async {
    await _run('respond:$id:$accept', () async {
      await _api.respondToGuardianInvitation(id, accept: accept);
      if (!mounted) return;
      _message(accept ? '보호자 초대를 수락했어요.' : '보호자 초대를 거절했어요.');
      await _load();
    });
  }

  Future<void> _toggleGuardian(
    Map<String, dynamic> guardian,
    bool enabled,
  ) async {
    await _run('toggle:${guardian['id']}', () async {
      await _api.updateGuardian(
        guardian['id'].toString(),
        enabled: enabled,
      );
      await _load();
    });
  }

  Future<void> _renameGuardian(Map<String, dynamic> guardian) async {
    if (_busyAction != null) return;
    var updatedName = guardian['name']?.toString() ?? '';
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('보호자 이름 수정'),
        scrollable: true,
        content: TextFormField(
          initialValue: updatedName,
          onChanged: (value) => updatedName = value,
          maxLength: 50,
          decoration: const InputDecoration(labelText: '이름'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, updatedName.trim()),
            child: const Text('저장'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    await _run('rename:${guardian['id']}', () async {
      await _api.updateGuardian(
        guardian['id'].toString(),
        name: name,
      );
      await _load();
    });
  }

  Future<void> _deleteGuardian(Map<String, dynamic> guardian) async {
    if (_busyAction != null) return;
    final confirmed = await showConfirmDialog(
      context,
      title: '보호자 연결 삭제',
      message: '${guardian['name'] ?? guardian['email']} 보호자 연결을 삭제할까요?',
      confirmLabel: '삭제',
      destructive: true,
    );
    if (!confirmed) return;
    await _run('delete:${guardian['id']}', () async {
      await _api.deleteGuardian(guardian['id'].toString());
      await _load();
    });
  }

  void _message(String message, {bool error = false}) {
    ScaffoldMessenger.of(context).showAppSnackBar(message, error: error);
  }

  @override
  Widget build(BuildContext context) {
    final notifications = _notifications;
    final connected = _guardians.where((g) => g['status'] == 'accepted').length;
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: RefreshIndicator.adaptive(
        onRefresh: _load,
        child: PageScrollView(
          title: '보호자 연결',
          compactHeading: true,
          showBackButton: true,
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            if (_isLoading)
              const Center(child: AdaptiveSpinner())
            else if (_error != null)
              ErrorNotice(message: _error!, onRetry: _load)
            else ...[
              const Text(
                '서버에 동기화된 일정과 복용 기록을 기준으로, 앱이 꺼져 있어도 복용 기록을 확인해요. '
                '설정한 시간이 지나도록 기록이 확인되지 않으면 연결된 보호자에게 알려요. '
                '오프라인에서 기록한 복용은 동기화 전까지 반영되지 않을 수 있어요.',
                style: TextStyle(color: muted, height: 1.6),
              ),
              const SizedBox(height: 16),
              SectionLabel(
                '내 보호자',
                trailing: Text(
                  connected > 0 ? '1명 연결' : '연결 없음',
                  style: const TextStyle(color: blue, fontSize: textCaption),
                ),
              ),
              if (_guardians.isEmpty)
                const EmptyNotice('아직 연결된 보호자가 없어요.')
              else
                ..._guardians.map((guardian) {
                  final status = '${guardian['status'] ?? 'pending'}';
                  final accepted = status == 'accepted';
                  final enabled = guardian['enabled'] == true;
                  final display = '${guardian['name'] ?? ''}'.isEmpty
                      ? '${guardian['email']}'
                      : '${guardian['name']}';
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: SoftPanel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            display,
                            style: const TextStyle(
                              fontSize: textSection,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${guardian['email']}',
                            style: const TextStyle(
                              color: muted,
                              fontSize: textCaption,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            accepted
                                ? enabled
                                      ? '연결됨 · 이 보호자에게 보내기 허용'
                                      : '연결됨 · 보내기 꺼짐'
                                : status == 'rejected'
                                ? '초대 거절됨'
                                : '초대 수락 기다리는 중',
                            style: TextStyle(
                              color: accepted && enabled ? blue : muted,
                              fontWeight: FontWeight.w600,
                              fontSize: textCaption,
                            ),
                          ),
                          if (accepted)
                            SettingSwitch(
                              title: '이 보호자에게 놓친 복용 알림 보내기',
                              value: enabled,
                              onChanged: _busyAction != null
                                  ? null
                                  : (v) => _toggleGuardian(guardian, v),
                            ),
                          if (_busyAction == 'toggle:${guardian['id']}')
                            const AdaptiveSpinner(size: 18),
                          Wrap(
                            spacing: 12,
                            children: [
                              TextButton(
                                onPressed: _busyAction != null
                                    ? null
                                    : () => _renameGuardian(guardian),
                                child: _busyAction == 'rename:${guardian['id']}'
                                    ? const AdaptiveSpinner(size: 18)
                                    : const Text('이름 수정'),
                              ),
                              TextButton(
                                onPressed: _busyAction != null
                                    ? null
                                    : () => _deleteGuardian(guardian),
                                child: _busyAction == 'delete:${guardian['id']}'
                                    ? const AdaptiveSpinner(size: 18)
                                    : const Text('연결 해제'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              if (_guardians.isEmpty) ...[
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _inviteGuardian,
                  icon: const Icon(Icons.person_add_alt_1),
                  label: const Text('보호자 초대'),
                ),
              ] else
                const KoreanText(
                  '보호자는 한 명만 연결할 수 있어요. 다른 보호자를 연결하려면 지금 연결을 삭제한 뒤 초대해 주세요.',
                  style: TextStyle(color: muted),
                ),
              const SizedBox(height: 12),
              KoreanText(
                '보내려면 놓친 복용 알림도 켜야 해요. 현재 ${AppServices.instance.getSettings()['guardianAlertsEnabled'] != false ? '켜져 있어요' : '꺼져 있어요'}.',
                style: const TextStyle(color: muted),
              ),
              TextButton(
                onPressed: () async {
                  await Navigator.push(
                    context,
                    MaterialPageRoute<void>(builder: (_) => const Alarmtime()),
                  );
                  if (mounted) setState(() {});
                },
                child: const Text('놓친 복용 알림 설정'),
              ),
              const SizedBox(height: 24),
              const SectionLabel('내게 온 초대'),
              if (_invitations.isEmpty)
                const EmptyNotice('대기 중인 초대가 없어요.')
              else
                ..._invitations.map(
                  (invitation) => Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: SoftPanel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${invitation['owner']?['email'] ?? '사용자'}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            '복약 보호자로 초대했어요.',
                            style: TextStyle(color: muted),
                          ),
                          const SizedBox(height: 16),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              TextButton(
                                onPressed: _busyAction != null
                                    ? null
                                    : () => _respond(
                                        '${invitation['id']}',
                                        false,
                                      ),
                                child:
                                    _busyAction ==
                                        'respond:${invitation['id']}:false'
                                    ? const AdaptiveSpinner(size: 18)
                                    : const Text('거절'),
                              ),
                              const SizedBox(width: 8),
                              FilledButton(
                                onPressed: _busyAction != null
                                    ? null
                                    : () =>
                                          _respond('${invitation['id']}', true),
                                child:
                                    _busyAction ==
                                        'respond:${invitation['id']}:true'
                                    ? const AdaptiveSpinner(size: 18)
                                    : const Text('수락'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 24),
              const Divider(),
              const SizedBox(height: 24),
              const SectionLabel('내가 보호자로 받는 알림'),
              const KoreanText('나를 초대한 사람의 알림을 받도록 이 기기를 등록해요.'),
              Text(
                notifications.statusMessage,
                style: const TextStyle(color: muted, height: 1.6),
              ),
              const SizedBox(height: 16),
              if (notifications.isConfigured)
                OutlinedButton.icon(
                  onPressed: _busyAction != null ? null : _registerDevice,
                  icon: _busyAction == 'device'
                      ? const AdaptiveSpinner(size: 18)
                      : const Icon(Icons.notifications_outlined),
                  label: Text(
                    notifications.isRegistered ? '알림 상태 갱신' : '알림 켜기',
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
