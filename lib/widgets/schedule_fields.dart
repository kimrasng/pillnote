import 'package:flutter/cupertino.dart' show CupertinoDatePickerMode;
import 'package:flutter/material.dart';
import 'package:pillnote/models/medication.dart';
import 'package:pillnote/widgets/app_ui.dart';

class ScheduleDraft {
  ScheduleDraft([Map<String, dynamic>? item]) {
    start = DateTime.tryParse('${item?['startDate']}') ?? DateTime.now();
    end = DateTime.tryParse('${item?['endDate']}');
    times = Medication.times(item?['times']);
    dosage = ((item?['dosage'] as num?) ?? 1).toDouble();
  }
  late DateTime start;
  DateTime? end;
  late List<String> times;
  late double dosage;
  Map<String, dynamic> get data => {
    'startDate': Medication.dateKey(start),
    'endDate': end == null ? null : Medication.dateKey(end!),
    'times': times,
    'dosage': dosage,
  };
}

class ScheduleFields extends StatefulWidget {
  const ScheduleFields({
    super.key,
    required this.draft,
    this.showDosage = true,
    this.showTimes = true,
    this.showPeriod = true,
    this.unit = '정',
    this.compactPeriod = false,
    this.preferEndDate = false,
    this.onUnitChanged,
    this.onChanged,
    this.timeError,
    this.timeErrorKey,
  });
  final String? timeError;
  final GlobalKey? timeErrorKey;
  final ScheduleDraft draft;
  final bool showDosage;
  final bool showTimes, showPeriod;
  final String unit;
  final bool compactPeriod;
  final bool preferEndDate;
  final ValueChanged<String>? onUnitChanged;
  final VoidCallback? onChanged;
  @override
  State<ScheduleFields> createState() => _ScheduleFieldsState();
}

class _ScheduleFieldsState extends State<ScheduleFields> {
  ScheduleDraft get draft => widget.draft;

  Future<void> _pickDate(bool isEnd) async {
    final initial = DateUtils.dateOnly(
      isEnd ? (draft.end ?? draft.start) : draft.start,
    );
    final first = isEnd ? DateUtils.dateOnly(draft.start) : DateTime(2000);
    final last = DateTime(2100);
    final picked = usesCupertinoStyle(context)
        ? await showCupertinoDateTimePicker(
            context,
            mode: CupertinoDatePickerMode.date,
            initial: initial,
            minimum: first,
            maximum: last,
          ).then((value) => value == null ? null : DateUtils.dateOnly(value))
        : await showDatePicker(
            context: context,
            initialDate: initial,
            firstDate: first,
            lastDate: last,
          );
    if (picked == null || !mounted) return;
    setState(() {
      if (isEnd) {
        draft.end = picked;
      } else {
        draft.start = picked;
        if (draft.end != null && draft.end!.isBefore(picked)) {
          draft.end = picked;
        }
      }
    });
    widget.onChanged?.call();
  }

