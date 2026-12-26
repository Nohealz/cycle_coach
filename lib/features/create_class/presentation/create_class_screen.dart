import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:cycle_coach/features/classes/data/class_repo.dart';
import 'package:cycle_coach/features/class_player/presentation/controls.dart';
import 'package:cycle_coach/shared/music/connectors/connector_registry.dart';
import 'package:cycle_coach/shared/music/connectors/music_connector.dart';
import 'package:cycle_coach/shared/services/audio_player_service.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/utils/formatting.dart';
import 'package:cycle_coach/shared/data/song_repository.dart';
import 'package:cycle_coach/shared/settings/preferences.dart';
import 'package:cycle_coach/features/class_player/presentation/session_bar.dart';
import 'package:cycle_coach/features/class_player/domain/live_session.dart';
import 'song_picker.dart';
import 'selection_check.dart';
import 'song_theme.dart';

class CreateClassScreen extends ConsumerWidget {
  const CreateClassScreen({super.key, this.classId});
  final String? classId;
  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(classesProvider)
      .when(
        loading: () =>
            const Scaffold(body: Center(child: CircularProgressIndicator())),
        error: (_, _) => Scaffold(
          body: LibraryError(retry: () => ref.invalidate(classesProvider)),
        ),
        data: (rides) {
          final original = rides.where((r) => r.id == classId).firstOrNull;
          if (classId != null && original == null) {
            return Scaffold(
              appBar: AppBar(leading: const BackLink()),
              body: const Center(child: Text('Class unavailable.')),
            );
          }
          return _Draft(original, key: ValueKey(classId));
        },
      );
}

class _Draft extends ConsumerStatefulWidget {
  const _Draft(this.original, {super.key});
  final Ride? original;
  @override
  ConsumerState<_Draft> createState() => _DraftState();
}

class _DraftState extends ConsumerState<_Draft> {
  final _draftScroll = ScrollController();
  final nameFocus = FocusNode();
  void finishName() => nameFocus.unfocus(disposition: UnfocusDisposition.scope);
  late final name = TextEditingController(text: widget.original?.name);
  late final sections = {
    for (final kind in PlaylistKind.values)
      kind: <Entry>[...?widget.original?.sections[kind]],
  };
  late final shuffle = {
    for (final kind in PlaylistKind.values)
      kind:
          widget.original?.shuffled(kind) ??
          switch (kind) {
            PlaylistKind.pre =>
              ref.read(preferencesProvider).get(Pref.shufflePre),
            PlaylistKind.post =>
              ref.read(preferencesProvider).get(Pref.shufflePost),
            PlaylistKind.workout => false,
          },
  };
  // A long list can recycle a section while editing another. Keep its
  // visibility with the draft, independent of saved class data.
  final _collapsed = <PlaylistKind>{};
  final _panelScroll = ExpansionScroll();
  bool dirty = false, saving = false;
  Entry? clipboard;
  @override
  void dispose() {
    _draftScroll.dispose();
    nameFocus.dispose();
    name.dispose();
    super.dispose();
  }

