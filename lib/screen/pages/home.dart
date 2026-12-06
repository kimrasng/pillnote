import 'dart:math' as math;
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pillnote/app/app_services.dart';
import 'package:pillnote/services/snapshot_sync_service.dart';
import 'package:pillnote/models/medication.dart';
import 'package:pillnote/screen/features/pillsearch.dart';
import 'package:pillnote/screen/management/pilmanagement.dart';
import 'package:pillnote/screen/pages/pill.dart';
import 'package:pillnote/widgets/app_ui.dart';
import 'package:pillnote/widgets/tab_visit.dart';

const _checkDuration = Duration(milliseconds: 240);

class Home extends StatefulWidget {
  const Home({super.key, this.onOpenMedicationBox});
  final VoidCallback? onOpenMedicationBox;
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  late final SnapshotSyncService _sync;
  final _dateScrollController = ScrollController();
  late DateTime _calendarStart;
  DateTime? _lastDialHaptic;
  Timer? _midnightTimer;
  static const _calendarDays = 21;
  static const _dateCardMargin = 6.0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sync = AppServices.instance.sync;
    _sync.addListener(_onSynced);
    _calendarStart = DateTime(_date.year, _date.month, _date.day - 10);
    _dateScrollController.addListener(_onDialScroll);
    _scheduleMidnightRefresh();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scrollToDate(animate: false);
    });
  }

  void _onSynced() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _midnightTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _sync.removeListener(_onSynced);
    _dateScrollController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _scheduleMidnightRefresh();
      setState(() {});
    }
  }

  void _scheduleMidnightRefresh() {
    _midnightTimer?.cancel();
    final now = DateTime.now();
    final midnight = DateTime(now.year, now.month, now.day + 1);
    _midnightTimer = Timer(midnight.difference(now), () {
      if (!mounted) return;
      setState(() {});
      _scheduleMidnightRefresh();
    });
  }

  DateTime _date = DateUtils.dateOnly(DateTime.now());
  final Set<String> _busy = {};

  Future<void> _open(Widget page) async {
    await Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => page),
    );
    if (mounted) setState(() {});
  }

  Future<void> _toggle(ScheduledDose dose, bool taken) async {
    if (_busy.contains(dose.key)) return;
    final date = Medication.dateKey(_date);
    if (taken) {
      HapticFeedback.lightImpact();
    } else {
      HapticFeedback.mediumImpact();
    }
    setState(() => _busy.add(dose.key));
    final intakes = AppServices.instance.intakes;
    var saved = false;
    try {
      if (taken) {
        await intakes.undoIntake(dose.pillId, dose.time, date: date);
      } else {
        await intakes.recordIntake(dose.pillId, dose.time, date: date);
      }
      saved = true;
    } catch (_) {
      // Reported below once the widget is known to be mounted.
    }
    if (!mounted) return;
    setState(() => _busy.remove(dose.key));
    if (!saved) {
      ScaffoldMessenger.of(
        context,
      ).showAppSnackBar(taken ? '복용 기록을 취소하지 못했어요.' : '복용 기록을 저장하지 못했어요.');
      return;
    }
    if (!taken) {
      ScaffoldMessenger.of(context).showAppSnackBar(
        '복용을 기록했어요.',
        actionLabel: '실행 취소',
        onAction: () async {
          try {
            await AppServices.instance.intakes.undoIntake(
              dose.pillId,
              dose.time,
              date: date,
            );
          } catch (_) {
            if (mounted) {
              ScaffoldMessenger.of(
                context,
              ).showAppSnackBar('복용 기록을 취소하지 못했어요. 다시 시도해 주세요.', error: true);
            }
          } finally {
            if (mounted) setState(() {});
          }
        },
      );
    }
  }

  bool _programmaticScroll = false;
  int? _dialIndex;

  void _selectDate(DateTime date) {
    if (_indexOf(date) < 0 || _indexOf(date) >= _calendarDays) {
      _calendarStart = DateTime(date.year, date.month, date.day - 10);
    }
    if (!DateUtils.isSameDay(date, _date)) HapticFeedback.mediumImpact();
    setState(() => _date = date);
    _scrollToDate();
  }

  double _itemExtent() =>
      _dateCardWidth(
        MediaQuery.sizeOf(context).width,
        MediaQuery.textScalerOf(context),
      ) +
      _dateCardMargin * 2;

  int _indexOf(DateTime date) => DateTime.utc(date.year, date.month, date.day)
      .difference(
        DateTime.utc(
          _calendarStart.year,
          _calendarStart.month,
          _calendarStart.day,
        ),
      )
      .inDays;

  void _onDialScroll() {
    if (_programmaticScroll || !_dateScrollController.hasClients) return;
    final index = (_dateScrollController.offset / _itemExtent()).round().clamp(
      0,
      _calendarDays - 1,
    );
    if (index == _dialIndex) return;
    _dialIndex = index;
    final now = DateTime.now();
    if (_lastDialHaptic == null ||
        now.difference(_lastDialHaptic!) >= const Duration(milliseconds: 60)) {
      _lastDialHaptic = now;
      HapticFeedback.heavyImpact();
    }
    setState(
      () => _date = DateTime(
        _calendarStart.year,
        _calendarStart.month,
        _calendarStart.day + index,
      ),
    );
  }

  Future<void> _scrollToDate({bool animate = true}) async {
    if (!_dateScrollController.hasClients) return;
    final position = _dateScrollController.position;
    final index = _indexOf(_date);
    _dialIndex = index;
    final offset = (index * _itemExtent()).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    _programmaticScroll = true;
    try {
      if (animate && !MediaQuery.disableAnimationsOf(context)) {
        await _dateScrollController.animateTo(
          offset,
          duration: const Duration(milliseconds: 400),
          curve: Curves.easeOutCubic,
        );
      } else {
        _dateScrollController.jumpTo(offset);
      }
    } finally {
      _programmaticScroll = false;
    }
  }

  double _dateCardWidth(double width, TextScaler scaler) => math.max(
    width * 0.156,
    scaler.scale(math.max(20, width * 0.048)) * 2 + 24,
  );

  Widget _buildCalendar(DateTime today) {
    final size = MediaQuery.sizeOf(context);
    final textScaler = MediaQuery.textScalerOf(context);
    final weekdayFontSize = math.max(15.0, size.width * 0.032);
    final dayFontSize = math.max(20.0, size.width * 0.048);
    final height = math.max(
      size.height * 0.13,
      textScaler.scale(weekdayFontSize) * 1.4 +
          textScaler.scale(dayFontSize) * 1.4 +
          46,
    );
    final itemExtent =
        _dateCardWidth(size.width, textScaler) + _dateCardMargin * 2;
    return SizedBox(
      height: height,
      child: ListView.builder(
        controller: _dateScrollController,
        scrollDirection: Axis.horizontal,
        physics: _DialSnapPhysics(
          itemExtent: itemExtent,
          parent: usesCupertinoStyle(context)
              ? const BouncingScrollPhysics()
              : const ClampingScrollPhysics(),
        ),
        padding: EdgeInsets.symmetric(
          horizontal: math.max(0, (size.width - itemExtent) / 2),
        ),
        itemExtent: itemExtent,
        itemCount: _calendarDays,
        itemBuilder: (context, index) {
          final day = DateTime(
            _calendarStart.year,
            _calendarStart.month,
            _calendarStart.day + index,
          );
          final selected = DateUtils.isSameDay(day, _date);
          final isToday = DateUtils.isSameDay(day, today);
          return Semantics(
            selected: selected,
            button: true,
            label: '${day.month}월 ${day.day}일${isToday ? ', 오늘' : ''}',
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: _dateCardMargin,
                vertical: 8,
              ),
              child: InkWell(
                onTap: () => _selectDate(day),
                borderRadius: BorderRadius.circular(20),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  decoration: BoxDecoration(
                    color: selected
                        ? blue
                        : isToday
                        ? blue.withValues(alpha: 0.05)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: selected
                          ? blue
                          : isToday
                          ? blue.withValues(alpha: 0.3)
                          : line,
                      width: 1.5,
                    ),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        ['월', '화', '수', '목', '금', '토', '일'][day.weekday - 1],
                        style: TextStyle(
                          color: selected ? Colors.white : muted,
                          fontSize: weekdayFontSize,
                          height: 1.4,
                          fontWeight: selected
                              ? FontWeight.bold
                              : FontWeight.normal,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${day.day}',
                        style: TextStyle(
                          color: selected ? Colors.white : ink,
                          fontWeight: FontWeight.bold,
                          fontSize: dayFontSize,
                          height: 1.4,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    TabVisit.watch(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final today = DateUtils.dateOnly(DateTime.now());
    if (_indexOf(today) < 0 || _indexOf(today) >= _calendarDays) {
      _calendarStart = DateTime(today.year, today.month, today.day - 10);
      _date = today;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrollToDate(animate: false);
      });
    }
    final isToday = DateUtils.isSameDay(_date, today);
    final future = _date.isAfter(today);
    final plan = AppServices.instance.dailyDosePlan(_date);
    final pills = AppServices.instance.medications.getPills();
    final doses = plan.doses;
    final completed = plan.completed;
    final pending = plan.pending;
    final next = plan.next;
    final progress = plan.progress;
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: PageScrollView(
        title: isToday ? '오늘의 복용' : '복용 기록',
        subtitle: isToday ? '한 번의 체크로, 꾸준한 하루를 만들어요.' : '날짜별 일정과 복용 기록을 확인해요.',
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              '${_date.year}년 ${_date.month}월',
              style: const TextStyle(
                color: muted,
                fontSize: 16,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          _buildCalendar(today),
          AnimatedSize(
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: AnimatedSwitcher(
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween(
                    begin: const Offset(0, -0.3),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              ),
              child: isToday
                  ? const SizedBox(key: ValueKey('today'), height: 24)
                  : Padding(
                      key: const ValueKey('go-today'),
                      padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
                      child: Center(
                        child: FilledButton.tonal(
                          onPressed: () => _selectDate(today),
                          style: FilledButton.styleFrom(
                            foregroundColor: blue,
                            backgroundColor: blue.withValues(alpha: 0.1),
                            minimumSize: const Size(0, 44),
                            padding: const EdgeInsets.symmetric(horizontal: 24),
                          ),
                          child: const Text(
                            '오늘로 돌아가기',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                    ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              children: [
                if (doses.isNotEmpty)
                  SoftPanel(
                    color: blueWash,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AnimatedSwitcher(
                          duration: reduceMotion
                              ? Duration.zero
                              : const Duration(milliseconds: 200),
                          layoutBuilder: (current, previous) => Stack(
                            alignment: Alignment.topLeft,
                            children: [...previous, ?current],
                          ),
                          child: Text(
                            next == null
                                ? '예정된 복용을 모두 마쳤어요'
                                : future
                                ? '예정된 복용'
                                : '다음으로 확인할 복용',
                            key: ValueKey(
                              next == null ? 'done' : (future ? 'f' : 'n'),
                            ),
                            style: const TextStyle(
                              color: blue,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        AnimatedSize(
                          duration: reduceMotion
                              ? Duration.zero
                              : const Duration(milliseconds: 260),
                          curve: Curves.easeOutCubic,
                          alignment: Alignment.topLeft,
                          child: AnimatedSwitcher(
                            duration: reduceMotion
                                ? Duration.zero
                                : const Duration(milliseconds: 260),
                            layoutBuilder: (current, previous) => Stack(
                              alignment: Alignment.topLeft,
                              children: [...previous, ?current],
                            ),
                            transitionBuilder: (child, animation) =>
                                FadeTransition(
                                  opacity: animation,
                                  child: SlideTransition(
                                    position: Tween(
                                      begin: const Offset(0, 0.15),
                                      end: Offset.zero,
                                    ).animate(animation),
                                    child: child,
                                  ),
                                ),
                            child: next == null
                                ? KoreanText(
                                    isToday
                                        ? '오늘도 잘 챙기셨어요'
                                        : future
                                        ? '예정된 복용이 없어요'
                                        : '이날의 복용을 모두 기록했어요',
                                    key: ValueKey('all-done'),
                                    style: const TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.w700,
                                      height: 1.4,
                                    ),
                                  )
                                : Column(
                                    key: ValueKey('next-${next.key}'),
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        next.time,
                                        style: const TextStyle(
                                          fontSize: 20,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      KoreanText(
                                        Medication.name(next.pill),
                                        key: const ValueKey('next-dose-name'),
                                        style: const TextStyle(
                                          fontSize: 20,
                                          fontWeight: FontWeight.w700,
                                          height: 1.4,
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                        const SizedBox(height: 16),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Semantics(
                            container: true,
                            child: TweenAnimationBuilder<double>(
                              tween: Tween(end: progress),
                              duration: reduceMotion
                                  ? Duration.zero
                                  : const Duration(milliseconds: 450),
                              curve: Curves.easeOutCubic,
                              builder: (context, value, _) =>
                                  LinearProgressIndicator(
                                    semanticsLabel:
                                        '복용 진행, ${completed.length}/${doses.length}회 완료',
                                    value: value,
                                    minHeight: 6,
                                    backgroundColor: blueTint,
                                    color: blue,
                                  ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${completed.length} / ${doses.length}회 완료',
                          style: const TextStyle(color: muted, fontSize: 15),
                        ),
                      ],
                    ),
                  ),
                if (doses.isEmpty)
                  EmptyState(
                    title: pills.isEmpty ? '복용할 약을 등록해요' : '이날의 복용 일정이 없어요',
                    description: pills.isEmpty
                        ? '약을 추가하고 시간을 정하면\n오늘의 복용이 여기에 표시돼요.'
                        : '내 약 상자에서 약의 일정을 설정하거나\n새로운 약을 등록해 주세요.',
                    action: Column(
                      children: [
                        FilledButton.icon(
                          onPressed: pills.isEmpty
                              ? () => _open(const Pillsearch())
                              : () {
                                  if (widget.onOpenMedicationBox != null) {
                                    widget.onOpenMedicationBox!();
                                  } else {
                                    _open(const Pill());
                                  }
                                },
                          icon: Icon(
                            pills.isEmpty
                                ? Icons.add
                                : Icons.medication_outlined,
                          ),
                          label: Text(
                            pills.isEmpty ? '약 등록하기' : '내 약 상자에서 일정 설정',
                          ),
                        ),
                        if (pills.isNotEmpty)
                          TextButton(
                            onPressed: () => _open(const Pillsearch()),
                            child: const Text('새 약 등록'),
                          ),
                      ],
                    ),
                  ),
                if (pending.isNotEmpty) ...[
                  SectionLabel(
                    future ? '복용 예정' : '확인할 복용',
                    trailing: Text(
                      '${pending.length}회',
                      style: const TextStyle(color: muted, fontSize: 15),
                    ),
                  ),
                  ..._doseRows(pending, false, future),
                ],
                if (completed.isNotEmpty) ...[
                  SectionLabel(
                    '복용 완료',
                    trailing: Text(
                      '${completed.length}회',
                      style: const TextStyle(color: muted, fontSize: 15),
                    ),
                  ),
                  ..._doseRows(completed, true, future),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _doseRows(List<ScheduledDose> doses, bool taken, bool future) {
    String? lastTime;
    return doses.map((dose) {
      final showTime = lastTime != dose.time;
      lastTime = dose.time;
      final dosage = (dose.pill['dosage'] as num?) ?? 1;
      return Column(
        key: ValueKey('row-${dose.key}-$taken'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showTime)
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 4),
              child: Text(
                dose.time,
                style: TextStyle(
                  color: taken ? muted : ink,
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),
            ),
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () => _open(Pilmanagement(pillId: dose.pillId)),
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Row(
                      children: [
                        PillAvatar(dose.pill, size: 42),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              KoreanText(
                                Medication.name(dose.pill),
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 17,
                                  color: taken ? muted : ink,
                                  height: 1.4,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${Medication.quantity(dosage)}${Medication.unit(dose.pill)}${dose.groups.isEmpty ? '' : ' · ${dose.groups.join(' · ')}'}',
                                style: const TextStyle(
                                  color: muted,
                                  fontSize: 15,
                                ),
                              ),
                              if (future)
                                const Text(
                                  '예정일에 체크',
                                  style: TextStyle(color: muted, fontSize: 13),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Semantics(
                container: true,
                excludeSemantics: true,
                enabled: !future && !_busy.contains(dose.key),
                onTap: future || _busy.contains(dose.key)
                    ? null
                    : () => _toggle(dose, taken),
                label:
                    '${Medication.name(dose.pill)} ${dose.time} ${taken ? '복용 취소' : '복용 체크'}',
                hint: future ? '예정일에 체크할 수 있어요' : null,
                button: true,
                child: _DoseCheckButton(
                  key: ValueKey('dose-${dose.key}'),
                  checked: taken,
                  enabled: !future && !_busy.contains(dose.key),
                  future: future,
                  tooltip: taken
                      ? '복용 취소'
                      : future
                      ? '예정일에 체크할 수 있어요'
                      : '복용 체크',
                  onPressed: () => _toggle(dose, taken),
                ),
              ),
            ],
          ),
          const Divider(),
        ],
      );
    }).toList();
  }
}

/// A round check that fills in place when a dose is recorded.
class _DoseCheckButton extends StatefulWidget {
  const _DoseCheckButton({
    super.key,
    required this.checked,
    required this.enabled,
    required this.future,
    required this.tooltip,
    required this.onPressed,
  });
  final bool checked, enabled, future;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  State<_DoseCheckButton> createState() => _DoseCheckButtonState();
}

class _DoseCheckButtonState extends State<_DoseCheckButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _checkDuration,
    value: widget.checked ? 1 : 0,
  );

  @override
  void didUpdateWidget(covariant _DoseCheckButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.checked == oldWidget.checked) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = widget.checked ? 1 : 0;
    } else if (widget.checked) {
      _controller.forward();
    } else {
      _controller.animateBack(
        0,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final idle = widget.future ? controlBorder : muted;
    return Tooltip(
      message: widget.tooltip,
      child: InkResponse(
        onTap: widget.enabled ? widget.onPressed : null,
        radius: 26,
        child: SizedBox.square(
          dimension: 48,
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final t = _controller.value;
              final fill = Curves.easeOut.transform((t / .5).clamp(0, 1));
              final check = Curves.easeOutCubic.transform(
                ((t - .25) / .75).clamp(0, 1),
              );
              final scale = 1 - .06 * math.sin(math.pi * t);
              return Center(
                child: Transform.scale(
                  scale: scale,
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color.lerp(Colors.transparent, blue, fill),
                      border: Border.all(
                        color: Color.lerp(idle, blue, fill)!,
                        width: 2,
                      ),
                    ),
                    child: CustomPaint(painter: _CheckPainter(progress: check)),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _CheckPainter extends CustomPainter {
  const _CheckPainter({required this.progress});
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;
    final path = Path()
      ..moveTo(size.width * .27, size.height * .52)
      ..lineTo(size.width * .43, size.height * .68)
      ..lineTo(size.width * .74, size.height * .36);
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * progress),
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_CheckPainter oldDelegate) =>
      oldDelegate.progress != progress;
}

class _DialSnapPhysics extends ScrollPhysics {
  const _DialSnapPhysics({required this.itemExtent, super.parent});
  final double itemExtent;

  @override
  _DialSnapPhysics applyTo(ScrollPhysics? ancestor) =>
      _DialSnapPhysics(itemExtent: itemExtent, parent: buildParent(ancestor));

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if (position.outOfRange) {
      return super.createBallisticSimulation(position, velocity);
    }
    final current = (position.pixels / itemExtent).round();
    final steps = ((velocity * 0.1) / itemExtent).round().clamp(-3, 3);
    final target = ((current + steps) * itemExtent).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if ((target - position.pixels).abs() < toleranceFor(position).distance &&
        velocity.abs() < toleranceFor(position).velocity) {
      return null;
    }
    return ScrollSpringSimulation(
      SpringDescription.withDampingRatio(mass: 1.6, stiffness: 260, ratio: 1),
      position.pixels,
      target,
      velocity * 0.4,
      tolerance: toleranceFor(position),
    );
  }

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) =>
      super.applyPhysicsToUserOffset(position, offset * 0.65);

  @override
  bool get allowImplicitScrolling => false;
}
