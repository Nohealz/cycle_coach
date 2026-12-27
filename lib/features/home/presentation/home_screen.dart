import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cycle_coach/features/classes/data/class_repo.dart';
import 'package:cycle_coach/features/classes/presentation/saved_class_widgets.dart';
import 'package:cycle_coach/shared/data/song_repository.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/utils/formatting.dart';
import 'package:cycle_coach/features/class_player/presentation/session_bar.dart';
import 'package:cycle_coach/features/class_player/domain/live_session.dart';
import 'package:cycle_coach/features/classes/domain/sample_ride.dart';
import 'ride_clock.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  Future<void> _trySample(
    BuildContext context,
    WidgetRef ref,
    Ride ride,
  ) async {
    try {
      await ref.read(classesProvider.notifier).save(ride);
    } catch (_) {
      if (context.mounted) notice(context, 'Could not save sample.');
      return;
    }
    if (context.mounted) {
      context.push('/class-player?id=${Uri.encodeQueryComponent(ride.id)}');
    }
  }

  Widget _currentClass(LiveSession session) {
    final player = session.player;
    return ListenableBuilder(
      listenable: player,
      child: Text(session.name, style: heading),
      builder: (context, title) {
        final section = player.kind.title.toUpperCase();
        final mode = player.demo ? '  ·  SILENT REHEARSAL' : '';
        final remaining = durationToMMSS(player.sectionRemaining);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$section$mode',
              style: accentLabel.copyWith(
                color: sectionColor(player.kind, player.preferences),
              ),
            ),
            const SizedBox(height: 10),
            title!,
            const SizedBox(height: 6),
            Text(
              'Track ${player.index + 1} of ${player.queue.length}   •   $remaining left in section',
              style: const TextStyle(color: muted),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(classesProvider);
    final session = ref.watch(sessionProvider);
    return Scaffold(
      bottomNavigationBar: const SessionBar(),
      body: PageBody(
        width: 680,
        child: library.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) =>
              LibraryError(retry: () => ref.invalidate(classesProvider)),
          data: (rides) {
            final preview = rides.firstOrNull ?? sampleRide();
            final featured = session == null
                ? preview
                : rides.where((ride) => ride.id == session.id).firstOrNull;
            return ListView(
              padding: const EdgeInsets.fromLTRB(22, 30, 22, 28),
              children: [
                Row(
                  children: [
                    const CycleCoachIcon(size: 36),
                    const SizedBox(width: 10),
                    const Expanded(child: Text('Cycle Coach', style: heading)),
                    IconButton(
                      tooltip: 'Settings',
                      icon: const Icon(Icons.settings_outlined),
                      onPressed: () => context.push('/settings'),
                    ),
                  ],
                ),
                if (session != null || rides.isEmpty) ...[
                  const SizedBox(height: 40),
                  Text(
                    session != null ? 'Current class' : 'Plan your first ride.',
                    style: const TextStyle(
                      fontSize: 34,
                      height: 1.1,
                      letterSpacing: -1.4,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.all(22),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    color: panel,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (session != null)
                        _currentClass(session)
                      else ...[
                        Text(
                          preview.entries.every(isDemo)
                              ? 'SILENT REHEARSAL'
                              : 'LAST EDITED',
                          style: accentLabel.copyWith(color: aqua),
                        ),
                        const SizedBox(height: 10),
                        Text(preview.name, style: heading),
                        const SizedBox(height: 6),
                        if (rides.isEmpty)
                          const Text(
                            'Try the cue countdown with a sample class. No music account needed.',
                            style: TextStyle(color: muted),
                          )
                        else
                          SavedClassSummary(preview),
                      ],
                      if (featured != null)
                        RideClock(featured, key: ObjectKey(featured)),
                      const SizedBox(height: 24),
                      if (session == null && rides.isNotEmpty)
                        SavedClassActions(classId: preview.id)
                      else
                        SizedBox(
                          width: double.infinity,
                          child: session != null
                              ? FilledButton.icon(
                                  icon: const Icon(Icons.graphic_eq_rounded),
                                  label: const Text('Back to Live'),
                                  onPressed: () =>
                                      context.push(session.location),
                                )
                              : FilledButton.icon(
                                  icon: const Icon(Icons.play_arrow_rounded),
                                  label: const Text('Try sample class'),
                                  onPressed: () =>
                                      _trySample(context, ref, preview),
                                ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                for (final item in [
                  (Icons.add_circle_outline, 'Create Class', '/create-class'),
                  (Icons.library_music_outlined, 'Classes', '/classes'),
                ])
                  ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 6,
                    ),
                    leading: Icon(item.$1, color: lime),
                    title: Text(
                      item.$2,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => context.push(item.$3),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
