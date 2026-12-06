import 'package:flutter/material.dart';
import 'package:pillnote/app/app_services.dart';
import 'package:pillnote/models/medication.dart';
import 'package:pillnote/screen/features/pillinfo.dart';
import 'package:pillnote/screen/management/medication_form.dart';
import 'package:pillnote/screen/management/pill_group_edit.dart';
import 'package:pillnote/widgets/app_ui.dart';
import 'package:pillnote/widgets/common/unsaved_changes.dart';

class Pilmanagement extends StatefulWidget {
  const Pilmanagement({super.key, required this.pillId});
  final String pillId;
  @override
  State<Pilmanagement> createState() => _PilmanagementState();
}

class _PilmanagementState extends State<Pilmanagement> {
  Future<void> _edit(Map<String, dynamic> pill) async {
    await Navigator.push<MedicationFormResult>(
      context,
      MaterialPageRoute(
        builder: (_) => MedicationForm(pill: pill, editing: true),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _stock(Map<String, dynamic> pill) async {
    final changes = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      isDismissible: false,
      enableDrag: false,
      builder: (_) => _StockEditor(pill: pill),
    );
    if (changes == null) return;
    try {
      await AppServices.instance.medications.updatePill(widget.pillId, changes);
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showAppSnackBar('수량을 저장하지 못했어요. 다시 시도해 주세요.', error: true);
      }
    }
  }

  Future<void> _archive(Map<String, dynamic> pill) async {
    final archived = pill['archived'] == true;
    if (!archived) {
      final confirm = await showConfirmDialog(
        context,
        title: '이 약을 보관할까요?',
        message: '앞으로의 복용 일정에서 빠져요. 지난 기록과 약 정보는 남아 있고 언제든 다시 꺼낼 수 있어요.',
        confirmLabel: '보관',
      );
      if (!confirm) return;
    }
    try {
      await AppServices.instance.medications.archivePill(
        widget.pillId,
        !archived,
      );
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showAppSnackBar('보관 상태를 바꾸지 못했어요. 다시 시도해 주세요.', error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pill = AppServices.instance.medications
        .getPills()
        .where((p) => p['id'] == widget.pillId)
        .firstOrNull;
    if (pill == null) {
      return Scaffold(
        resizeToAvoidBottomInset: false,
        appBar: AppBar(title: const Text('내 약')),
        body: const Center(child: Text('약을 찾을 수 없어요.')),
      );
    }
    final groups = AppServices.instance.medications.getGroups();
    final times = Medication.times(pill['times']);
    final memberships = groups
        .where((g) => (g['pillIds'] as List? ?? []).contains(pill['id']))
        .toList();
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: PageScrollView(
        title: '내 약',
        compactHeading: true,
        showBackButton: true,
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
        children: [
          PillHeader(
            pill,
            titleSize: 25,
            manufacturerFallback: '직접 등록한 약',
            fullWidthImage: true,
          ),
          const SizedBox(height: 28),
          if (pill['archived'] == true) ...[
            const SoftPanel(
              child: KoreanText('보관 중인 약이에요. 지난 기록은 유지되며 홈의 복용 일정에는 표시되지 않아요.'),
            ),
            const SizedBox(height: 20),
          ],
          SectionLabel(
            '복용 일정',
            trailing: SectionAction('수정', onPressed: () => _edit(pill)),
          ),
          SoftPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  times.isEmpty ? '개별 일정이 없어요' : '매일 ${times.join(' · ')}',
                  style: TextStyle(
                    color: times.isEmpty ? muted : ink,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '한 번에 ${Medication.quantity((pill['dosage'] as num?) ?? 1)}${Medication.unit(pill)}',
                  style: const TextStyle(color: muted),
                ),
                if (pill['startDate'] != null) ...[
                  const SizedBox(height: 8),
                  KoreanText(
                    '${medicationDateLabel('${pill['startDate']}')}부터 · ${pill['endDate'] == null ? '계속 복용' : '${medicationDateLabel('${pill['endDate']}')}까지'}',
                    style: const TextStyle(color: muted, fontSize: 15),
                  ),
                ],
                if (Medication.isEnded(pill)) ...[
                  const SizedBox(height: 8),
                  const KoreanText(
                    '복용 기간이 끝났어요. 다시 복용하려면 기간을 수정해 주세요.',
                    style: TextStyle(color: warning),
                  ),
                ],
                if (memberships.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  const Divider(),
                  const SizedBox(height: 12),
                  ...memberships.map(
                    (g) => InkWell(
                      onTap: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                            builder: (_) => PillGroupEdit(group: g),
                          ),
                        );
                        if (mounted) setState(() {});
                      },
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 44),
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '${g['name']} · ${Medication.times(g['times']).join(' · ')}${Medication.isEnded(g) ? ' · 종료됨' : ''}',
                          style: TextStyle(
                            fontSize: textSecondary,
                            color: Medication.isEnded(g) ? muted : blue,
                            height: 1.7,
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (memberships.any((g) => !Medication.isEnded(g))) ...[
                    const SizedBox(height: 6),
                    const KoreanText(
                      '묶음 일정도 홈에 표시돼요. 같은 시간은 한 번만 체크해요.',
                      style: TextStyle(color: muted, fontSize: textSecondary),
                    ),
                  ],
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          SectionLabel(
            '남은 약',
            trailing: SectionAction(
              Medication.tracksStock(pill) ? '수량 수정' : '설정',
              onPressed: () => _stock(pill),
            ),
          ),
          SoftPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  Medication.tracksStock(pill)
                      ? '${Medication.quantity(pill['stock'] as num)}${Medication.unit(pill)} 남았어요'
                      : '수량을 관리하지 않고 있어요',
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                KoreanText(
                  Medication.isLowStock(pill)
                      ? '몇 회분 남지 않았어요. 보유 수량을 확인해 주세요.'
                      : '수량은 선택 사항이에요. 복용 체크는 언제든 가능해요.',
                  style: TextStyle(
                    color: Medication.isLowStock(pill) ? warning : muted,
                    fontSize: 15,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          const Divider(),
          ListRow(
            leading: const Icon(Icons.info_outline),
            title: '약 정보 · 복용 안내',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => Pillinfo(pillSEQ: widget.pillId, isLocal: true),
              ),
            ),
          ),
          ListRow(
            leading: Icon(
              pill['archived'] == true
                  ? Icons.unarchive_outlined
                  : Icons.archive_outlined,
            ),
            title: pill['archived'] == true ? '다시 관리하기' : '이 약 보관하기',
            subtitle: '지난 복용 기록을 유지해요.',
            trailing: const SizedBox.shrink(),
            onTap: () => _archive(pill),
            divider: false,
          ),
        ],
      ),
    );
  }
}

class _StockEditor extends StatefulWidget {
  const _StockEditor({required this.pill});
  final Map<String, dynamic> pill;
  @override
  State<_StockEditor> createState() => _StockEditorState();
}

class _StockEditorState extends State<_StockEditor> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _stock;
  late bool _tracking;
  late final bool _initialTracking;
  late final String _initialStock;
  @override
  void initState() {
    super.initState();
    _tracking = Medication.tracksStock(widget.pill);
    _stock = TextEditingController(
      text: _tracking ? Medication.quantity(widget.pill['stock'] as num) : '',
    );
    _initialTracking = _tracking;
    _initialStock = _stock.text;
  }

  @override
  void dispose() {
    _stock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => UnsavedChanges<Map<String, dynamic>>(
    hasChanges: () =>
        _tracking != _initialTracking || _stock.text != _initialStock,
    child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  '남은 약 수량',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                SettingSwitch(
                  title: '수량 관리',
                  value: _tracking,
                  onChanged: (value) => setState(() => _tracking = value),
                ),
                if (_tracking)
                  TextFormField(
                    controller: _stock,
                    onChanged: (_) => setState(() {}),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: '현재 보유 수량',
                      suffixText: Medication.unit(widget.pill),
                    ),
                    validator: (value) {
                      final n = num.tryParse(value?.trim() ?? '');
                      return n == null || !n.isFinite || n < 0
                          ? '0 이상의 수량을 입력해 주세요.'
                          : null;
                    },
                  ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: () {
                    if (!_form.currentState!.validate()) return;
                    Navigator.pop(context, {
                      'trackStock': _tracking,
                      'stock': _tracking ? num.parse(_stock.text.trim()) : null,
                    });
                  },
                  child: const Text('저장'),
                ),
                TextButton(
                  onPressed: () => Navigator.maybePop(context),
                  child: const Text('취소'),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
