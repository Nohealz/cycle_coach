import 'dart:async';

import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:cycle_coach/shared/music/music_agreement.dart';
import 'package:cycle_coach/shared/music/music_terms.dart';
import 'class_focus_settings.dart';
import '../../updates/launch_update.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cycle_coach/shared/settings/preferences.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/utils/formatting.dart';
import 'package:cycle_coach/shared/music/connectors/connector_registry.dart';
import 'package:cycle_coach/shared/music/connectors/music_connector.dart';
import 'package:cycle_coach/features/classes/data/class_repo.dart';
import 'package:cycle_coach/features/classes/domain/sample_ride.dart';
import 'package:cycle_coach/features/backup/backup_screen.dart';
import 'package:cycle_coach/features/backup/activity.dart';
import 'package:cycle_coach/features/class_player/domain/live_session.dart';
import 'package:cycle_coach/features/class_player/presentation/session_bar.dart';

final _versionProvider = FutureProvider<String>((ref) async {
  final info = await PackageInfo.fromPlatform().timeout(
    const Duration(seconds: 5),
  );
  if (info.version.isEmpty) return 'Version unavailable';
  final build = info.buildNumber.isEmpty ? '' : ' (${info.buildNumber})';
  return 'Version ${info.version}$build';
}, retry: (_, _) => null);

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
  Timer? _retryIndicator;

  void _retryUpdate() {
    if (_retryIndicator != null) return;
    // Give even an immediate failure visible feedback. Never delay the check
    // or the update gate, which can close Settings before the timer fires.
    setState(() {
      _retryIndicator = Timer(const Duration(milliseconds: 500), () {
        setState(() => _retryIndicator = null);
      });
    });
    ref.invalidate(launchUpdateProvider);
  }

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
    _retryIndicator?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !working) refresh();
  }

  Future<void> refresh() async {
    final id = ++request;
    if (!music.supported || !prefs.musicAllowed) return;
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
      if (connected) {
        await store.set(Pref.disconnected, true);
      } else if (await requestMusicConnection(context, ref) !=
          MusicChoice.connected) {
        return;
      }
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
          if (music.source == 'preview') {
            issue = 'Turn on Silent library in the preview controls and retry.';
          }
        }
      }
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> withdraw() async {
    if (working) return;
    if (ref.read(sessionProvider) != null) {
      notice(
        context,
        'End the current session before withdrawing your agreement.',
      );
      return;
    }
    final remove = await confirm(
      context,
      'Withdraw music agreement?',
      'Cycle Coach will disconnect and forget your acceptance. Your classes, cues and song details will stay on this device. Device permissions are managed separately.',
      'Withdraw',
      destructive: true,
    );
    if (!mounted || !remove || ref.read(sessionProvider) != null) return;
    request++;
    setState(() => working = true);
    await save(() async {
      await store.withdrawMusicTerms();
      if (!mounted) return;
      setState(() {
        access = null;
        issue = null;
      });
      notice(context, 'Agreement withdrawn. Your classes are unchanged.');
    });
    if (mounted) setState(() => working = false);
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
          sheetAnimationStyle: AppMotion.sheet(context),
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

  String seconds(int v) => v == 0
      ? 'Off'
      : v == 1
      ? '1 second'
      : '$v seconds';

  Widget textSize(Setting<double> pref, String title) {
    // Player and cue text use different scales for the same four sizes.
    const labels = ['Small', 'Medium', 'Large', 'Extra large'];
    return options(
      pref,
      title,
      (value) => labels[pref.choices!.indexOf(value)],
    );
  }

  final _panelScroll = ExpansionScroll();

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
      child: Builder(
        builder: (panel) => ExpansionTile(
          key: PageStorageKey(title),
          expansionAnimationStyle: AnimationStyle(
            duration: AppMotion.duration(panel, AppMotion.expand),
            curve: AppMotion.ease,
          ),
          onExpansionChanged: (open) => _panelScroll.reveal(panel, open),
          shape: const Border(),
          collapsedShape: const Border(),
          tilePadding: const EdgeInsets.symmetric(horizontal: 14),
          leading: Icon(icon, color: lime, size: 22),
          title: Text(title, style: heading.copyWith(fontSize: 17)),
          subtitle: MediaQuery.sizeOf(context).height < 600
              ? null
              : Text(
                  summary,
                  style: const TextStyle(fontSize: 13, color: muted),
                ),
          children: [const Divider(height: 1), ...items],
        ),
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
        ? 'Remove ${targets.length == 1 ? 'the sample class' : '${targets.length} sample classes'} from this device?'
        : 'This permanently removes all classes, tracks, cues and recovery history from this device. Export a backup first. Your Music library is unaffected.';
    if (!await confirm(
          context,
          title,
          help,
          samples ? 'Remove' : 'Delete all',
          destructive: true,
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
              destructive: true,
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
    final inSession = ref.watch(sessionProvider) != null;
    final connected = s.musicAllowed && access == LibraryAccess.authorized;
    final name = music.displayName;
    final accepted = s.musicAcceptedAt?.toLocal();
    final termsStatus = accepted == null
        ? 'Version $musicTermsRevision · Not accepted'
        : 'Version $musicTermsRevision · Accepted ${MaterialLocalizations.of(context).formatShortDate(accepted)}';
    final status = !music.supported
        ? 'Unavailable in this build'
        : s.musicAcceptedAt == null
        ? 'Not connected'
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
                    inSession && music.supported
                        ? '$status · End the session to change music access.'
                        : issue ?? status,
                    style: TextStyle(color: connected ? aqua : muted),
                  ),
                  trailing: !music.supported
                      ? null
                      : TextButton(
                          onPressed: working || inSession
                              ? null
                              : () => connect(connected),
                          child: Text(
                            connected
                                ? 'Disconnect'
                                : accepted != null && s.get(Pref.disconnected)
                                ? 'Reconnect'
                                : 'Connect',
                          ),
                        ),
                ),
                if (music.supported) ...[
                  ListTile(
                    title: const Text('Music Terms'),
                    subtitle: Text(termsStatus),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => showMusicTerms(context),
                  ),
                  if (accepted != null)
                    ListTile(
                      title: const Text('Withdraw agreement'),
                      subtitle: Text(
                        inSession
                            ? 'End the session before withdrawing.'
                            : 'Disconnect and clear your acceptance. Keep your classes.',
                      ),
                      onTap: working || inSession ? null : withdraw,
                    ),
                ],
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
                  'Check all class songs',
                  help:
                      'Play in Classes checks library access, songs and cue timing in every section. '
                      'Problems appear on the songs and block playback until resolved. Streaming can still fail.',
                ),
              ],
            ),
            group(
              'Playback',
              Icons.play_circle_outline,
              'Autoplay, background audio and Focus',
              [
                toggle(
                  Pref.advance,
                  'Automatically advance tracks',
                  help: 'Turn off to wait after every song.',
                ),
                toggle(
                  Pref.startWorkout,
                  'Start workout automatically',
                  help: !s.get(Pref.advance)
                      ? 'Turn on automatic track advance first.'
                      : s.get(Pref.startWorkout)
                      ? 'Start the workout after the last pre-workout song.'
                      : 'Use Start Workout to begin when ready.',
                  enabled: s.get(Pref.advance),
                ),
                toggle(
                  Pref.loopPre,
                  'Repeat pre-workout',
                  help: !s.get(Pref.advance)
                      ? 'Turn on automatic track advance first.'
                      : s.get(Pref.startWorkout)
                      ? 'Turn off Start workout automatically to repeat.'
                      : 'Loop until you tap Start Workout.',
                  enabled: s.get(Pref.advance) && !s.get(Pref.startWorkout),
                ),
                toggle(
                  Pref.startPost,
                  'Start cooldown automatically',
                  help: !s.get(Pref.advance)
                      ? 'Turn on automatic track advance first.'
                      : 'Play post-workout music after the workout.',
                  enabled: s.get(Pref.advance),
                ),
                toggle(
                  Pref.loopPost,
                  'Repeat post-workout',
                  help: !s.get(Pref.advance)
                      ? 'Turn on automatic track advance first.'
                      : s.get(Pref.loopPost)
                      ? 'Loop until you end the class.'
                      : 'Stop after the last cooldown song.',
                  enabled: s.get(Pref.advance),
                ),
                if (music.source == 'apple-ios' &&
                    ref.watch(sessionProvider) != null)
                  const ListTile(
                    subtitle: Text(
                      'Changes apply when the next queue loads. To stop a live loop, tap the repeat button below its last song in the player.',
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
                  help: music.source == 'apple-ios'
                      ? 'Keep MusicKit playing when you switch apps or lock the phone. Music stops at manual section breaks. Calls and other audio may still pause it.'
                      : 'Allow playback to continue when you switch apps.',
                ),
                if (music.supported && music.source == 'apple-ios')
                  const ClassFocusSettings(),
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
                toggle(
                  Pref.nextTrack,
                  'Highlight next track',
                  help:
                      'After the last cue, show the next song and its first cue. '
                      'The timer counts down to the song change. With pulses on, '
                      'the panel pulses for the warning interval.',
                ),
                textSize(Pref.cueSize, 'Cue text size'),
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
                textSize(Pref.playerSize, 'Player text size'),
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
                        : '${classCount(rides.length)}  ·  ${songCount(tracks.length)}  ·  ${cueCount(tracks.fold<int>(0, (n, e) => n + e.cues.length))}',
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
                          destructive: true,
                        ) &&
                        mounted) {
                      await save(store.reset);
                    }
                  },
                ),
                if (rides.any(isSampleRide))
                  ListTile(
                    title: const Text('Remove sample classes'),
                    onTap: idle ? () => remove(rides, true) : null,
                  ),
                ListTile(
                  title: Text(
                    'Delete all class data',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                  enabled: idle && library.hasValue,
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
                ListTile(
                  title: Consumer(
                    builder: (_, ref, _) => Text(
                      ref
                          .watch(_versionProvider)
                          .when(
                            data: (label) => label,
                            loading: () => 'Version…',
                            error: (_, _) => 'Version unavailable',
                          ),
                    ),
                  ),
                  subtitle: const Text(
                    'Plan cycling classes and rehearse with timed cues. Your classes are stored on this device.',
                  ),
                ),
                ListTile(
                  title: const Text('Privacy Policy'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showPrivacy(context),
                ),
                if (ref.watch(updateChecksEnabled))
                  Consumer(
                    builder: (context, ref, _) {
                      final status = ref.watch(launchUpdateProvider);
                      final checking =
                          status.isLoading || _retryIndicator != null;
                      final message = switch (status.error) {
                        UpdateCheckFailure failure => failure.message,
                        _ => 'Update check failed.',
                      };
                      return ListTile(
                        leading: checking
                            ? const SizedBox.square(
                                dimension: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.system_update_rounded),
                        title: const Text('Check for updates'),
                        subtitle: Semantics(
                          liveRegion: true,
                          child: Text(
                            checking
                                ? 'Checking\u2026'
                                : status.hasError
                                ? '$message Tap to retry.'
                                : status.value?.summary ??
                                      'Tap to check for updates.',
                          ),
                        ),
                        onTap: checking ? null : _retryUpdate,
                      );
                    },
                  ),
                Builder(
                  builder: (panel) => ExpansionTile(
                    key: const PageStorageKey('Troubleshooting'),
                    title: const Text('Troubleshooting'),
                    onExpansionChanged: (open) =>
                        _panelScroll.reveal(panel, open),
                    expansionAnimationStyle: AnimationStyle(
                      duration: AppMotion.duration(panel, AppMotion.expand),
                      curve: AppMotion.ease,
                    ),
                    children: const [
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
                        title: Text('During rehearsal'),
                        subtitle: Text(
                          'Tap a section to browse. Back to Live follows the current cue. Unlock the controls before starting a new section or ending a ride.',
                        ),
                      ),
                    ],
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
