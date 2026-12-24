import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cycle_coach/features/classes/data/class_repo.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/utils/formatting.dart';
import 'package:cycle_coach/shared/data/song_repository.dart';
import 'package:cycle_coach/shared/services/audio_player_service.dart';
import 'package:cycle_coach/shared/music/connectors/connector_registry.dart';
import 'controls.dart';
import 'package:cycle_coach/features/classes/domain/class_providers.dart';

class ClassPlayerScreen extends ConsumerWidget {
  const ClassPlayerScreen({super.key, this.classId});
  final String? classId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ref
        .watch(classesProvider)
        .when(
          loading: () =>
              const Scaffold(body: Center(child: CircularProgressIndicator())),
          error: (_, _) => Scaffold(
            body: LibraryError(retry: () => ref.invalidate(classesProvider)),
          ),
          data: (rides) {
            final ride = classId == null
                ? null
                : ref.watch(rideProvider(classId!));
            if (ride == null || ride.entries.isEmpty) {
              return Scaffold(
                appBar: AppBar(leading: const BackLink()),
                body: const Center(child: Text('Class unavailable.')),
              );
            }
            return _Studio(ride, key: ValueKey(ride.id));
          },
        );
  }
}

class _Studio extends ConsumerStatefulWidget {
  const _Studio(this.ride, {super.key});
  final Ride ride;
  @override
  ConsumerState<_Studio> createState() => _StudioState();
}

class _StudioState extends ConsumerState<_Studio> with WidgetsBindingObserver {
  late final RidePlayer p;
  bool checking = false, writing = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    p = RidePlayer(
      ref.read(musicProvider),
      buildQueue(widget.ride),
      elapsed: ref.read(rehearsalTimeProvider),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      p.interrupt();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    p.dispose();
    super.dispose();
  }

