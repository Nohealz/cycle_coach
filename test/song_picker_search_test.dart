import 'package:cycle_coach/app.dart';
import 'package:cycle_coach/preview/preview_library.dart';
import 'package:cycle_coach/shared/music/connectors/connector_registry.dart';
import 'package:flutter/cupertino.dart' show CupertinoSearchTextField;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:cycle_coach/shared/settings/preferences.dart';
import 'widget_helpers.dart';

final search = find.byType(CupertinoSearchTextField);

Future<void> openLibrary(WidgetTester t) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(390, 844);
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({
    PreferenceStore.key: acceptedSettings(),
  });
  final library = PreviewLibrary(PreviewClock(() => Duration.zero));
  await library.authorize();
  await t.pumpWidget(
    ProviderScope(
      overrides: [platformMusicProvider.overrideWithValue(library)],
      child: const App(),
    ),
  );
  await t.pumpAndSettle();
  await tap(t, 'Create Class');
  await tap(t, 'Add Song');
}

void main() {
  useTestFonts();

  testWidgets(
    'dismiss search with the toolbar, a drag at the top, or a tap without clearing it',
    (t) async {
      await openLibrary(t);
      await t.enterText(search, 'morning');
      await t.pump(const Duration(milliseconds: 350));
      await t.pumpAndSettle();
      expect(t.testTextInput.isVisible, isTrue);
      await t.tap(find.byTooltip('Hide keyboard'));
      await t.pumpAndSettle();
      expect(t.testTextInput.isVisible, isFalse);
      expect(find.text('morning'), findsOneWidget);
      await t.tap(search);
      await t.pumpAndSettle();
      expect(t.testTextInput.isVisible, isTrue);
      await t.drag(find.text('Morning Arc'), const Offset(0, 120));
      await t.pumpAndSettle();
      expect(t.testTextInput.isVisible, isFalse);
      expect(find.text('morning'), findsOneWidget);
      await t.tap(search);
      await t.pumpAndSettle();
      await tap(t, 'Morning Arc');
      expect(t.testTextInput.isVisible, isFalse);
      expect(find.text('Add (1)'), findsOneWidget);
      expect(find.text('morning'), findsOneWidget);
      await tap(t, 'Playlists');
      await t.enterText(search, 'cool');
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Hide keyboard'));
      await t.pumpAndSettle();
      expect(t.testTextInput.isVisible, isFalse);
      expect(find.text('Cool down'), findsOneWidget);
    },
  );

  testWidgets(
    'search playlist names, drill into songs and return to filtered playlists',
    (t) async {
      await openLibrary(t);
      await tap(t, 'Morning Arc');
      await tap(t, 'Playlists');
      expect(find.text('Search playlists'), findsOneWidget);
      await t.enterText(search, '  No MATCH ');
      await t.pumpAndSettle();
      expect(find.text('No matching playlists.'), findsOneWidget);
      await t.enterText(search, 'SpRiNt');
      await t.testTextInput.receiveAction(TextInputAction.search);
      await t.pumpAndSettle();
      expect(find.text('Warm-up spins'), findsNothing);
      expect(find.text('Sprint intervals'), findsOneWidget);
      await tap(t, 'Sprint intervals');
      expect(find.text('Search this playlist'), findsOneWidget);
      await t.enterText(search, 'dawn');
      await t.pump(const Duration(milliseconds: 350));
      await t.pumpAndSettle();
      await tap(t, 'Dash to Dawn');
      expect(find.text('Add (2)'), findsOneWidget);
      await t.tap(find.byTooltip('All playlists'));
      await t.pumpAndSettle();
      expect(find.text('SpRiNt'), findsOneWidget);
      expect(find.text('Sprint intervals'), findsOneWidget);
      expect(find.text('Warm-up spins'), findsNothing);
      await t.enterText(search, '');
      await t.pumpAndSettle();
      expect(find.text('Warm-up spins'), findsOneWidget);
      await tap(t, 'Songs');
      expect(find.text('Search your library'), findsOneWidget);
      expect(find.text('Add (2)'), findsOneWidget);
    },
  );
}
