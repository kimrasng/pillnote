import 'package:flutter/material.dart';
import 'package:pillnote/widgets/app_ui.dart';
import 'package:pillnote/services/app_device_service.dart';

class DevicePrivacy extends StatefulWidget {
  const DevicePrivacy({super.key});
  @override
  State<DevicePrivacy> createState() => _DevicePrivacyState();
}

class _DevicePrivacyState extends State<DevicePrivacy> {
  bool _enabled = false;
  bool _loading = true;
  bool _loadError = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = false;
    });
    try {
      final value = await AppDeviceService.instance.detailsConsent();
      if (mounted) setState(() => _enabled = value);
    } catch (_) {
      if (mounted) setState(() => _loadError = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _change(bool value) async {
    if (_busy) return;
    final previous = _enabled;
    setState(() => _busy = true);
    try {
      final saved = await AppDeviceService.instance.setDetailsConsent(value);
      if (!mounted) return;
      setState(() => _enabled = value);
      ScaffoldMessenger.of(context).showAppSnackBar(
        saved
            ? (value ? '기기 정보 제공을 켰어요.' : '서버의 상세 기기 정보를 지웠어요.')
            : '선택을 기기에 저장했어요. 서버 반영은 다음 온라인 접속 때 다시 시도해요.',
      );
    } catch (_) {
      if (mounted) {
        setState(() => _enabled = previous);
        ScaffoldMessenger.of(
          context,
        ).showAppSnackBar('설정을 변경하지 못했어요. 기존 설정은 그대로예요.', error: true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: PageScrollView(
      title: '기기 정보 제공',
      compactHeading: true,
      showBackButton: true,
      children: [
        if (_loading) ...[
          const AdaptiveSpinner(),
          const SizedBox(height: 12),
          const KoreanText('설정을 확인하고 있어요'),
        ] else if (_loadError)
          ErrorNotice(message: '설정을 확인하지 못했어요.', onRetry: _load)
        else ...[
          const SectionLabel('기본 정보 (필수)'),
          const KoreanText(
            '로그인한 앱의 OS 종류(Android/iOS), 설치별 임의 ID, 로그인 세션과 최근 서버 접속 시각을 계정과 연결해 관리해요. 알림 권한과는 별개예요.',
          ),
          const SizedBox(height: 24),
          const SectionLabel('선택 정보'),
          SettingSwitch(
            title: '상세 기기 정보 제공 (선택)',
            value: _enabled,
            onChanged: _busy ? null : _change,
          ),
          const KoreanText(
            '앱 호환성 문제 확인을 위해 기종 코드, OS 버전, 앱 버전·빌드 번호를 PillNote 운영자에게 제공해요. 제공하지 않아도 로그인·복약 기록·알림을 이용할 수 있어요.',
          ),
          const SizedBox(height: 24),
          const SectionLabel('수집하지 않는 정보'),
          const KoreanText('이 기능에서는 기기 이름, 전화번호, 일련번호, 광고 식별자, 위치를 수집하지 않아요.'),
          const SizedBox(height: 24),
          const SectionLabel('삭제와 보관'),
          const KoreanText(
            '선택을 끄면 서버에서 상세 정보를 삭제해요. 기기 등록 정보는 계정 삭제 시 삭제해요. 유효한 로그인 세션이 없고 최근 접속 후 30일이 지난 기록도 정리해요. 온라인 연결이 없으면 선택 변경을 다음 접속 시 다시 반영해요.',
          ),
        ],
      ],
    ),
  );
}
