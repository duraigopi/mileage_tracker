import 'package:flutter/material.dart';

const kDeleteFailed = "Couldn't delete this entry. Please try again.";

/// Says that something was deleted and offers to put it back with [restore].
void offerUndo(ScaffoldMessengerState messenger, String message, Future<void> Function() restore) {
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(message),
      duration: const Duration(seconds: 5),
      // With an action it would otherwise stay until dismissed
      persist: false,
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () async {
          try {
            await restore();
          } catch (e) {
            debugPrint('Could not restore the entry: $e');
            messenger.showSnackBar(const SnackBar(content: Text("Couldn't bring the entry back")));
          }
        },
      ),
    ));
}
