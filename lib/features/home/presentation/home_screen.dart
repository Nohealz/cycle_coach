import 'package:flutter/material.dart';
import 'package:cycle_coach/features/updates/launch_gate.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cycle_coach/features/classes/data/class_repo.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/utils/formatting.dart';
import 'package:cycle_coach/features/class_player/presentation/session_bar.dart';
import 'package:cycle_coach/features/class_player/domain/live_session.dart';
import 'package:cycle_coach/features/classes/domain/sample_ride.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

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
            final latest = rides.firstOrNull;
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
                if (session == null) const OptionalUpdateBanner(),
                const SizedBox(height: 40),
                Text(
                  session != null
                      ? 'Current class'
                      : latest == null
                      ? 'Plan your first ride.'
                      : 'Ready to ride?',
                  style: const TextStyle(
                    fontSize: 34,
                    height: 1.1,
                    letterSpacing: -1.4,
                    fontWeight: FontWeight.w800,
                  ),
                ),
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
                          latest == null ||
                                  latest.entries.every(
                                    (e) => e.song.source == 'demo',
                                  )
                              ? 'SILENT REHEARSAL'
                              : 'LAST EDITED',
                          style: accentLabel.copyWith(color: aqua),
                        ),
                        const SizedBox(height: 10),
                        Text(latest?.name ?? 'Rolling hills', style: heading),
                        const SizedBox(height: 6),
                        Text(
                          latest == null
                              ? 'Try the cue countdown with a sample class. No music account needed.'
                              : '${trackCount(latest.entries.length)}   •   ${durationToMMSS(latest.duration)}   •   ${cueCount(latest.entries.fold<int>(0, (n, e) => n + e.cues.length))}',
                          style: const TextStyle(color: muted),
                        ),
                      ],
                      const SizedBox(height: 18),
                      SizedBox(
                        height: 52,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            for (final h in [
                              8,
                              12,
                              14,
                              16,
                              16,
                              22,
                              26,
                              25,
                              28,
                              32,
                              34,
                              22,
                              19,
                              18,
                              22,
                              30,
                              37,
                              48,
                              48,
                              44,
                              32,
                              24,
                              19,
                              25,
                              31,
                              36,
                              41,
                              42,
                              32,
                              20,
                              16,
                              14,
                              12,
                              10,
                            ])
                              Expanded(
                                child: Container(
                                  margin: const EdgeInsets.symmetric(
                                    horizontal: 1.6,
                                  ),
                                  height: h.toDouble(),
                                  decoration: BoxDecoration(
                                    color: h > 32
                                        ? lime
                                        : h > 18
                                        ? aqua
                                        : const Color(0xff577e76),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          icon: Icon(
                            session == null
                                ? Icons.play_arrow_rounded
                                : Icons.graphic_eq_rounded,
                          ),
                          label: Text(
                            session != null
                                ? 'Back to Live'
                                : latest == null
                                ? 'Try sample class'
                                : 'Open player',
                          ),
                          onPressed: () async {
                            if (session != null) {
                              context.push(session.location);
                              return;
                            }
                            final ride = latest ?? sampleRide();
                            if (latest == null) {
                              try {
                                await ref
                                    .read(classesProvider.notifier)
                                    .save(ride);
                              } catch (_) {
                                if (context.mounted) {
                                  notice(context, 'Could not save sample.');
                                }
                                return;
                              }
                            }
                            if (context.mounted) {
                              context.push(
                                '/class-player?id=${Uri.encodeQueryComponent(ride.id)}',
                              );
                            }
                          },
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
