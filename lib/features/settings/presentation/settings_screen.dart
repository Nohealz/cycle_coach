import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cycle_coach/shared/settings/preferences.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/music/connectors/connector_registry.dart';
import 'package:cycle_coach/shared/music/connectors/music_connector.dart';
import 'package:cycle_coach/features/classes/data/class_repo.dart';
import 'package:cycle_coach/features/classes/domain/sample_ride.dart';
import 'package:cycle_coach/features/backup/backup_screen.dart';
import 'package:cycle_coach/features/backup/activity.dart';
import 'package:cycle_coach/features/class_player/domain/live_session.dart';
import 'package:cycle_coach/features/class_player/presentation/session_bar.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});
  @override
  ConsumerState<SettingsScreen> createState() => _SettingsState();
}

class _SettingsState extends ConsumerState<SettingsScreen>
    with WidgetsBindingObserver {
  LibraryAccess? access;
  String? issue;
  bool working = false;
  int request = 0;
  PreferenceStore get store => ref.read(preferencesProvider.notifier);
  Preferences get prefs => ref.read(preferencesProvider);
  MusicConnector get music => ref.read(musicProvider);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !working) refresh();
  }

  Future<void> refresh() async {
    final id = ++request;
    if (!music.supported || prefs.get(Pref.disconnected)) return;
    try {
      final status = await music.status();
      if (mounted && id == request) {
        setState(() {
          access = status;
          issue = null;
        });
      }
    } catch (e) {
      if (mounted && id == request) {
        setState(
          () => issue = e is LibraryIssue
              ? e.message
              : 'Could not read music access.',
        );
      }
    }
  }

  Future<void> save(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      if (mounted) {
        notice(
          context,
          e is LibraryIssue
              ? e.message
              : 'Could not save this change. Please retry.',
        );
      }
    }
  }

  Future<void> connect(bool connected) async {
    if (working) return;
    if (connected && ref.read(sessionProvider) != null) {
      notice(context, 'End the current session before disconnecting music.');
      return;
    }
    if (connected &&
        !await confirm(
          context,
          'Disconnect ${music.displayName}?',
          'Your classes and cues stay on this device. Cycle Coach will stop accessing your library until you reconnect. You can revoke device permission in Settings.',
          'Disconnect',
        )) {
      return;
    }
    if (!mounted) return;
    request++;
    setState(() {
      working = true;
      issue = null;
    });
    try {
      if (!connected) await music.authorize();
      if (!mounted) return;
      await store.set(Pref.disconnected, connected);
      if (mounted) {
        setState(() => access = connected ? null : LibraryAccess.authorized);
      }
    } catch (e) {
      if (mounted) {
        setState(
          () => issue = e is LibraryIssue
              ? e.message
              : 'Could not update library access. Try again.',
        );
        if (e is LibraryIssue && e.code == 'denied') {
          access = LibraryAccess.denied;
        }
      }
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Widget toggle(
    Setting<bool> pref,
    String title, {
    String? help,
    bool enabled = true,
  }) => SwitchListTile(
    value: prefs.get(pref),
    title: Text(title),
    subtitle: help == null ? null : Text(help),
    onChanged: enabled ? (v) => save(() => store.set(pref, v)) : null,
  );

  Widget options<T extends Object>(
    Setting<T> pref,
    String title,
    String Function(T) label,
  ) {
    final current = prefs.get(pref);
    return ListTile(
      title: Text(title),
      subtitle: Text(label(current), style: const TextStyle(color: aqua)),
      trailing: const Icon(Icons.unfold_more_rounded),
      onTap: () async {
        final chosen = await showModalBottomSheet<T>(
          context: context,
          showDragHandle: true,
          builder: (ctx) => SafeArea(
            child: ListView(
              shrinkWrap: true,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Text(title, style: heading),
                ),
                for (final item in pref.choices!)
                  ListTile(
                    title: Text(label(item)),
                    selected: item == current,
                    trailing: item == current ? const Icon(Icons.check) : null,
                    onTap: () => Navigator.pop(ctx, item),
                  ),
              ],
            ),
          ),
        );
        if (chosen != null && mounted) {
          await save(() => store.set(pref, chosen));
        }
      },
    );
  }

  String seconds(int v) => v == 0 ? 'Off' : '$v seconds';
  String size(double v) => v == 1
      ? 'Medium'
      : v < 1
      ? 'Small'
      : v > 1.3
      ? 'Extra large'
      : 'Large';

  Widget group(
    String title,
    IconData icon,
    String summary,
    List<Widget> items,
  ) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Material(
      color: panel,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        key: PageStorageKey(title),
        expansionAnimationStyle: MediaQuery.disableAnimationsOf(context)
            ? AnimationStyle.noAnimation
            : null,
        shape: const Border(),
        collapsedShape: const Border(),
        tilePadding: const EdgeInsets.symmetric(horizontal: 14),
        leading: Icon(icon, color: lime, size: 22),
        title: Text(title, style: heading.copyWith(fontSize: 17)),
        subtitle: MediaQuery.sizeOf(context).height < 600
            ? null
            : Text(summary, style: const TextStyle(fontSize: 13, color: muted)),
        children: [const Divider(height: 1), ...items],
      ),
    ),
  );

  Future<void> remove(List<Ride> rides, bool samples) async {
    final targets = rides.where((r) => !samples || isSampleRide(r)).toList();
    if (samples && targets.isEmpty) return;
    final active = ref.read(sessionProvider);
    if (targets.any((r) => r.id == active?.id)) {
      notice(context, 'End the live class before removing it.');
      return;
    }
    final title = samples ? 'Remove sample classes?' : 'Delete all class data?';
    final help = samples
        ? 'Remove ${targets.length} sample class(es) from this device?'
        : 'This permanently removes all ${targets.length} classes, tracks, cues and recovery history from this device. Export a backup first. Your Music library is unaffected.';
    if (!await confirm(
          context,
          title,
          help,
          samples ? 'Remove' : 'Delete all',
        ) ||
        !mounted) {
      return;
    }
    if (!samples &&
        (!await confirm(
              context,
              'Permanently erase classes?',
              'This cannot be undone.',
              'Erase classes',
            ) ||
            !mounted)) {
      return;
    }
    final repo = ref.read(classesProvider.notifier);
    await save(() async {
      if (samples) {
        await repo.deleteMany(targets.map((r) => r.id).toSet());
      } else {
        await repo.clearLibrary();
      }
      if (mounted) {
        notice(context, samples ? 'Samples removed.' : 'Classes deleted.');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(preferencesProvider);
    final library = ref.watch(classesProvider);
    final idle = ref.watch(activityProvider) == Activity.idle;
    final rides = library.asData?.value ?? const <Ride>[];
    final tracks = rides.expand((r) => r.entries);
    final connected =
        !s.get(Pref.disconnected) && access == LibraryAccess.authorized;
    final name = music.displayName;
    final status = !music.supported
        ? 'Unavailable in this build'
        : s.get(Pref.disconnected)
        ? 'Disconnected'
        : switch (access) {
            LibraryAccess.denied => 'Permission denied',
            LibraryAccess.authorized => 'Connected',
            LibraryAccess.restricted => 'Restricted on this device',
            LibraryAccess.undetermined => 'Not connected',
            null => 'Checking access…',
          };
    return Scaffold(
      appBar: AppBar(leading: const BackLink(), title: const Text('Settings')),
      bottomNavigationBar: const SessionBar(),
      body: PageBody(
        width: 650,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            group(
              'Music & connections',
              Icons.library_music_outlined,
              '$name and song checks',
              [
                ListTile(
                  title: Text(name),
                  subtitle: Text(
                    issue ?? status,
                    style: TextStyle(color: connected ? aqua : muted),
                  ),
                  trailing: !music.supported
                      ? null
                      : TextButton(
                          onPressed: working ? null : () => connect(connected),
                          child: Text(
                            connected
                                ? 'Disconnect'
                                : s.get(Pref.disconnected)
                                ? 'Reconnect'
                                : 'Connect',
                          ),
                        ),
                ),
                if (music.device != null)
                  ListTile(
                    title: const Text('Open music permissions'),
                    trailing: const Icon(Icons.open_in_new),
                    onTap: () => save(() => music.device!.openSettings()),
                  ),
                if (music.supported)
                  toggle(
                    Pref.demo,
                    'Default to silent demo tracks',
                    help: s.get(Pref.demo)
                        ? 'Use Library to switch sources.'
                        : 'Open $name first.',
                  ),
                toggle(Pref.artwork, 'Show album artwork'),
                toggle(
                  Pref.preflight,
                  'Check music before playback',
                  help:
                      'Check library access, missing songs and cue timing across all sections. '
                      'Playback waits until issues are fixed. This doesn’t test streaming.',
                ),
              ],
            ),
            group(
              'Playback',
              Icons.play_circle_outline,
              'Autoplay, fades and screen lock',
              [
                toggle(
                  Pref.advance,
                  'Automatically advance tracks',
                  help: 'Turn off to wait after every song.',
                ),
                toggle(
                  Pref.startWorkout,
                  'Pre-workout to workout',
                  help: 'Start the next section automatically.',
                  enabled: s.get(Pref.advance),
                ),
                toggle(
                  Pref.loopPre,
                  'Repeat pre-workout',
                  help:
                      'Loop until you tap Start Class. Automatic section changes take priority.',
                  enabled: s.get(Pref.advance) && !s.get(Pref.startWorkout),
                ),
                toggle(
                  Pref.startPost,
                  'Workout to post-workout',
                  help: 'Start cooldown automatically.',
                  enabled: s.get(Pref.advance),
                ),
                options(Pref.fade, 'Section fade', seconds),
                const ListTile(
                  subtitle: Text(
                    'Manual starts fade compatible local tracks. Apple Music streams and protected tracks switch directly.',
                  ),
                ),
                toggle(
                  Pref.shufflePre,
                  'Shuffle pre-workout',
                  help: 'Default for new classes.',
                ),
                toggle(
                  Pref.shufflePost,
                  'Shuffle post-workout',
                  help: 'Default for new classes.',
                ),
                toggle(
                  Pref.background,
                  'Continue in background',
                  help:
                      'Allow audio when you lock the screen or switch apps. '
                      'iOS may delay the next song until you return.',
                ),
                if (music.source == 'apple-ios' && s.get(Pref.background))
                  toggle(
                    Pref.systemQueue,
                    'Use Music app for locked playback',
                    help:
                        'Let the Music app play streamed or protected songs while locked. '
                        'The next such song replaces your Music queue. Turn off Repeat in Music.',
                  ),
                if (music.source == 'apple-ios')
                  const ExpansionTile(
                    leading: Icon(Icons.notifications_off_outlined),
                    title: Text('Quiet the studio'),
                    subtitle: Text('Set up an iPhone Focus for class'),
                    children: [
                      Padding(
                        padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                        child: Text(
                          '1. In iPhone Settings → Focus, create a Class Focus. Under People and Apps, choose Allow Notifications From and leave both lists empty.\n\n'
                          '2. Allow calls from allowed people only. Turn off repeated calls, time-sensitive notifications and intelligent breakthrough if shown. Check alarms and emergency exceptions.\n\n'
                          '3. Turn on Class Focus in Control Center for the whole ride. A time limit keeps it active when you switch apps.\n\n'
                          'Cycle Coach can’t silence your phone. Alarms, calls you accept and other audio can interrupt playback.',
                        ),
                      ),
                    ],
                  ),
                toggle(Pref.confirmEnd, 'Confirm before ending a class'),
                toggle(
                  Pref.autoReturn,
                  'Return to live automatically',
                  help:
                      'Return 10 seconds before the next cue or the end of a song. Editors stay open.',
                ),
              ],
            ),
            group(
              'Coaching cues',
              Icons.timer_outlined,
              'Timing, pulses and cue size',
              [
                options(Pref.warning, 'Upcoming cue warning', seconds),
                toggle(Pref.pulse, 'Pulse before a cue'),
                if (s.get(Pref.pulse))
                  options(Pref.pulseAt, 'Pulse begins', seconds),
                toggle(Pref.animate, 'Animate cue changes'),
                toggle(Pref.nextTrack, 'Show next track details'),
                options(Pref.cueSize, 'Cue text size', size),
                toggle(
                  Pref.countUp,
                  'Count up between cues',
                  help:
                      'Show elapsed cue time. Warnings still use time remaining.',
                ),
              ],
            ),
            group(
              'Display & accessibility',
              Icons.dark_mode_outlined,
              'Dimming, motion and orientation',
              [
                toggle(
                  Pref.awake,
                  'Keep screen awake during class',
                  help:
                      'Prevent Auto-Lock while the class plays. Pausing or ending the class restores Auto-Lock. '
                      'You can still lock the screen yourself.',
                ),
                toggle(
                  Pref.dim,
                  'Studio dim mode',
                  help:
                      'Dim every screen in Cycle Coach without changing your phone’s brightness.',
                ),
                toggle(Pref.colors, 'Section colors'),
                options(Pref.playerSize, 'Player text size', size),
                toggle(Pref.contrast, 'High contrast'),
                toggle(
                  Pref.reduce,
                  'Reduce motion',
                  help:
                      'Skip cue pulses, sliding transitions and animated scrolling back to live. '
                      'Warning colors stay on. Device settings can also reduce motion.',
                ),
                options(Pref.orientation, 'Player orientation', (v) => v),
              ],
            ),
            group(
              'Library & data',
              Icons.folder_open,
              'Backups, restore and reset',
              [
                ListTile(
                  title: Text(
                    library.hasError
                        ? 'Library unavailable'
                        : '${rides.length} classes  ·  ${tracks.length} songs  ·  ${tracks.fold<int>(0, (n, e) => n + e.cues.length)} cues',
                  ),
                ),
                ListTile(
                  title: const Text('Back up or restore'),
                  subtitle: Text(
                    idle
                        ? 'Save your library, import classes or recover recent changes.'
                        : 'Available after the class or transfer ends.',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: !idle || !library.hasValue
                      ? null
                      : () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const BackupScreen(),
                          ),
                        ),
                ),
                ListTile(
                  title: const Text('Reset preferences'),
                  onTap: () async {
                    if (await confirm(
                          context,
                          'Reset preferences?',
                          'Your classes and library connection stay unchanged.',
                          'Reset',
                        ) &&
                        mounted) {
                      await save(store.reset);
                    }
                  },
                ),
                ListTile(
                  title: const Text('Remove sample classes'),
                  onTap: rides.any(isSampleRide)
                      ? () => remove(rides, true)
                      : null,
                ),
                ListTile(
                  title: Text(
                    'Delete all class data',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  onTap: !idle || !library.hasValue
                      ? null
                      : () => remove(rides, false),
                ),
              ],
            ),
            group(
              'About Cycle Coach',
              Icons.info_outline,
              'Version and troubleshooting',
              [
                const ListTile(
                  title: Text('Version 0.3.0 (6)'),
                  subtitle: Text(
                    'Plan and teach cycling classes with timed cues. Your classes are stored on this device.',
                  ),
                ),
                const ExpansionTile(
                  key: PageStorageKey('Troubleshooting'),
                  title: Text('Troubleshooting'),
                  children: [
                    ListTile(
                      title: Text('Missing music'),
                      subtitle: Text(
                        'Check library access, open the song in Music and refresh the library. Replace a missing track from its menu.',
                      ),
                    ),
                    ListTile(
                      title: Text('No sound'),
                      subtitle: Text(
                        'Check your output route, check for silent rehearsal and try a downloaded song.',
                      ),
                    ),
                    ListTile(
                      title: Text('Teaching live'),
                      subtitle: Text(
                        'Tap a section to browse. Back to Live follows the current cue. Unlock the controls before starting a new section or ending a ride.',
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
