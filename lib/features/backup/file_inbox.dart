import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'activity.dart';
import 'class_files.dart';
import 'import_review.dart';

/// Keep the current route intact when iOS sends a document. The first poll
/// also catches a cold launch before the platform channel was listening.
class FileInbox extends ConsumerStatefulWidget {
  const FileInbox({required this.navigatorKey, required this.child, super.key});
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;
  @override
  ConsumerState<FileInbox> createState() => _FileInboxState();
}

class _FileInboxState extends ConsumerState<FileInbox>
    with WidgetsBindingObserver {
  late final ClassFiles files;
  bool requested = false;
  bool reading = false;

  @override
  void initState() {
    super.initState();
    files = ref.read(classFilesProvider);
    if (files.supported) {
      WidgetsBinding.instance.addObserver(this);
      files.listen(request);
      request();
    }
  }

  @override
  void dispose() {
    if (files.supported) {
      WidgetsBinding.instance.removeObserver(this);
      files.listen(null);
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && requested) request();
  }

  void request() {
    requested = true;
    if (reading || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(drain());
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> drain() async {
    final navigator = widget.navigatorKey.currentState;
    if (!requested ||
        reading ||
        navigator == null ||
        ref.read(activityProvider) != Activity.idle ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    requested = false;
    reading = true;
    try {
      await ref.read(activityProvider.notifier).transfer(() async {
        while (mounted && navigator.mounted) {
          if (WidgetsBinding.instance.lifecycleState !=
              AppLifecycleState.resumed) {
            requested = true;
            return;
          }
          try {
            final data = await files.takePending();
            if (data == null || !mounted || !navigator.mounted) return;
            await reviewPlans(navigator, readPlans(data));
          } on PlatformException catch (e) {
            // iOS consumes one URL even if it is damaged. Continue with later files.
            if (e.code != 'invalid') rethrow;
            if (mounted) {
              showError(
                'Could not read this .cyclecoach file. Check that it is valid and under 8 MB.',
              );
            }
          } on FormatException catch (e) {
            if (mounted) showError(e.message);
          }
        }
      });
    } catch (_) {
      if (mounted) {
        showError(
          'Could not open the class file. Choose a .cyclecoach file under Back up or restore.',
        );
      }
    } finally {
      reading = false;
      if (mounted && requested) request();
    }
  }

  void showError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(activityProvider, (_, next) {
      if (next == Activity.idle && requested) request();
    });
    return widget.child;
  }
}