  Future<void> _pickTime([String? old]) async {
    final pieces = (old ?? '08:00').split(':');
    final initial = TimeOfDay(
      hour: int.parse(pieces[0]),
      minute: int.parse(pieces[1]),
    );
    final TimeOfDay? picked;
    if (usesCupertinoStyle(context)) {
      final now = DateTime.now();
      final value = await showCupertinoDateTimePicker(
        context,
        mode: CupertinoDatePickerMode.time,
        initial: DateTime(
          now.year,
          now.month,
          now.day,
          initial.hour,
          initial.minute,
        ),
      );
      picked = value == null ? null : TimeOfDay.fromDateTime(value);
    } else {
      picked = await showTimePicker(context: context, initialTime: initial);
    }
    if (picked == null || !mounted) return;
    final time = picked;
    setState(() {
      if (old != null) draft.times.remove(old);
      draft.times = Medication.times([
        ...draft.times,
        '${time.hour}:${time.minute.toString().padLeft(2, '0')}',
      ]);
    });
    widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (widget.showTimes) ...[
        const SectionLabel('복용 시간'),
        const KoreanText('매일 복용할 시간을 선택해 주세요.', style: TextStyle(color: muted)),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ...draft.times.map(
              (time) => InputChip(
                label: Text(time),
                onPressed: () => _pickTime(time),
                onDeleted: () {
                  setState(() => draft.times.remove(time));
                  widget.onChanged?.call();
                },
                deleteButtonTooltipMessage: '$time 삭제',
              ),
            ),
            ActionChip(
              avatar: const Icon(Icons.add, size: 18),
              label: const Text('시간 추가'),
              onPressed: _pickTime,
            ),
          ],
        ),
      ],
      if (widget.timeError != null)
        Padding(
          key: widget.timeErrorKey,
          padding: const EdgeInsets.only(top: 8),
          child: InlineError(widget.timeError!),
        ),
      if (widget.showDosage) ...[
        const SizedBox(height: 20),
        TextFormField(
          initialValue: Medication.quantity(draft.dosage),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: '한 번에 복용할 수량',
            suffixText: widget.unit,
          ),
          validator: (value) {
            final n = double.tryParse(value ?? '');
            return n == null || !n.isFinite || n <= 0
                ? '0보다 큰 수량을 입력해 주세요.'
                : null;
          },
          onChanged: (value) {
            draft.dosage = double.tryParse(value) ?? 0;
            widget.onChanged?.call();
          },
        ),
        if (widget.onUnitChanged != null) ...[
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: widget.unit,
            items: {'정', '캡슐', '포', 'mL', '회', widget.unit}
                .map((unit) => DropdownMenuItem(value: unit, child: Text(unit)))
                .toList(),
            onChanged: (value) => widget.onUnitChanged!(value!),
            decoration: const InputDecoration(labelText: '복용 단위'),
          ),
        ],
      ],
      if (widget.showPeriod && (widget.showTimes || widget.showDosage))
        const SizedBox(height: 20),
      if (widget.showPeriod && widget.compactPeriod)
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          shape: const Border(),
          collapsedShape: const Border(),
          title: const Text('복용 기간'),
          subtitle: Text(
            '${medicationDateLabel(Medication.dateKey(draft.start))}부터 · '
            '${draft.end == null ? '종료일 없이' : '${medicationDateLabel(Medication.dateKey(draft.end!))}까지'}',
          ),
          children: _periodFields(),
        )
      else if (widget.showPeriod) ...[
        const SectionLabel('복용 기간'),
        ..._periodFields(),
      ],
    ],
  );

  List<Widget> _periodFields() => [
    ListTile(
      contentPadding: EdgeInsets.zero,
      title: const Text('시작일'),
      subtitle: Text(medicationDateLabel(Medication.dateKey(draft.start))),
      trailing: const Icon(Icons.calendar_today_outlined, size: 20),
      onTap: () => _pickDate(false),
    ),
    if (!widget.preferEndDate)
      SettingSwitch(
        title: '종료일 없이 계속 복용',
        value: draft.end == null,
        onChanged: (ongoing) {
          setState(
            () => draft.end = ongoing ? null : DateUtils.dateOnly(draft.start),
          );
          widget.onChanged?.call();
        },
      ),
    if (widget.preferEndDate || draft.end != null)
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('종료일'),
        subtitle: Text(
          draft.end == null
              ? '종료일 없이 계속 복용'
              : medicationDateLabel(Medication.dateKey(draft.end!)),
        ),
        trailing: const Icon(Icons.calendar_today_outlined, size: 20),
        onTap: () => _pickDate(true),
      ),
    if (widget.preferEndDate)
      Align(
        alignment: Alignment.centerLeft,
        child: draft.end == null
            ? TextButton(
                onPressed: () => _pickDate(true),
                child: const Text('복용 종료일 선택'),
              )
            : TextButton(
                onPressed: () {
                  setState(() => draft.end = null);
                  widget.onChanged?.call();
                },
                child: const Text('종료일 없이 계속 복용'),
              ),
      ),
  ];
}
