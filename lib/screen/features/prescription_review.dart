import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pillnote/app/app_services.dart';
import 'package:pillnote/models/medication.dart';
import 'package:pillnote/repositories/medication_repository.dart';
import 'package:pillnote/screen/features/pillinfo.dart';
import 'package:pillnote/services/api_client.dart';
import 'package:pillnote/services/prescription_ocr_service.dart';
import 'package:pillnote/widgets/app_ui.dart';
import 'package:pillnote/widgets/common/unsaved_changes.dart';
import 'package:pillnote/widgets/schedule_fields.dart';

Future<PrescriptionImageSource?> choosePrescriptionPhoto(
  BuildContext context,
) => showModalBottomSheet<PrescriptionImageSource>(
  context: context,
  builder: (context) => SafeArea(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: const Icon(Icons.photo_camera_outlined),
          title: const Text('카메라로 촬영'),
          onTap: () => Navigator.pop(context, PrescriptionImageSource.camera),
        ),
        ListTile(
          leading: const Icon(Icons.photo_library_outlined),
          title: const Text('앨범에서 사진 선택'),
          onTap: () => Navigator.pop(context, PrescriptionImageSource.gallery),
        ),
      ],
    ),
  ),
);

class PrescriptionReview extends StatefulWidget {
  const PrescriptionReview({
    super.key,
    required this.service,
    required this.source,
    this.repository,
    this.now,
  });

  final PrescriptionScanService service;
  final PrescriptionImageSource source;
  final MedicationRepository? repository;
  final DateTime Function()? now;

  @override
  State<PrescriptionReview> createState() => _PrescriptionReviewState();
}

class _PrescriptionReviewState extends State<PrescriptionReview> {
  final _groupName = TextEditingController();
  final _period = ScheduleDraft();
  final List<_ReviewItem> _pendingDispose = [];
  List<_ReviewItem> _items = [];
  String? _path, _error, _aiNotice;
  bool _loading = true,
      _picking = false,
      _matching = false,
      _analyzingWithAi = false,
      _canRetryRemoteAi = false,
      _aiNoticeIsError = false,
      _dirty = false,
      _saving = false;
  bool? _groupOverride;
  int _loadGeneration = 0;

