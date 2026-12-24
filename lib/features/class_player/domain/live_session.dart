import 'dart:async';
import 'package:flutter/services.dart';
import 'package:cycle_coach/features/backup/activity.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:cycle_coach/features/classes/data/class_repo.dart';
import 'package:cycle_coach/shared/music/connectors/connector_registry.dart';
import 'package:cycle_coach/shared/music/connectors/music_connector.dart';
import 'package:cycle_coach/shared/services/audio_player_service.dart';
import 'package:cycle_coach/shared/services/class_focus.dart';
import 'package:cycle_coach/shared/settings/preferences.dart';

final sessionProvider = StateNotifierProvider<SessionController, LiveSession?>((
  ref,
) {
  final controller = SessionController(
    ref.watch(musicProvider),
    ref.watch(rehearsalTimeProvider),
    ref.read(preferencesProvider),
    ref.read(activityProvider.notifier),
  );
  ref.listen(preferencesProvider, (_, prefs) => controller.configure(prefs));
  return controller;
});

class LiveSession {
  const LiveSession(this.id, this.name, this.player);
  final String id, name;
  final RidePlayer player;
  String get location => Uri(
    path: '/class-player',
    queryParameters: {'id': id, if (player.silent) 'silent': '1'},
  ).toString();
}

/// Routes only attach to this session. Closing a route never stops a ride.
class SessionController extends StateNotifier<LiveSession?>
    with WidgetsBindingObserver {
  SessionController(this.music, this.elapsed, this.preferences, this.activity)
    : super(null) {
    WidgetsBinding.instance.addObserver(this);
  }
  final LibraryActivity activity;
  final MusicConnector music;
  final Duration Function() elapsed;
  Preferences preferences;
  bool _closing = false;
  void configure(Preferences next) {
    preferences = next;
    state?.player.configure(next);
  }

  LiveSession? open(Ride ride, {required bool silent}) {
    if (_closing || state != null || ride.entries.isEmpty) return null;
    if (!activity.beginSession()) return null;
    final player = RidePlayer(
      music,
      buildQueue(ride),
      elapsed: elapsed,
      silent: silent,
      preferences: preferences,
      isSession: true,
      requestFocus: music.source == 'apple-ios' ? ClassFocus.start : null,
    );
    final session = LiveSession(ride.id, ride.name, player);
    state = session;
    return session;
  }

  Future<bool> end(LiveSession target) async {
    if (_closing || state != target || target.player.locked) return false;
    _closing = true;
    try {
      if (!await target.player.close() || !mounted) return false;
      state = null;
      activity.endSession();
      // ListenableBuilders detach during the next frame.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => target.player.dispose(),
      );
      return true;
    } finally {
      _closing = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final player = this.state?.player;
    if (player == null) return;
    if (state == AppLifecycleState.resumed) {
      unawaited(player.sample(resume: true));
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      player.enterBackground();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    state?.player.dispose();
    super.dispose();
  }
}

void setPlayerOrientation(String mode) {
  final orientations = switch (mode) {
    'Portrait' => [DeviceOrientation.portraitUp],
    'Landscape' => [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ],
    _ => <DeviceOrientation>[],
  };
  unawaited(
    SystemChrome.setPreferredOrientations(
      orientations,
    ).catchError((Object _) {}),
  );
}
