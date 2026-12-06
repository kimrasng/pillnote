import 'package:flutter/widgets.dart';

/// Tells a kept-alive tab each time it is shown again, so it rebuilds from
/// current data without losing state such as the selected date or scroll.
class TabVisit extends InheritedWidget {
  const TabVisit({super.key, required this.visit, required super.child});
  final int visit;

  /// Call from a tab page's build method to rebuild it whenever it is shown.
  static void watch(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TabVisit>();

  @override
  bool updateShouldNotify(TabVisit oldWidget) => visit != oldWidget.visit;
}
