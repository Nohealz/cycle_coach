import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:cycle_coach/features/class_player/presentation/session_bar.dart';
import 'package:cycle_coach/features/class_player/domain/live_session.dart';
import '../data/class_repo.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/utils/formatting.dart';
import 'package:cycle_coach/shared/data/song_repository.dart';

class ClassesListScreen extends ConsumerWidget {
  const ClassesListScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final classes = ref.watch(classesProvider);
    final active = ref.watch(sessionProvider);
    final repo = ref.read(classesProvider.notifier);
    return Scaffold(
      bottomNavigationBar: const SessionBar(),
      appBar: AppBar(
        leading: const BackLink(),
        title: const Text('Classes'),
        actions: [
          IconButton(
            tooltip: 'Back up or restore',
            onPressed: classes.hasValue
                ? () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const BackupScreen()),
                  )
                : null,
            icon: const Icon(Icons.settings_backup_restore_rounded),
          ),
          IconButton(
            tooltip: 'New class',
            onPressed: () => context.push('/create-class'),
            icon: const Icon(Icons.add_circle_outline),
          ),
        ],
      ),
      body: PageBody(
        child: classes.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) =>
              LibraryError(retry: () => ref.invalidate(classesProvider)),
          data: (rides) {
            if (rides.isEmpty) {
              return Center(
                child: FilledButton.icon(
                  icon: const Icon(Icons.add),
                  onPressed: () => context.push('/create-class'),
                  label: const Text('Create Class'),
                ),
              );
            }
            return ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: rides.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (ctx, i) {
                final r = rides[i];
                final id = Uri.encodeQueryComponent(r.id);
                final live = active?.id == r.id;
                return Container(
                  padding: const EdgeInsets.fromLTRB(18, 12, 12, 16),
                  decoration: BoxDecoration(
                    color: panel,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(child: Text(r.name, style: heading)),
                          PopupMenuButton<String>(
                            tooltip: 'Class options',
                            onSelected: (action) async {
                              try {
                                if (action == 'duplicate') {
                                  await repo.save(
                                    r.duplicate('${r.name} (copy)'),
                                  );
                                } else if (live) {
                                  notice(
                                    context,
                                    'End the live class before deleting it.',
                                  );
                                } else if (await confirm(
                                      context,
                                      'Delete class?',
                                      'Remove “${r.name}” and its cues from this device?',
                                      'Delete',
                                    ) &&
                                    context.mounted) {
                                  await repo.delete(r.id);
                                }
                              } catch (_) {
                                if (context.mounted) {
                                  notice(
                                    context,
                                    'Could not save changes. Please try again.',
                                  );
                                }
                              }
                            },
                            itemBuilder: (_) => const [
                              PopupMenuItem(
                                value: 'duplicate',
                                child: Text('Duplicate'),
                              ),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text('Delete'),
                              ),
                            ],
                          ),
                        ],
                      ),
                      Text(
                        '${durationToMMSS(r.duration)}  •  ${trackCount(r.entries.length)}  •  ${cueCount(r.entries.fold<int>(0, (n, e) => n + e.cues.length))}',
                        style: const TextStyle(color: muted),
                      ),
                      if (r.entries.any(isDemo))
                        const Padding(
                          padding: EdgeInsets.only(top: 6),
                          child: Text(
                            'Includes silent rehearsal tracks',
                            style: TextStyle(color: aqua),
                          ),
                        ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          FilledButton.icon(
                            icon: const Icon(Icons.play_arrow_rounded),
                            label: Text(live ? 'Back to Live' : 'Play'),
                            onPressed: () => context.push(
                              live ? active!.location : '/class-player?id=$id',
                            ),
                          ),
                          OutlinedButton.icon(
                            icon: const Icon(Icons.edit_outlined),
                            label: const Text('Edit'),
                            onPressed: live
                                ? () => notice(
                                    context,
                                    'Edit cues from the player. End the session to change the playlist.',
                                  )
                                : () => context.push('/create-class?id=$id'),
                          ),
                          if (!live && !r.entries.every(isDemo))
                            TextButton.icon(
                              onPressed: () =>
                                  context.push('/class-player?id=$id&silent=1'),
                              icon: const Icon(Icons.volume_off_outlined),
                              label: const Text('Rehearse silently'),
                            ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class BackupScreen extends ConsumerStatefulWidget {
  const BackupScreen({super.key});
  @override
  ConsumerState<BackupScreen> createState() => _BackupState();
}

class _BackupState extends ConsumerState<BackupScreen> {
  final input = TextEditingController();
  bool busy = false;
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  Future<void> restore() async {
    if (busy) return;
    late List<Ride> rides;
    try {
      rides = decodeLibrary(input.text.trim());
    } catch (_) {
      notice(context, 'This is not a valid Cycle Coach backup.');
      return;
    }
    if (rides.isEmpty) {
      notice(context, 'This backup contains no classes.');
      return;
    }
    if (!await confirm(
          context,
          'Restore ${rides.length} classes?',
          'They will be added as separate copies. Existing classes will stay intact.',
          'Restore',
        ) ||
        !mounted) {
      return;
    }
    setState(() => busy = true);
    try {
      await ref.read(classesProvider.notifier).importCopies(rides);
      if (mounted) {
        notice(context, 'Classes restored.');
        Navigator.pop(context);
      }
    } catch (_) {
      if (mounted) {
        notice(context, 'Could not restore. Check available storage.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rides = ref.watch(classesProvider).requireValue;
    return Scaffold(
      appBar: AppBar(title: const Text('Backup & restore')),
      body: PageBody(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Text('Back up this device', style: heading),
            const SizedBox(height: 10),
            const Text(
              'Copy your class names, track references and cues into a private text file. Audio and sign-in details are excluded. Track references may need relinking on another device.',
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              icon: const Icon(Icons.copy),
              label: Text('Copy backup (${rides.length})'),
              onPressed: rides.isEmpty
                  ? null
                  : () async {
                      try {
                        await Clipboard.setData(
                          ClipboardData(text: encodeLibrary(rides)),
                        );
                        if (context.mounted) {
                          notice(
                            context,
                            'Copied. Paste into a file to keep your backup.',
                          );
                        }
                      } catch (_) {
                        if (context.mounted) {
                          notice(context, 'Clipboard access failed.');
                        }
                      }
                    },
            ),
            const SizedBox(height: 32),
            const Text('Restore a backup', style: heading),
            const SizedBox(height: 14),
            TextField(
              controller: input,
              maxLines: 6,
              autocorrect: false,
              decoration: const InputDecoration(
                hintText: 'Paste your backup text here',
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: busy ? null : restore,
              child: const Text('Review backup'),
            ),
          ],
        ),
      ),
    );
  }
}
