import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:pillnote/services/api_client.dart';
import 'package:pillnote/widgets/app_ui.dart' hide PageScrollView;
import 'package:pillnote/widgets/common/page_scroll_view.dart';
import 'package:url_launcher/url_launcher.dart';

class Distanc extends StatefulWidget {
  const Distanc({super.key});
  @override
  State<Distanc> createState() => _DistancState();
}

class _DistancState extends State<Distanc> {
  final _map = MapController();
  List<Map<String, dynamic>> _pharmacies = [];
  LatLng? _searchCenter;
  LatLng? _myLocation;
  Map<String, dynamic>? _selected;
  bool _loading = false, _locating = false, _mapReady = false;
  bool _hasMoved = false;
  String _locationText = '서울 시청 주변 지도예요';
  String? _error;
  int _request = 0;
  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  Future<void> _location() async {
    if (_locating) return;
    final permission = await Geolocator.checkPermission();
    if (!mounted) return;
    if (permission == LocationPermission.denied) {
      final allow = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('가까운 약국을 찾아요'),
          content: const Text(
            '현재 위치를 사용하면 주변 약국을 찾을 수 있어요. 허용하지 않아도 지도를 움직여 검색할 수 있어요.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('지도에서 찾기'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('현재 위치 사용'),
            ),
          ],
        ),
      );
      if (allow != true || !mounted) return;
    }
    setState(() {
      _locating = true;
      _error = null;
    });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw StateError('위치 서비스가 꺼져 있어요. 지도를 움직여 검색하거나 기기 설정에서 위치를 켜세요.');
      }
      var current = await Geolocator.checkPermission();
      if (current == LocationPermission.denied) {
        current = await Geolocator.requestPermission();
      }
      if (current == LocationPermission.denied ||
          current == LocationPermission.deniedForever) {
        throw StateError(
          '위치 권한이 없어요. 지도를 움직여 검색하거나 기기 설정에서 PillNote의 위치 권한을 허용하세요.',
        );
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          timeLimit: Duration(seconds: 15),
        ),
      );
      if (!mounted) return;
      final center = LatLng(position.latitude, position.longitude);
      if (_mapReady) _map.move(center, 15);
      setState(() {
        _myLocation = center;
        _locationText = '현재 위치 주변';
        _hasMoved = false;
      });
      await _search(center);
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is StateError
              ? error.message.toString()
              : '현재 위치를 확인하지 못했어요. 지도를 움직여 원하는 지역을 검색하세요.',
        );
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  void _searchMapArea() {
    if (!_mapReady || _loading) return;
    setState(() => _locationText = '지도에서 선택한 지역 주변');
    _search(_map.camera.center);
  }

  Future<void> _search(LatLng center) async {
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await ApiClient.instance.searchPharmacies(
        latitude: center.latitude,
        longitude: center.longitude,
      );
      if (!mounted || request != _request) return;
      results.sort(
        (a, b) => _distance(a, center).compareTo(_distance(b, center)),
      );
      setState(() {
        _pharmacies = results;
        _searchCenter = center;
        _selected = null;
        _hasMoved = false;
      });
    } catch (error) {
      if (mounted && request == _request) {
        setState(
          () => _error = error is ApiException
              ? error.message
              : '약국 정보를 불러오지 못했어요. 다시 검색하세요.',
        );
      }
    } finally {
      if (mounted && request == _request) setState(() => _loading = false);
    }
  }

  LatLng? _point(Map<String, dynamic> pharmacy) {
    final lat = pharmacy['latitude'], lng = pharmacy['longitude'];
    if (lat is! num || lng is! num) return null;
    return LatLng(lat.toDouble(), lng.toDouble());
  }

  double _distance(Map<String, dynamic> pharmacy, LatLng center) {
    final point = _point(pharmacy);
    if (point == null) return double.infinity;
    return const Distance().as(LengthUnit.Meter, center, point);
  }

  String? _distanceLabel(Map<String, dynamic> pharmacy) {
    final center = _searchCenter;
    if (center == null) return null;
    final distance = _distance(pharmacy, center);
    if (!distance.isFinite) return null;
    return distance < 1000
        ? '${distance.round()}m'
        : '${(distance / 1000).toStringAsFixed(1)}km';
  }

  void _focus(Map<String, dynamic> pharmacy) {
    final point = _point(pharmacy);
    if (point != null && _mapReady) {
      _map.move(point, _map.camera.zoom < 16 ? 16 : _map.camera.zoom);
    }
    setState(() => _selected = pharmacy);
  }

  Future<void> _copy(String label, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('$label를 복사했어요.')));
  }

  void _notice(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _call(Map<String, dynamic> pharmacy) async {
    final phone = '${pharmacy['phone'] ?? ''}'.replaceAll(
      RegExp(r'[^0-9+]'),
      '',
    );
    if (phone.isEmpty) return _notice('전화번호 정보가 없어요.');
    final opened = await launchUrl(Uri(scheme: 'tel', path: phone));
    if (!opened) _notice('이 기기에서는 전화를 걸 수 없어요.');
  }

  Future<void> _openNaverMap(Map<String, dynamic> pharmacy) async {
    final name = '${pharmacy['name'] ?? '약국'}';
    final point = _point(pharmacy);
    final app = point == null
        ? Uri.parse(
            'nmap://search?query=${Uri.encodeComponent(name)}'
            '&appname=kr.kimrasng.pillnote.pillnote',
          )
        : Uri.parse(
            'nmap://place?lat=${point.latitude}&lng=${point.longitude}'
            '&name=${Uri.encodeComponent(name)}'
            '&appname=kr.kimrasng.pillnote.pillnote',
          );
    final address = '${pharmacy['address'] ?? ''}'.trim();
    final web = Uri.parse(
      'https://map.naver.com/p/search/'
      '${Uri.encodeComponent(address.isEmpty ? name : '$name $address')}',
    );
    try {
      if (await launchUrl(app, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    final opened = await launchUrl(web, mode: LaunchMode.externalApplication);
    if (!opened) _notice('네이버 지도를 열지 못했어요.');
  }

  void _details(List<Map<String, dynamic>> pharmacies) {
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: pharmacies.length > 1 ? .55 : .42,
        minChildSize: .3,
        maxChildSize: .85,
        builder: (_, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          children: [
            if (pharmacies.length > 1)
              SectionLabel('이 위치의 약국 ${pharmacies.length}곳'),
            for (final p in pharmacies) _detailCard(p),
            const Text(
              '영업시간이 바뀔 수 있으니 방문 전에 전화로 확인하세요.',
              style: TextStyle(color: muted, fontSize: 13, height: 1.5),
            ),
          ],
        ),
      ),
    );
  }

  Widget _detailCard(Map<String, dynamic> p) {
    final address = '${p['address'] ?? ''}'.trim();
    final phone = '${p['phone'] ?? ''}'.trim();
    final distance = _distanceLabel(p);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: SoftPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${p['name'] ?? '약국'}',
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: ink,
                    ),
                  ),
                ),
                if (distance != null) _DistanceChip(distance),
              ],
            ),
            const SizedBox(height: 16),
            _InfoRow(
              icon: Icons.place_outlined,
              text: address.isEmpty ? '주소 정보 없음' : address,
              actionLabel: address.isEmpty ? null : '주소 복사',
              onAction: () => _copy('주소', address),
            ),
            const SizedBox(height: 12),
            _InfoRow(
              icon: Icons.call_outlined,
              text: phone.isEmpty ? '전화번호 정보 없음' : phone,
              actionLabel: phone.isEmpty ? null : '번호 복사',
              onAction: () => _copy('전화번호', phone),
            ),
            const SizedBox(height: 16),
            _ActionButtons(
              canCall: phone.isNotEmpty,
              onCall: () => _call(p),
              onMap: () => _openNaverMap(p),
            ),
          ],
        ),
      ),
    );
  }

  List<Marker> _markers() {
    final clusters = <List<Map<String, dynamic>>>[];
    for (final p in _pharmacies) {
      final point = _point(p);
      if (point == null) continue;
      final cluster = clusters.where((c) {
        final first = _point(c.first)!;
        return (first.latitude - point.latitude).abs() +
                (first.longitude - point.longitude).abs() <
            .0008;
      }).firstOrNull;
      if (cluster == null) {
        clusters.add([p]);
      } else {
        cluster.add(p);
      }
    }
    return [
      if (_myLocation != null)
        Marker(
          point: _myLocation!,
          width: 22,
          height: 22,
          child: Semantics(
            label: '현재 위치',
            child: Container(
              decoration: BoxDecoration(
                color: const Color(0xFF0EA5E9),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 3),
                boxShadow: const [
                  BoxShadow(color: Color(0x330EA5E9), spreadRadius: 6),
                ],
              ),
            ),
          ),
        ),
      for (final cluster in clusters)
        Marker(
          point: _point(cluster.first)!,
          width: cluster.contains(_selected) ? 52 : 40,
          height: cluster.contains(_selected) ? 52 : 40,
          child: Semantics(
            label: cluster.length > 1
                ? '약국 ${cluster.length}곳'
                : '${cluster.first['name']}',
            button: true,
            child: GestureDetector(
              onTap: () {
                setState(() => _selected = cluster.first);
                _details(cluster);
              },
              child: Container(
                decoration: BoxDecoration(
                  color: cluster.contains(_selected) ? ink : blue,
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 3),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x33000000),
                      blurRadius: 6,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: Center(
                  child: cluster.length > 1
                      ? Text(
                          '${cluster.length}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        )
                      : const Icon(
                          Icons.local_pharmacy,
                          color: Colors.white,
                          size: 20,
                        ),
                ),
              ),
            ),
          ),
        ),
    ];
  }

  Widget _mapView() => ClipRRect(
    borderRadius: BorderRadius.circular(20),
    child: SizedBox(
      height: 340,
      child: Stack(
        children: [
          FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: const LatLng(37.5665, 126.9780),
              initialZoom: 14,
              onMapReady: () => _mapReady = true,
              onTap: (_, _) {
                if (_selected != null) setState(() => _selected = null);
              },
              onPositionChanged: (_, gesture) {
                if (gesture && !_hasMoved) {
                  setState(() => _hasMoved = true);
                }
              },
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'kr.kimrasng.pillnote.pillnote',
              ),
              MarkerLayer(markers: _markers()),
              const RichAttributionWidget(
                attributions: [
                  TextSourceAttribution('OpenStreetMap contributors'),
                ],
              ),
            ],
          ),
          if (_hasMoved || _searchCenter == null)
            Positioned(
              top: 12,
              left: 0,
              right: 0,
              child: Center(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    elevation: 2,
                  ),
                  onPressed: _loading ? null : _searchMapArea,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: Text(
                    _searchCenter == null ? '이 지역 약국 찾기' : '이 지역에서 다시 검색',
                  ),
                ),
              ),
            ),
          Positioned(
            right: 12,
            bottom: 28,
            child: Material(
              color: Colors.white,
              shape: const CircleBorder(),
              elevation: 3,
              child: IconButton(
                tooltip: '현재 위치로 찾기',
                onPressed: _locating ? null : _location,
                icon: _locating
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.my_location, color: blue),
              ),
            ),
          ),
          if (_loading)
            const Positioned(
              left: 0,
              right: 0,
              top: 0,
              child: LinearProgressIndicator(minHeight: 3),
            ),
        ],
      ),
    ),
  );

  Widget _results() {
    if (_error != null) {
      return SoftPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_error!, style: const TextStyle(color: muted, height: 1.6)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                  onPressed: _loading ? null : _searchMapArea,
                  child: const Text('지도 지역으로 검색'),
                ),
                TextButton(
                  onPressed: _locating ? null : _location,
                  child: const Text('현재 위치 다시 시도'),
                ),
              ],
            ),
          ],
        ),
      );
    }
    if (_loading && _pharmacies.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_pharmacies.isEmpty) {
      return EmptyState(
        icon: Icons.local_pharmacy_outlined,
        title: _searchCenter == null ? '어디서 찾아볼까요?' : '검색된 약국이 없어요',
        description: _searchCenter == null
            ? '현재 위치로 찾거나, 지도를 원하는 곳으로 옮긴 뒤 검색해 주세요.'
            : '지도를 다른 지역으로 옮긴 뒤 다시 검색해 보세요.',
        padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 8),
        action: _searchCenter == null
            ? FilledButton.icon(
                onPressed: _locating ? null : _location,
                icon: const Icon(Icons.my_location, size: 18),
                label: const Text('현재 위치로 찾기'),
              )
            : null,
      );
    }
    return Column(
      children: [
        for (final p in _pharmacies)
          _PharmacyTile(
            pharmacy: p,
            distance: _distanceLabel(p),
            selected: identical(p, _selected),
            onTap: () => _focus(p),
            onDetails: () => _details([p]),
            onCall: () => _call(p),
            onMap: () => _openNaverMap(p),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    resizeToAvoidBottomInset: false,
    body: PageScrollView(
      title: '주변 약국',
      subtitle: '지도에서 찾고, 방문 전에 확인해요.',
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _mapView(),
              const SizedBox(height: 8),
              Text(
                _hasMoved && _searchCenter != null
                    ? '지도를 옮겼어요. 위의 버튼으로 다시 검색하세요.'
                    : _locationText,
                style: const TextStyle(color: muted, fontSize: 12),
              ),
              const SizedBox(height: 8),
              SectionLabel(
                '가까운 약국',
                trailing: _pharmacies.isEmpty
                    ? null
                    : Text(
                        '${_pharmacies.length}곳 · 가까운 순',
                        style: const TextStyle(color: muted, fontSize: 13),
                      ),
              ),
              _results(),
            ],
          ),
        ),
      ],
    ),
  );
}

