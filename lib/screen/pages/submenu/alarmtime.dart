import 'package:flutter/material.dart';
import 'package:pillnote/app/app_services.dart';
import 'package:pillnote/screen/pages/submenu/pushalarm.dart';
import 'package:pillnote/screen/register/register.dart';
import 'package:pillnote/services/session_store.dart';
import 'package:pillnote/widgets/app_ui.dart';
import 'package:pillnote/widgets/common/unsaved_changes.dart';

class Alarmtime extends StatefulWidget {
  const Alarmtime({super.key});
  @override
  State<Alarmtime> createState() => _AlarmtimeState();
}

class _AlarmtimeState extends State<Alarmtime> {
  late double _minutes;
  late bool _enabled;
  bool _saving = false;
  bool _saveError = false;
  late final int _initialMinutes;
  late final bool _initialEnabled;
  @override
  void initState() {
    super.initState();
    final settings = AppServices.instance.getSettings();
    _minutes = ((settings['reminderMinutes'] as num?)?.toDouble() ?? 30).clamp(
      0,
      120,
    );
    _enabled = settings['guardianAlertsEnabled'] != false;
    _initialMinutes = _minutes.round();
    _initialEnabled = _enabled;
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      await AppServices.instance.saveSettings({
        ...AppServices.instance.getSettings(),
        'reminderMinutes': _minutes.round(),
        'guardianAlertsEnabled': _enabled,
      });
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showAppSnackBar('알림 설정을 저장했어요.');
    } catch (_) {
      if (mounted) {
        setState(() => _saveError = true);
        ScaffoldMessenger.of(
          context,
        ).showAppSnackBar('알림 설정을 저장하지 못했어요. 다시 시도해 주세요.', error: true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => UnsavedChanges<void>(
    hasChanges: () =>
        _minutes.round() != _initialMinutes || _enabled != _initialEnabled,
    busy: _saving,
    child: AbsorbPointer(
      absorbing: _saving,
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        body: PageScrollView(
          title: '놓친 복용 알림',
          compactHeading: true,
          subtitle: '조금 늦어도 괜찮은 시간을 정해요.',
          showBackButton: true,
          children: [
            SettingSwitch(
              title: '보호자에게 알림 보내기',
              subtitle: '초대를 수락한 보호자가 필요해요.',
              bold: true,
              value: _enabled,
              onChanged: (v) => setState(() {
                _enabled = v;
                _saveError = false;
              }),
            ),
            const SizedBox(height: 12),
            const Text(
              '알림을 켜면 아래 대기 시간이 적용돼요.',
              style: TextStyle(color: muted),
            ),
            const SizedBox(height: 12),
            Opacity(
              opacity: _enabled ? 1 : 0.45,
              child: IgnorePointer(
                ignoring: !_enabled,
                child: SoftPanel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${_minutes.round()}분',
                        style: const TextStyle(
                          fontSize: textTitle,
                          fontWeight: FontWeight.w700,
                          color: blue,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        '예정 시각에서 이만큼 지난 뒤에도 복용 기록이 없으면 연결된 보호자에게 알려요.',
                        style: TextStyle(color: muted, height: 1.6),
                      ),
                      const SizedBox(height: 20),
                      Wrap(
                        spacing: 8,
                        children: [15, 30, 60]
                            .map(
                              (m) => ChoiceChip(
                                label: Text('$m분'),
                                selected: _minutes.round() == m,
                                onSelected: (_) => setState(() {
                                  _minutes = m.toDouble();
                                  _saveError = false;
                                }),
                              ),
                            )
                            .toList(),
                      ),
                      Slider(
                        value: _minutes,
                        min: 0,
                        max: 120,
                        divisions: 24,
                        label: '${_minutes.round()}분',
                        onChanged: (v) => setState(() {
                          _minutes = v;
                          _saveError = false;
                        }),
                      ),
                      const Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('대기 없음', style: TextStyle(color: muted)),
                          Text('120분', style: TextStyle(color: muted)),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
            const Divider(),
            const SizedBox(height: 20),
            const Text(
              '서버에 동기화한 일정과 복용 기록은 앱이 꺼져 있어도 확인해요. '
              '오프라인 복용 기록은 동기화된 뒤에 반영돼요. 동기화 후에도 알림 전달이 늦어질 수 있어요.',
              style: TextStyle(color: muted, height: 1.7),
            ),
            if (!SessionStore.instance.isLoggedIn) ...[
              const Text('로그인하고 보호자를 연결하면 알림을 보낼 수 있어요.'),
              TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(builder: (_) => const Register()),
                ),
                child: const Text('로그인'),
              ),
            ] else
              TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(builder: (_) => const Pushalarm()),
                ),
                child: const Text('보호자 연결 관리'),
              ),
            if (_saveError) const InlineError('알림 설정을 저장하지 못했어요. 다시 시도해 주세요.'),
          ],
        ),
        bottomNavigationBar: BottomAction(
          label: '알림 설정 저장',
          onPressed: _save,
          busy: _saving,
        ),
      ),
    ),
  );
}
