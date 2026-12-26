import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/features/classes/domain/models/class_model.dart';
import 'package:cycle_coach/shared/models/song.dart';
import 'package:cycle_coach/shared/models/cue_card.dart';

/// One versioned snapshot. Leave the v1 preferences intact for recovery.
class LocalStorageService {
  final _encoder = LibraryEncoder();
  static const key = 'cycle_coach_library_v2';
  Future<List<Ride>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final snapshot = prefs.getString(key);
    if (snapshot != null) return decodeLibrary(snapshot);
    final raw = prefs.getString('classes');
    if (raw == null) return const [];
    final classes = (jsonDecode(raw) as List)
        .map((m) => ClassModel.fromJson(m))
        .toList();
    final songs =
        (jsonDecode(prefs.getString('songs') ?? '{}') as Map<String, dynamic>)
            .map((id, s) => MapEntry(id, Song.fromJson(s)));
    final cues =
        (jsonDecode(prefs.getString('cues') ?? '{}') as Map<String, dynamic>)
            .map(
              (id, cs) => MapEntry(
                id,
                (cs as List).map((c) => CueCard.fromJson(c)).toList(),
              ),
            );
    final migrated = migrateLibrary(classes, songs, cues);
    await save(migrated);
    return migrated;
  }

  Future<void> removeLegacyData() async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in ['classes', 'songs', 'cues']) {
      if (prefs.containsKey(key) && !await prefs.remove(key)) {
        throw StateError('Legacy data not removed');
      }
    }
  }

  Future<void> save(List<Ride> rides) async {
    final prefs = await SharedPreferences.getInstance();
    final snapshot = _encoder.encode(rides);
    try {
      if (!await prefs.setString(key, snapshot)) {
        throw StateError('Write rejected');
      }
    } catch (_) {
      // The legacy preferences API updates its memory cache before the write.
      await prefs.reload();
      rethrow;
    }
  }
}
