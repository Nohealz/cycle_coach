import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:cycle_coach/features/classes/data/class_repo.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/utils/formatting.dart';
import 'package:cycle_coach/shared/data/song_repository.dart';
import 'package:cycle_coach/shared/models/cue_card.dart';
import 'package:cycle_coach/shared/services/audio_player_service.dart';
import 'package:cycle_coach/shared/settings/preferences.dart';
import '../domain/live_session.dart';
import 'controls.dart';
import 'cue_display.dart';
import 'queue_browser.dart';

class ClassPlayerScreen extends ConsumerWidget {
  const ClassPlayerScreen({super.key, this.classId, this.silent = false});
  final String? classId;
  final bool silent;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = ref.watch(sessionProvider);
    if (live != null && live.id == classId && live.player.silent == silent) {
      return _Studio(live, key: ObjectKey(live));
    }
    return ref
        .watch(classesProvider)
        .when(
          loading: () =>
              const Scaffold(body: Center(child: CircularProgressIndicator())),
          error: (_, _) => Scaffold(
            body: LibraryError(retry: () => ref.invalidate(classesProvider)),
          ),
          data: (rides) {
            final ride = rides.where((r) => r.id == classId).firstOrNull;
            if (ride == null || ride.entries.isEmpty) {
              return Scaffold(
                appBar: AppBar(leading: const BackLink()),
                body: const Center(child: Text('Class unavailable.')),
              );
            }
            final controller = ref.read(sessionProvider.notifier);
            void start() {
              if (context.mounted &&
                  ModalRoute.of(context)?.isCurrent == true) {
                controller.open(ride, silent: silent);
              }
            }

            if (live == null) {
              WidgetsBinding.instance.addPostFrameCallback((_) => start());
              return const Scaffold(
                body: Center(child: CircularProgressIndicator()),
              );
            }
            return Scaffold(
              appBar: AppBar(leading: const BackLink(), title: Text(ride.name)),
              body: PageBody(
                width: 490,
                child: ListView(
                  padding: const EdgeInsets.all(24),
                  children: [
                    Text('“${live.name}” is active', style: heading),
                    const SizedBox(height: 16),
                    const Text(
                      'Opening another session will end the current one.',
                    ),
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: () => context.replace(live.location),
                      child: const Text('Back to Live'),
                    ),
                    TextButton(
                      onPressed: () async {
                        if (live.player.locked) {
                          notice(
                            context,
                            'Unlock playback in the live class first.',
                          );
                          return;
                        }
                        if (await confirm(
                              context,
                              'Switch classes?',
                              'End the active session and open “${ride.name}”?',
                              'Switch',
                            ) &&
                            context.mounted) {
                          await controller.end(live);
                        }
                      },
                      child: const Text('End session and switch'),
                    ),
                  ],
                ),
              ),
            );
          },
        );
  }
}

class _Studio extends ConsumerStatefulWidget {
  const _Studio(this.session, {super.key});
  final LiveSession session;
  @override
  ConsumerState<_Studio> createState() => _StudioState();
}

class _StudioState extends ConsumerState<_Studio> {
  RidePlayer get p => widget.session.player;
  int? view;
  bool checking = false, writing = false;
  Timer? returnTimer;
  @override
  void initState() {
    super.initState();
    setPlayerOrientation(p.preferences.get(Pref.orientation));
  }

  @override
  void dispose() {
    returnTimer?.cancel();
    setPlayerOrientation('Automatic');
    super.dispose();
  }

  void backToLive() {
    returnTimer?.cancel();
    if (mounted) setState(() => view = null);
  }

  void restartTimer() {
    returnTimer?.cancel();
    final seconds = p.preferences.get(Pref.returnDelay);
    if (view == null || seconds == 0 || writing || checking) return;
    returnTimer = Timer(Duration(seconds: seconds), () {
      if (!mounted || view == null) return;
      if (ModalRoute.of(context)?.isCurrent == true) {
        backToLive();
      } else {
        restartTimer();
      }
    });
  }

  void browse(int i) {
    setState(() => view = i);
    restartTimer();
  }

