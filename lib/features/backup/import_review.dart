import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cycle_coach/features/classes/data/class_repo.dart';
import 'package:cycle_coach/shared/data/song_repository.dart';
import 'package:cycle_coach/shared/music/connectors/connector_registry.dart';
import 'package:cycle_coach/shared/music/connectors/music_connector.dart';
import 'package:cycle_coach/shared/settings/preferences.dart';
import 'package:cycle_coach/shared/music/music_agreement.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/utils/formatting.dart';
import 'class_files.dart';

/// Callers keep the library reserved from file open through confirmation.
Future<void> reviewPlans(
  NavigatorState navigator,
  List<Ride> plans, {
  bool recovery = false,
}) async {
  if (plans.isEmpty) {
    throw const FormatException('This backup contains no classes.');
  }
  await navigator.push(
    MaterialPageRoute<void>(builder: (_) => _Review(plans, recovery: recovery)),
  );
}

class _Review extends ConsumerStatefulWidget {
  const _Review(this.plans, {required this.recovery});
  final List<Ride> plans;
  final bool recovery;
  @override
  ConsumerState<_Review> createState() => _ReviewState();
}

class _ReviewState extends ConsumerState<_Review> {
  late List<Ride> plans = widget.plans;
  late final selected = plans.map((r) => r.id).toSet();
  bool busy = false;
  bool checked = false;
  String? matching;
  bool stop = false;
  String? error;
  List<Ride> get chosen => plans.where((r) => selected.contains(r.id)).toList();

  Future<void> match() async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      stop = false;
      if (!ref.read(preferencesProvider).musicAllowed) {
        if (await requestMusicConnection(context, ref) !=
                MusicChoice.connected ||
            !mounted) {
          return;
        }
      }
      matching = 'Connecting to your library…';
      final results = await matchPlans(
        chosen,
        ref.read(musicProvider),
        cancelled: () => stop || !mounted,
        progress: (current, total) => setState(() {
          matching = 'Checking song $current of $total';
        }),
      );
      final byId = {for (final r in results) r.id: r};
      plans = [for (final r in plans) byId[r.id] ?? r];
      checked = true;
    } catch (e) {
      error = e is LibraryIssue
          ? e.message
          : 'Library unavailable. You can still import and replace songs later.';
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          matching = null;
        });
      }
    }
  }

  Future<void> save() async {
    if (busy || selected.isEmpty) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref.read(classesProvider.notifier).importCopies(chosen);
      if (!mounted) return;
      notice(
        context,
        widget.recovery
            ? 'Copy restored.'
            : selected.length == 1
            ? 'Class imported.'
            : 'Classes imported.',
      );
      Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = 'Could not import. Check storage and try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final library = ref.watch(classesProvider);
    final music = ref.watch(musicProvider);
    final connected = ref.watch(preferencesProvider).musicAllowed;
    final songs = chosen
        .expand((r) => r.entries)
        .where((e) => !isDemo(e))
        .toList();
    final missing = songs.where((e) => trackProblem(e, music) != null).length;
    final all = selected.length == plans.length;
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.recovery ? 'Restore a copy' : 'Review import'),
        ),
        body: PageBody(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 24),
            itemCount: plans.length + 2,
            itemBuilder: (context, i) {
              if (i == 0) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Adds separate copies to Classes. Existing classes stay unchanged. No audio is included.',
                    ),
                    if (plans.length > 1)
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => setState(() {
                                if (all) {
                                  selected.clear();
                                } else {
                                  selected.addAll(plans.map((r) => r.id));
                                }
                              }),
                        child: Text(all ? 'Clear selection' : 'Select all'),
                      ),
                  ],
                );
              }
              if (i <= plans.length) {
                final r = plans[i - 1];
                final count = r.entries.fold<int>(
                  0,
                  (n, e) => n + e.cues.length,
                );
                return Card(
                  child: ExpansionTile(
                    leading: Checkbox(
                      semanticLabel: 'Import ${r.name}',
                      value: selected.contains(r.id),
                      onChanged: busy
                          ? null
                          : (value) => setState(() {
                              if (value == true) {
                                selected.add(r.id);
                              } else {
                                selected.remove(r.id);
                              }
                            }),
                    ),
                    title: Text(r.name),
                    subtitle: Text(
                      '${durationToMMSS(r.duration)} · ${trackCount(r.entries.length)} · ${cueCount(count)}',
                    ),
                    children: [
                      for (final kind in PlaylistKind.values)
                        if (r.sections[kind]!.isNotEmpty) ...[
                          ListTile(
                            title: Text(
                              kind.title,
                              style: const TextStyle(color: aqua),
                            ),
                          ),
                          for (final e in r.sections[kind]!)
                            ListTile(
                              title: Text(e.displayTitle),
                              subtitle: Text(
                                [
                                  e.displaySubtitle,
                                  if (e.rating case final rating?) rating,
                                ].join(' · '),
                              ),
                              trailing: isDemo(e)
                                  ? const Icon(
                                      Icons.volume_off,
                                      semanticLabel: 'Silent rehearsal',
                                    )
                                  : trackProblem(e, music) != null
                                  ? const Icon(
                                      Icons.link_off,
                                      semanticLabel: 'Needs linking',
                                    )
                                  : const Icon(
                                      Icons.link,
                                      semanticLabel: 'Linked',
                                      color: aqua,
                                    ),
                            ),
                        ],
                    ],
                  ),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 14),
                  if (songs.isNotEmpty && !widget.recovery) ...[
                    Text(
                      missing == 0
                          ? 'All songs matched.'
                          : checked
                          ? '$missing of ${songs.length} songs need linking.'
                          : 'Match these songs with your own music library.',
                    ),
                    if (missing > 0) ...[
                      const Text(
                        'You can import now and replace unmatched songs in Edit. Your cues stay with each song.',
                      ),
                      if (music.supported)
                        OutlinedButton.icon(
                          onPressed: busy ? null : match,
                          icon: const Icon(Icons.library_music_outlined),
                          label: Text(
                            connected
                                ? 'Match my songs'
                                : 'Connect to match songs',
                          ),
                        )
                      else
                        const Text(
                          'Connect your music library in Settings to match songs.',
                        ),
                    ],
                  ],
                  if (error != null || library.hasError)
                    Text(
                      error ?? 'Could not open the class library.',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  const SizedBox(height: 16),
                  if (busy && ModalRoute.isCurrentOf(context) == true)
                    const LinearProgressIndicator(),
                  if (matching != null) ...[
                    Text(stop ? 'Finishing current song…' : matching!),
                    TextButton(
                      onPressed: stop
                          ? null
                          : () => setState(() => stop = true),
                      child: const Text('Stop matching'),
                    ),
                  ],
                  FilledButton(
                    onPressed: busy || !library.hasValue || selected.isEmpty
                        ? null
                        : save,
                    child: Text(
                      widget.recovery
                          ? 'Restore as copy'
                          : selected.length == 1
                          ? 'Import class'
                          : 'Import ${selected.length} classes',
                    ),
                  ),
                  TextButton(
                    onPressed: busy ? null : () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
