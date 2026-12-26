import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app_router.dart';
import '../../shared/theme/app_theme.dart';
import '../backup/activity.dart';
import 'launch_update.dart';

class LaunchGate extends ConsumerStatefulWidget {
  const LaunchGate({required this.child, super.key});
  final Widget child;

  @override
  ConsumerState<LaunchGate> createState() => _LaunchGateState();
}

class _LaunchGateState extends ConsumerState<LaunchGate>
    with WidgetsBindingObserver {
  bool backgrounded = false;
  bool exitPreview = false;
  late final router = ref.read(appRouterProvider).routerDelegate;
  bool waitingForDraft = false;

  void routeChanged() {
    if (!waitingForDraft) return;
    // GoRouter can notify while the navigator is building its pages.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && waitingForDraft) setState(() {});
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  @override
  void initState() {
    super.initState();
    router.addListener(routeChanged);
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    router.removeListener(routeChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      backgrounded = true;
    } else if (state == AppLifecycleState.resumed && backgrounded) {
      backgrounded = false;
      if (ref.read(updateChecksEnabled) &&
          !ref.read(launchUpdateProvider).isLoading) {
        ref.invalidate(launchUpdateProvider);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = ref.watch(launchUpdateProvider);
    // Riverpod keeps the last success on errors. Respect a beta withdrawal
    // deadline even if several consecutive rechecks fail.
    final required = result.value?.requiredUpdate;
    final update = required?.expired == true ? null : required;
    // A refresh must leave the mounted navigator, editor and live session intact.
    if (result.isLoading && !result.hasValue && !result.hasError) {
      return const ColoredBox(
        color: ink,
        child: Center(child: CycleCoachIcon(size: 60)),
      );
    }
    waitingForDraft =
        update != null &&
        router.currentConfiguration.matches.any(
          (m) => m.matchedLocation == '/create-class',
        );
    if (update == null ||
        (update.preview && exitPreview) ||
        waitingForDraft ||
        ref.watch(activityProvider) != Activity.idle) {
      return widget.child;
    }
    return Material(
      color: ink,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 410),
              child: _UpdateCard(
                update,
                checking: result.isLoading,
                retry: () => ref.invalidate(launchUpdateProvider),
                exitPreview: () => setState(() => exitPreview = true),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _UpdateCard extends StatefulWidget {
  const _UpdateCard(
    this.update, {
    required this.checking,
    required this.retry,
    required this.exitPreview,
  });
  final LaunchUpdate update;
  final bool checking;
  final VoidCallback retry, exitPreview;

  @override
  State<_UpdateCard> createState() => _UpdateCardState();
}

class _UpdateCardState extends State<_UpdateCard> {
  bool opening = false, failed = false;

  Future<void> open() async {
    if (opening) return;
    setState(() => opening = true);
    final opened = await widget.update.open();
    if (mounted) {
      setState(() {
        opening = false;
        failed = !opened;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final update = widget.update;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: panel,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const CycleCoachIcon(size: 36),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'CYCLE COACH  ${update.label}',
                    style: accentLabel.copyWith(color: aqua),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            const Text('Update required', style: heading),
            const SizedBox(height: 8),
            Text(
              'Install the latest version of Cycle Coach in ${update.destination} to continue. Your saved classes stay on this device.',
            ),
            const SizedBox(height: 20),
            if (update.preview)
              const Text(
                'Preview only. No update will be installed.',
                style: TextStyle(color: aqua),
              )
            else if (failed)
              Text(
                'Open ${update.destination} and select Cycle Coach to update manually.',
                style: const TextStyle(color: Colors.amber),
              ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: opening || update.preview ? null : open,
              icon: const Icon(Icons.open_in_new_rounded, size: 18),
              label: Text('Open ${update.destination}'),
            ),
            if (update.preview)
              TextButton(
                onPressed: widget.exitPreview,
                child: const Text('Exit update preview'),
              )
            else
              TextButton(
                onPressed: widget.checking ? null : widget.retry,
                child: Text(widget.checking ? 'Checking…' : 'Check again'),
              ),
          ],
        ),
      ),
    );
  }
}