  Future<void> check() async {
    setState(() => checking = true);
    final problems = await checkTracks(widget.ride.entries, p.music);
    if (!mounted) return;
    setState(() => checking = false);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          problems.isEmpty ? 'Class check complete' : 'Tracks need attention',
        ),
        scrollable: true,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Library availability can change. Rehearse on this device before teaching.',
            ),
            const SizedBox(height: 12),
            for (final e in widget.ride.entries)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  problems.containsKey(e.song.id)
                      ? Icons.warning_amber
                      : Icons.check_circle_outline,
                  color: problems.containsKey(e.song.id) ? Colors.amber : lime,
                ),
                title: Text(e.song.title),
                subtitle: Text(
                  problems[e.song.id] ??
                      (isDemo(e) ? 'Silent rehearsal' : 'In your library'),
                ),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  Future<void> mark() async {
    final entry = p.entry;
    final cue = await cueForm(context, entry, p.position);
    if (cue == null || !mounted) return;
    final changed = entry.withCues([...entry.cues, cue]);
    setState(() => writing = true);
    try {
      await ref
          .read(classesProvider.notifier)
          .save(widget.ride.replaceEntry(changed));
      if (mounted) {
        final index = p.queue.indexWhere(
          (q) => q.entry.song.id == changed.song.id,
        );
        if (index == p.index) {
          p.updateEntry(changed);
        } else if (index >= 0) {
          p.queue[index] = (kind: p.queue[index].kind, entry: changed);
        }
        notice(context, 'Cue saved at ${durationToMMSS(cue.offset)}.');
      }
    } catch (_) {
      if (mounted) notice(context, 'Could not save cue. Please retry.');
    } finally {
      if (mounted) setState(() => writing = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: p,
    builder: (context, _) {
      final cue = p.cues;
      final song = p.entry.song;
      final next = p.index + 1 < p.queue.length
          ? p.queue[p.index + 1].entry
          : null;
      final remaining = cue.next == null
          ? p.length - p.position
          : cue.remaining;
      final seconds = (remaining.inMilliseconds / 1000).ceil();
      final warning = cue.warning;
      final issue = trackProblem(p.entry, p.music);
      return Scaffold(
        appBar: AppBar(
          leading: const BackLink(),
          title: Text(widget.ride.name),
          actions: [
            IconButton(
              tooltip: 'Check class',
              onPressed: checking || p.playing || p.busy ? null : check,
              icon: checking
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.fact_check_outlined),
            ),
          ],
        ),
        body: PageBody(
          width: 780,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxHeight < 570;
                final trackInfo = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        for (final kind in PlaylistKind.values)
                          if (p.queue.any((e) => e.kind == kind))
                            ChoiceChip(
                              showCheckmark: false,
                              label: Text(kind.label),
                              selected: p.kind == kind,
                              onSelected: p.busy
                                  ? null
                                  : (value) {
                                      if (value) {
                                        p.select(
                                          p.queue.indexWhere(
                                            (q) => q.kind == kind,
                                          ),
                                        );
                                      }
                                    },
                            ),
                      ],
                    ),
                    SizedBox(height: compact ? 6 : 16),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'TRACK ${p.index + 1} / ${p.queue.length}',
                            style: accentLabel,
                          ),
                        ),
                        Text(
                          '${durationToMMSS(p.remaining)} left',
                          style: digits.copyWith(color: muted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      song.title,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      song.artist,
                      style: TextStyle(color: p.demo ? aqua : muted),
                    ),
                    if (issue != null)
                      Text(issue, style: const TextStyle(color: Colors.amber)),
                    SizedBox(height: compact ? 10 : 22),
                  ],
                );
                final coaching = Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(22),
                        color: panel,
                      ),
                      padding: EdgeInsets.all(compact ? 16 : 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            p.finished ? 'COMPLETE' : 'NOW',
                            style: accentLabel.copyWith(color: lime),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            p.finished
                                ? 'Class complete'
                                : cue.current?.title ??
                                      (p.playing
                                          ? 'Follow the track'
                                          : 'Ready to ride'),
                            style: TextStyle(
                              fontSize: compact ? 31 : 42,
                              fontWeight: FontWeight.w800,
                              height: 1.05,
                              letterSpacing: -1.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      padding: EdgeInsets.all(compact ? 14 : 20),
                      decoration: BoxDecoration(
                        color: warning ? lime : panel,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  cue.next != null
                                      ? 'NEXT CUE'
                                      : next != null
                                      ? 'NEXT TRACK'
                                      : 'FINISH',
                                  style: accentLabel.copyWith(
                                    color: warning ? ink : muted,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  cue.next?.title ??
                                      next?.song.title ??
                                      'End of class',
                                  style: TextStyle(
                                    fontSize: 19,
                                    fontWeight: FontWeight.w700,
                                    color: warning ? ink : Colors.white,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Text(
                            durationToMMSS(Duration(seconds: seconds)),
                            style: digits.copyWith(
                              color: warning ? ink : aqua,
                              fontSize: compact ? 25 : 31,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Expanded(
                          child: Text('TRACK CUES', style: accentLabel),
                        ),
                        TextButton.icon(
                          onPressed: writing || p.busy ? null : mark,
                          icon: const Icon(Icons.add),
                          label: const Text('Mark cue'),
                        ),
                      ],
                    ),
                    for (final c in p.entry.cues)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        selected: cue.current == c,
                        leading: Text(durationToMMSS(c.offset), style: digits),
                        title: Text(c.title),
                        onTap: () => p.seek(c.offset),
                      ),
                  ],
                );
                final controls = AbsorbPointer(
                  absorbing: checking,
                  child: Transport(p),
                );
                final largeText =
                    MediaQuery.textScalerOf(context).scale(16) > 22;
                // In landscape keep both cue cards in sight alongside the transport.
                if (compact && constraints.maxWidth >= 615 && !largeText) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          primary: false,
                          child: Column(children: [trackInfo, controls]),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: SingleChildScrollView(
                          key: ValueKey(p.index),
                          primary: false,
                          child: coaching,
                        ),
                      ),
                    ],
                  );
                }
                if (constraints.maxHeight < 380 || largeText) {
                  return ListView(children: [controls, trackInfo, coaching]);
                }
                final content = Column(children: [trackInfo, coaching]);
                return Column(
                  children: [
                    Expanded(child: SingleChildScrollView(child: content)),
                    const Divider(height: 1),
                    controls,
                  ],
                );
              },
            ),
          ),
        ),
      );
    },
  );
}