  Future<void> end() async {
    if (p.locked || p.busy) return;
    if (!p.finished &&
        p.preferences.get(Pref.confirmEnd) &&
        !await confirm(
          context,
          'End class?',
          'This will stop playback. Your saved class and cues will stay on this device.',
          'End class',
        )) {
      return;
    }
    if (!mounted) return;
    final closed = await ref.read(sessionProvider.notifier).end(widget.session);
    if (!mounted || !closed) return;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/');
    }
  }

  Future<void> check() async {
    setState(() => checking = true);
    final problems = p.silent
        ? <String, String>{}
        : p.disconnected
        ? {
            for (final q in p.queue)
              if (!isDemo(q.entry)) q.entry.song.id: 'Reconnect in Settings.',
          }
        : await checkTracks(p.queue.map((q) => q.entry), p.music);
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
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final q in p.queue)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  problems.containsKey(q.entry.song.id)
                      ? Icons.warning_amber
                      : Icons.check_circle_outline,
                  color: problems.containsKey(q.entry.song.id)
                      ? Colors.amber
                      : lime,
                ),
                title: Text(q.entry.song.title),
                subtitle: Text(
                  problems[q.entry.song.id] ??
                      (p.silent || isDemo(q.entry)
                          ? 'Silent rehearsal'
                          : 'In your library'),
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

  Future<void> edit(int i, CueCard? existing, {bool delete = false}) async {
    if (writing) return;
    returnTimer?.cancel();
    final entry = p.queue[i].entry;
    final offset = i == p.index ? p.position : Duration.zero;
    setState(() => writing = true);
    try {
      final list = [...entry.cues];
      if (delete) {
        if (!await confirm(context, 'Delete cue?', existing!.title, 'Delete')) {
          return;
        }
        list.remove(existing);
      } else {
        final result = await cueForm(context, entry, offset, cue: existing);
        if (result == null) return;
        list.removeWhere((c) => c.id == result.id);
        list.add(result);
      }
      if (!mounted) return;
      final changed = entry.withCues(list);
      final player = p;
      await ref
          .read(classesProvider.notifier)
          .saveCues(widget.session.id, changed);
      player.updateEntry(changed);
      if (mounted) notice(context, delete ? 'Cue removed.' : 'Cue saved.');
    } catch (_) {
      if (mounted) notice(context, 'Could not save cue. Please retry.');
    } finally {
      if (mounted) {
        setState(() => writing = false);
        restartTimer();
      }
    }
  }

  Future<void> playTrack(int index) async {
    if (!await confirm(
          context,
          'Change the live song?',
          p.queue[index].entry.song.title,
          'Play now',
        ) ||
        !mounted) {
      return;
    }
    backToLive();
    await p.select(index, continuePlaying: true);
  }

  Widget sections(Color accent) {
    final selected = p.queue[view ?? p.index].kind;
    return Row(
      children: [
        for (final kind in PlaylistKind.values)
          if (p.first(kind) >= 0)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: TextButton(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 2),
                    minimumSize: const Size(36, 40),
                    backgroundColor: selected == kind
                        ? sectionColor(
                            kind,
                            p.preferences,
                          ).withValues(alpha: 0.15)
                        : panel,
                    foregroundColor: selected == kind
                        ? sectionColor(kind, p.preferences)
                        : muted,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                  ),
                  onPressed: () => browse(p.first(kind)),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (p.kind == kind) ...[
                          Icon(
                            Icons.graphic_eq_rounded,
                            color: accent,
                            size: 16,
                            semanticLabel: 'Live section',
                          ),
                          const SizedBox(width: 3),
                        ],
                        Text(kind.label),
                      ],
                    ),
                  ),
                ),
              ),
            ),
      ],
    );
  }

  Widget startButton() {
    final target = p.nextSection;
    if (target == null || p.finished) return const SizedBox.shrink();
    final color = sectionColor(target, p.preferences);
    final label = target == PlaylistKind.workout
        ? 'Start Class'
        : 'Start Cooldown';
    final fade = p.preferences.get(Pref.fade);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: color,
            foregroundColor: ink,
            minimumSize: const Size(46, 42),
          ),
          onPressed: p.locked || p.busy
              ? null
              : () {
                  backToLive();
                  p.startSection(target);
                },
          icon: const Icon(Icons.skip_next_rounded),
          label: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(p.transition == null ? label : 'Starting ${target.label}…'),
              if (p.playing && p.transition == null && fade > 0)
                Text(
                  p.canFade ? '  ·  ${fade}s fade' : '  ·  Direct',
                  style: const TextStyle(fontSize: 12),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget trackInfo(Color accent, {required bool compact}) {
    final song = p.entry.song;
    final issue = p.silent ? null : trackProblem(p.entry, p.music);
    final estimate = TimeOfDay.fromDateTime(
      DateTime.now().add(p.remaining),
    ).format(context);
    final indefinite =
        p.waiting ||
        p.boundary == Boundary.repeat ||
        (p.kind == PlaylistKind.pre && !p.preferences.get(Pref.startWorkout)) ||
        (!p.preferences.get(Pref.advance) && p.following != null);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text(
                p.silent
                    ? 'SILENT REHEARSAL'
                    : '${view == null ? "TRACK" : "LIVE"} ${p.index + 1} / ${p.queue.length}',
                style: accentLabel.copyWith(color: accent),
              ),
            ),
            Text(
              '${durationToMMSS(p.remaining)} left',
              style: digits.copyWith(color: muted),
            ),
          ],
        ),
        const SizedBox(height: 4),
        InkWell(
          onTap: () => browse(p.index),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      song.title,
                      style: TextStyle(
                        fontSize: compact ? 17 : 20,
                        fontWeight: FontWeight.bold,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      song.artist,
                      style: TextStyle(color: p.demo ? accent : muted),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const Icon(Icons.queue_music_rounded, color: muted),
            ],
          ),
        ),
        if (issue != null)
          Text(issue, style: const TextStyle(color: Colors.amber)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 12,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Text(
              'Workout ${durationToMMSS(p.workoutElapsed)}',
              style: digits.copyWith(fontSize: 13, color: accent),
            ),
            Text(
              p.finished
                  ? 'Finished'
                  : indefinite
                  ? 'Manual start'
                  : 'Est. $estimate',
              style: digits.copyWith(fontSize: 13, color: muted),
            ),
          ],
        ),
        if (view != null && p.cues.current != null)
          Text(
            p.cues.current!.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: accent, fontWeight: FontWeight.w700),
          ),
        SizedBox(height: compact ? 6 : 12),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(preferencesProvider, (old, next) {
      if (old?.get(Pref.returnDelay) != next.get(Pref.returnDelay)) {
        restartTimer();
      }
      if (old?.get(Pref.orientation) != next.get(Pref.orientation)) {
        setPlayerOrientation(next.get(Pref.orientation));
      }
    });
    return ListenableBuilder(
      listenable: p,
      builder: (context, _) {
        final prefs = p.preferences;
        final accent = sectionColor(p.kind, prefs);
        final motion =
            !prefs.get(Pref.reduce) && !MediaQuery.disableAnimationsOf(context);
        final base = Theme.of(context);
        final media = MediaQuery.of(context);
        final height = media.size.height - media.padding.vertical;
        final small = height < 570;
        final scale =
            media.textScaler.scale(16) / 16 * prefs.get(Pref.playerSize);
        final editAction = p.locked || writing ? null : edit;
        final EditCue? remove = p.locked || writing
            ? null
            : (i, c) => edit(i, c, delete: true);
        return Listener(
          onPointerDown: (_) => restartTimer(),
          onPointerMove: (_) => restartTimer(),
          onPointerSignal: (_) => restartTimer(),
          child: AnimatedTheme(
            duration: motion
                ? const Duration(milliseconds: 350)
                : Duration.zero,
            data: base.copyWith(
              colorScheme: base.colorScheme.copyWith(primary: accent),
            ),
            child: Scaffold(
              appBar: AppBar(
                toolbarHeight: small ? 44 : 54,
                leading: view == null
                    ? const BackLink()
                    : IconButton(
                        tooltip: 'Back to Live',
                        onPressed: backToLive,
                        icon: const Icon(Icons.arrow_back),
                      ),
                titleSpacing: 0,
                title: view == null
                    ? Text(
                        widget.session.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      )
                    : TextButton.icon(
                        onPressed: backToLive,
                        icon: const Icon(Icons.graphic_eq_rounded, size: 17),
                        label: const FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text('Back to Live'),
                        ),
                      ),
                actions: [
                  if (view == null)
                    IconButton(
                      tooltip: 'Check class',
                      onPressed: checking || p.busy || p.playing ? null : check,
                      icon: checking
                          ? const SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.fact_check_outlined),
                    ),
                  IconButton(
                    tooltip: p.locked ? 'Unlock controls' : 'Lock controls',
                    onPressed: p.toggleLock,
                    icon: Icon(
                      p.locked ? Icons.lock_rounded : Icons.lock_open_outlined,
                      color: p.locked ? accent : muted,
                      size: 21,
                    ),
                  ),
                  IconButton(
                    tooltip: 'End class',
                    onPressed: p.busy || p.locked || writing ? null : end,
                    icon: const Icon(Icons.stop_circle_outlined),
                  ),
                ],
              ),
              body: MediaQuery(
                data: media
                    .removePadding(removeTop: true)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: PageBody(
                  width: 950,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
                    child: LayoutBuilder(
                      builder: (context, box) {
                        final split =
                            box.maxWidth >= 600 &&
                            box.maxHeight < 580 &&
                            scale <= 1.32;
                        final compact = box.maxHeight < 600;
                        final controls = AbsorbPointer(
                          absorbing: checking,
                          child: Transport(p, key: ValueKey(p.index)),
                        );
                        final head = Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            sections(accent),
                            trackInfo(accent, compact: compact),
                          ],
                        );
                        final content = view != null
                            ? QueueBrowser(
                                p,
                                view!,
                                browse: browse,
                                edit: editAction,
                                remove: remove,
                                play: playTrack,
                              )
                            : ListView(
                                key: ValueKey(p.index),
                                primary: false,
                                padding: EdgeInsets.zero,
                                children: [
                                  CueDisplay(p, compact: compact),
                                  const SizedBox(height: 6),
                                  TrackCues(
                                    p,
                                    p.index,
                                    edit: editAction,
                                    remove: remove,
                                  ),
                                ],
                              );
                        if (split) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: SingleChildScrollView(
                                  primary: false,
                                  child: Column(
                                    children: [head, controls, startButton()],
                                  ),
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(child: content),
                            ],
                          );
                        }
                        if (box.maxHeight < 420 ||
                            scale > 1.4 ||
                            p.error != null) {
                          return ListView(
                            children: [
                              sections(accent),
                              controls,
                              startButton(),
                              trackInfo(accent, compact: true),
                              SizedBox(
                                height: box.maxHeight.clamp(350, 650),
                                child: content,
                              ),
                            ],
                          );
                        }
                        return Column(
                          children: [
                            head,
                            Expanded(child: content),
                            const Divider(height: 1),
                            controls,
                            startButton(),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
