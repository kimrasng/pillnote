import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

bool usesCupertinoStyle(BuildContext context) {
  final platform = Theme.of(context).platform;
  return platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;
}

/// A two-choice confirmation that looks native on each platform.
Future<bool> showConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = '취소',
  bool destructive = false,
  bool filledConfirm = true,
  Key? confirmKey,
  Key? cancelKey,
}) async {
  final result = await showAdaptiveDialog<bool>(
    context: context,
    builder: (dialogContext) {
      void close(bool value) => Navigator.pop(dialogContext, value);
      if (usesCupertinoStyle(dialogContext)) {
        return CupertinoAlertDialog(
          title: Text(title),
          content: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(message),
          ),
          actions: [
            CupertinoDialogAction(
              key: cancelKey,
              onPressed: () => close(false),
              child: Text(cancelLabel),
            ),
            CupertinoDialogAction(
              key: confirmKey,
              isDefaultAction: !destructive,
              isDestructiveAction: destructive,
              onPressed: () => close(true),
              child: Text(confirmLabel),
            ),
          ],
        );
      }
      final scheme = Theme.of(dialogContext).colorScheme;
      return AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            key: cancelKey,
            onPressed: () => close(false),
            child: Text(cancelLabel),
          ),
          if (filledConfirm)
            FilledButton(
              key: confirmKey,
              style: destructive
                  ? FilledButton.styleFrom(
                      backgroundColor: scheme.error,
                      foregroundColor: scheme.onError,
                    )
                  : null,
              onPressed: () => close(true),
              child: Text(confirmLabel),
            )
          else
            TextButton(
              key: confirmKey,
              style: destructive
                  ? TextButton.styleFrom(foregroundColor: scheme.error)
                  : null,
              onPressed: () => close(true),
              child: Text(confirmLabel),
            ),
        ],
      );
    },
  );
  return result == true;
}

/// Small busy indicator for buttons and inline actions.
class AdaptiveSpinner extends StatelessWidget {
  const AdaptiveSpinner({
    super.key,
    this.size = 20,
    this.color,
    this.semanticsLabel,
  });
  final double size;
  final Color? color;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: usesCupertinoStyle(context)
        ? Semantics(
            label: semanticsLabel,
            child: CupertinoActivityIndicator(color: color, radius: size / 2),
          )
        : CircularProgressIndicator(
            strokeWidth: 2,
            color: color,
            semanticsLabel: semanticsLabel,
          ),
  );
}

/// iOS-style wheel picker in a bottom popup. Returns null when cancelled.
Future<DateTime?> showCupertinoDateTimePicker(
  BuildContext context, {
  required CupertinoDatePickerMode mode,
  required DateTime initial,
  DateTime? minimum,
  DateTime? maximum,
}) {
  var value = initial;
  return showCupertinoModalPopup<DateTime>(
    context: context,
    builder: (popupContext) => ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
      child: ColoredBox(
        color: CupertinoColors.systemBackground.resolveFrom(popupContext),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 300,
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    CupertinoButton(
                      onPressed: () => Navigator.pop(popupContext),
                      child: const Text('취소'),
                    ),
                    CupertinoButton(
                      onPressed: () => Navigator.pop(popupContext, value),
                      child: const Text(
                        '확인',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
                Expanded(
                  child: CupertinoDatePicker(
                    mode: mode,
                    initialDateTime: initial,
                    minimumDate: minimum,
                    maximumDate: maximum,
                    use24hFormat: MediaQuery.alwaysUse24HourFormatOf(
                      popupContext,
                    ),
                    onDateTimeChanged: (picked) => value = picked,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