  List<_ReviewItem> get _selected =>
      _items.where((item) => item.included).toList();
  bool get _asGroup =>
      _selected.isNotEmpty && (_groupOverride ?? (_selected.length >= 2));
  bool get _commonTimes {
    final selected = _selected;
    return _asGroup &&
        selected.every(
          (item) =>
              listEquals(item.schedule.times, selected.first.schedule.times),
        );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load(source: widget.source, initial: true);
    });
  }

  @override
  void dispose() {
    _disposePendingItems();
    for (final item in _items) {
      item.dispose();
    }
    _groupName.dispose();
    super.dispose();
  }

  void _disposePendingItems() {
    for (final item in _pendingDispose) {
      item.dispose();
    }
    _pendingDispose.clear();
  }

  void _clearItems() {
    if (_items.isNotEmpty) {
      _pendingDispose.addAll(_items);
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _disposePendingItems(),
      );
    }
    _items = [];
    _groupOverride = null;
    _dirty = false;
  }

  void _replaceItems(
    List<PrescriptionScanItem> items, {
    required bool matching,
  }) {
    final now = (widget.now ?? DateTime.now)();
    final maxDays = items
        .map((item) => item.parsed.days ?? 0)
        .fold(0, (a, b) => a > b ? a : b);
    _clearItems();
    _items = items.map(_ReviewItem.new).toList();
    _groupName.text = '${now.month}월 ${now.day}일 처방약';
    _period.start = DateUtils.dateOnly(now);
    final duration = maxDays > 0 ? maxDays : 3;
    _period.end = DateTime(now.year, now.month, now.day + duration - 1);
    _loading = false;
    _matching = matching;
  }

  bool _matchesPreliminary(List<PrescriptionScanItem> items) =>
      _items.length == items.length &&
      _items.indexed.every(
        (entry) =>
            entry.$2.scan.parsed.normalizedName ==
            items[entry.$1].parsed.normalizedName,
      );

  static String _platformErrorMessage(PlatformException error) =>
      switch (error.code) {
        'camera_access_denied' || 'camera_access_restricted' =>
          '카메라 접근을 허용한 뒤 다시 촬영해 주세요. 앨범에서도 사진을 선택할 수 있어요.',
        'photo_access_denied' ||
        'photo_access_restricted' => '사진 보관함 접근을 허용한 뒤 다시 선택해 주세요.',
        'no_available_camera' => '카메라를 사용할 수 없어요. 앨범에서 사진을 선택해 주세요.',
        'UNSUPPORTED_OS_VERSION' ||
        'INVALID_IMAGE' ||
        'OCR_FAILED' => error.message ?? '사진을 읽지 못했어요.',
        _ => '사진을 열지 못했어요. 다시 촬영하거나 선택해 주세요.',
      };

  void _handlePickError(String message) {
    if (!mounted) return;
    setState(() {
      if (_items.isNotEmpty && _error == null) {
        _aiNotice = message;
        _aiNoticeIsError = true;
      } else {
        _loadGeneration++;
        _clearItems();
        _path = null;
        _canRetryRemoteAi = false;
        _aiNotice = null;
        _aiNoticeIsError = false;
        _error = message;
        _loading = false;
        _matching = false;
        _analyzingWithAi = false;
      }
    });
  }

  void _handleScanError(
    String message, {
    required bool preserveItems,
    required bool previousCanRetryRemoteAi,
  }) {
    setState(() {
      if (preserveItems) {
        _canRetryRemoteAi = previousCanRetryRemoteAi;
        _aiNotice = message;
        _aiNoticeIsError = true;
      } else {
        _clearItems();
        _canRetryRemoteAi = false;
        _aiNotice = null;
        _aiNoticeIsError = false;
        _error = message;
      }
    });
  }

  Future<void> _load({
    PrescriptionImageSource? source,
    bool forceRemoteAi = false,
    bool initial = false,
  }) async {
    if ((!initial && _loading) || _picking || _saving) return;
    if (source != null) {
      _picking = true;
      String? selected;
      try {
        selected = await widget.service.pickImage(source);
      } on PlatformException catch (error) {
        _handlePickError(_platformErrorMessage(error));
        return;
      } catch (_) {
        _handlePickError('사진을 처리하지 못했어요. 다시 시도해 주세요.');
        return;
      } finally {
        _picking = false;
      }
      if (!mounted) return;
      if (selected == null) {
        if (_path == null && _error == null) Navigator.pop(context);
        return;
      }
      _path = selected;
    }

    final path = _path;
    if (path == null) return;
    final generation = ++_loadGeneration;
    final hadItems = source == null && _items.isNotEmpty;
    final previousCanRetryRemoteAi = _canRetryRemoteAi;
    setState(() {
      if (source != null) _clearItems();
      _loading = true;
      _matching = false;
      _analyzingWithAi = forceRemoteAi;
      _canRetryRemoteAi = false;
      _error = null;
      _aiNotice = null;
      _aiNoticeIsError = false;
    });
    try {
      var showedPreliminary = false;
      final items = await widget.service.scan(
        path,
        forceRemoteAi: forceRemoteAi,
        onPreliminary: (preliminary) {
          if (!mounted || generation != _loadGeneration) return;
          showedPreliminary = true;
          setState(() => _replaceItems(preliminary, matching: true));
        },
        onRemoteAi: () {
          if (!mounted || generation != _loadGeneration) return;
          setState(() => _analyzingWithAi = true);
        },
        onRemoteAiFallback: (message) {
          if (!mounted || generation != _loadGeneration) return;
          setState(() {
            _aiNotice = message;
            _aiNoticeIsError = true;
          });
        },
        onRemoteAiAvailable: (available) {
          if (!mounted || generation != _loadGeneration) return;
          setState(() => _canRetryRemoteAi = available);
        },
      );
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        if (forceRemoteAi && items.isEmpty && hadItems) {
          _matching = false;
          _canRetryRemoteAi = false;
          _aiNotice = 'AI 정밀 분석에서 추가로 찾은 약이 없어 기존 인식 결과를 유지했어요.';
          _aiNoticeIsError = false;
        } else if (showedPreliminary && _matchesPreliminary(items)) {
          for (final (index, item) in items.indexed) {
            _items[index].applyMatch(item);
          }
          _matching = false;
        } else {
          _replaceItems(items, matching: false);
        }
      });
    } on PrescriptionAiFailure catch (error) {
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _canRetryRemoteAi = error.retryable;
          _aiNotice = error.message;
          _aiNoticeIsError = true;
        });
      }
    } on PlatformException catch (error) {
      if (mounted && generation == _loadGeneration) {
        _handleScanError(
          _platformErrorMessage(error),
          preserveItems: forceRemoteAi && hadItems,
          previousCanRetryRemoteAi: previousCanRetryRemoteAi,
        );
      }
    } catch (_) {
      if (mounted && generation == _loadGeneration) {
        _handleScanError(
          '사진을 처리하지 못했어요. 다시 시도해 주세요.',
          preserveItems: forceRemoteAi && hadItems,
          previousCanRetryRemoteAi: previousCanRetryRemoteAi,
        );
      }
    } finally {
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _loading = false;
          _matching = false;
          _analyzingWithAi = false;
        });
      }
    }
  }

  Future<void> _chooseAgain() async {
    if (_loading || _picking || _saving) return;
    final source = await choosePrescriptionPhoto(context);
    if (source == null || !mounted) return;
    if (_dirty && _items.isNotEmpty) {
      final discard = await showConfirmDialog(
        context,
        title: '새 사진으로 다시 읽을까요?',
        message: '현재 인식 결과에 수정한 내용은 사라져요.',
        cancelLabel: '계속 수정',
        confirmLabel: '사진 바꾸기',
      );
      if (!discard || !mounted) return;
    }
    await _load(source: source);
  }

  Future<void> _analyzeWithRemoteAi() async {
    if (_loading || _picking || _saving || _matching || _path == null) return;
    if (_dirty && _items.isNotEmpty) {
      final discard = await showConfirmDialog(
        context,
        title: 'AI 정밀 분석을 다시 진행할까요?',
        message: '새 분석 결과가 적용되면 현재 수정한 내용은 사라져요.',
        cancelLabel: '계속 수정',
        confirmLabel: '다시 분석',
      );
      if (!discard || !mounted) return;
    }
    await _load(forceRemoteAi: true);
  }

  void _edit([VoidCallback? change]) => setState(() {
    change?.call();
    _dirty = true;
  });

  Future<void> _chooseDrug(_ReviewItem item) async {
    final choice = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _DrugChoiceSheet(item: item, service: widget.service),
    );
    if (choice != null && mounted) {
      _edit(() {
        item.drug = choice;
        item.choiceMade = true;
      });
    }
  }

  void _message(String text) =>
      ScaffoldMessenger.of(context).showAppSnackBar(text);

  Future<void> _save() async {
    final selected = _selected;
    if (_saving || selected.isEmpty) return;
    for (final item in selected) {
      final stock = item.stockValue;
      if (!item.schedule.dosage.isFinite ||
          item.schedule.dosage <= 0 ||
          (item.trackStock &&
              (stock == null || !stock.isFinite || stock < 0))) {
        _message('${Medication.name(item.drug)}의 복용량과 보유 수량을 확인해 주세요.');
        return;
      }
    }
    final groupName = _groupName.text.trim();
    if (_asGroup && groupName.isEmpty) {
      _message('약 묶음 이름을 입력해 주세요.');
      return;
    }
    final start = Medication.dateKey(_period.start);
    final end = _period.end == null ? null : Medication.dateKey(_period.end!);
    final commonTimes = _commonTimes;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _saving = true);
    try {
      final repository = widget.repository ?? AppServices.instance.medications;
      final dataGeneration = repository.dataGeneration;
      final pills = await Future.wait([
        for (final item in selected)
          _batchInput(item, start: start, end: end, commonTimes: commonTimes),
      ]);
      if (!mounted) return;
      if (repository.dataGeneration != dataGeneration) {
        _message('계정이 바뀌었어요. 약을 다시 등록해 주세요.');
        return;
      }
      final result = await repository.addPillsBatch(
        pills: pills,
        group: _asGroup
            ? BatchGroupInput(
                name: groupName,
                startDate: commonTimes ? start : null,
                endDate: commonTimes ? end : null,
                times: commonTimes ? selected.first.schedule.times : const [],
              )
            : null,
      );
      if (!mounted) return;
      if (result.pillIds.isEmpty) {
        _message('계정이 바뀌었어요. 약을 다시 등록해 주세요.');
        return;
      }
      _message('${result.pillIds.length}개의 약을 등록했어요.');
      Navigator.pop(context, true);
    } catch (_) {
      if (mounted) _message('약을 저장하지 못했어요. 다시 시도해 주세요.');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<BatchPillInput> _batchInput(
    _ReviewItem item, {
    required String start,
    required String? end,
    required bool commonTimes,
  }) async {
    final drug = await widget.service.enrichDrug(item.drug);
    return BatchPillInput(
      pill: {
        ...drug,
        'strength': item.scan.parsed.strength ?? '',
        'unit': item.unit,
        'startDate': start,
        'endDate': end,
        'times': commonTimes ? <String>[] : item.schedule.times,
        'dosage': item.schedule.dosage,
      },
      stock: item.trackStock ? item.stockValue : null,
    );
  }

  @override
  Widget build(BuildContext context) => UnsavedChanges<bool>(
    hasChanges: () => _dirty,
    busy: _saving,
    child: Scaffold(
      body: AbsorbPointer(
        absorbing: _saving,
        child: PageScrollView(
          title: '처방전 확인',
          compactHeading: true,
          showBackButton: true,
          children: _content(),
        ),
      ),
      bottomNavigationBar: !_loading && _error == null && _items.isNotEmpty
          ? BottomAction(
              label: _matching
                  ? '약 정보 확인 중...'
                  : '${_selected.length}개 약 한 번에 등록',
              onPressed: _matching || _selected.isEmpty ? null : _save,
              busy: _saving || _matching,
            )
          : null,
    ),
  );

  List<Widget> _content() {
    if (_loading) {
      return [
        const SizedBox(height: 40),
        const Center(
          child: CircularProgressIndicator(semanticsLabel: '처방전 인식 중'),
        ),
        const SizedBox(height: 16),
        Center(
          child: KoreanText(
            _analyzingWithAi
                ? 'AI로 처방전을 정밀 분석하고 있어요...'
                : '처방전에서 약과 복약안내를 분석하고 있어요...',
          ),
        ),
      ];
    }
    if (_error case final error?) {
      return [
        ErrorNotice(message: error, onRetry: _path == null ? null : _load),
        OutlinedButton(onPressed: _chooseAgain, child: const Text('다시 촬영/선택')),
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('직접 추가'),
        ),
      ];
    }
    if (_items.isEmpty) {
      return [
        EmptyState(
          title: '처방전에서 약 이름을 찾지 못했어요.',
          description: _aiNotice ?? '밝은 곳에서 글자가 선명하게 보이도록 다시 찍어보세요.',
          icon: Icons.document_scanner_outlined,
          action: FilledButton(
            onPressed: _chooseAgain,
            child: const Text('재촬영 또는 사진 선택'),
          ),
        ),
        if (_canRetryRemoteAi && _path != null)
          OutlinedButton.icon(
            onPressed: _analyzeWithRemoteAi,
            icon: const Icon(Icons.auto_awesome_outlined),
            label: const Text('AI 정밀 분석 다시 시도'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('직접 추가'),
        ),
      ];
    }
    return [
      SoftPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionLabel('${_items.length}개 약을 찾았어요'),
            KoreanText(
              _matching
                  ? '식약처 약품 정보를 확인하고 있어요. 일정은 지금 바로 수정할 수 있어요.'
                  : '인식 결과를 꼭 확인한 뒤 등록해 주세요.',
            ),
            if (!_matching &&
                _items.any(
                  (item) => item.scan.match.status == DrugMatchStatus.error,
                ))
              const KoreanText('일부 약은 식약처 검색을 완료하지 못했어요. 약 이름을 확인해 주세요.'),
            if (!_matching && _aiNotice != null)
              _aiNoticeIsError
                  ? InlineError(_aiNotice!)
                  : _InlineNotice(_aiNotice!),
            Wrap(
              spacing: 8,
              children: [
                TextButton.icon(
                  onPressed: _chooseAgain,
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: const Text('다시 찍기'),
                ),
                if (!_matching && _canRetryRemoteAi && _path != null)
                  TextButton.icon(
                    onPressed: _analyzeWithRemoteAi,
                    icon: const Icon(Icons.auto_awesome_outlined),
                    label: const Text('AI 정밀 분석'),
                  ),
              ],
            ),
          ],
        ),
      ),
      for (final item in _items) ...[
        const SizedBox(height: 12),
        _itemCard(item),
      ],
      const SizedBox(height: 20),
      const SectionLabel('공통 처방 설정'),
      ScheduleFields(
        draft: _period,
        showTimes: false,
        showDosage: false,
        preferEndDate: true,
        onChanged: _edit,
      ),
      const Divider(),
      SettingSwitch(
        title: '약 묶음으로 함께 등록',
        value: _asGroup,
        onChanged: _selected.isEmpty
            ? null
            : (value) => _edit(() => _groupOverride = value),
      ),
      if (_asGroup) ...[
        TextField(
          controller: _groupName,
          onChanged: (_) => _edit(),
          decoration: const InputDecoration(labelText: '약 묶음 이름'),
        ),
        const SizedBox(height: 8),
        KoreanText(
          _commonTimes
              ? '같은 복용 시간을 묶음의 공통 일정으로 저장해요.'
              : '복용 시간이 달라 각 약에 개별 일정을 저장해요.',
          style: const TextStyle(color: muted),
        ),
      ],
    ];
  }

  Widget _itemCard(_ReviewItem item) {
    final (status, color) = item.catalogued
        ? ('식약처 매칭', blue)
        : _matching && !item.choiceMade
        ? ('식약처 정보 확인 중...', muted)
        : item.needsChoice
        ? ('후보 확인 필요', Colors.brown)
        : ('직접 입력 등록', muted);
    final days = item.scan.parsed.days;
    final directions = item.scan.parsed.directions?.trim();
    final manufacturer = '${item.drug['ENTP_NAME'] ?? ''}'.trim();
    return SoftPanel(
      key: ObjectKey(item),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Checkbox(
                semanticLabel: '${Medication.name(item.drug)} 등록 선택',
                value: item.included,
                onChanged: (value) =>
                    _edit(() => item.included = value == true),
              ),
              Expanded(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: PillAvatar(item.drug, size: 36),
                  title: KoreanText(Medication.name(item.drug)),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      KoreanText(
                        status,
                        style: TextStyle(
                          color: color,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (item.catalogued && manufacturer.isNotEmpty)
                        KoreanText(manufacturer),
                    ],
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => _chooseDrug(item),
                ),
              ),
            ],
          ),
          if (item.catalogued)
            TextButton.icon(
              onPressed: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => Pillinfo(
                    pillSEQ: '${item.drug['ITEM_SEQ']}',
                    isLocal: false,
                    canSelect: false,
                    apiClient: widget.service.apiClient,
                  ),
                ),
              ),
              icon: const Icon(Icons.info_outline, size: 18),
              label: const Text('약 정보 보기'),
            ),
          if (directions != null && directions.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: KoreanText('복약안내: $directions'),
            ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            shape: const Border(),
            collapsedShape: const Border(),
            title: const Text('복용량 및 일정'),
            subtitle: KoreanText(
              [
                if (item.schedule.dosage.isFinite && item.schedule.dosage > 0)
                  '1회 ${Medication.quantity(item.schedule.dosage)}${item.unit}',
                if (item.schedule.times.isNotEmpty)
                  item.schedule.times.join(' · '),
                if (days != null) '인식된 투약 일수 $days일',
              ].join(' / '),
            ),
            children: [
              ScheduleFields(
                draft: item.schedule,
                unit: item.unit,
                showPeriod: false,
                onChanged: () => _edit(item.updateStock),
                onUnitChanged: (unit) => _edit(() => item.unit = unit),
              ),
              SettingSwitch(
                title: '남은 약 수량 관리',
                value: item.trackStock,
                onChanged: (value) => _edit(() => item.trackStock = value),
              ),
              if (item.trackStock)
                TextField(
                  controller: item.stock,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: '보유 수량',
                    suffixText: item.unit,
                  ),
                  onChanged: (_) => _edit(() => item.stockEdited = true),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _InlineNotice extends StatelessWidget {
  const _InlineNotice(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Icon(Icons.info_outline, size: 18, color: muted),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: KoreanText(
              message,
              style: const TextStyle(
                color: muted,
                fontSize: textSecondary,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _ReviewItem {
  _ReviewItem(this.scan)
    : unit = scan.parsed.unit,
      drug =
          (scan.match.status == DrugMatchStatus.matched
              ? scan.match.bestMatch
              : null) ??
          {'ITEM_NAME': scan.parsed.normalizedName},
      schedule = ScheduleDraft({
        'times': scan.parsed.suggestedTimes,
        'dosage': scan.parsed.dosage,
      }),
      trackStock = scan.parsed.suggestedStock != null {
    final count = scan.parsed.suggestedStock;
    if (count != null) stock.text = Medication.quantity(count);
  }

  PrescriptionScanItem scan;
  final ScheduleDraft schedule;
  final stock = TextEditingController();
  Map<String, dynamic> drug;
  String unit;
  bool included = true, trackStock, stockEdited = false, choiceMade = false;

  void applyMatch(PrescriptionScanItem updated) {
    scan = updated;
    if (!choiceMade &&
        updated.match.status == DrugMatchStatus.matched &&
        updated.match.bestMatch != null) {
      drug = updated.match.bestMatch!;
    }
  }

  bool get catalogued => '${drug['ITEM_SEQ'] ?? ''}'.isNotEmpty;
  bool get needsChoice => !choiceMade && scan.match.candidates.isNotEmpty;
  num? get stockValue => num.tryParse(stock.text.trim());

  void updateStock() {
    final days = scan.parsed.days;
    if (stockEdited ||
        days == null ||
        !schedule.dosage.isFinite ||
        schedule.dosage <= 0) {
      return;
    }
    final count = schedule.dosage * schedule.times.length * days;
    if (count.isFinite) stock.text = Medication.quantity(count);
  }

  void dispose() => stock.dispose();
}

class _DrugChoiceSheet extends StatefulWidget {
  const _DrugChoiceSheet({required this.item, required this.service});

  final _ReviewItem item;
  final PrescriptionScanService service;

  @override
  State<_DrugChoiceSheet> createState() => _DrugChoiceSheetState();
}

class _DrugChoiceSheetState extends State<_DrugChoiceSheet> {
  late final _name = TextEditingController(
    text: Medication.name(widget.item.drug),
  );
  List<Map<String, dynamic>>? _results;
  String? _error;
  bool _loading = false;
  bool _choosing = false;
  int _request = 0;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final input = _name.text.trim();
    if (_choosing || input.length < 2) return;
    final request = ++_request;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await widget.service.searchDrugs(input);
      if (mounted && request == _request) setState(() => _results = results);
    } catch (_) {
      if (mounted && request == _request) {
        setState(() => _error = '검색에 연결하지 못했어요. 다시 시도해 주세요.');
      }
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  Future<void> _choose(Map<String, dynamic> option) async {
    if (_choosing) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _choosing = true);
    final drug = await widget.service.enrichDrug(option);
    if (mounted && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context, drug);
    }
  }

  Future<void> _viewOption(Map<String, dynamic> option, String itemSeq) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final drug = await Navigator.push<Map<String, dynamic>>(
      context,
      MaterialPageRoute(
        builder: (_) => Pillinfo(
          pillSEQ: itemSeq,
          isLocal: false,
          returnSelectedPill: true,
          selectLabel: '이 약으로 선택',
          apiClient: widget.service.apiClient,
        ),
      ),
    );
    if (drug != null && mounted && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context, {...option, ...drug});
    }
  }

  @override
  Widget build(BuildContext context) {
    final options = _results ?? widget.item.scan.match.candidates;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: .7,
        maxChildSize: .95,
        builder: (context, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
          children: [
            const SectionLabel('약 정보 확인'),
            TextField(
              controller: _name,
              enabled: !_choosing,
              decoration: const InputDecoration(labelText: '약 이름'),
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
              onChanged: (_) => setState(() {
                _request++;
                _error = null;
                _loading = false;
                _results = null;
              }),
            ),
            Wrap(
              spacing: 8,
              children: [
                TextButton(
                  onPressed:
                      _choosing || _loading || _name.text.trim().length < 2
                      ? null
                      : _search,
                  child: const Text('식약처에서 검색'),
                ),
                TextButton(
                  onPressed: _choosing || _name.text.trim().isEmpty
                      ? null
                      : () => Navigator.pop(context, {
                          'ITEM_NAME': _name.text.trim(),
                        }),
                  child: const Text('이 이름으로 직접 입력'),
                ),
              ],
            ),
            if (_loading || _choosing) const LinearProgressIndicator(),
            if (_error case final error?) InlineError(error),
            if (options.isNotEmpty)
              SectionLabel(_results == null ? '매칭 후보' : '검색 결과'),
            if (_results?.isEmpty == true) const KoreanText('검색 결과가 없어요.'),
            for (final option in options) _optionTile(option),
          ],
        ),
      ),
    );
  }

  Widget _optionTile(Map<String, dynamic> option) {
    final itemSeq = '${option['ITEM_SEQ'] ?? ''}'.trim();
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: PillAvatar(option, size: 32),
      title: KoreanText(Medication.name(option)),
      subtitle: KoreanText('${option['ENTP_NAME'] ?? ''}'),
      onTap: _choosing ? null : () => _choose(option),
      trailing: itemSeq.isEmpty
          ? null
          : IconButton(
              tooltip: '약 정보 보기',
              icon: const Icon(Icons.info_outline),
              onPressed: _choosing ? null : () => _viewOption(option, itemSeq),
            ),
    );
  }
}
