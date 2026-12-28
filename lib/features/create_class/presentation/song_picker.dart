import 'dart:async';
import 'package:flutter/cupertino.dart'
    show CupertinoSearchTextField, CupertinoSlidingSegmentedControl;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/shared/music/connectors/connector_registry.dart';
import 'package:cycle_coach/shared/music/connectors/music_connector.dart';
import 'package:cycle_coach/shared/music/demo_tracks.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/utils/formatting.dart';
import 'package:cycle_coach/shared/settings/preferences.dart';
import 'package:cycle_coach/features/classes/domain/prior_songs.dart';
import 'package:cycle_coach/shared/music/music_agreement.dart';
import 'cue_reuse.dart';
import 'music_tile.dart';
import 'selection_check.dart';

class SongPicker extends ConsumerStatefulWidget {
  const SongPicker({
    super.key,
    this.single = false,
    this.saved = const [],
    this.editing,
    this.section = PlaylistKind.workout,
  });
  final PlaylistKind section;
  final bool single;
  final List<Ride> saved;
  final String? editing;
  @override
  ConsumerState<SongPicker> createState() => _PickerState();
}

enum _SourceTab { songs, playlists, prior }

typedef _Playlist = ({String id, String name});

class _PickerState extends ConsumerState<SongPicker>
    with WidgetsBindingObserver {
  late final MusicConnector music = ref.read(musicProvider);
  final search = TextEditingController();
  final searchFocus = FocusNode();

  void dismissSearch() =>
      searchFocus.unfocus(disposition: UnfocusDisposition.scope);
  final scroll = ScrollController();
  final selected = <Object, Entry>{};
  late final prior = PriorSongs(
    widget.saved,
    source: music.source,
    editing: widget.editing,
  );
  _SourceTab tab = _SourceTab.songs;
  bool get showPrior => tab == _SourceTab.prior;
  bool get showLists => tab == _SourceTab.playlists && playlist == null;
  final demoTracksList = demoTracks();
  List<Entry> tracks = [];
  List<_Playlist> playlists = [];
  _Playlist? playlist;
  String playlistFilter = '';
  LibraryAccess access = LibraryAccess.undetermined;
  String? error;
  bool demo = false, busy = false, picking = false;
  bool verifying = false;
  int generation = 0;
  int? nextOffset;
  Timer? debounce;

  bool get preview => music.source == 'preview';
  bool get searchPlaylist =>
      playlist != null && (preview || music.device != null);
  bool get connected => access == LibraryAccess.authorized;
  bool get localHistory =>
      demo && !connected && music.supported && prior.hasLibrarySongs;
  Object keyOf(Entry e) => recordingKey(e) ?? e.song.id;

  String? historyLabel(Entry e) {
    if (widget.single) return null;
    final sets = prior.matches(e);
    if (sets.isEmpty) return showPrior ? 'No prior cues' : null;
    if (!showPrior) return setCount(sets.length);
    final labels = sets.take(2).map((set) => set.label).join(' / ');
    final more = sets.length > 2 ? ' +${sets.length - 2}' : '';
    return '${setCount(sets.length)} · $labels$more';
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final prefs = ref.read(preferencesProvider);
    demo = !music.supported || prefs.get(Pref.demo);
    if (!demo) connect();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        music.device != null &&
        !demo &&
        !busy &&
        !picking &&
        !verifying) {
      connect();
    }
  }

  @override
  void dispose() {
    generation++;
    WidgetsBinding.instance.removeObserver(this);
    debounce?.cancel();
    scroll.dispose();
    searchFocus.dispose();
    search.dispose();
    super.dispose();
  }

  void updateAccess(LibraryAccess status) {
    final hadAccess = connected;
    access = status;
    if (connected) return;
    tracks = [];
    playlists = [];
    playlist = null;
    nextOffset = null;
    tab = _SourceTab.songs;
    playlistFilter = '';
    search.clear();
    if (hadAccess) {
      selected.removeWhere((_, entry) => entry.song.source == music.source);
    }
  }

  void failure(Object issue) {
    final code = issue is LibraryIssue ? issue.code : '';
    setState(() {
      busy = false;
      if (code == 'restricted' || code == 'denied' || code == 'undetermined') {
        updateAccess(LibraryAccess.values.byName(code));
        error = null;
      } else {
        error = issue is LibraryIssue
            ? issue.message
            : 'Could not load your library. Check your connection and retry.';
      }
    });
  }

  Future<void> connect({bool request = false}) async {
    final current = ++generation;
    debounce?.cancel();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await ref.read(preferencesProvider.notifier).ready;
      if (!mounted || current != generation) return;
      if (request) {
        final choice = await requestMusicConnection(context, ref);
        if (!mounted || current != generation) return;
        if (choice != MusicChoice.connected) {
          if (choice == MusicChoice.silent) {
            switchSource();
          } else {
            setState(() => busy = false);
          }
          return;
        }
      } else if (!ref.read(preferencesProvider).musicAllowed) {
        setState(() {
          updateAccess(LibraryAccess.undetermined);
          busy = false;
        });
        return;
      }
      final status = request ? LibraryAccess.authorized : await music.status();
      if (!mounted || current != generation) return;
      setState(() {
        updateAccess(status);
        busy = false;
      });
      if (connected && !showPrior) await load();
    } catch (e) {
      if (mounted && current == generation) failure(e);
    }
  }

  void resetScroll() {
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  Future<void> load({bool append = false, bool all = false}) async {
    debounce?.cancel();
    final current = ++generation;
    final term = showLists ? '' : search.text.trim();
    if (!append) resetScroll();
    setState(() {
      busy = true;
      error = null;
      if (!append) {
        tracks = [];
        nextOffset = null;
      }
    });
    try {
      do {
        final offset = nextOffset ?? 0;
        final page = await music.browse(
          query: term,
          playlist: playlist?.id,
          offset: offset,
        );
        if (!mounted || current != generation) return;
        if (page.nextOffset != null && page.nextOffset! <= offset) {
          throw const LibraryIssue('pagination');
        }
        setState(() {
          if (offset == 0 && playlist == null && term.isEmpty) {
            playlists = page.playlists;
          }
          tracks.addAll(page.tracks);
          nextOffset = page.nextOffset;
        });
      } while (all && nextOffset != null);
      setState(() {
        if (all) {
          for (final e in tracks) {
            selected.putIfAbsent(keyOf(e), () => e);
          }
        }
        busy = false;
      });
    } catch (e) {
      if (mounted && current == generation) failure(e);
    }
  }

  void searchChanged(String input) {
    if (showPrior || demo) {
      setState(() {});
      resetScroll();
      return;
    }
    // Playlist names arrive with the first library page. Filter locally so
    // typing cannot switch tabs or invalidate an in-flight library refresh.
    if (showLists) {
      setState(() => playlistFilter = input);
      resetScroll();
      return;
    }
    debounce?.cancel();
    generation++;
    setState(() {
      if (!searchPlaylist) {
        playlist = null;
        tab = _SourceTab.songs;
      }
      nextOffset = null;
      tracks = [];
      busy = true;
      error = null;
    });
    debounce = Timer(const Duration(milliseconds: 320), load);
  }

  void navigate({_SourceTab target = _SourceTab.songs, _Playlist? open}) {
    final lists = target == _SourceTab.playlists;
    debounce?.cancel();
    generation++;
    resetScroll();
    if (lists && playlist != null) {
      search.text = playlistFilter;
    } else {
      if (open == null) playlistFilter = '';
      search.clear();
    }
    setState(() {
      tab = open == null ? target : _SourceTab.playlists;
      playlist = open;
      busy = false;
      error = null;
    });
    if (!demo && !showPrior && (!lists || playlists.isEmpty)) load();
  }

  void switchSource() {
    generation++;
    debounce?.cancel();
    resetScroll();
    search.clear();
    setState(() {
      demo = !demo;
      playlist = null;
      tab = _SourceTab.songs;
      error = null;
      busy = false;
    });
    if (!demo) connect();
  }

  Future<void> submit(List<Entry> songs) async {
    if (verifying) return;
    verifying = true;
    try {
      // A saved reference can be reused locally just like Paste Song.
      // Without a connection, verify the recording at music playback instead.
      final checked = !connected
          ? songs
          : await checkSelection(context, music, songs);
      if (!mounted || checked == null) return;
      if (checked.isEmpty) {
        setState(selected.clear);
      } else {
        final result = widget.single
            ? checked
            : await reviewCues(
                context,
                checked,
                prior,
                sectionColor(widget.section, ref.read(preferencesProvider)),
              );
        if (mounted &&
            result != null &&
            ModalRoute.isCurrentOf(context) == true) {
          Navigator.pop(context, result);
        }
      }
    } finally {
      verifying = false;
    }
  }

  void toggle(Entry e) {
    if (widget.single) {
      submit([e]);
      return;
    }
    setState(() {
      if (selected.remove(keyOf(e)) == null) selected[keyOf(e)] = e;
    });
  }

  Future<void> nativePicker() async {
    if (picking) return;
    setState(() => picking = true);
    try {
      final picked = await music.device!.pick(single: widget.single);
      if (!mounted || picked == null) return;
      if (picked.skipped > 0) {
        notice(
          context,
          'Skipped ${picked.skipped} unavailable selections. Choose songs with a duration.',
        );
      }
      if (widget.single && picked.tracks.isNotEmpty) {
        toggle(picked.tracks.first);
        return;
      }
      setState(() {
        for (final e in picked.tracks) {
          selected.putIfAbsent(keyOf(e), () => e);
        }
      });
    } catch (e) {
      if (!mounted) return;
      if (e is LibraryIssue &&
          ['denied', 'restricted', 'undetermined'].contains(e.code)) {
        failure(e);
      } else {
        notice(
          context,
          'Could not open the iPhone picker. Use Songs or Playlists below.',
        );
      }
    } finally {
      if (mounted) setState(() => picking = false);
    }
  }

  Future<void> settings() async {
    try {
      await music.device!.openSettings();
    } catch (_) {
      if (mounted) {
        notice(context, 'Open Settings and find Cycle Coach under Apps.');
      }
    }
  }

  Widget connection() {
    final denied = access == LibraryAccess.denied;
    final restricted = access == LibraryAccess.restricted;
    final canOpen = denied && music.device != null;
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 28, 24, 28),
      children: [
        const Align(alignment: Alignment.centerLeft, child: MusicBadge()),
        const SizedBox(height: 20),
        Text(
          restricted
              ? 'Music access restricted'
              : denied
              ? 'Library access is off'
              : preview
              ? 'Try the music library'
              : 'Connect ${music.displayName}',
          style: heading.copyWith(fontSize: 28),
        ),
        const SizedBox(height: 12),
        Text(
          restricted
              ? 'This device limits music access. You can still rehearse with demo tracks.'
              : denied
              ? (preview
                    ? 'Turn on Silent library in the preview controls, then retry.'
                    : 'Allow Media & Apple Music for Cycle Coach in Settings, then return here.')
              : preview
              ? 'Browse fictional songs and 4 playlists. This preview is silent and never contacts Apple.'
              : 'Choose songs and playlists saved in your Music library. Cycle Coach uses your permission to play them alongside your cues.',
          style: const TextStyle(color: muted, fontSize: 16, height: 1.45),
        ),
        const SizedBox(height: 24),
        if (error != null)
          Text(error!, style: const TextStyle(color: Colors.amber)),
        if (busy && ModalRoute.isCurrentOf(context) == true)
          const Center(child: CircularProgressIndicator())
        else if (!restricted)
          FilledButton(
            onPressed: busy
                ? null
                : canOpen
                ? settings
                : () => connect(request: true),
            child: Text(
              canOpen
                  ? 'Open Settings'
                  : denied || error != null
                  ? 'Retry'
                  : preview
                  ? 'Open test library'
                  : 'Connect',
            ),
          ),
        if (canOpen || restricted)
          TextButton(
            onPressed: () => connect(),
            child: const Text('Check access'),
          ),
        if (!busy && prior.hasLibrarySongs)
          TextButton(
            onPressed: () {
              switchSource();
              navigate(target: _SourceTab.prior);
            },
            child: const Text('Prior Classes'),
          ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: switchSource,
          child: const Text('Use silent demo tracks'),
        ),
      ],
    );
  }

  Widget browser(Color accent) {
    final order = {for (final (i, key) in selected.keys.indexed) key: i + 1};
    final artwork = ref.read(preferencesProvider).get(Pref.artwork);
    Widget song(Entry entry) => MusicTile(
      key: ValueKey(entry.song.id),
      entry: entry,
      device: demo || !artwork ? null : music.device,
      order: order[keyOf(entry)],
      historyLabel: historyLabel(entry),
      accent: accent,
      single: widget.single,
      onTap: () => toggle(entry),
    );

    final allSelected =
        nextOffset == null &&
        tracks.isNotEmpty &&
        tracks.every((e) => selected.containsKey(keyOf(e)));
    final filter = playlistFilter.trim().toLowerCase();
    final lists = !showLists
        ? null
        : filter.isEmpty
        ? playlists
        : playlists
              .where((p) => p.name.toLowerCase().contains(filter))
              .toList(growable: false);
    Widget segment(String label) => SizedBox(
      height: 40,
      child: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1)),
    );
    final header = <Widget>[
      if (demo) ...[
        Text(
          showPrior && localHistory
              ? 'Use saved song details and cues. Connect to check recordings before playback.'
              : 'Silent tracks for practicing cues and timing.',
          style: TextStyle(color: muted),
        ),
        const SizedBox(height: 12),
      ] else ...[
        Row(
          children: [
            const Icon(Icons.check_circle, color: aqua, size: 16),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                preview ? 'Test library  ·  Silent' : 'Library connected',
                style: const TextStyle(color: aqua),
              ),
            ),
            IconButton(
              tooltip: 'Refresh library',
              onPressed: busy ? null : () => connect(),
              icon: const Icon(Icons.refresh, size: 21),
            ),
          ],
        ),
        if (music.device != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: OutlinedButton.icon(
              onPressed: picking ? null : nativePicker,
              icon: const Icon(Icons.library_music_outlined),
              label: const Text('Open iPhone music picker'),
            ),
          ),
      ],
      if (!demo || showPrior)
        TapRegion(
          onTapOutside: (_) => dismissSearch(),
          child: CupertinoSearchTextField(
            controller: search,
            focusNode: searchFocus,
            placeholder: showPrior
                ? 'Song, artist, theme or class'
                : showLists
                ? 'Search playlists'
                : searchPlaylist
                ? 'Search this playlist'
                : 'Search your library',
            backgroundColor: panel,
            itemColor: muted,
            style: const TextStyle(color: Colors.white, fontSize: 16),
            padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 8),
            onChanged: searchChanged,
            onSubmitted: (_) {
              dismissSearch();
              if (!showLists && !showPrior && !demo) load();
            },
          ),
        ),
      const SizedBox(height: 14),
      CupertinoSlidingSegmentedControl<_SourceTab>(
        groupValue: tab,
        proportionalWidth: true,
        thumbColor: line,
        backgroundColor: panel,
        children: {
          _SourceTab.songs: segment('Songs'),
          if (!demo) _SourceTab.playlists: segment('Playlists'),
          _SourceTab.prior: segment('Prior Classes'),
        },
        onValueChanged: (v) {
          if (v != null) navigate(target: v);
        },
      ),
      const SizedBox(height: 10),
      if (playlist != null) ...[
        Row(
          children: [
            IconButton(
              tooltip: 'All playlists',
              icon: const Icon(Icons.chevron_left),
              onPressed: () => navigate(target: _SourceTab.playlists),
            ),
            Expanded(
              child: Text(
                playlist!.name,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            if (!widget.single && tracks.isNotEmpty)
              TextButton(
                onPressed: busy
                    ? null
                    : () {
                        if (allSelected) {
                          setState(() {
                            for (final e in tracks) {
                              selected.remove(keyOf(e));
                            }
                          });
                        } else if (nextOffset == null) {
                          setState(() {
                            for (final e in tracks) {
                              selected.putIfAbsent(keyOf(e), () => e);
                            }
                          });
                        } else {
                          load(append: true, all: true);
                        }
                      },
                child: Text(allSelected ? 'Deselect all' : 'Select all'),
              ),
          ],
        ),
      ],
      if (error != null) ...[
        Text(error!, style: const TextStyle(color: Colors.amber)),
        TextButton(
          onPressed: () => load(append: nextOffset != null),
          child: const Text('Retry'),
        ),
      ],
      if (showPrior)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 6),
          child: Text('From saved classes', style: TextStyle(color: muted)),
        ),
    ];
    final entries = showPrior
        ? prior.search(search.text, demoOnly: demo && !localHistory)
        : demo
        ? demoTracksList
        : tracks;
    final footer = <Widget>[
      if (showPrior && entries.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 22),
          child: Text(
            search.text.trim().isNotEmpty
                ? 'No matching songs in prior classes.'
                : demo
                ? 'No silent tracks in other saved classes.'
                : 'Songs from other saved classes will appear here.',
            style: const TextStyle(color: muted),
          ),
        )
      else if (!demo && !showPrior) ...[
        if (busy)
          const LinearProgressIndicator()
        else if (error == null && !showLists && nextOffset != null)
          TextButton(
            onPressed: () => load(append: true),
            child: const Text('Load more'),
          )
        else if (error == null && (lists?.isEmpty ?? tracks.isEmpty))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 22),
            child: Text(
              showLists
                  ? (filter.isEmpty
                        ? 'No saved playlists. Create one in Music, then refresh.'
                        : 'No matching playlists.')
                  : search.text.trim().isNotEmpty
                  ? (searchPlaylist
                        ? 'No matching songs in this playlist.'
                        : 'No matching songs in your library.')
                  : playlist != null
                  ? 'No playable songs in this playlist.'
                  : 'Add songs to your library in Music, then refresh.',
              style: const TextStyle(color: muted),
            ),
          ),
      ],
    ];
    final count = lists?.length ?? entries.length;
    return ListView.builder(
      controller: scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
      itemCount: header.length + count + footer.length,
      itemBuilder: (context, index) {
        if (index < header.length) return header[index];
        final row = index - header.length;
        if (row >= count) return footer[row - count];
        if (lists == null) return song(entries[row]);
        final list = lists[row];
        return ListTile(
          contentPadding: EdgeInsets.zero,
          minTileHeight: 62,
          leading: MusicBadge(
            small: true,
            playlist: true,
            seed: list.name.codeUnits.fold<int>(0, (a, b) => a + b),
          ),
          title: Text(list.name),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => navigate(open: list),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = sectionColor(widget.section, ref.watch(preferencesProvider));
    final name = showPrior && localHistory
        ? 'Saved songs'
        : demo
        ? 'Demo tracks'
        : connected
        ? music.displayName
        : 'Add songs';
    return PopScope(
      canPop: playlist == null && selected.isEmpty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (playlist != null) {
          navigate(target: _SourceTab.playlists);
          return;
        }
        final discard = await confirm(
          context,
          'Discard selection?',
          'The selected songs will not be added to ${widget.section.title}.',
          'Discard',
          destructive: true,
        );
        if (discard && context.mounted) Navigator.pop(context);
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          title: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(widget.single ? 'Replace track' : name),
                Text(
                  widget.section.title,
                  style: TextStyle(
                    color: accent,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            ListenableBuilder(
              listenable: searchFocus,
              builder: (_, _) => searchFocus.hasFocus
                  ? IconButton(
                      tooltip: 'Hide keyboard',
                      icon: const Icon(Icons.keyboard_hide_outlined),
                      onPressed: dismissSearch,
                    )
                  : const SizedBox.shrink(),
            ),
            if (music.supported && (demo || connected))
              TextButton(
                onPressed: switchSource,
                child: Text(demo ? 'Library' : 'Demo'),
              ),
          ],
        ),
        bottomNavigationBar: MotionReveal(
          open: selected.isNotEmpty,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      durationToMMSS(Ride.totalTime(selected.values)),
                      style: digits.copyWith(
                        color: accent,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(selected.clear),
                    child: const Text('Clear'),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: ink,
                    ),
                    onPressed: () => submit(selected.values.toList()),
                    child: MotionSwap(
                      selected.length,
                      child: Text('Add (${selected.length})'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        body: PageBody(
          width: 620,
          child: MotionSwap(
            demo || connected,
            panel: true,
            child: demo || connected ? browser(accent) : connection(),
          ),
        ),
      ),
    );
  }
}
