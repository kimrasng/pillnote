import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:pillnote/models/medication.dart';

import 'common/app_colors.dart';
import 'common/components.dart';
import 'common/korean_text.dart';

export 'common/adaptive.dart';
export 'common/app_colors.dart';
export 'common/app_snack_bar.dart';
export 'common/components.dart';
export 'common/content_reveal.dart';
export 'common/korean_text.dart';
export 'common/page_scroll_view.dart';

class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 12),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: ink,
            ),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

class SoftPanel extends StatelessWidget {
  const SoftPanel({super.key, required this.child, this.color = wash});
  final Widget child;
  final Color color;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: Material(
      color: color,
      borderRadius: BorderRadius.circular(20),
      child: Padding(padding: const EdgeInsets.all(20), child: child),
    ),
  );
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.title,
    required this.description,
    this.icon = Icons.medication_outlined,
    this.action,
    this.padding = const EdgeInsets.symmetric(vertical: 40, horizontal: 8),
  });
  final String title, description;
  final IconData icon;
  final Widget? action;
  final EdgeInsetsGeometry padding;
  @override
  Widget build(BuildContext context) => Padding(
    padding: padding,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: const BoxDecoration(color: wash, shape: BoxShape.circle),
          child: Icon(icon, size: 32, color: blue),
        ),
        const SizedBox(height: 20),
        Text(
          title,
          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 8),
        KoreanText(
          description,
          style: const TextStyle(color: muted, height: 1.6),
          textAlign: TextAlign.center,
        ),
        if (action != null) ...[const SizedBox(height: 20), action!],
      ],
    ),
  );
}

class PillAvatar extends StatelessWidget {
  const PillAvatar(
    this.pill, {
    super.key,
    this.size = 48,
    this.width,
    this.alignment = Alignment.center,
    this.fullWidth = false,
  });
  final Map<String, dynamic> pill;
  final double size;
  final double? width;
  final Alignment alignment;
  final bool fullWidth;
  @override
  Widget build(BuildContext context) {
    final url = (pill['ITEM_IMAGE'] ?? '').toString().trim();
    final placeholder = SizedBox(
      height: size,
      child: Align(
        alignment: alignment,
        child: Icon(
          Icons.medication_outlined,
          size: math.min(size * .48, 40),
          color: muted,
        ),
      ),
    );
    return SizedBox(
      width: fullWidth ? double.infinity : width ?? size * 1.5,
      height: fullWidth ? null : size,
      child: ExcludeSemantics(
        child: url.isEmpty
            ? placeholder
            : Image.network(
                url,
                fit: fullWidth ? BoxFit.fitWidth : BoxFit.contain,
                alignment: alignment,
                filterQuality: FilterQuality.medium,
                frameBuilder: (_, child, frame, wasSynchronouslyLoaded) =>
                    wasSynchronouslyLoaded || frame != null
                    ? child
                    : placeholder,
                errorBuilder: (_, _, _) => placeholder,
              ),
      ),
    );
  }
}

/// Image on top, then name, strength and manufacturer, all left-aligned.
class PillHeader extends StatelessWidget {
  const PillHeader(
    this.pill, {
    super.key,
    this.imageSize = 96,
    this.titleSize = 24,
    this.manufacturerFallback,
    this.fullWidthImage = false,
  });
  final Map<String, dynamic> pill;
  final double imageSize, titleSize;
  final String? manufacturerFallback;
  final bool fullWidthImage;

  @override
  Widget build(BuildContext context) {
    final hasImage = '${pill['ITEM_IMAGE'] ?? ''}'.trim().isNotEmpty;
    final strength = '${pill['strength'] ?? ''}'.trim();
    final maker = '${pill['ENTP_NAME'] ?? ''}'.trim();
    final makerText = maker.isEmpty ? manufacturerFallback : maker;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (hasImage)
          PillAvatar(
            pill,
            size: imageSize,
            alignment: Alignment.centerLeft,
            fullWidth: fullWidthImage,
          )
        else
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: wash,
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Icon(Icons.medication_outlined, color: muted),
          ),
        const SizedBox(height: 16),
        KoreanText(
          Medication.name(pill),
          style: TextStyle(
            fontSize: titleSize,
            fontWeight: FontWeight.w700,
            height: 1.35,
          ),
        ),
        if (strength.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(strength, style: const TextStyle(color: muted)),
        ],
        if (makerText != null) ...[
          const SizedBox(height: 4),
          Text(makerText, style: const TextStyle(color: muted)),
        ],
      ],
    );
  }
}

/// The standard pinned bottom button. See [BottomActionBar] for variants.
class BottomAction extends BottomActionBar {
  const BottomAction({
    super.key,
    required super.label,
    required super.onPressed,
    super.busy,
  });
}

String scheduleSummary(
  Map<String, dynamic> pill,
  List<Map<String, dynamic>> groups,
) {
  final times = <String>{
    if (!Medication.isEnded(pill)) ...Medication.times(pill['times']),
  };
  for (final group in groups.where(
    (g) =>
        (g['pillIds'] as List? ?? []).contains(pill['id']) &&
        !Medication.isEnded(g),
  )) {
    times.addAll(Medication.times(group['times']));
  }
  return times.isEmpty
      ? '일정 설정하기'
      : '매일 ${(times.toList()..sort()).join(' · ')}';
}

bool isStoredMedication(
  Map<String, dynamic> pill,
  List<Map<String, dynamic>> groups,
) {
  if (pill['archived'] == true) return true;
  if (!Medication.isEnded(pill)) return false;
  return !groups.any(
    (g) =>
        (g['pillIds'] as List? ?? []).contains(pill['id']) &&
        !Medication.isEnded(g) &&
        Medication.times(g['times']).isNotEmpty,
  );
}

String medicationDateLabel(String value) {
  final date = DateTime.tryParse(value);
  return date == null ? value : '${date.year}년 ${date.month}월 ${date.day}일';
}