class _PharmacyTile extends StatelessWidget {
  const _PharmacyTile({
    required this.pharmacy,
    required this.distance,
    required this.selected,
    required this.onTap,
    required this.onDetails,
    required this.onCall,
    required this.onMap,
  });
  final Map<String, dynamic> pharmacy;
  final String? distance;
  final bool selected;
  final VoidCallback onTap, onDetails, onCall, onMap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Material(
      color: selected ? const Color(0xFFEFF4FF) : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: selected ? blue : line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            '${pharmacy['name'] ?? '약국'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 16,
                              color: ink,
                            ),
                          ),
                        ),
                        if (distance != null) ...[
                          const SizedBox(width: 8),
                          _DistanceChip(distance!),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${pharmacy['address'] ?? '주소 정보 없음'}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: muted,
                        fontSize: 13,
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
              if ('${pharmacy['phone'] ?? ''}'.trim().isNotEmpty)
                IconButton(
                  tooltip: '전화 걸기',
                  onPressed: onCall,
                  icon: const Icon(Icons.call_outlined, color: blue),
                ),
              IconButton(
                tooltip: '네이버 지도에서 열기',
                onPressed: onMap,
                icon: const Icon(Icons.map_outlined, color: blue),
              ),
              IconButton(
                tooltip: '약국 정보 보기',
                onPressed: onDetails,
                icon: const Icon(Icons.info_outline, color: muted),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _ActionButtons extends StatelessWidget {
  const _ActionButtons({
    required this.canCall,
    required this.onCall,
    required this.onMap,
  });
  final bool canCall;
  final VoidCallback onCall, onMap;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: FilledButton.icon(
          onPressed: canCall ? onCall : null,
          icon: const Icon(Icons.call, size: 18),
          label: const Text('전화 걸기'),
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: OutlinedButton.icon(
          onPressed: onMap,
          icon: const Icon(Icons.map_outlined, size: 18),
          label: const Text('네이버 지도'),
        ),
      ),
    ],
  );
}

class _DistanceChip extends StatelessWidget {
  const _DistanceChip(this.label);
  final String label;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: const Color(0xFFE8F0FE),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      label,
      style: const TextStyle(
        color: blue,
        fontSize: 12,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.text,
    this.actionLabel,
    required this.onAction,
  });
  final IconData icon;
  final String text;
  final String? actionLabel;
  final VoidCallback onAction;
  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Icon(icon, size: 18, color: muted),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: SelectableText(
          text,
          style: const TextStyle(color: ink, height: 1.5),
        ),
      ),
      if (actionLabel != null)
        TextButton(
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 8),
          ),
          onPressed: onAction,
          child: Text(actionLabel!, style: const TextStyle(fontSize: 13)),
        ),
    ],
  );
}
