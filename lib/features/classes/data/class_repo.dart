import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:cycle_coach/shared/services/local_storage_service.dart';
import '../../backup/recovery.dart';
import '../domain/ride.dart';
export '../domain/ride.dart';

final storageProvider = Provider((ref) => LocalStorageService());
final classesProvider =
    StateNotifierProvider<ClassRepo, AsyncValue<List<Ride>>>(
      (ref) => ClassRepo(
        ref.watch(storageProvider),
        history: ref.watch(recoveryProvider),
      ),
    );

class ClassRepo extends StateNotifier<AsyncValue<List<Ride>>> {
  ClassRepo(this.storage, {this.history}) : super(const AsyncLoading()) {
    _pending = _load();
  }
  final LocalStorageService storage;
  final Recovery? history;
  late Future<void> _pending;
  Future<void> _load() async {
    final result = await AsyncValue.guard(storage.load);
    if (mounted) state = result;
  }

  Future<void> get ready => _pending;
  Future<void> _write(
    List<Ride> Function(List<Ride>) change, {
    bool remember = true,
  }) {
    final result = _pending.then((_) async {
      if (!mounted) throw StateError('Library closed');
      final next = List<Ride>.unmodifiable(change(state.requireValue));
      await storage.save(next);
      if (mounted) {
        if (remember) history?.remember(state.requireValue, next);
        state = AsyncData(next);
      }
    });
    _pending = result.catchError((Object _) {});
    return result;
  }

  Future<void> save(Ride ride) =>
      _write((old) => [ride, ...old.where((r) => r.id != ride.id)]);
  Future<void> clearLibrary() async {
    Future<void> erase() async {
      await _write((_) => [], remember: false);
      await history?.clear();
      await storage.removeLegacyData();
    }

    final archive = history;
    if (archive == null) return erase();
    await archive.activity.transfer(erase);
  }

  Future<void> deleteMany(Set<String> ids) =>
      _write((old) => old.where((r) => !ids.contains(r.id)).toList());
  Future<void> saveLiveEntry(String id, Entry changed) => _write((old) {
    final current = old.firstWhere((r) => r.id == id);
    final target = current.entries.firstWhere(
      (e) => e.song.id == changed.song.id,
    );
    if (target.song != changed.song) throw StateError('Track changed');
    return [
      for (final r in old)
        if (r.id == id) current.replaceEntry(changed) else r,
    ];
  });
  Future<void> delete(String id) =>
      _write((old) => old.where((r) => r.id != id).toList());
  Future<void> importCopies(List<Ride> rides) => _write(
    (old) => [
      for (final r in rides)
        r.duplicate(
          old.any((e) => e.name == r.name) ? '${r.name} (restored)' : r.name,
        ),
      ...old,
    ],
  );
}
