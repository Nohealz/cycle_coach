import 'package:cycle_coach/shared/settings/preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:cycle_coach/shared/services/local_storage_service.dart';
import 'fixtures.dart';
import 'widget_helpers.dart';

Future<void> musicSettings(WidgetTester t) async {
  await t.tap(find.byTooltip('Settings'));
  await t.pumpAndSettle();
  await tap(t, 'Music & connections');
}

void main() {
  useTestFonts();
  testWidgets(
    'authorized upgrade needs agreement and separate connection; decline keeps draft',
    (t) async {
      final music = await launch(
        t,
        music: FakeMusic()..granted = true,
        accepted: false,
      );
      await tap(t, 'Create Class');
      await t.enterText(find.byType(TextField).first, 'My ride');
      await tap(t, 'Add Song');
      expect(find.text('Track A'), findsNothing);
      await tap(t, 'Connect');
      await tap(t, 'Music Terms');
      expect(find.text('1. Planning and playback'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await tap(t, 'Privacy Policy');
      expect(find.text('1. Your classes'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await tap(t, 'Continue without music');
      expect(music.requests, 0);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.text('My ride'), findsOneWidget);
      await tap(t, 'Add Song');
      await tap(t, 'Connect');
      await tap(t, 'I agree');
      expect(music.requests, 0);
      await t.tap(find.widgetWithText(FilledButton, 'Connect Apple Music'));
      await t.pumpAndSettle();
      expect(find.text('Track A'), findsOneWidget);
      expect(music.requests, 1);
    },
  );
  testWidgets(
    'an old terms revision prompts only at Connect and once after upgrade',
    (t) async {
      final music = await launch(
        t,
        prefs:
            '{"musicTerms":{"revision":0,"acceptedAt":"2026-01-02T13:01:00.000Z"}}',
        music: FakeMusic()..granted = true,
      );
      await musicSettings(t);
      expect(find.text('I agree'), findsNothing);
      expect(find.textContaining('Not accepted'), findsOneWidget);
      await tap(t, 'Connect');
      await tap(t, 'I agree');
      await t.tap(find.widgetWithText(FilledButton, 'Connect Apple Music'));
      await t.pumpAndSettle();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(find.text('Connected'), findsOneWidget);
      expect(music.requests, 1);
      await t.pageBack();
      await t.pumpAndSettle();
      await tap(t, 'Create Class');
      await tap(t, 'Add Song');
      expect(find.text('Track A'), findsOneWidget);
      expect(find.text('I agree'), findsNothing);
      expect(music.requests, 1);
    },
  );
  testWidgets(
    'saved class does not automatically connect and declining goes directly to silent playback',
    (t) async {
      final music = await launch(
        t,
        accepted: false,
        music: FakeMusic()..granted = true,
      );
      await tap(t, 'Play');
      expect(find.text('I agree'), findsNothing);
      expect(music.requests, 0);
      expect(music.checked, isEmpty);
      await tap(t, 'Connect Apple Music');
      await tap(t, 'Continue without music');
      expect(find.text('SILENT REHEARSAL'), findsOneWidget);
      await tap(t, 'Play');
      expect(music.playing, isFalse);
      expect(music.requests, 0);
      expect(music.checked, isEmpty);
      await tap(t, 'Pause');
    },
  );

  testWidgets(
    'upgrade can connect from the saved class and preflight remains paused',
    (t) async {
      final music = await launch(
        t,
        accepted: false,
        music: FakeMusic()
          ..granted = true
          ..seconds = 6,
      );
      await tap(t, 'Play');
      await tap(t, 'Connect Apple Music');
      await tap(t, 'I agree');
      await t.tap(
        find.widgetWithText(FilledButton, 'Connect Apple Music').last,
      );
      await t.pumpAndSettle();
      expect(music.checked, ['A1', 'B1', 'C1']);
      expect(music.playing, isFalse);
      expect(find.text('Play'), findsOneWidget);
      await tap(t, 'Play');
      expect(music.playing, isTrue);
      await tap(t, 'Pause');
    },
  );

  testWidgets(
    'disconnect preserves terms, withdrawal removes them without changing classes',
    (t) async {
      final music = await launch(t, music: FakeMusic()..granted = true);
      await musicSettings(t);
      expect(find.textContaining('Accepted'), findsOneWidget);
      await tap(t, 'Music Terms');
      expect(find.text('1. Planning and playback'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await tap(t, 'Disconnect');
      await t.tap(find.text('Disconnect').last);
      await t.pumpAndSettle();
      expect(find.textContaining('Accepted'), findsOneWidget);
      await tap(t, 'Reconnect');
      expect(find.text('I agree'), findsNothing);
      await tap(t, 'Withdraw agreement');
      await tap(t, 'Cancel');
      expect(find.text('Connected'), findsOneWidget);
      await tap(t, 'Withdraw agreement');
      await tap(t, 'Withdraw');
      expect(find.textContaining('Not accepted'), findsOneWidget);
      expect(find.text('Withdraw agreement'), findsNothing);
      final saved = await LocalStorageService().load();
      expect(saved.length, 2);
      expect(saved.first.entries.first.cues.first.offset, cue.offset);
      await tap(t, 'Connect');
      expect(find.text('I agree'), findsOneWidget);
      expect(music.requests, 1);
    },
  );

  testWidgets('two quick taps cannot authorize or double-close the sheet', (
    t,
  ) async {
    final music = await launch(t, accepted: false);
    await musicSettings(t);
    await tap(t, 'Connect');
    final agree = find.text('I agree');
    await t.ensureVisible(agree);
    await t.pumpAndSettle();
    final location = t.getCenter(agree);
    await t.tapAt(location);
    await t.pump();
    await t.pump(const Duration(milliseconds: 100));
    await t.tapAt(location);
    await t.pumpAndSettle();
    expect(music.requests, 0);
    final connect = find.widgetWithText(FilledButton, 'Connect Apple Music');
    expect(connect, findsOneWidget);
    final connectPosition = t.getCenter(connect);
    await t.tap(connect);
    await t.tapAt(connectPosition);
    await t.pumpAndSettle();
    expect(music.requests, 1);
    expect(find.text('Settings'), findsOneWidget);
  });

  testWidgets('a paused session remains usable while reading the terms', (
    t,
  ) async {
    final music = await launch(
      t,
      music: FakeMusic()
        ..granted = true
        ..seconds = 6,
    );
    await openPlayerFromHome(t);
    await tap(t, 'Play');
    await tap(t, 'Pause');
    await t.pageBack();
    await t.pumpAndSettle();
    await musicSettings(t);
    await tap(t, 'Music Terms');
    await t.pageBack();
    await t.pumpAndSettle();
    await tap(t, 'Withdraw agreement');
    expect(find.text('Withdraw'), findsNothing);
    expect(find.textContaining('Accepted'), findsOneWidget);
    expect(music.calls, isNot(contains('stop')));
    await t.pageBack();
    await t.pumpAndSettle();
    await tap(t, 'Back to Live');
    await tap(t, 'Play');
    expect(music.playing, isTrue);
    await tap(t, 'Pause');
  });

  testWidgets(
    'settings sheet supports large type on a small phone with reduced motion',
    (t) async {
      t.platformDispatcher.textScaleFactorTestValue = 1.45;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final music = await launch(
        t,
        accepted: false,
        size: const Size(320, 568),
        prefs: '{"reduce":true}',
      );
      await musicSettings(t);
      await tap(t, 'Connect');
      await tap(t, 'I agree');
      expect(music.requests, 0);
      await tap(t, 'Continue without music');
      expect(music.requests, 0);
      final store = PreferenceStore();
      addTearDown(store.dispose);
      await store.ready;
      expect(store.current.musicAcceptedAt, isNotNull);
      expect(store.current.musicAllowed, isFalse);
      await tap(t, 'Reconnect');
      expect(music.requests, 1);
      expect(find.text('Connected'), findsOneWidget);
    },
  );
}
