import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/theme/app_theme.dart';
import 'launch_update.dart';

/// The navigator and file inbox are mounted once, after the launch decision.
/// A class, an import or a draft can never be interrupted by a late result.
class LaunchGate extends ConsumerStatefulWidget {
  const LaunchGate({required this.child, super.key});
  final Widget child;

  @override
  ConsumerState<LaunchGate> createState() => _LaunchGateState();
}

class _LaunchGateState extends ConsumerState<LaunchGate> {
  bool continued = false;

  @override
  Widget build(BuildContext context) {
    if (continued) return widget.child;
    final result = ref.watch(launchUpdateProvider);
    if (result.isLoading) {
      return const ColoredBox(
        color: ink,
        child: Center(child: CycleCoachIcon(size: 60)),
      );
    }
    final update = result.asData?.value;
    if (update == null || update.level == UpdateLevel.optional) {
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
                onContinue: () => setState(() => continued = true),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class OptionalUpdateBanner extends ConsumerWidget {
  const OptionalUpdateBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final update = ref.watch(launchUpdateProvider).asData?.value;
    if (update == null || update.level != UpdateLevel.optional) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: Material(
        color: lime.withValues(alpha: .09),
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          leading: const Icon(Icons.system_update_rounded, color: lime),
          title: const Text('Update available'),
          subtitle: Text('Cycle Coach ${update.label}'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => showDialog<void>(
            context: context,
            animationStyle: AppMotion.dialog(context),
            builder: (dialog) => Dialog(
              insetPadding: const EdgeInsets.all(20),
              child: SingleChildScrollView(
                child: _UpdateCard(
                  update,
                  onContinue: () => Navigator.pop(dialog),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _UpdateCard extends StatefulWidget {
  const _UpdateCard(this.update, {required this.onContinue});
  final LaunchUpdate update;
  final VoidCallback onContinue;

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
    final required = update.level == UpdateLevel.required;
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
            Text(
              required ? 'Update required' : 'Update available',
              style: heading,
            ),
            if (required) ...[
              const SizedBox(height: 8),
              const Text('Update Cycle Coach to continue using this app.'),
            ],
            if (update.notes.isNotEmpty) ...[
              const SizedBox(height: 18),
              const Text(
                'What’s new',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              Text(
                update.notes,
                style: const TextStyle(height: 1.4, color: muted),
              ),
            ],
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
            if (!required || update.preview)
              TextButton(
                onPressed: widget.onContinue,
                child: Text(switch (update.level) {
                  UpdateLevel.required => 'Exit update preview',
                  UpdateLevel.recommended => 'Remind me next launch',
                  UpdateLevel.optional => 'Close',
                }),
              ),
          ],
        ),
      ),
    );
  }
}
