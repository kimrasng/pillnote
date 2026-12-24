import 'dart:async';
import 'package:flutter/material.dart';
import 'package:pillnote/app/app_services.dart';
import 'package:pillnote/models/medication.dart';
import 'package:pillnote/services/api_client.dart';
import 'package:pillnote/screen/features/pillinfo.dart';
import 'package:pillnote/screen/features/prescription_review.dart';
import 'package:pillnote/screen/management/medication_form.dart';
import 'package:pillnote/services/prescription_ocr_service.dart';
import 'package:pillnote/widgets/app_ui.dart';

class Pillsearch extends StatefulWidget {
  const Pillsearch({super.key, this.apiClient, this.ocrService});
  final ApiClient? apiClient;
  final PrescriptionScanService? ocrService;
  @override
  State<Pillsearch> createState() => _PillsearchState();
}

class _PillsearchState extends State<Pillsearch> {
  final _search = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> _results = [];
  bool _loading = false, _searched = false;
  String? _error;
  int _request = 0;

  Future<void> _scanPrescription() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final source = await choosePrescriptionPhoto(context);
    if (!mounted || source == null) return;
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => PrescriptionReview(
          service: widget.ocrService ?? AppServices.instance.prescriptionScan,
          source: source,
        ),
      ),
    );
    if (!mounted) return;
    if (saved == true) {
      Navigator.pop(context, true);
    } else if (saved == false) {
      await _open(const MedicationForm());
    }
  }

  void _changed(String value) {
    _debounce?.cancel();
    _request++;
    setState(() {
      _results = [];
      _searched = false;
      _loading = false;
      _error = null;
    });
    if (value.trim().length >= 2) {
      _debounce = Timer(
        const Duration(milliseconds: 400),
        () => _searchPills(value),
      );
    }
  }

  Future<void> _searchPills(String query) async {
    _debounce?.cancel();
    final normalized = query.trim();
    if (normalized.length < 2) return;
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await (widget.apiClient ?? ApiClient.instance)
          .searchDrugs(normalized);
      if (mounted && request == _request) {
        setState(() {
          _results = results;
          _searched = true;
        });
      }
    } catch (error) {
      if (mounted && request == _request) {
        setState(
          () => _error = error is ApiException
              ? error.message
              : '검색에 연결하지 못했어요. 직접 입력할 수도 있어요.',
        );
      }
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  Future<void> _open(Widget screen) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final result = await Navigator.push<MedicationFormResult>(
      context,
      MaterialPageRoute(builder: (_) => screen),
    );
    if (!mounted) return;
    if (result == MedicationFormResult.saved) {
      Navigator.pop(context, true);
    } else if (result == MedicationFormResult.addAnother) {
      _search.clear();
      _changed('');
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    resizeToAvoidBottomInset: false,
    body: PageScrollView(
      title: '약 추가',
      compactHeading: true,
      showBackButton: true,
      sliver: SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              children: [
                TextField(
                  controller: _search,
                  onChanged: _changed,
                  onSubmitted: _searchPills,
                  textInputAction: TextInputAction.search,
                  decoration: const InputDecoration(
                    labelText: '약 이름',
                    hintText: '두 글자 이상 입력',
                    prefixIcon: Icon(Icons.search),
                  ),
                ),
                const SizedBox(height: 16),
                if (widget.ocrService != null ||
                    PrescriptionScanService.supportsNativeOcr) ...[
                  SoftPanel(
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(
                        Icons.document_scanner_outlined,
                        color: blue,
                      ),
                      title: const KoreanText('처방전 · 약봉투로 한 번에 추가'),
                      subtitle: const KoreanText(
                        '카메라 촬영이나 사진으로 약과 일정을 자동 입력해요',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _scanPrescription,
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
              ],
            ),
          ),
          if (_loading)
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.all(40),
                child: Column(
                  children: [
                    CircularProgressIndicator(semanticsLabel: '약 검색 중'),
                    SizedBox(height: 16),
                    Text('약 검색 중'),
                  ],
                ),
              ),
            )
          else if (_error != null)
            SliverToBoxAdapter(
              child: ErrorNotice(
                message: _error!,
                onRetry: () => _searchPills(_search.text),
              ),
            )
          else if (_results.isEmpty)
            SliverToBoxAdapter(
              child: EmptyState(
                title: _searched
                    ? '검색 결과가 없어요'
                    : _search.text.trim().length == 1
                    ? '한 글자 더 입력해 주세요.'
                    : '포장에 적힌 이름으로 찾아보세요',
                description: _searched
                    ? '검색되지 않는 약이나 영양제는\n아래에서 직접 입력할 수 있어요.'
                    : '검색이 어려우면 직접 입력해도 돼요.',
                icon: Icons.search,
              ),
            )
          else
            SliverList.separated(
              itemCount: _results.length,
              separatorBuilder: (_, _) => const Divider(),
              itemBuilder: (_, index) {
                final pill = _results[index];
                return ListRow(
                  leading: PillAvatar(pill),
                  title: Medication.name(pill),
                  subtitle: '${pill['ENTP_NAME'] ?? ''}',
                  divider: false,
                  onTap: () => _open(
                    Pillinfo(
                      pillSEQ: '${pill['ITEM_SEQ']}',
                      isLocal: false,
                      apiClient: widget.apiClient,
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    ),
    bottomNavigationBar: BottomActionBar(
      label: '검색 없이 직접 입력',
      outlined: true,
      icon: Icons.edit_outlined,
      onPressed: () => _open(
        MedicationForm(
          pill: _search.text.trim().isEmpty
              ? null
              : {'ITEM_NAME': _search.text.trim()},
        ),
      ),
    ),
  );
}
