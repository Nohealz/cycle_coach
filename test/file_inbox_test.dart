import 'dart:async';
import 'package:cycle_coach/app.dart';
import 'package:cycle_coach/features/backup/activity.dart';
import 'package:cycle_coach/features/backup/class_files.dart';
import 'package:cycle_coach/features/backup/recovery.dart';
import 'package:cycle_coach/features/classes/data/class_repo.dart';
import 'package:cycle_coach/shared/music/connectors/connector_registry.dart';
import 'package:cycle_coach/shared/services/local_storage_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cycle_coach/shared/settings/preferences.dart';
import 'fixtures.dart';
import 'widget_helpers.dart';

class _Files extends ClassFiles {
  @override
  bool get supported => true;
  VoidCallback? onFile;
  final queue = <String>[];
  int polls = 0;
  bool saved = true;
  String? backup, shared;

  @override
  void listen(VoidCallback? available) => onFile = available;
  @override
  Future<String?> takePending() async {
    polls++;
    return queue.isEmpty ? null : queue.removeAt(0);
  }

  @override
  Future<String?> pick() async => queue.removeAt(0);
  @override
  Future<bool> export(String name, String data, {required bool share}) async {
    if (share) {
      shared = data;
    } else {
      backup = data;
    }
    return saved;
  }
}

