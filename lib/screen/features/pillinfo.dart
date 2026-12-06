import 'package:flutter/material.dart';
import 'package:pillnote/app/app_services.dart';
import 'package:pillnote/services/api_client.dart';
import 'package:pillnote/screen/management/medication_form.dart';
import 'package:pillnote/widgets/app_ui.dart';

class Pillinfo extends StatefulWidget {
  const Pillinfo({
    super.key,
    required this.pillSEQ,
    required this.isLocal,
    this.canSelect = true,
    this.apiClient,
  });
  final String pillSEQ;
  final bool isLocal;
  final bool canSelect;
  final ApiClient? apiClient;
  @override
  State<Pillinfo> createState() => _PillinfoState();
}

class _PillinfoState extends State<Pillinfo> {
  Map<String, dynamic>? _pill;
  String? _error;
  String? _guidanceError;
  bool _loading = true, _guidanceLoading = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _guidanceError = null;
    });
    Map<String, dynamic>? localPill;
    if (widget.isLocal) {
      final pill = AppServices.instance.medications
          .getPills()
          .where(
            (p) => p['id'] == widget.pillSEQ || p['ITEM_SEQ'] == widget.pillSEQ,
          )
          .firstOrNull;
      if (pill != null) {
        localPill = pill;
        setState(() {
          _pill = pill;
          _loading = false;
          _guidanceLoading =
              '${pill['ITEM_SEQ'] ?? ''}'.isNotEmpty &&
              !(pill['consumerInfo'] is Map &&
                  (pill['consumerInfo'] as Map).isNotEmpty);
        });
        if ('${pill['ITEM_SEQ'] ?? ''}'.isEmpty ||
            (pill['consumerInfo'] is Map &&
                (pill['consumerInfo'] as Map).isNotEmpty)) {
          return;
        }
      }
    }
    try {
      final pill = await (widget.apiClient ?? ApiClient.instance).drugDetail(
        '${localPill?['ITEM_SEQ'] ?? widget.pillSEQ}',
      );
      if (mounted) {
        setState(
          () => _pill = {
            ...pill,
            ...?localPill,
            if (pill['consumerInfo'] != null)
              'consumerInfo': pill['consumerInfo'],
          },
        );
      }
    } catch (error) {
      if (mounted && localPill == null) {
        setState(
          () => _error = error is ApiException
              ? error.message
              : '약 정보를 불러오지 못했어요.',
        );
      } else if (mounted) {
        setState(() => _guidanceError = '복용 안내를 불러오지 못했어요. 다시 시도해 주세요.');
      }
    } finally {
      if (mounted) {
        setState(() {
          _loading = false;
          _guidanceLoading = false;
        });
      }
    }
  }

  Future<void> _register() async {
    final result = await Navigator.push<MedicationFormResult>(
      context,
      MaterialPageRoute(builder: (_) => MedicationForm(pill: _pill)),
    );
    if (result != null && mounted) Navigator.pop(context, result);
  }

  @override
  Widget build(BuildContext context) {
    final pill = _pill;
    final consumer = Map<String, dynamic>.from(
      pill?['consumerInfo'] as Map? ?? {},
    );
    final hasIdentification = [
      'ITEM_IMAGE',
      'CLASS_NAME',
      'DRUG_SHAPE',
      'COLOR_CLASS1',
      'PRINT_FRONT',
      'PRINT_BACK',
    ].any((key) => '${pill?[key] ?? ''}'.trim().isNotEmpty);
    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: _loading || pill == null || _error != null
          ? AppBar(title: const Text('약 정보'))
          : null,
      body: _loading
          ? const Center(
              child: CircularProgressIndicator.adaptive(
                semanticsLabel: '약 정보를 불러오는 중',
              ),
            )
          : pill == null || _error != null
          ? ErrorNotice(
              inline: false,
              message: _error ?? '약 정보를 찾지 못했어요.',
              onRetry: _load,
            )
          : PageScrollView(
              title: '약 정보',
              compactHeading: true,
              showBackButton: true,
              children: [
                PillHeader(pill, manufacturerFallback: '직접 등록한 약'),
                const SizedBox(height: 24),
                if (_guidanceLoading)
                  const Row(
                    children: [
                      AdaptiveSpinner(size: 18),
                      SizedBox(width: 8),
                      Text('복용 안내를 불러오고 있어요'),
                    ],
                  )
                else if (consumer.isEmpty)
                  ErrorNotice(
                    message:
                        _guidanceError ??
                        '제공된 복용 안내가 없어요. 약 포장이나 처방전의 안내를 확인해 주세요.',
                    retryLabel: '다시 시도',
                    onRetry: _guidanceError == null ? null : _load,
                  )
                else ...[
                  _section('효능 · 효과', consumer['efficacy']),
                  _section('복용 방법', consumer['usage']),
                  _section(
                    '주의사항',
                    consumer['precautions'] ?? consumer['warning'],
                  ),
                  _section('부작용', consumer['sideEffects']),
                  _section('보관 방법', consumer['storage']),
                ],
                if (hasIdentification) ...[
                  const SizedBox(height: 12),
                  const Divider(),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    shape: const Border(),
                    collapsedShape: const Border(),
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    childrenPadding: const EdgeInsets.only(bottom: 16),
                    title: const Text(
                      '모양 · 색상 등 식별 정보',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    children: [
                      if ('${pill['ITEM_IMAGE'] ?? ''}'.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 16),
                          child: PillAvatar(
                            pill,
                            size: 160,
                            width: double.infinity,
                            alignment: Alignment.centerLeft,
                          ),
                        ),
                      _detail('분류', pill['CLASS_NAME']),
                      _detail('모양', pill['DRUG_SHAPE']),
                      _detail('색상', pill['COLOR_CLASS1']),
                      _detail('앞면 표시', pill['PRINT_FRONT']),
                      _detail('뒷면 표시', pill['PRINT_BACK']),
                    ],
                  ),
                ],
              ],
            ),
      bottomNavigationBar:
          !widget.isLocal &&
              widget.canSelect &&
              pill != null &&
              !_loading &&
              _error == null
          ? BottomAction(label: '이 약 선택 · 일정 설정', onPressed: _register)
          : null,
    );
  }

  Widget _section(String title, dynamic value) {
    final text = value?.toString().trim() ?? '';
    if (text.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SectionLabel(title),
          Text(text, style: const TextStyle(height: 1.7)),
        ],
      ),
    );
  }

  Widget _detail(String label, dynamic value) {
    final text = value?.toString().trim() ?? '';
    final stacked =
        MediaQuery.sizeOf(context).width < 360 ||
        MediaQuery.textScalerOf(context).scale(15) > 20;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: stacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(color: muted)),
                Text(text.isEmpty ? '정보 없음' : text),
              ],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 90,
                  child: Text(label, style: const TextStyle(color: muted)),
                ),
                Expanded(child: Text(text.isEmpty ? '정보 없음' : text)),
              ],
            ),
    );
  }
}