  void edit(VoidCallback change) => setState(() {
    change();
    dirty = true;
  });
  Future<void> back() async {
    if (saving) return;
    if (dirty &&
        !await confirm(
          context,
          'Discard changes?',
          'Your saved class and cues will stay unchanged.',
          'Discard',
          destructive: true,
        )) {
      return;
    }
    if (!mounted) return;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/');
    }
  }

  Future<void> reset() async {
    if (!await confirm(
          context,
          'Start over?',
          'Clear tracks and cues from this draft? Changes only apply when you save.',
          'Start Over',
          destructive: true,
        ) ||
        !mounted) {
      return;
    }
    edit(() {
      clipboard = null;
      for (final k in PlaylistKind.values) {
        sections[k]!.clear();
        shuffle[k] = false;
      }
    });
  }

  Future<void> save() async {
    if (saving) return;
    if (name.text.trim().isEmpty) {
      notice(context, 'Give this class a name.');
      final position = _draftScroll.position;
      if (position.pixels != position.minScrollExtent) {
        await position.moveTo(
          position.minScrollExtent,
          duration: AppMotion.duration(context, AppMotion.expand),
          curve: AppMotion.ease,
        );
        // The list may need to rebuild the name field before it can take focus.
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted ||
            !_draftScroll.hasClients ||
            _draftScroll.offset > 1 ||
            ModalRoute.isCurrentOf(context) != true ||
            name.text.trim().isNotEmpty) {
          return;
        }
      }
      nameFocus.requestFocus();
      return;
    }
    if (sections.values.every((items) => items.isEmpty)) {
      notice(context, 'Add at least one song.');
      return;
    }
    final now = DateTime.now();
    final ride = Ride(
      id: widget.original?.id ?? newId(),
      name: name.text.trim(),
      createdAt: widget.original?.createdAt ?? now,
      updatedAt: now,
      sections: sections,
      shufflePre: shuffle[PlaylistKind.pre]!,
      shufflePost: shuffle[PlaylistKind.post]!,
    );
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    setState(() => saving = true);
    try {
      await ref.read(classesProvider.notifier).save(ride);
    } catch (_) {
      if (mounted) {
        setState(() => saving = false);
        notice(
          context,
          'Save failed. Your edits are still here. Please retry.',
        );
      }
      return;
    }
    if (!mounted) return;
    setState(() => dirty = false);
    final destination = await showDialog<String>(
      animationStyle: AppMotion.dialog(context),
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        title: const Text('Class saved'),
        contentPadding: const EdgeInsets.fromLTRB(24, 12, 24, 14),
        content: SizedBox(
          width: 320,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(ride.name),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () => Navigator.pop(
                  ctx,
                  '/class-player?id=${Uri.encodeQueryComponent(ride.id)}',
                ),
                child: const Text('Open player'),
              ),
              const SizedBox(height: 6),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, '/'),
                    child: const Text('Home'),
                  ),
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, '/classes'),
                    child: const Text('Classes'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted) context.go(destination ?? '/classes');
  }

  Future<void> add(PlaylistKind kind, {int? replace}) async {
    finishName();
    final selected = await Navigator.push<List<Entry>>(
      context,
      MaterialPageRoute(
        builder: (_) => SongPicker(single: replace != null, section: kind),
      ),
    );
    if (!mounted || selected == null || selected.isEmpty) return;
    final list = sections[kind]!;
    if (replace == null) {
      edit(() => list.addAll(selected));
      return;
    }
    final previous = list[replace];
    final track = selected.first;
    if (previous.cues.any((c) => c.offset >= track.song.duration)) {
      notice(context, 'Choose a longer track or adjust the later cues first.');
      return;
    }
    if (previous.rating != null && previous.rating != track.rating) {
      final next = track.rating ?? 'Unrated';
      final use = await confirm(
        context,
        'Change recording rating?',
        'The saved version is ${previous.rating}. The selected version of ${track.song.title} is $next.',
        'Use $next version',
      );
      if (!mounted || !use) return;
    }
    edit(() => list[replace] = previous.replacingSong(track));
  }

  Future<void> cues(PlaylistKind kind, int index) async {
    finishName();
    final tracks = sections[kind]!;
    final prefs = ref.read(preferencesProvider);
    final engine = RidePlayer(
      ref.read(musicProvider),
      [(kind: kind, entry: tracks[index])],
      keepScreenOn: false,
      // A single-track editor always stops at the end of its preview.
      preferences: prefs.withValue(Pref.loopPre, false),
      silent: ref.read(sessionProvider) != null || prefs.get(Pref.disconnected),
      elapsed: ref.read(rehearsalTimeProvider),
    );
    final edited = await Navigator.push<Entry>(
      context,
      MaterialPageRoute(builder: (_) => CueEditor(player: engine)),
    );
    if (!mounted) return;
    final change = edited ?? engine.entry;
    if (!identical(tracks[index], change)) edit(() => tracks[index] = change);
  }

  Future<void> paste(PlaylistKind kind, int at) async {
    final original = clipboard;
    if (original == null) return;
    if (original.song.source == 'apple-ios' &&
        ref.read(preferencesProvider).get(Pref.disconnected)) {
      notice(context, 'Reconnect Apple Music before pasting this song.');
      return;
    }
    final checked = await checkSelection(context, ref.read(musicProvider), [
      original.duplicate(),
    ]);
    if (!mounted || checked == null || clipboard != original) return;
    edit(() {
      sections[kind]!.insert(at, checked.single);
      clipboard = null;
    });
  }

  Future<void> actions(PlaylistKind kind, int index) async {
    final list = sections[kind]!;
    final entry = list[index];
    final action = await showModalBottomSheet<String>(
      sheetAnimationStyle: AppMotion.sheet(context),
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text(
                  entry.displayTitle,
                  style: heading,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  '${kind.title}  ·  ${durationToMMSS(entry.song.duration)}  ·  ${cueCount(entry.cues.length)}',
                ),
              ),
              const Divider(),
              for (final (label, icon) in [
                ('Edit cues', Icons.sticky_note_2_outlined),
                ('Copy song', Icons.copy_outlined),
                if (clipboard != null) ...[
                  ('Paste above', Icons.vertical_align_top),
                  ('Paste below', Icons.vertical_align_bottom),
                ],
                ('Replace track', Icons.swap_horiz_rounded),
                ('Remove', Icons.remove_circle_outline),
              ])
                ListTile(
                  leading: Icon(icon),
                  textColor: label == 'Remove'
                      ? Theme.of(ctx).colorScheme.error
                      : null,
                  iconColor: label == 'Remove'
                      ? Theme.of(ctx).colorScheme.error
                      : null,
                  title: Text(label),
                  onTap: () => Navigator.pop(ctx, label),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    switch (action) {
      case 'Edit cues':
        await cues(kind, index);
      case 'Copy song':
        setState(() => clipboard = entry);
        notice(context, 'Copied song, theme and cues for one paste.');
      case 'Paste above':
        await paste(kind, index);
      case 'Paste below':
        await paste(kind, index + 1);
      case 'Replace track':
        await add(kind, replace: index);
      case 'Remove':
        if (!await confirm(
              context,
              'Remove song?',
              'Remove “${entry.displayTitle}” and its cues from ${kind.title}? The song stays in your music library.',
              'Remove',
              destructive: true,
            ) ||
            !mounted) {
          return;
        }
        edit(() => list.removeAt(index));
    }
  }

  @override
  Widget build(BuildContext context) {
    final music = ref.watch(musicProvider);
    final prefs = ref.watch(preferencesProvider);
    return PopScope(
      canPop: !dirty && !saving,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) back();
      },
      child: Scaffold(
        bottomNavigationBar: const SessionBar(),
        appBar: AppBar(
          leading: BackButton(onPressed: back),
          title: Text(widget.original == null ? 'Create Class' : 'Edit Class'),
          actions: [
            TextButton(
              onPressed: saving ? null : save,
              child: Text(saving ? 'Saving…' : 'Save'),
            ),
          ],
        ),
        body: PageBody(
          child: AbsorbPointer(
            absorbing: saving,
            child: ListView(
              controller: _draftScroll,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
              children: [
                TextField(
                  controller: name,
                  focusNode: nameFocus,
                  onTapOutside: (_) => finishName(),
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => finishName(),
                  onChanged: (_) {
                    if (!dirty) setState(() => dirty = true);
                  },
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    suffixIcon: ListenableBuilder(
                      listenable: nameFocus,
                      builder: (_, _) => MotionSwap(
                        nameFocus.hasFocus,
                        child: nameFocus.hasFocus
                            ? TextButton(
                                onPressed: finishName,
                                child: const Text('OK'),
                              )
                            : const Icon(Icons.edit_outlined, size: 18),
                      ),
                    ),
                    labelText: 'Class name',
                    hintText: 'Saturday intervals',
                  ),
                ),
                const SizedBox(height: 14),
                for (final kind in PlaylistKind.values)
                  _section(kind, sectionColor(kind, prefs), music),
                if (sections.values.any((items) => items.isNotEmpty))
                  Center(
                    child: TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: Theme.of(context).colorScheme.error,
                      ),
                      onPressed: reset,
                      icon: const Icon(Icons.restart_alt),
                      label: const Text('Start Over'),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _section(PlaylistKind kind, Color accent, MusicConnector music) {
    final items = sections[kind]!;
    final issues = [for (final e in items) trackProblem(e, music)];
    final cues = items.fold<int>(0, (sum, e) => sum + e.cues.length);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        color: panel,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: Builder(
          builder: (card) => ExpansionTile(
            key: ValueKey(kind),
            initiallyExpanded: !_collapsed.contains(kind),
            onExpansionChanged: (open) {
              if (open) {
                _collapsed.remove(kind);
              } else {
                _collapsed.add(kind);
              }
              _panelScroll.reveal(card, open);
            },
            shape: const Border(),
            collapsedShape: const Border(),
            iconColor: accent,
            collapsedIconColor: muted,
            tilePadding: const EdgeInsets.symmetric(horizontal: 16),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            expandedCrossAxisAlignment: CrossAxisAlignment.start,
            expandedAlignment: Alignment.centerLeft,
            title: Text(kind.title, style: heading.copyWith(color: accent)),
            subtitle: Wrap(
              spacing: 12,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  durationToMMSS(Ride.totalTime(items)),
                  style: digits.copyWith(color: aqua),
                ),
                Text(songCount(items.length)),
                Text(cueCount(cues)),
                if (shuffle[kind]!)
                  const Icon(
                    Icons.shuffle_rounded,
                    size: 16,
                    color: muted,
                    semanticLabel: 'Shuffle on',
                  ),
                if (issues.any((issue) => issue != null))
                  const Icon(
                    Icons.warning_amber_rounded,
                    size: 17,
                    color: Colors.amber,
                    semanticLabel: 'Song needs attention',
                  ),
              ],
            ),
            children: [
              if (kind != PlaylistKind.workout)
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Shuffle playback',
                        style: TextStyle(color: muted),
                      ),
                    ),
                    Switch(
                      value: shuffle[kind]!,
                      onChanged: (v) => edit(() => shuffle[kind] = v),
                    ),
                  ],
                ),
              const SizedBox(height: 8),
              if (items.isNotEmpty)
                ReorderableListView.builder(
                  primary: false,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  itemCount: items.length,
                  onReorder: (from, to) => edit(() {
                    if (to > from) to--;
                    final moved = items.removeAt(from);
                    items.insert(to, moved);
                  }),
                  itemBuilder: (_, i) => _songRow(kind, i, issues[i]),
                ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: ink,
                    ),
                    onPressed: () => add(kind),
                    icon: const Icon(Icons.add),
                    label: const Text('Add Song'),
                  ),
                  if (clipboard != null)
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(foregroundColor: accent),
                      onPressed: () => paste(kind, items.length),
                      icon: const Icon(Icons.content_paste),
                      label: const Text('Paste Song'),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _songRow(PlaylistKind kind, int i, String? issue) {
    final items = sections[kind]!;
    final e = items[i];
    return Container(
      key: ValueKey(e.song.id),
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: line)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              ReorderableDragStartListener(
                index: i,
                child: const Padding(
                  padding: EdgeInsets.only(right: 10),
                  child: Icon(Icons.drag_handle, color: muted),
                ),
              ),
              Expanded(
                child: InkWell(
                  onLongPress: () => actions(kind, i),
                  onTap: () => cues(kind, i),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${i + 1}. ${e.song.title}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      Text(
                        [
                          e.song.artist,
                          if (e.rating case final rating?) rating,
                        ].join(' · '),
                        style: const TextStyle(fontSize: 12, color: muted),
                      ),
                      Text(
                        '${durationToMMSS(e.song.duration)}  •  ${cueCount(e.cues.length)}',
                        style: const TextStyle(fontSize: 12, color: aqua),
                      ),
                      if (issue != null)
                        Text(
                          issue,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.amber,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Edit cues',
                onPressed: () => cues(kind, i),
                icon: const Icon(Icons.sticky_note_2_outlined),
              ),
              IconButton(
                tooltip: 'Track options',
                onPressed: () => actions(kind, i),
                icon: const Icon(Icons.more_vert),
              ),
            ],
          ),
          SongThemeField(
            key: ValueKey('theme-${e.song.id}'),
            initial: e.theme,
            onChanged: (value) {
              final changed = items[i].withTheme(value);
              if (dirty) {
                items[i] = changed;
              } else {
                edit(() => items[i] = changed);
              }
            },
          ),
        ],
      ),
    );
  }
}
