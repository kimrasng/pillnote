import 'package:flutter/material.dart';

import 'adaptive.dart';

/// Checks live draft values, including edits made inside child widgets.
///
/// Native iOS edge swipes are disabled for changed drafts because canPop must
/// be known before the gesture starts. Keep a visible Back or Cancel action.
/// Successful mutations deliberately use Navigator.pop to return their result.
class UnsavedChanges<T> extends StatefulWidget {
  const UnsavedChanges({
    super.key,
    required this.hasChanges,
    required this.child,
    this.busy = false,
  });

  final bool Function() hasChanges;
  final bool busy;
  final Widget child;

  @override
  State<UnsavedChanges<T>> createState() => _UnsavedChangesState<T>();
}

class _UnsavedChangesState<T> extends State<UnsavedChanges<T>> {
  bool _prompting = false;

  Future<void> _onPop(bool didPop, T? result) async {
    if (didPop || widget.busy || _prompting) return;
    if (!widget.hasChanges()) {
      Navigator.of(context).pop(result);
      return;
    }
    _prompting = true;
    try {
      final discard = await showConfirmDialog(
        context,
        title: '변경 사항을 버릴까요?',
        message: '저장하지 않은 변경 사항이 있어요.',
        cancelLabel: '계속 수정',
        confirmLabel: '버리기',
        destructive: true,
        filledConfirm: false,
        cancelKey: const ValueKey('keep-editing'),
        confirmKey: const ValueKey('discard-changes'),
      );
      if (discard && mounted && !widget.busy) {
        Navigator.of(context).pop(result);
      }
    } finally {
      _prompting = false;
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<T>(
    canPop: !widget.busy && !widget.hasChanges(),
    onPopInvokedWithResult: _onPop,
    child: widget.child,
  );
}
