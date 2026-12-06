import 'package:flutter/material.dart';

import 'adaptive.dart';
import 'app_colors.dart';
import 'app_sizes.dart';
import 'korean_text.dart';

/// A soft, full-width surface that groups related content.
class SoftPanel extends StatelessWidget {
  const SoftPanel({super.key, required this.child, this.color = wash});
  final Widget child;
  final Color color;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: Material(
      color: color,
      borderRadius: BorderRadius.circular(radiusLarge),
      child: Padding(padding: const EdgeInsets.all(20), child: child),
    ),
  );
}

/// A problem that stays next to the control it concerns until it is fixed.
///
/// Unlike a message bar it does not disappear, and it is announced when shown.
class InlineError extends StatelessWidget {
  const InlineError(this.message, {super.key});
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
            child: Icon(Icons.error_outline, size: 18, color: danger),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: KoreanText(
              message,
              style: const TextStyle(
                color: danger,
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

/// A failed load, shown the same way everywhere with one retry action.
///
/// Use [inline] inside a scrolling page; leave it off for a full-screen error.
class ErrorNotice extends StatelessWidget {
  const ErrorNotice({
    super.key,
    required this.message,
    this.retryLabel = '다시 시도',
    this.onRetry,
    this.inline = true,
  });
  final String message;
  final String retryLabel;
  final VoidCallback? onRetry;
  final bool inline;

  @override
  Widget build(BuildContext context) {
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: inline
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      children: [
        KoreanText(
          message,
          textAlign: inline ? TextAlign.start : TextAlign.center,
          style: const TextStyle(color: muted, height: 1.6),
        ),
        if (onRetry != null) ...[
          const SizedBox(height: 12),
          OutlinedButton(onPressed: onRetry, child: Text(retryLabel)),
        ],
      ],
    );
    if (!inline) {
      return Center(
        child: Padding(padding: const EdgeInsets.all(24), child: body),
      );
    }
    return SoftPanel(child: body);
  }
}

/// A line of text for lists that are simply empty. Larger gaps use EmptyState.
class EmptyNotice extends StatelessWidget {
  const EmptyNotice(this.message, {super.key});
  final String message;
  @override
  Widget build(BuildContext context) => SoftPanel(
    child: KoreanText(message, style: const TextStyle(color: muted)),
  );
}

/// A tappable row inside a list: leading widget, title, subtitle, chevron.
class ListRow extends StatelessWidget {
  const ListRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.destructive = false,
    this.divider = true,
    this.dense = false,
  });
  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool destructive, divider, dense;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ListTile(
        contentPadding: EdgeInsets.symmetric(vertical: dense ? 8 : 12),
        leading: leading == null
            ? null
            : IconTheme.merge(
                data: IconThemeData(color: destructive ? danger : muted),
                child: leading!,
              ),
        title: KoreanText(
          title,
          style: TextStyle(
            fontWeight: FontWeight.w600,
            color: destructive ? danger : ink,
          ),
        ),
        subtitle: subtitle == null
            ? null
            : KoreanText(
                subtitle!,
                style: const TextStyle(color: muted, fontSize: 15, height: 1.5),
              ),
        trailing:
            trailing ??
            (onTap == null
                ? null
                : const Icon(Icons.chevron_right, color: muted, size: 20)),
        onTap: onTap,
      ),
      if (divider) const Divider(),
    ],
  );
}

/// A rounded, outlined card used for list items that carry their own actions.
class CardRow extends StatelessWidget {
  const CardRow({
    super.key,
    required this.child,
    this.selected = false,
    this.onTap,
  });
  final Widget child;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Material(
      color: selected ? blueWash : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: selected ? blue : line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: child,
      ),
    ),
  );
}

/// A small rounded label such as a distance.
class InfoChip extends StatelessWidget {
  const InfoChip(this.label, {super.key});
  final String label;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: blueTint,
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

/// An on/off setting, the same everywhere.
class SettingSwitch extends StatelessWidget {
  const SettingSwitch({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.bold = false,
  });
  final String title;
  final String? subtitle;
  final bool value, bold;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile.adaptive(
    activeTrackColor: blue,
    contentPadding: EdgeInsets.zero,
    title: KoreanText(
      title,
      style: bold ? const TextStyle(fontWeight: FontWeight.w600) : null,
    ),
    subtitle: subtitle == null ? null : KoreanText(subtitle!),
    value: value,
    onChanged: onChanged,
  );
}

/// A full-width action pinned to the bottom of a page.
///
/// [secondaryLabel] adds a quieter second choice under the main one.
class BottomActionBar extends StatelessWidget {
  const BottomActionBar({
    super.key,
    required this.label,
    required this.onPressed,
    this.busy = false,
    this.outlined = false,
    this.icon,
    this.secondaryLabel,
    this.onSecondary,
  });
  final String label;
  final VoidCallback? onPressed;
  final bool busy, outlined;
  final IconData? icon;
  final String? secondaryLabel;
  final VoidCallback? onSecondary;

  @override
  Widget build(BuildContext context) {
    final child = busy
        ? AdaptiveSpinner(color: outlined ? null : Colors.white)
        : Text(label);
    final VoidCallback? press = busy ? null : onPressed;
    final Widget main;
    if (outlined) {
      main = icon == null || busy
          ? OutlinedButton(onPressed: press, child: child)
          : OutlinedButton.icon(
              onPressed: press,
              icon: Icon(icon),
              label: child,
            );
    } else {
      main = FilledButton(onPressed: press, child: child);
    }
    return SafeArea(
      maintainBottomViewPadding: true,
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            main,
            if (secondaryLabel != null)
              TextButton(
                onPressed: busy ? null : onSecondary,
                child: Text(secondaryLabel!),
              ),
          ],
        ),
      ),
    );
  }
}

/// A short action next to a section title, such as "수정".
class SectionAction extends StatelessWidget {
  const SectionAction(this.label, {super.key, required this.onPressed});
  final String label;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) =>
      TextButton(onPressed: onPressed, child: Text(label));
}
