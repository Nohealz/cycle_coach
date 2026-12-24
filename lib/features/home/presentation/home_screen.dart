import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cycle_coach/features/classes/data/class_repo.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/utils/formatting.dart';
import 'package:cycle_coach/shared/music/connectors/web_upload_connector.dart';
import 'package:cycle_coach/shared/models/cue_card.dart';

Ride sampleRide() {
  final demo = demoTracks();
  Entry withCues(int i, List<(int, String)> cues) => demo[i].withCues([
    for (final (seconds, label) in cues)
      CueCard(
        id: newId(),
        title: label,
        offset: Duration(seconds: seconds),
      ),
  ]);
  return Ride(
    id: newId(),
    name: 'Rolling hills',
    createdAt: DateTime.now(),
    updatedAt: DateTime.now(),
    sections: {
      PlaylistKind.pre: [
        withCues(0, [
          (0, 'Find your rhythm'),
          (20, 'Relax your shoulders'),
          (75, 'Add a little resistance'),
        ]),
      ],
      PlaylistKind.workout: [
        withCues(1, [
          (0, 'Seated push'),
          (45, 'Lift the pace'),
          (105, 'Recover'),
        ]),
        withCues(2, [
          (0, 'Start the climb'),
          (60, 'Add resistance'),
          (150, 'Back to flat'),
        ]),
      ],
      PlaylistKind.post: [
        withCues(4, [(0, 'Easy spin'), (90, 'Slow the pedals')]),
      ],
    },
  );
}

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(classesProvider);
    return Scaffold(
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
                const Row(
                  children: [
                    Icon(Icons.directions_bike_rounded, color: lime, size: 30),
                    SizedBox(width: 10),
                    Text('Cycle Coach', style: heading),
                  ],
                ),
                const SizedBox(height: 40),
                Text(
                  latest == null ? 'Plan your first ride.' : 'Ready to ride?',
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
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: Text(
                            latest == null ? 'Try sample class' : 'Open player',
                          ),
                          onPressed: () async {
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
