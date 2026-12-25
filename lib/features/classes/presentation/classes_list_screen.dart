import 'package:flutter/material.dart';
import '../../backup/backup_screen.dart';
import '../../backup/class_files.dart';
import '../../backup/activity.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:cycle_coach/features/class_player/presentation/session_bar.dart';
import 'package:cycle_coach/features/class_player/presentation/class_player_screen.dart';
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
    final idle = ref.watch(activityProvider) == Activity.idle;
    final repo = ref.read(classesProvider.notifier);
    return Scaffold(
      bottomNavigationBar: const SessionBar(),
      appBar: AppBar(
        leading: const BackLink(),
        title: const Text('Classes'),
        actions: [
          IconButton(
            tooltip: 'Back up or restore',
            onPressed: classes.hasValue && idle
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
                          if (!live)
                            PopupMenuButton<String>(
                              popUpAnimationStyle: AppMotion.menu(context),
                              tooltip: 'Class options',
                              onSelected: (action) async {
                                try {
                                  if (action == 'share') {
                                    await shareClass(context, ref, r);
                                  } else if (action == 'duplicate') {
                                    await repo.save(
                                      r.duplicate('${r.name} (copy)'),
                                    );
                                  } else if (ref.read(sessionProvider)?.id ==
                                      r.id) {
                                    notice(
                                      context,
                                      'End the live class before deleting it.',
                                    );
                                  } else if (await confirm(
                                        context,
                                        'Delete class?',
                                        'Remove “${r.name}” and its cues from this device?',
                                        'Delete',
                                        destructive: true,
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
                              itemBuilder: (_) => [
                                if (ref.read(classFilesProvider).supported)
                                  PopupMenuItem(
                                    value: 'share',
                                    enabled: idle,
                                    child: const _MenuAction(
                                      Icons.ios_share,
                                      'Share class',
                                    ),
                                  ),
                                const PopupMenuItem(
                                  value: 'duplicate',
                                  child: _MenuAction(
                                    Icons.copy_outlined,
                                    'Duplicate',
                                  ),
                                ),
                                const PopupMenuDivider(),
                                const PopupMenuItem(
                                  value: 'delete',
                                  child: _MenuAction(
                                    Icons.delete_outline,
                                    'Delete',
                                    destructive: true,
                                  ),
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
                      Row(
                        children: [
                          Expanded(
                            child: FilledButton.icon(
                              icon: Icon(
                                live
                                    ? Icons.graphic_eq_rounded
                                    : Icons.play_arrow_rounded,
                              ),
                              label: Text(live ? 'Back to Live' : 'Play'),
                              onPressed: () => context.push(
                                live
                                    ? active!.location
                                    : '/class-player?id=$id',
                                extra: live
                                    ? null
                                    : ClassPlayerScreen.checkIntent,
                              ),
                            ),
                          ),
                          if (!live) ...[
                            const SizedBox(width: 12),
                            Expanded(
                              child: OutlinedButton.icon(
                                icon: const Icon(Icons.edit_outlined),
                                label: const Text('Edit'),
                                onPressed: () =>
                                    context.push('/create-class?id=$id'),
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (!live && !r.entries.every(isDemo))
                        Align(
                          alignment: Alignment.center,
                          child: TextButton.icon(
                            onPressed: () =>
                                context.push('/class-player?id=$id&silent=1'),
                            icon: const Icon(Icons.volume_off_outlined),
                            label: const Text('Rehearse silently'),
                          ),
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

class _MenuAction extends StatelessWidget {
  const _MenuAction(this.icon, this.text, {this.destructive = false});
  final IconData icon;
  final String text;
  final bool destructive;
  @override
  Widget build(BuildContext context) {
    final color = destructive ? Theme.of(context).colorScheme.error : null;
    return Row(
      children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 12),
        Flexible(
          child: Text(text, style: TextStyle(color: color)),
        ),
      ],
    );
  }
}
