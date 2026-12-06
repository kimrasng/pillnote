import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:pillnote/app/app_services.dart';
import 'package:pillnote/models/medication.dart';
import 'package:pillnote/screen/features/pillsearch.dart';
import 'package:pillnote/widgets/app_ui.dart';
import 'package:pillnote/widgets/schedule_fields.dart';
import 'package:pillnote/widgets/common/unsaved_changes.dart';

class PillGroupEdit extends StatefulWidget {
  const PillGroupEdit({super.key, this.group});
  final Map<String, dynamic>? group;
  @override
  State<PillGroupEdit> createState() => _PillGroupEditState();
}

class _PillGroupEditState extends State<PillGroupEdit> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final ScheduleDraft _schedule;
  late Set<String> _ids;
  bool _saving = false;
  String? _selectionError, _timeError;
  final _selectionKey = GlobalKey();
  final _timeKey = GlobalKey();
  late final String _initialDraft;

  String get _draft =>
      jsonEncode([_name.text, _ids.toList()..sort(), _schedule.data]);
  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: '${widget.group?['name'] ?? ''}');
    _schedule = ScheduleDraft(widget.group);
    _ids = (widget.group?['pillIds'] as List? ?? [])
        .map((id) => id.toString())
        .toSet();
    _initialDraft = _draft;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final validName = _form.currentState!.validate();
    setState(() {
      _selectionError = _ids.isEmpty ? '함께 복용할 약을 하나 이상 골라 주세요.' : null;
      _timeError = _schedule.times.isEmpty ? '복용 시간을 하나 이상 정해 주세요.' : null;
    });
    if (!validName || _selectionError != null || _timeError != null) {
      final key = _selectionError != null ? _selectionKey : _timeKey;
      if (validName) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && key.currentContext != null) {
            Scrollable.ensureVisible(
              key.currentContext!,
              duration: const Duration(milliseconds: 180),
            );
          }
        });
      }
      return;
    }
    setState(() => _saving = true);
    try {
      await AppServices.instance.medications.saveGroup({
        ...?widget.group,
        'name': _name.text.trim(),
        'pillIds': _ids.toList(),
        ..._schedule.data,
      });
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showAppSnackBar('약 묶음을 저장하지 못했어요. 다시 시도해 주세요.', error: true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    if (_saving) return;
    final confirmed = await showConfirmDialog(
      context,
      title: '약 묶음을 삭제할까요?',
      message: '묶음의 공통 일정만 삭제돼요. 포함된 약과 지난 복용 기록은 그대로 남아요.',
      confirmLabel: '삭제',
      destructive: true,
    );
    if (!confirmed || !mounted || _saving) return;
    setState(() => _saving = true);
    try {
      await AppServices.instance.medications.removeGroup(
        '${widget.group!['id']}',
      );
      if (mounted) Navigator.pop(context);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showAppSnackBar('약 묶음을 삭제하지 못했어요. 다시 시도해 주세요.', error: true);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pills = AppServices.instance.medications
        .getPills()
        .where((p) => p['archived'] != true || _ids.contains('${p['id']}'))
        .toList();
    return UnsavedChanges<void>(
      hasChanges: () => _draft != _initialDraft,
      busy: _saving,
      child: AbsorbPointer(
        absorbing: _saving,
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          body: Form(
            key: _form,
            onChanged: () => setState(() {}),
            child: PageScrollView(
              title: widget.group == null ? '약 묶음 만들기' : '약 묶음 수정',
              compactHeading: true,
              subtitle: '함께 복용하는 약과 공통 일정을 정해요.',
              showBackButton: true,
              trailing: widget.group == null
                  ? null
                  : IconButton(
                      tooltip: '묶음 삭제',
                      onPressed: _delete,
                      icon: const Icon(Icons.delete_outline),
                    ),
              children: [
                TextFormField(
                  controller: _name,
                  decoration: const InputDecoration(
                    labelText: '묶음 이름',
                    hintText: '예: 아침에 먹는 약',
                  ),
                  validator: (v) =>
                      v == null || v.trim().isEmpty ? '묶음 이름을 입력해 주세요.' : null,
                ),
                const SizedBox(height: 20),
                SectionLabel(
                  '포함할 약',
                  trailing: Text(
                    '${_ids.length}개 선택',
                    style: const TextStyle(color: blue, fontSize: 15),
                  ),
                ),
                if (pills.isEmpty)
                  SoftPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const KoreanText('내 약 상자에서 먼저 약을 추가해 주세요.'),
                        FilledButton.tonal(
                          onPressed: () async {
                            await Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => const Pillsearch(),
                              ),
                            );
                            if (mounted) setState(() {});
                          },
                          child: const Text('약 추가'),
                        ),
                      ],
                    ),
                  ),
                if (_selectionError != null)
                  Padding(
                    key: _selectionKey,
                    padding: const EdgeInsets.only(top: 8),
                    child: InlineError(_selectionError!),
                  ),
                ...pills.map(
                  (pill) => CheckboxListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: KoreanText(Medication.name(pill)),
                    subtitle: Text(
                      pill['archived'] == true
                          ? '보관 중 · 홈 일정에서 제외됨'
                          : '${pill['strength'] ?? pill['ENTP_NAME'] ?? ''}',
                    ),
                    value: _ids.contains('${pill['id']}'),
                    onChanged: (value) => setState(() {
                      if (value == true) {
                        _ids.add('${pill['id']}');
                        _selectionError = null;
                      } else {
                        _ids.remove('${pill['id']}');
                      }
                    }),
                  ),
                ),
                const SizedBox(height: 20),
                const SoftPanel(
                  child: KoreanText(
                    '묶음의 공통 일정이 개별 일정에 더해져요. 같은 약의 같은 시간은 한 번만 표시되고, 복용량은 각 약의 설정을 따라요.',
                    style: TextStyle(color: muted, height: 1.6),
                  ),
                ),
                const SizedBox(height: 16),
                ScheduleFields(
                  draft: _schedule,
                  showDosage: false,
                  timeError: _timeError,
                  timeErrorKey: _timeKey,
                  onChanged: () => setState(() {
                    if (_schedule.times.isNotEmpty) _timeError = null;
                  }),
                ),
              ],
            ),
          ),
          bottomNavigationBar: BottomAction(
            label: '약 묶음 저장',
            onPressed: _save,
            busy: _saving,
          ),
        ),
      ),
    );
  }
}