void main() {
  useTestFonts();
  late _Files files;
  late FakeMusic music;

  setUp(() {
    SharedPreferences.setMockInitialValues({
      PreferenceStore.key: acceptedSettings(),
    });
    files = _Files();
    music = FakeMusic()..seconds = 6;
  });

  Future<ProviderContainer> start(WidgetTester t) async {
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    t.view.physicalSize = const Size(375, 812);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await LocalStorageService().save([ride('1')]);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          classFilesProvider.overrideWithValue(files),
          platformMusicProvider.overrideWithValue(music),
        ],
        child: const App(),
      ),
    );
    await t.pumpAndSettle();
    expect(files.polls, greaterThan(0));
    return ProviderScope.containerOf(
      t.element(find.byType(App)),
      listen: false,
    );
  }

  testWidgets('import stays local when the user declines matching', (t) async {
    SharedPreferences.setMockInitialValues({});
    files.queue.add(exportPlans([ride('2')]));
    await start(t);
    expect(find.text('Review import'), findsOneWidget);
    expect(music.requests, 0);
    await tap(t, 'Connect to match songs');
    await tap(t, 'Continue without music');
    expect(find.text('Review import'), findsOneWidget);
    await tap(t, 'Import class');
    expect((await LocalStorageService().load()), hasLength(2));
    expect(music.requests, 0);
    expect(music.checked, isEmpty);
  });

  testWidgets('a completed song check returns after import review', (t) async {
    await start(t);
    await tap(t, 'Create Class');
    await tap(t, 'Add Song');
    await tap(t, 'Connect');
    await tap(t, 'Track A');
    music.availabilityDelay = Completer<void>();
    await t.tap(find.text('Add (1)'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 420));
    await t.pump();
    expect(find.text('Checking song'), findsOneWidget);
    files.queue.add(exportPlans([ride('2')]));
    files.onFile!();
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Review import'), findsOneWidget);
    music.availabilityDelay!.complete();
    await t.pump();
    expect(find.text('Review import'), findsOneWidget);
    await tap(t, 'Cancel');
    expect(find.text('Checking song'), findsNothing);
    expect(find.text('1. Track A'), findsOneWidget);
    expect(music.checked, ['A']);
  });

  testWidgets(
    'open at launch asks first, permits selection, never overwrites',
    (t) async {
      files.queue.add(exportPlans([ride('1'), ride('2')]));
      final container = await start(t);
      expect(find.text('Review import'), findsOneWidget);
      expect((await LocalStorageService().load()), hasLength(1));
      await t.tap(find.byType(Checkbox).last);
      await t.pumpAndSettle();
      await tap(t, 'Import class');
      final saved = await LocalStorageService().load();
      expect(saved, hasLength(2));
      expect(saved.first.name, 'Ride 1 (restored)');
      expect(saved.last.id, '1');
      expect(saved.first.entries.first.song.appleMusicId, isNull);
      expect(saved.last.entries.first.song.appleMusicId, 'A1');
      expect(container.read(activityProvider), Activity.idle);
    },
  );

  testWidgets(
    'incoming share waits through play and pause until end, cancel changes nothing',
    (t) async {
      final container = await start(t);
      await openPlayerFromHome(t);
      await tap(t, 'Play');
      expect(music.playing, isTrue);
      final polls = files.polls;
      files.queue.add(exportPlans([ride('2')]));
      files.onFile!();
      await t.pumpAndSettle();
      expect(find.text('Review import'), findsNothing);
      expect(music.calls, ['load A1', 'play']);
      await tap(t, 'Pause');
      expect(container.read(activityProvider), Activity.session);
      expect(files.polls, polls);
      await t.tap(find.byTooltip('End class'));
      await t.pumpAndSettle();
      await tap(t, 'End class');
      expect(find.text('Review import'), findsOneWidget);
      await tap(t, 'Cancel');
      expect(container.read(activityProvider), Activity.idle);
      expect((await LocalStorageService().load()), hasLength(1));
    },
  );

  testWidgets(
    'a malformed file leaves the current route intact and a later document still opens',
    (t) async {
      await start(t);
      files.queue.add('{');
      files.onFile!();
      await t.pumpAndSettle();
      expect(
        find.text('This is not a valid Cycle Coach file.'),
        findsOneWidget,
      );
      files.queue.add(exportPlans([ride('2')]));
      files.onFile!();
      await t.pumpAndSettle();
      expect(find.text('Review import'), findsOneWidget);
      await tap(t, 'Cancel');
      expect(find.text('Play'), findsOneWidget);
    },
  );

  testWidgets(
    'recover a deleted class from an empty library without relinking local songs',
    (t) async {
      final container = await start(t);
      await container.read(classesProvider.notifier).delete('1');
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Settings'));
      await t.pumpAndSettle();
      await tap(t, 'Library & data');
      await tap(t, 'Back up or restore');
      await tap(t, 'Recently deleted');
      await tap(t, 'Ride 1');
      expect(find.text('Restore a copy'), findsOneWidget);
      await tap(t, 'Restore as copy');
      final copy = (await LocalStorageService().load()).single;
      expect(copy.id, isNot('1'));
      expect(copy.entries.first.song.appleMusicId, 'A1');
      expect(container.read(activityProvider), Activity.idle);
    },
  );

  testWidgets(
    'share one class and save a full backup, cancellation does not set a date',
    (t) async {
      final container = await start(t);
      final history = container.read(recoveryProvider);
      await container.read(classesProvider.notifier).save(ride('2'));
      await t.pumpAndSettle();
      await tap(t, 'Classes');
      await t.tap(find.byTooltip('Class options').first);
      await t.pumpAndSettle();
      await tap(t, 'Share class');
      expect(readPlans(files.shared!).single.name, 'Ride 2');
      expect((await history.read()).exported, isNull);
      await t.tap(find.byTooltip('Back up or restore'));
      await t.pumpAndSettle();
      files.saved = false;
      await tap(t, 'Save library to Files');
      expect((await history.read()).exported, isNull);
      files.saved = true;
      await tap(t, 'Save library to Files');
      expect((await history.read()).exported, isNotNull);
      expect(readPlans(files.backup!), hasLength(2));
      files.queue.add(files.backup!);
      await tap(t, 'Open .cyclecoach file');
      expect(find.text('Import 2 classes'), findsOneWidget);
      await tap(t, 'Cancel');
      expect((await LocalStorageService().load()), hasLength(2));
    },
  );
}
