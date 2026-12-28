import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:cycle_coach/features/classes/data/class_repo.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/data/song_repository.dart';
import 'package:cycle_coach/shared/models/cue_card.dart';
import 'package:cycle_coach/shared/services/audio_player_service.dart';
import 'package:cycle_coach/shared/settings/preferences.dart';
import 'package:cycle_coach/shared/music/music_agreement.dart';
import '../domain/live_session.dart';
import 'package:cycle_coach/shared/music/connectors/connector_registry.dart';
import 'package:cycle_coach/shared/music/connectors/music_connector.dart';
import 'package:cycle_coach/features/backup/activity.dart';
import 'controls.dart';
import 'session_bar.dart';
import 'package:cycle_coach/shared/music/song_review.dart';
import '../domain/live_return.dart';
import 'live_timeline.dart';
import 'cue_display.dart';
import 'queue_browser.dart';
import 'studio_controls.dart';

class ClassPlayerScreen extends ConsumerWidget {
  const ClassPlayerScreen({
    super.key,
    this.classId,
    this.silent = false,
    this.checkOnOpen = false,
  });
  // Only check a freshly opened class. Reattaching must leave playback alone.
  static const checkIntent = 'check';
  final bool checkOnOpen;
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
                final opened = controller.open(ride, silent: silent);
                if (checkOnOpen && opened != null) {
                  unawaited(opened.player.checkBeforePlay());
                }
              }
            }

            if (live == null) {
              final music = ref.read(musicProvider);
              if (!silent &&
                  music.supported &&
                  ride.entries.any(
                    (entry) => entry.song.source == music.source,
                  ) &&
                  !ref.watch(preferencesProvider).musicAllowed) {
                return _ChoosePlayback(ride);
              }
              if (ref.watch(activityProvider) == Activity.idle) {
                WidgetsBinding.instance.addPostFrameCallback((_) => start());
              }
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

/// Choose the playback mode before reserving a session or checking tracks.
/// Reattaching to an active session always bypasses this choice.
class _ChoosePlayback extends ConsumerStatefulWidget {
  const _ChoosePlayback(this.ride);
  final Ride ride;
  @override
  ConsumerState<_ChoosePlayback> createState() => _ChoosePlaybackState();
}

class _ChoosePlaybackState extends ConsumerState<_ChoosePlayback> {
  bool busy = false;
  String? problem;

  void rehearseSilently() => context.replace(
    Uri(
      path: '/class-player',
      queryParameters: {'id': widget.ride.id, 'silent': '1'},
    ).toString(),
  );

  Future<void> connect() async {
    if (busy) return;
    setState(() {
      busy = true;
      problem = null;
    });
    try {
      final choice = await requestMusicConnection(context, ref);
      if (mounted && choice == MusicChoice.silent) rehearseSilently();
    } catch (e) {
      problem = e is LibraryIssue
          ? e.message
          : 'Could not connect. Please retry.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final music = ref.read(musicProvider);
    return Scaffold(
      appBar: AppBar(leading: const BackLink(), title: Text(widget.ride.name)),
      body: PageBody(
        width: 490,
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const Align(
              alignment: Alignment.centerLeft,
              child: Icon(Icons.headphones_rounded, size: 32, color: aqua),
            ),
            const SizedBox(height: 18),
            const Text('How would you like to rehearse?', style: heading),
            const SizedBox(height: 12),
            const Text(
              'Connect to play your songs with timed cues, or use the same cues and timings in silence.',
              style: TextStyle(color: muted, fontSize: 16, height: 1.4),
            ),
            if (problem != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  problem!,
                  style: const TextStyle(color: Colors.amber),
                ),
              ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: busy ? null : connect,
              child: Text('Connect ${music.displayName}'),
            ),
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: busy ? null : rehearseSilently,
              child: const Text('Rehearse silently'),
            ),
          ],
        ),
      ),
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
  PlaylistKind? section;
  int? expanded;
  late int liveIndex;
  final scroll = ScrollController(keepScrollOffset: false);
  final warnings = LiveReturn();
  final cardsKey = GlobalKey();
  bool pendingReturn = false, scrolling = false;
  TimelineAnchor? anchor;
  bool checking = false, writing = false, returning = false;
  bool get away =>
      section != null ||
      anchor != null ||
      (expanded != null && expanded != p.index);
  late Object lastStructure;

  // Transport, live cue cards and timers listen directly to the player. The
  // list of songs only changes when a row or its controls need to change.
  Object get structure => (
    p.index,
    p.entry,
    p.locked,
    p.playing,
    p.hasStarted,
    p.finished,
    p.waiting,
    p.busy,
    p.startingWorkout,
    p.preferences,
    p.error,
    p.trackProblems,
    p.checkingTracks,
    p.repeats(PlaylistKind.pre),
    p.repeats(PlaylistKind.post),
    p.cues.current?.id,
  );

  @override
  void initState() {
    super.initState();
    setPlayerOrientation(p.preferences.get(Pref.orientation));
    liveIndex = p.index;
    expanded = liveIndex;
    lastStructure = structure;
    warnings.crossed(p);
    p.addListener(playbackChanged);
    scroll.addListener(scrolled);
  }

  @override
  void dispose() {
    p.removeListener(playbackChanged);
    scroll.dispose();
    setPlayerOrientation('Automatic');
    super.dispose();
  }

  void playbackChanged() {
    if (liveIndex != p.index) {
      // Follow new songs at the top. Leave a section or a scrolled preview
      // alone, even when automatic return is disabled.
      if (section == null &&
          anchor == null &&
          (expanded == liveIndex || expanded == null || expanded! < p.index)) {
        expanded = p.index;
      }
      liveIndex = p.index;
    }
    final crossed = warnings.crossed(p);
    if (crossed &&
        away &&
        p.preferences.get(Pref.autoReturn) &&
        !writing &&
        !checking &&
        ModalRoute.of(context)?.isCurrent == true) {
      if (scrolling) {
        pendingReturn = true;
      } else {
        unawaited(backToLive());
      }
    }
    final now = structure;
    if (now != lastStructure) {
      lastStructure = now;
      setState(() {});
    }
  }

  bool onScroll(PlaylistKind? source, ScrollNotification event) {
    // Ignore nested cue lists and any section that is still fading out.
    if (event.depth != 0 || source != section) return false;
    if (event is ScrollStartNotification) scrolling = true;
    if (event is! ScrollEndNotification) return false;
    scrolling = false;
    if (pendingReturn) {
      pendingReturn = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            away &&
            !writing &&
            !checking &&
            ModalRoute.of(context)?.isCurrent == true) {
          unawaited(backToLive());
        }
      });
    }
    return false;
  }

  void scrolled() {
    if (returning || section != null || scroll.positions.length != 1) return;
    final awayFromLive = scroll.offset.abs() > 24;
    final behind = scroll.offset < 0;
    if (awayFromLive == (anchor != null) &&
        (!awayFromLive || anchor!.behind == behind)) {
      return;
    }
    setState(() {
      if (anchor?.behind == true && (!awayFromLive || !behind)) {
        expanded = p.index;
      }
      anchor = awayFromLive
          ? (
              behind: behind,
              index: p.index,
              position: p.position,
              cards: cardsKey.currentContext?.size,
              layout: LiveTimeline.layoutFor(p),
            )
          : null;
    });
  }

  void browse(PlaylistKind kind) {
    if (section == kind) return;
    setState(() {
      pendingReturn = false;
      scrolling = false;
      section = kind;
      anchor = null;
      final first = p.first(kind);
      expanded = first < p.index ? null : first;
    });
  }

  void toggleTrack(int index) {
    setState(() {
      final history = section == null && index < (anchor?.index ?? p.index);
      expanded = expanded != index
          ? index
          : history
          ? p.index
          : null;
    });
  }

  Future<void> togglePreview(int index) async {
    if (section != null || anchor != null) {
      await backToLive();
      if (!mounted ||
          section != null ||
          anchor != null ||
          index != LiveTimeline.layoutFor(p).preview) {
        return;
      }
    }
    toggleTrack(index);
  }

  Future<void> backToLive() async {
    if (returning || !mounted) return;
    pendingReturn = false;
    if (section == null && scroll.positions.length == 1 && scroll.offset != 0) {
      returning = true;
      if (MediaQuery.disableAnimationsOf(context) ||
          p.preferences.get(Pref.reduce)) {
        scroll.jumpTo(0);
      } else {
        await scroll.animateTo(
          0,
          duration: AppMotion.section,
          curve: AppMotion.ease,
        );
      }
      returning = false;
      if (!mounted || section != null) return;
      // Respect a new manual gesture instead of snapping over it.
      if (scroll.positions.length == 1 && scroll.offset.abs() > 1) {
        scrolled();
        return;
      }
    }
    setState(() {
      scrolling = false;
      section = null;
      expanded = p.index;
      anchor = null;
    });
  }

  Future<void> end() async {
    final closed = await endLiveClass(context, ref, widget.session);
    if (!mounted || !closed) return;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/');
    }
  }

  Future<void> turnOffRepeat(PlaylistKind section) async {
    if (p.locked || p.busy || !p.repeats(section)) return;
    final pre = section == PlaylistKind.pre;
    final label = section.title.toLowerCase();
    final after =
        pre &&
            (p.first(PlaylistKind.workout) >= 0 ||
                p.first(PlaylistKind.post) >= 0)
        ? 'The playlist will finish this pass and wait for you to continue.'
        : 'Music will stop after the last song in this pass.';
    final confirmed = await confirm(
      context,
      'Turn off $label repeat?',
      'This also turns off Repeat $label in Settings. $after',
      'Turn off',
    );
    if (!confirmed || !mounted) return;
    final settings = ref.read(preferencesProvider.notifier);
    if (!await p.turnOffRepeat(section)) return;
    try {
      await settings.set(pre ? Pref.loopPre : Pref.loopPost, false);
    } catch (_) {
      if (mounted) {
        notice(
          context,
          'Repeat is off for this class. Could not save the setting.',
        );
      }
    }
  }

  Future<void> check() async {
    setState(() => checking = true);
    final problems = await p.checkClass();
    if (!mounted) return;
    setState(() => checking = false);
    final reviewId = await showDialog<String>(
      animationStyle: AppMotion.dialog(context),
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
                onTap: p.issueFor(q.entry.song.id) == null
                    ? null
                    : () => Navigator.pop(ctx, q.entry.song.id),
                trailing: p.issueFor(q.entry.song.id) == null
                    ? null
                    : const Icon(Icons.chevron_right),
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
    if (mounted && reviewId != null) await reviewSong(reviewId);
  }

  Future<void> reviewSong(String id) async {
    final player = p;
    if (writing ||
        checking ||
        player.busy ||
        player.playing ||
        player.checkingTracks) {
      return;
    }
    final issue = player.issueFor(id);
    final entry = player.queue
        .where((q) => q.entry.song.id == id)
        .firstOrNull
        ?.entry;
    if (entry == null || issue == null) return;
    final chosen = await showDialog<String>(
      context: context,
      animationStyle: AppMotion.dialog(context),
      builder: (ctx) => SongReview(
        entry,
        issue,
        onUse: canEdit ? (id) => Navigator.pop(ctx, id) : null,
      ),
    );
    if (chosen == null || !mounted || !canEdit) return;
    final repo = ref.read(classesProvider.notifier);
    final classId = widget.session.id;
    final saved = await player.chooseCopy(
      id,
      chosen,
      (changed) => repo.saveLiveEntry(classId, changed),
    );
    // The warning disappears on success. A snackbar here covers Play on
    // smaller phones and can follow the instructor back to Classes.
    if (!saved && mounted && player.error == null) {
      notice(context, 'Check class to retry this song.');
    }
  }

  bool get canEdit => !p.hasStarted && !p.locked && !p.busy && !writing;

  Future<void> changeEntry(int i, Future<Entry?> Function(Entry) prompt) async {
    // An outgoing menu can outlive the row that opened it.
    if (!canEdit) return;
    final player = p;
    final original = player.queue[i].entry;
    setState(() => writing = true);
    try {
      final changed = await prompt(original);
      if (!mounted || changed == null) return;
      while (mounted) {
        try {
          await ref
              .read(classesProvider.notifier)
              .saveLiveEntry(widget.session.id, changed);
          player.updateEntry(changed);
          return;
        } catch (_) {
          if (!mounted ||
              !await confirm(
                context,
                'Unable to save',
                'The saved song is unchanged. Retry this edit?',
                'Retry',
              )) {
            return;
          }
        }
      }
    } finally {
      if (mounted) {
        setState(() => writing = false);
        await backToLive();
      }
    }
  }

  Future<void> edit(int i, CueCard? existing, {bool delete = false}) =>
      changeEntry(i, (entry) async {
        final list = [...entry.cues];
        if (delete) {
          if (!await confirm(
            context,
            'Delete cue?',
            existing!.title,
            'Delete',
            destructive: true,
          )) {
            return null;
          }
          list.remove(existing);
        } else {
          final offset = i == p.index ? p.position : Duration.zero;
          final result = await cueForm(
            context,
            entry,
            offset,
            cue: existing,
            live: p,
            accent: sectionColor(p.queue[i].kind, p.preferences),
          );
          if (result == null) return null;
          list.removeWhere((c) => c.id == result.id);
          list.add(result);
        }
        return entry.withCues(list);
      });

  Future<void> editTheme(int i) => changeEntry(i, (entry) async {
    final value = await editSongTheme(context, entry, p);
    if (value == null || value == entry.theme) return null;
    return entry.withTheme(value);
  });

  Future<void> playTrack(int index) async {
    if (!await confirm(
          context,
          'Change the live song?',
          p.queue[index].entry.displayTitle,
          'Play now',
        ) ||
        !mounted) {
      return;
    }
    unawaited(backToLive());
    if (index != p.index) await p.select(index, continuePlaying: true);
  }

  // The pinned clock stays outside the scrolling queue and section
  // transition. Only the stopped section editor needs the full screen.
  Widget coachingArea(Widget timeline, TrackActions actions) {
    return LayoutBuilder(
      builder: (context, area) {
        final frozen = anchor?.cards;
        final keepHeight =
            frozen != null &&
            frozen.width == area.maxWidth &&
            frozen.height > 0;
        final preview = LiveTimeline.layoutFor(p).preview;
        return Column(
          children: [
            // Reserve room to browse even with large text or a long cue.
            // Keep the list still under the user's finger during a preview.
            MotionReveal(
              open: section == null || p.hasStarted,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: area.maxHeight * .62),
                child: SizedBox(
                  key: cardsKey,
                  width: area.maxWidth,
                  height: keepHeight ? frozen.height : null,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.topCenter,
                    child: SizedBox(
                      width: area.maxWidth,
                      child: ListenableBuilder(
                        listenable: p,
                        builder: (context, _) => CueDisplay(
                          p,
                          compact: area.maxHeight < 350,
                          preview: preview,
                          togglePreview: togglePreview,
                          expanded:
                              section == null &&
                              anchor == null &&
                              expanded == preview,
                          actions: actions,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Expanded(child: timeline),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(preferencesProvider, (old, next) {
      if (old?.get(Pref.orientation) != next.get(Pref.orientation)) {
        setPlayerOrientation(next.get(Pref.orientation));
      }
    });
    final prefs = p.preferences;
    final accent = sectionColor(p.kind, prefs);
    final media = MediaQuery.of(context);
    final motion = !prefs.get(Pref.reduce) && !media.disableAnimations;
    final base = Theme.of(context);
    final small = media.size.height - media.padding.vertical < 570;
    final scale = media.textScaler.scale(16) / 16 * prefs.get(Pref.playerSize);
    final actions = TrackActions(
      toggle: toggleTrack,
      review: reviewSong,
      play: playTrack,
      edit: canEdit ? edit : null,
      remove: canEdit ? (i, c) => edit(i, c, delete: true) : null,
      theme: canEdit ? editTheme : null,
    );
    return AnimatedTheme(
      duration: motion ? AppMotion.section : Duration.zero,
      data: base.copyWith(
        colorScheme: base.colorScheme.copyWith(primary: accent),
      ),
      child: Scaffold(
        appBar: AppBar(
          toolbarHeight: small ? 44 : 50,
          leading: const BackLink(),
          titleSpacing: 0,
          title: Text(
            widget.session.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            IconButton(
              tooltip: 'Check class',
              onPressed: checking || p.checkingTracks || p.busy || p.playing
                  ? null
                  : check,
              icon: checking || p.checkingTracks
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.fact_check_outlined),
            ),
            IconButton(
              tooltip: p.locked ? 'Unlock controls' : 'Lock controls',
              onPressed: p.toggleLock,
              icon: MotionSwap(
                p.locked,
                child: Icon(
                  p.locked ? Icons.lock_rounded : Icons.lock_open_outlined,
                  color: p.locked ? accent : muted,
                  size: 21,
                ),
              ),
            ),
            IconButton(
              tooltip: 'End class',
              onPressed: p.busy || p.locked || writing ? null : end,
              color: stopRed,
              disabledColor: stopRed.withAlpha(115),
              icon: const Icon(Icons.stop_circle_rounded, size: 26),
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
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
              child: LayoutBuilder(
                builder: (context, box) {
                  final split = box.maxWidth >= 530 && box.maxHeight < 570;
                  final head = StudioHeader(
                    p,
                    section: section,
                    browse: browse,
                  );
                  final view = section;
                  final timeline = MotionSwap(
                    view,
                    panel: true,
                    child: NotificationListener<ScrollNotification>(
                      onNotification: (event) => onScroll(view, event),
                      child: LiveTimeline(
                        p,
                        section: view,
                        anchor: anchor,
                        scroll: scroll,
                        expanded: expanded,
                        actions: actions,
                        turnOffRepeat: turnOffRepeat,
                        backToLive: backToLive,
                      ),
                    ),
                  );
                  final content = coachingArea(timeline, actions);
                  final footer = StudioFooter(
                    p,
                    away: away,
                    checking: checking,
                    backToLive: backToLive,
                    actions: actions,
                    behind:
                        anchor?.behind ??
                        (view != null && p.first(view) < p.index),
                    browsingSection: view != null,
                    showDetails: LiveTimeline.hasLiveDetails(p),
                    expanded: expanded == p.index,
                  );
                  if (split) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: SingleChildScrollView(
                            primary: false,
                            child: Column(children: [head, footer]),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(child: content),
                      ],
                    );
                  }
                  return Column(
                    children: [
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: box.maxHeight * .29,
                        ),
                        child: SingleChildScrollView(
                          primary: false,
                          child: head,
                        ),
                      ),
                      Expanded(child: content),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: box.maxHeight * .51,
                        ),
                        child: SingleChildScrollView(
                          primary: false,
                          child: footer,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
