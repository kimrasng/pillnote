import 'dart:async';

import 'package:flutter/material.dart';

import 'app_colors.dart';

/// How long a message stays fully visible once it has come up.
const appSnackBarDuration = Duration(seconds: 3);
const _enterDuration = Duration(milliseconds: 300);
const _exitDuration = Duration(milliseconds: 280);
const _removalSlack = Duration(milliseconds: 120);
const _enterStyle = AnimationStyle(
  duration: _enterDuration,
  reverseDuration: Duration(milliseconds: 250),
);

/// Every message leaves after three seconds.
///
/// Flutter's own exit is a near-instant fade, so the message body animates its
/// own exit: it slides back down and fades after three seconds, mirroring how
/// it came up. Flutter's bar is transparent and only hosts the body.
extension AppSnackBarMessenger on ScaffoldMessengerState {
  /// Replaces any visible message so they never queue up.
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showAppSnackBar(
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
    bool error = false,
  }) {
    hideCurrentSnackBar();
    return showSnackBar(
      SnackBar(
        content: _Toast(
          message: message,
          actionLabel: actionLabel,
          onAction: onAction,
          error: error,
        ),
        behavior: SnackBarBehavior.floating,
        backgroundColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        padding: EdgeInsets.zero,
        shape: const RoundedRectangleBorder(),
        // Flutter removes the bar only after the message has finished leaving.
        duration: appSnackBarDuration + _exitDuration + _removalSlack,
        persist: false,
      ),
      snackBarAnimationStyle: _enterStyle,
    );
  }
}

class _Toast extends StatefulWidget {
  const _Toast({
    required this.message,
    required this.actionLabel,
    required this.onAction,
    required this.error,
  });
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool error;

  @override
  State<_Toast> createState() => _ToastState();
}

class _ToastState extends State<_Toast> with SingleTickerProviderStateMixin {
  late final AnimationController _exit = AnimationController(
    vsync: this,
    duration: _exitDuration,
  );
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(_enterDuration + appSnackBarDuration, _leave);
  }

  void _leave() {
    if (!mounted) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
    } else {
      _exit.forward();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _exit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hasAction = widget.actionLabel != null;
    final card = DecoratedBox(
      decoration: BoxDecoration(
        color: widget.error ? danger : ink,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          16,
          hasAction ? 6 : 14,
          hasAction ? 6 : 16,
          hasAction ? 6 : 14,
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                widget.message,
                style: const TextStyle(
                  fontFamily: 'Pretendard',
                  color: Colors.white,
                  fontSize: 15,
                  height: 1.4,
                ),
              ),
            ),
            if (hasAction)
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: widget.error ? Colors.white : blueOnDark,
                  textStyle: const TextStyle(
                    fontFamily: 'Pretendard',
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onPressed: () {
                  widget.onAction?.call();
                  ScaffoldMessenger.of(
                    context,
                  ).hideCurrentSnackBar(reason: SnackBarClosedReason.action);
                },
                child: Text(widget.actionLabel!),
              ),
          ],
        ),
      ),
    );
    return AnimatedBuilder(
      animation: _exit,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        child: card,
      ),
      builder: (context, child) {
        final t = Curves.easeInCubic.transform(_exit.value);
        return IgnorePointer(
          ignoring: t > 0,
          child: Opacity(
            opacity: 1 - t,
            child: Transform.translate(offset: Offset(0, 72 * t), child: child),
          ),
        );
      },
    );
  }
}
