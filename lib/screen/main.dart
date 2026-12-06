import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:pillnote/app/app_services.dart';
import 'package:pillnote/screen/pages/distanc.dart';
import 'package:pillnote/screen/pages/home.dart';
import 'package:pillnote/screen/pages/pill.dart';
import 'package:pillnote/screen/pages/menu.dart';
import 'package:pillnote/widgets/app_ui.dart';
import 'package:pillnote/widgets/tab_visit.dart';

class Main extends StatefulWidget {
  const Main({super.key});

  @override
  State<Main> createState() => _MainState();
}

class _MainState extends State<Main> with WidgetsBindingObserver {
  int _currentIndex = 0;
  Timer? _missedDoseTimer;

  final List<({String label, String icon})> _navItems = [
    (label: '홈', icon: 'assets/icon/home.svg'),
    (label: '내 약 상자', icon: 'assets/icon/pill.svg'),
    (label: '약국', icon: 'assets/icon/distance.svg'),
    (label: '설정', icon: 'assets/icon/menu.svg'),
  ];

  final List<Widget?> _pages = List.filled(4, null);
  final List<int> _visits = List.filled(4, 0);

  void _selectTab(int index) {
    if (index == _currentIndex) return;
    HapticFeedback.selectionClick();
    setState(() {
      _currentIndex = index;
      // Kept-alive tabs redraw on return so they show data changed elsewhere.
      _visits[index]++;
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkMissedDoses();
    _missedDoseTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => _checkMissedDoses(),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refreshAfterResume());
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      unawaited(_flushBeforeBackground());
    }
  }

  Future<void> _flushBeforeBackground() async {
    try {
      await AppServices.instance.sync.flushPendingChanges();
    } catch (_) {
      // The OS can stop the app; unsent records retry on the next resume.
    }
  }

  Future<void> _refreshAfterResume() async {
    try {
      await AppServices.instance.sync.reconcileWithServer();
    } catch (_) {
      // Retry failed offline edits when the app returns to the foreground.
    }
    if (mounted) await _checkMissedDoses();
  }

  Future<void> _checkMissedDoses() async {
    await AppServices.instance.reminders.refresh();
    try {
      await AppServices.instance.sync.flushPendingChanges();
      await AppServices.instance.alerts.checkAndSend();
    } catch (_) {
      // 로컬 복약 화면은 네트워크 장애와 무관하게 계속 동작합니다.
    }
  }

  @override
  void dispose() {
    _missedDoseTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _pages[_currentIndex] ??= switch (_currentIndex) {
      0 => Home(onOpenMedicationBox: () => _selectTab(1)),
      1 => const Pill(),
      2 => const Distanc(),
      _ => const Menu(),
    };
    return Scaffold(
      resizeToAvoidBottomInset: false,
      body: IndexedStack(
        index: _currentIndex,
        children: [
          for (var i = 0; i < _pages.length; i++)
            _pages[i] == null
                ? const SizedBox.shrink()
                : TabVisit(visit: _visits[i], child: _pages[i]!),
        ],
      ),
      bottomNavigationBar: _buildBottomBar(),
    );
  }

  Widget _buildBottomBar() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        border: const Border(top: BorderSide(color: line, width: 1)),
      ),
      child: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: _selectTab,
        backgroundColor: Colors.white,
        elevation: 0,
        height: 70,
        // The pill-shaped Material indicator looks foreign on iOS tab bars.
        indicatorColor: usesCupertinoStyle(context)
            ? Colors.transparent
            : blue.withValues(alpha: 0.1),
        overlayColor: usesCupertinoStyle(context)
            ? const WidgetStatePropertyAll(Colors.transparent)
            : null,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontFamily: 'Pretendard',
            fontSize: 12,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
            color: states.contains(WidgetState.selected) ? blue : muted,
          ),
        ),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: _navItems
            .map(
              (item) => NavigationDestination(
                icon: SvgPicture.asset(
                  item.icon,
                  width: 24,
                  height: 24,
                  colorFilter: ColorFilter.mode(muted, BlendMode.srcIn),
                ),
                selectedIcon: SvgPicture.asset(
                  item.icon,
                  width: 24,
                  height: 24,
                  colorFilter: ColorFilter.mode(blue, BlendMode.srcIn),
                ),
                label: item.label,
              ),
            )
            .toList(),
      ),
    );
  }
}
