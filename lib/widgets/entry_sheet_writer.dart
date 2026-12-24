import 'package:flutter/material.dart';

import 'undo_delete.dart';

/// Saves or deletes from an entry form, closing the form only once that has
/// actually worked. If it fails the form stays open with everything typed.
mixin EntrySheetWriter<T extends StatefulWidget> on State<T> {
  bool _writing = false;

  Future<void> writeAndClose(
    Future<void> Function() write, {
    required String failureMessage,
    required void Function(String message) onError,
    String? successMessage,
    Future<void> Function()? undo,
  }) async {
    if (_writing) return; // a second tap must not save twice
    _writing = true;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await write();
    } catch (e) {
      debugPrint('$failureMessage: $e');
      if (mounted) onError(failureMessage);
      return;
    } finally {
      _writing = false;
    }

    if (mounted) Navigator.pop(context);
    if (successMessage == null) return;
    if (undo != null) return offerUndo(messenger, successMessage, undo);
    messenger.showSnackBar(
      SnackBar(
        content: Text(successMessage),
        backgroundColor: const Color(0xFF2E7D32),
        duration: const Duration(seconds: 2),
      ),
    );
  }
}
