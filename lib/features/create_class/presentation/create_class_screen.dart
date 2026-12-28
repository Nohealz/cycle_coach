import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:cycle_coach/features/classes/data/class_repo.dart';
import 'package:cycle_coach/features/class_player/presentation/controls.dart';
import 'package:cycle_coach/shared/music/connectors/connector_registry.dart';
import 'package:cycle_coach/shared/music/connectors/music_connector.dart';
import 'package:cycle_coach/shared/services/audio_player_service.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/theme/reorder_lift.dart';
import 'package:cycle_coach/shared/utils/formatting.dart';
import 'package:cycle_coach/shared/data/song_repository.dart';
import 'package:cycle_coach/shared/settings/preferences.dart';
import 'package:cycle_coach/features/class_player/presentation/session_bar.dart';
import 'package:cycle_coach/features/class_player/domain/live_session.dart';
import 'class_section_header.dart';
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
  final _pressedGrip = ValueNotifier<String?>(null);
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
  final _bodies = {for (final kind in PlaylistKind.values) kind: GlobalKey()};
  // A new class stays on its original route when the instructor saves
  // periodically. Keep the identity of the last successful save here.
  late Ride? _lastSaved = widget.original;
  bool dirty = false, saving = false;
  Entry? clipboard;

  // Select placements, so copies of a recording can be removed independently.
  Set<String>? _selection;
  bool get selecting => _selection != null;

  double _offsetBeforeSelection = 0;

  void startSelection(Entry entry) {
    FocusScope.of(context).focusedChild?.unfocus();
    _offsetBeforeSelection = _draftScroll.offset;
    setState(() => _selection = {entry.song.id});
    // The checklist is shorter than the editable rows. Keep the song that
    // opened the menu below the pinned header when the layout changes.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !selecting || _offsetBeforeSelection <= 0) return;
      final row = GlobalObjectKey(entry).currentContext;
      if (row != null) Scrollable.ensureVisible(row, alignment: .4);
    });
  }

  void cancelSelection() {
    setState(() => _selection = null);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _draftScroll.hasClients && !selecting) {
        _draftScroll.position.moveTo(_offsetBeforeSelection);
      }
    });
  }

  Future<void> deleteSelection() async {
    final ids = _selection;
    if (ids == null || ids.isEmpty) return;
    final summary = <String>[];
    for (final kind in PlaylistKind.values) {
      final count = sections[kind]!
          .where((e) => ids.contains(e.song.id))
          .length;
      if (count > 0) summary.add('${kind.title}  ·  ${songCount(count)}');
    }
    final remove = await confirm(
      context,
      'Delete ${songCount(ids.length)}?',
      "${summary.join('\n')}\n\nThe selected songs and their cues will be removed from this class. Your music library will stay unchanged.",
      'Delete',
      destructive: true,
    );
    if (!mounted || !remove) return;
    edit(() {
      for (final items in sections.values) {
        items.removeWhere((e) => ids.contains(e.song.id));
      }
      _selection = null;
    });
  }

  @override
  void dispose() {
    _pressedGrip.dispose();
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
    if (selecting) {
      cancelSelection();
      return;
    }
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
      id: _lastSaved?.id ?? newId(),
      name: name.text.trim(),
      createdAt: _lastSaved?.createdAt ?? now,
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
    setState(() {
      _lastSaved = ride;
      dirty = false;
      saving = false;
    });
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
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.arrow_back_rounded, size: 18),
                label: const Text(
                  'Back to editing',
                  textAlign: TextAlign.center,
                ),
                onPressed: () => Navigator.pop(ctx),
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
    if (mounted && destination != null) context.go(destination);
  }

  Future<void> add(PlaylistKind kind, {int? replace}) async {
    finishName();
    final saved = ref.read(classesProvider).requireValue;
    final selected = await Navigator.push<List<Entry>>(
      context,
      MaterialPageRoute(
        builder: (_) => SongPicker(
          single: replace != null,
          section: kind,
          saved: saved,
          editing: _lastSaved?.id,
        ),
      ),
    );
    if (!mounted || selected == null || selected.isEmpty) return;
    final list = sections[kind]!;
    if (replace == null) {
      edit(() {
        list.addAll(selected);
        _collapsed.remove(kind);
      });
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
      preferences: prefs.withValue(Pref.advance, false),
      silent: ref.read(sessionProvider) != null || !prefs.musicAllowed,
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
    // Local copies keep their references. Only a connected library can
    // revalidate a recording, and the player checks it before playback.
    final copy = original.duplicate();
    final checked = ref.read(preferencesProvider).musicAllowed
        ? await checkSelection(context, ref.read(musicProvider), [copy])
        : [copy];
    if (!mounted || checked == null || clipboard != original) return;
    edit(() {
      sections[kind]!.insert(at, checked.single);
      clipboard = null;
    });
  }

  Future<void> clearSection(PlaylistKind kind) async {
    final items = sections[kind]!;
    if (items.isEmpty || saving) return;
    FocusScope.of(context).focusedChild?.unfocus();
    final clear = await confirm(
      context,
      'Clear ${kind.title}?',
      'Remove ${songCount(items.length)} and all their cues from this section? '
          'Your other sections and music library will stay unchanged.',
      'Clear all',
      destructive: true,
    );
    if (mounted && clear) edit(items.clear);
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
                ('Select', Icons.check_circle_outline),
                ('Copy song', Icons.copy_outlined),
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
      case 'Select':
        startSelection(entry);
      case 'Copy song':
        setState(() => clipboard = entry);
        notice(context, 'Copied song and cues. Tap ↑ Paste to insert above.');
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
      canPop: !selecting && !dirty && !saving,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop) back();
      },
      child: Scaffold(
        bottomNavigationBar: const SessionBar(),
        appBar: selecting
            ? AppBar(
                leading: IconButton(
                  tooltip: 'Cancel selection',
                  icon: const Icon(Icons.close),
                  onPressed: cancelSelection,
                ),
                title: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('${_selection!.length} selected'),
                ),
                actions: [
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: stopRed),
                    onPressed: _selection!.isEmpty ? null : deleteSelection,
                    child: const Text('Delete'),
                  ),
                ],
              )
            : AppBar(
                leading: BackButton(onPressed: back),
                title: Text(_lastSaved == null ? 'Create Class' : 'Edit Class'),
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
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: CustomScrollView(
                controller: _draftScroll,
                slivers: [
                  SliverList.list(
                    children: [
                      const SizedBox(height: 12),
                      TextField(
                        controller: name,
                        enabled: !selecting,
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
                    ],
                  ),
                  for (final kind in PlaylistKind.values) ...[
                    _section(kind, sectionColor(kind, prefs), music),
                    const SliverToBoxAdapter(child: SizedBox(height: 14)),
                  ],
                  if (!selecting &&
                      sections.values.any((items) => items.isNotEmpty))
                    SliverToBoxAdapter(
                      child: Center(
                        child: TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: Theme.of(
                              context,
                            ).colorScheme.error,
                          ),
                          onPressed: reset,
                          icon: const Icon(Icons.restart_alt),
                          label: const Text('Start Over'),
                        ),
                      ),
                    ),
                  const SliverToBoxAdapter(child: SizedBox(height: 14)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _section(PlaylistKind kind, Color accent, MusicConnector music) {
    final items = sections[kind]!;
    final issues = [for (final e in items) trackProblem(e, music)];
    final open = !_collapsed.contains(kind);
    // Group the heading with its own rows so the next section pushes it
    // away. PinnedHeaderSliver measures the header at the current text size.
    return SliverMainAxisGroup(
      key: ValueKey(kind),
      slivers: [
        ClassSectionHeader(
          kind: kind,
          accent: accent,
          items: items,
          open: open,
          shuffled: shuffle[kind]!,
          hasIssue: issues.any((issue) => issue != null),
          selecting: selecting,
          onToggle: (offset) => _toggleSection(kind, offset),
          onAdd: () => add(kind),
          onClear: () => clearSection(kind),
        ),
        SliverToBoxAdapter(
          child: MotionReveal(
            key: _bodies[kind],
            open: open,
            child: Material(
              color: panel,
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(20),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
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
                            onChanged: selecting
                                ? null
                                : (v) => edit(() => shuffle[kind] = v),
                          ),
                        ],
                      ),
                    const SizedBox(height: 8),
                    if (selecting)
                      for (final (index, entry) in items.indexed)
                        _selectionRow(entry, index, accent)
                    else if (items.isNotEmpty)
                      ReorderableListView.builder(
                        primary: false,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        buildDefaultDragHandles: false,
                        onReorderStart: (_) {
                          _pressedGrip.value = null;
                          FocusScope.of(context).focusedChild?.unfocus();
                        },
                        proxyDecorator: (child, _, animation) =>
                            ReorderLift.proxy(
                              child,
                              animation,
                              accent: accent,
                              key: const ValueKey('moving-song'),
                            ),
                        itemCount: items.length,
                        onReorder: (from, to) => edit(() {
                          if (to > from) to--;
                          final moved = items.removeAt(from);
                          items.insert(to, moved);
                        }),
                        itemBuilder: (_, i) =>
                            _songRow(kind, i, issues[i], accent),
                      ),
                    if (!selecting)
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
                              style: OutlinedButton.styleFrom(
                                foregroundColor: accent,
                              ),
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
          ),
        ),
      ],
    );
  }

  void _toggleSection(PlaylistKind kind, double offset) {
    FocusScope.of(context).focusedChild?.unfocus();
    final opening = _collapsed.contains(kind);
    setState(() {
      if (opening) {
        _collapsed.remove(kind);
      } else {
        _collapsed.add(kind);
      }
    });
    _panelScroll.reveal(_bodies[kind]!.currentContext!, opening);
    if (!opening && offset > 0) {
      // Collapse a long section in place rather than jumping past the next one.
      _draftScroll.position.moveTo(
        _draftScroll.offset - offset,
        duration: AppMotion.duration(context, AppMotion.expand),
        curve: AppMotion.ease,
      );
    }
  }

  Widget _selectionRow(Entry entry, int index, Color accent) {
    final id = entry.song.id;
    final checked = _selection!.contains(id);
    return CheckboxListTile(
      key: GlobalObjectKey(entry),
      controlAffinity: ListTileControlAffinity.leading,
      contentPadding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      activeColor: accent,
      checkColor: ink,
      value: checked,
      selected: checked,
      selectedTileColor: accent.withValues(alpha: .10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      title: Text(
        '${index + 1}. ${entry.song.title}',
        style: TextStyle(
          color: checked ? accent : Colors.white,
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Text(
        [
          if (entry.theme.isNotEmpty) entry.theme,
          entry.song.artist,
          if (entry.rating case final rating?) rating,
          durationToMMSS(entry.song.duration),
          cueCount(entry.cues.length),
        ].join(' · '),
        style: const TextStyle(fontSize: 13, color: muted),
      ),
      onChanged: (_) => setState(() {
        if (checked) {
          _selection!.remove(id);
        } else {
          _selection!.add(id);
        }
      }),
    );
  }

  Widget _songRow(PlaylistKind kind, int i, String? issue, Color accent) {
    final items = sections[kind]!;
    final e = items[i];
    return ValueListenableBuilder<String?>(
      key: ValueKey(e.song.id),
      valueListenable: _pressedGrip,
      builder: (context, pressed, child) => TweenAnimationBuilder<double>(
        tween: Tween(end: pressed == e.song.id ? 0.65 : 0),
        duration: AppMotion.duration(context, AppMotion.control),
        curve: Curves.easeOutCubic,
        builder: (_, amount, child) =>
            ReorderLift(accent: accent, amount: amount, child: child!),
        child: child,
      ),
      child: Container(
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
                  child: Listener(
                    onPointerDown: (_) => _pressedGrip.value = e.song.id,
                    onPointerUp: (_) => _pressedGrip.value = null,
                    onPointerCancel: (_) => _pressedGrip.value = null,
                    behavior: HitTestBehavior.opaque,
                    child: const SizedBox(
                      width: 38,
                      height: 48,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Icon(
                          Icons.drag_handle,
                          color: muted,
                          semanticLabel: 'Drag to reorder',
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: ReorderableDelayedDragStartListener(
                    index: i,
                    child: InkWell(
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
            Row(
              children: [
                Expanded(
                  child: SongThemeField(
                    key: ValueKey('theme-${e.song.id}'),
                    initial: e.theme,
                    compact: clipboard != null,
                    onChanged: (value) {
                      final changed = items[i].withTheme(value);
                      if (dirty) {
                        items[i] = changed;
                      } else {
                        edit(() => items[i] = changed);
                      }
                    },
                  ),
                ),
                MotionSize(
                  alignment: Alignment.centerRight,
                  child: clipboard == null
                      ? const SizedBox.shrink()
                      : Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: Tooltip(
                            message: 'Paste above ${e.song.title}',
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: accent,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                ),
                              ),
                              icon: const Icon(
                                Icons.arrow_upward_rounded,
                                size: 18,
                              ),
                              label: const Text('Paste'),
                              onPressed: () => paste(kind, i),
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
