import 'package:flutter_riverpod/legacy.dart';

enum Activity { idle, session, transfer }

final activityProvider = StateNotifierProvider<LibraryActivity, Activity>(
  (_) => LibraryActivity(),
);

/// Reserve synchronously, before awaiting a file picker, share sheet or write.
/// A paused class still owns the session until the instructor ends it.
class LibraryActivity extends StateNotifier<Activity> {
  LibraryActivity() : super(Activity.idle);

  bool get idle => state == Activity.idle;

  bool beginSession() {
    if (state != Activity.idle) return false;
    state = Activity.session;
    return true;
  }

  void endSession() {
    if (state == Activity.session) state = Activity.idle;
  }

  Future<T> transfer<T>(Future<T> Function() work) async {
    if (state != Activity.idle) throw const LibraryBusy();
    state = Activity.transfer;
    try {
      return await work();
    } finally {
      if (mounted) state = Activity.idle;
    }
  }
}

class LibraryBusy implements Exception {
  const LibraryBusy();
}
