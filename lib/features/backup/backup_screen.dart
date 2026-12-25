import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cycle_coach/features/classes/data/class_repo.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'activity.dart';
import 'class_files.dart';
import 'import_review.dart';
import 'recovery.dart';

Future<void> _run(
  BuildContext context,
  WidgetRef ref,
  Future<void> Function() work,
) async {
  try {
    await ref.read(activityProvider.notifier).transfer(work);
  } catch (e) {
    if (!context.mounted) return;
    notice(context, switch (e) {
      LibraryBusy() => 'Finish the class or file transfer first.',
      FormatException() => e.message,
      PlatformException(code: 'invalid') =>
        'Choose a valid .cyclecoach file up to 8 MB.',
      _ =>
        'Could not complete the transfer. Check the file and available storage.',
    });
  }
}

Future<void> shareClass(BuildContext context, WidgetRef ref, Ride ride) =>
    _run(context, ref, () async {
      await ref
          .read(classFilesProvider)
          .export(ride.name, exportPlans([ride]), share: true);
    });

String _date(BuildContext context, DateTime date) {
  final local = date.toLocal();
  final day = MaterialLocalizations.of(context).formatMediumDate(local);
  return '$day · ${TimeOfDay.fromDateTime(local).format(context)}';
}

class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});
  @override
  ConsumerState<BackupScreen> createState() => _BackupState();
}

class _BackupState extends ConsumerState<BackupScreen> {
  final input = TextEditingController();
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> openFile(Future<String?> Function() read) =>
      _run(context, ref, () async {
        final data = await read();
        if (data != null && mounted) {
          await reviewPlans(Navigator.of(context), readPlans(data));
        }
      });

  Future<void> export(List<Ride> rides) => _run(context, ref, () async {
    final history = ref.read(recoveryProvider);
    final stamp = DateTime.now()
        .toIso8601String()
        .split('.')
        .first
        .replaceAll(':', '-');
    final saved = await ref
        .read(classFilesProvider)
        .export('Cycle Coach $stamp', exportPlans(rides), share: false);
    if (!saved) return;
    try {
      await history.markExported();
    } catch (_) {
      if (mounted) {
        notice(context, 'File saved. Could not record the backup date.');
      }
      return;
    }
    if (mounted) notice(context, 'Class library saved to Files.');
  });

  @override
  Widget build(BuildContext context) {
    final activity = ref.watch(activityProvider);
    final rides = ref.watch(classesProvider).asData?.value;
    final files = ref.watch(classFilesProvider);
    final busy = activity != Activity.idle;
    final locked = activity == Activity.session;
    final archive = locked ? null : ref.watch(historyProvider).asData?.value;
    final exported = archive?.exported;
    return Scaffold(
      appBar: AppBar(title: const Text('Backup & restore')),
      body: PageBody(
        child: locked
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text('End the class to back up, share or restore.'),
                ),
              )
            : rides == null
            ? const Center(child: Text('Library unavailable.'))
            : ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  const Text('Class library', style: heading),
                  const SizedBox(height: 8),
                  const Text(
                    'Includes your class plans, song details, themes and cues. Audio and sign-in details stay private.',
                  ),
                  if (files.supported) ...[
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: busy || rides.isEmpty
                          ? null
                          : () => export(rides),
                      icon: const Icon(Icons.save_alt),
                      label: const Text('Save library to Files'),
                    ),
                    Text(
                      exported == null
                          ? 'Choose iCloud Drive or On My iPhone.'
                          : 'Last saved · ${_date(context, exported)}',
                      style: const TextStyle(color: muted),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: busy ? null : () => openFile(files.pick),
                      icon: const Icon(Icons.folder_open),
                      label: const Text('Open .cyclecoach file'),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'To send a single class, choose Share class from its menu in Classes.',
                    ),
                  ],
                  const SizedBox(height: 22),
                  const Text('On this device', style: heading),
                  const SizedBox(height: 6),
                  const Text(
                    'Recent changes are kept for up to 30 days, limited to 40 copies or 2 MB. Restoring adds a copy.',
                  ),
                  if (ref.watch(recoveryProvider).failed ||
                      ref.watch(historyProvider).hasError)
                    const Text(
                      'Recovery history could not be updated. Save a backup to keep your work.',
                    ),
                  if (archive != null)
                    for (final deleted in [true, false])
                      _HistoryGroup(
                        deleted: deleted,
                        items: archive.items
                            .where((r) => r.deleted == deleted)
                            .toList(),
                      ),
                  const Divider(height: 32),
                  ExpansionTile(
                    shape: const Border(),
                    collapsedShape: const Border(),
                    tilePadding: EdgeInsets.zero,
                    title: const Text('Text backups'),
                    initiallyExpanded: !files.supported,
                    children: [
                      OutlinedButton.icon(
                        icon: const Icon(Icons.copy),
                        label: Text('Copy backup (${rides.length})'),
                        onPressed: rides.isEmpty || busy
                            ? null
                            : () => _run(context, ref, () async {
                                await Clipboard.setData(
                                  ClipboardData(text: exportPlans(rides)),
                                );
                                if (context.mounted) {
                                  notice(
                                    context,
                                    'Copied. Paste into a file to keep your backup.',
                                  );
                                }
                              }),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: input,
                        maxLines: 4,
                        autocorrect: false,
                        decoration: const InputDecoration(
                          hintText: 'Paste your backup text here',
                        ),
                      ),
                      const SizedBox(height: 12),
                      ValueListenableBuilder(
                        valueListenable: input,
                        builder: (_, value, child) => FilledButton(
                          onPressed: busy || value.text.trim().isEmpty
                              ? null
                              : () => openFile(() async => input.text),
                          child: child,
                        ),
                        child: const Text('Review backup'),
                      ),
                    ],
                  ),
                ],
              ),
      ),
    );
  }
}

class _HistoryGroup extends ConsumerWidget {
  const _HistoryGroup({required this.deleted, required this.items});
  final bool deleted;
  final List<Revision> items;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ExpansionTile(
    tilePadding: EdgeInsets.zero,
    title: Text(deleted ? 'Recently deleted' : 'Previous versions'),
    trailing: Text('${items.length}'),
    enabled: items.isNotEmpty,
    children: [
      for (final item in items)
        ListTile(
          title: Text(item.ride.name),
          subtitle: Text(_date(context, item.saved)),
          trailing: const Icon(Icons.restore),
          onTap: ref.watch(activityProvider) != Activity.idle
              ? null
              : () => _run(
                  context,
                  ref,
                  () => reviewPlans(Navigator.of(context), [
                    item.ride,
                  ], recovery: true),
                ),
        ),
    ],
  );
}
