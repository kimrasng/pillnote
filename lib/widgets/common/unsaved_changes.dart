import 'package:flutter/material.dart';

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
      final discard = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('변경 사항을 버릴까요?'),
          content: const Text('저장하지 않은 변경 사항이 있어요.'),
          actions: [
            TextButton(
              key: const ValueKey('keep-editing'),
              onPressed: () => Navigator.pop(context, false),
              child: const Text('계속 수정'),
            ),
            TextButton(
              key: const ValueKey('discard-changes'),
              style: TextButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error,
              ),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('버리기'),
            ),
          ],
        ),
      );
      if (discard == true && mounted && !widget.busy) {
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
