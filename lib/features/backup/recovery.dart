import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'activity.dart';

final recoveryProvider = Provider((ref) {
  final history = Recovery(ref.read(activityProvider.notifier));
  ref.listen(activityProvider, (_, next) {
    if (next == Activity.idle) history.schedule();
  });
  ref.onDispose(history.dispose);
  return history;
});

final historyProvider = FutureProvider.autoDispose((ref) async {
  final history = ref.watch(recoveryProvider);
  ref.listen(activityProvider, (_, next) {
    if (next == Activity.idle) ref.invalidateSelf();
  });
  return history.read();
});

typedef Revision = ({Ride ride, DateTime saved, bool deleted});
typedef Archive = ({List<Revision> items, DateTime? exported});

/// On-device undo history. While teaching, keep only the original immutable
/// reference per class. No serialization, disk access or retries during a ride.
class Recovery {
  Recovery(this.activity);
  final LibraryActivity activity;
  static const key = 'cycle_coach_recovery_v1';
  static const exportedKey = 'cycle_coach_last_export';
  final _pending = <String, Revision>{};
  Timer? _timer;
  bool _closed = false;
  bool _failed = false;

  void remember(List<Ride> before, List<Ride> after) {
    final current = {for (final r in after) r.id: r};
    for (final r in before) {
      if (identical(current[r.id], r) || r.sample) continue;
      final deleted = !current.containsKey(r.id);
      if (deleted || !_pending.containsKey(r.id)) {
        _pending[r.id] = (ride: r, deleted: deleted, saved: DateTime.now());
      }
    }
    _failed = false;
    schedule();
  }

  void schedule() {
    if (_closed ||
        _failed ||
        _pending.isEmpty ||
        _timer != null ||
        !activity.idle) {
      return;
    }
    _timer = Timer(Duration.zero, () async {
      _timer = null;
      try {
        await activity.transfer(() async {
          final batch = Map.of(_pending);
          final existing = (await read()).items;
          await _save([...batch.values.toList().reversed, ...existing]);
          for (final id in batch.keys) {
            if (_pending[id] == batch[id]) _pending.remove(id);
          }
        });
      } on LibraryBusy {
        // The next transition to idle schedules a single retry.
      } catch (_) {
        _failed = true;
        _timer?.cancel();
        _timer = null;
      }
    });
  }

  bool get failed => _failed;

  Future<Archive> read() async {
    final prefs = await SharedPreferences.getInstance();
    final items = <Revision>[];
    final cutoff = DateTime.now().subtract(const Duration(days: 30));
    for (final row in prefs.getStringList(key) ?? const <String>[]) {
      try {
        final m = jsonDecode(row);
        final saved = DateTime.parse(m['saved']);
        if (saved.isBefore(cutoff)) continue;
        items.add((
          ride: Ride.fromJson(m['ride']),
          saved: saved,
          deleted: m['deleted'] as bool,
        ));
      } catch (_) {
        // A bad history item must never prevent loading the main library.
      }
    }
    return (
      items: items,
      exported: DateTime.tryParse(prefs.getString(exportedKey) ?? ''),
    );
  }

  Future<void> markExported() async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(exportedKey, DateTime.now().toIso8601String())) {
      throw StateError('Backup date unavailable');
    }
  }

  Future<void> _save(List<Revision> items) async {
    final rows = <String>[];
    var remaining = 2 * 1024 * 1024;
    for (final item in items.take(40)) {
      final row = jsonEncode({
        'ride': item.ride.toJson(),
        'saved': item.saved.toIso8601String(),
        'deleted': item.deleted,
      });
      final bytes = utf8.encode(row).length;
      if (bytes > remaining) continue;
      rows.add(row);
      remaining -= bytes;
    }
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setStringList(key, rows)) throw StateError('History full');
  }

  Future<void> clear() async {
    _pending.clear();
    _timer?.cancel();
    _timer = null;
    final prefs = await SharedPreferences.getInstance();
    for (final name in [key, exportedKey]) {
      if (prefs.containsKey(name) && !await prefs.remove(name)) {
        throw StateError('Could not remove history');
      }
    }
    _failed = false;
  }

  void dispose() {
    _closed = true;
    _timer?.cancel();
  }
}
