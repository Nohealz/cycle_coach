import 'dart:convert';
import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../music/music_terms.dart';

/// Typed, bounded values. Unknown settings from newer versions are ignored.
class Setting<T extends Object> {
  const Setting(this.key, this.initial, [this.choices]);
  final String key;
  final T initial;
  final List<T>? choices;
  bool accepts(Object? raw) =>
      raw is T && (choices == null || choices!.contains(raw));
}

abstract final class Pref {
  static const disconnected = Setting('disconnected', false);
  static const demo = Setting('demo', false);
  static const artwork = Setting('artwork', true);
  static const preflight = Setting('preflight', true);
  static const advance = Setting('advance', true);
  static const startWorkout = Setting('startWorkout', false);
  static const startPost = Setting('startPost', true);
  static const loopPre = Setting('loopPre', true);
  static const loopPost = Setting('loopPost', true);
  static const shufflePre = Setting('shufflePre', false);
  static const shufflePost = Setting('shufflePost', false);
  static const confirmEnd = Setting('confirmEnd', true);
  static const background = Setting('background', true);
  static const classFocus = Setting('classFocus', false);
  static const warning = Setting('warning', 10, [5, 10, 15, 20, 30]);
  static const pulseAt = Setting('pulseAt', 5, [2, 3, 5, 8, 10]);
  static const pulse = Setting('pulse', true);
  static const animate = Setting('animate', true);
  static const nextTrack = Setting('nextTrack', true);
  static const cueSize = Setting('cueSize', 1.0, [0.85, 1.0, 1.2, 1.4]);
  static const countUp = Setting('countUp', false);
  static const awake = Setting('awake', true);
  static const dim = Setting('dim', false);
  static const colors = Setting('colors', true);
  static const playerSize = Setting('playerSize', 1.0, [0.9, 1.0, 1.12, 1.25]);
  static const contrast = Setting('contrast', false);
  static const reduce = Setting('reduce', false);
  static const orientation = Setting('orientation', 'Automatic', [
    'Automatic',
    'Portrait',
    'Landscape',
  ]);
  static const autoReturn = Setting('autoReturn', true);
}

class Preferences {
  const Preferences([this._data = const {}]);
  final Map<String, Object?> _data;
  T get<T extends Object>(Setting<T> setting) {
    final raw = _data[setting.key];
    return setting.accepts(raw) ? raw as T : setting.initial;
  }

  Preferences withValue<T extends Object>(Setting<T> setting, T value) {
    if (!setting.accepts(value)) throw ArgumentError.value(value);
    return Preferences({..._data, setting.key: value});
  }

  static const _terms = 'musicTerms';

  DateTime? get musicAcceptedAt {
    final record = _data[_terms];
    if (record case {
      'revision': int revision,
      'acceptedAt': String date,
    } when revision == musicTermsRevision) {
      final value = DateTime.tryParse(date);
      if (value != null && value.isUtc && value.toIso8601String() == date) {
        return value;
      }
    }
    return null;
  }

  bool get musicAllowed => musicAcceptedAt != null && !get(Pref.disconnected);

  // Acceptance never grants access by itself. A separate, deliberate Connect
  // action must succeed before the library or a saved track can be used.
  Preferences _agreement(DateTime? acceptedAt) {
    final next = {..._data, Pref.disconnected.key: true}..remove(_terms);
    if (acceptedAt != null) {
      next[_terms] = {
        'revision': musicTermsRevision,
        'acceptedAt': acceptedAt.toUtc().toIso8601String(),
      };
    }
    return Preferences(next);
  }

  Preferences defaults() => Preferences({
    Pref.disconnected.key: get(Pref.disconnected),
    if (_data.containsKey(_terms)) _terms: _data[_terms],
  });
}

final preferencesProvider = StateNotifierProvider<PreferenceStore, Preferences>(
  (ref) => PreferenceStore(),
);

class PreferenceStore extends StateNotifier<Preferences> {
  PreferenceStore() : super(const Preferences()) {
    ready = _load();
  }
  static const key = 'cycle_coach_settings_v1';
  Preferences get current => state;
  late final Future<void> ready;
  Future<void> _pending = Future.value();
  Future<void> _load() async {
    try {
      final stored = (await SharedPreferences.getInstance()).getString(key);
      if (stored == null) return;
      final map = jsonDecode(stored);
      if (mounted && map is Map<String, dynamic>) {
        // Preserve an explicit opt-out from the retired inactivity timer.
        map.remove('systemQueue');
        map.remove('fade');
        final oldDelay = map.remove('returnDelay');
        map.putIfAbsent(Pref.autoReturn.key, () => oldDelay != 0);
        state = Preferences(map);
      }
    } catch (_) {
      // Keep saved classes available while requiring a new music decision.
      if (mounted) {
        state = const Preferences().withValue(Pref.disconnected, true);
      }
    }
  }

  Future<void> _write(Preferences Function(Preferences) change) {
    final task = _pending.then((_) async {
      await ready;
      if (!mounted) return;
      final next = change(state);
      final storage = await SharedPreferences.getInstance();
      try {
        if (!await storage.setString(key, jsonEncode(next._data))) {
          throw StateError('Could not save settings');
        }
      } catch (_) {
        await storage.reload();
        rethrow;
      }
      if (mounted) state = next;
    });
    _pending = task.catchError((Object _) {});
    return task;
  }

  Future<void> set<T extends Object>(Setting<T> key, T value) =>
      _write((s) => s.withValue(key, value));
  Future<void> acceptMusicTerms() => _write(
    (s) => s.musicAcceptedAt == null ? s._agreement(DateTime.now()) : s,
  );

  Future<void> withdrawMusicTerms() => _write((s) => s._agreement(null));

  Future<void> reset() => _write((s) => s.defaults());
}
