import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app.dart';
import 'preview/phone_preview.dart';
import 'preview/preview_library.dart';
import 'shared/music/connectors/connector_registry.dart';
import 'shared/services/audio_player_service.dart';

/// Local browser entry point. The normal app and Codemagic use lib/main.dart.
void main() {
  final watch = Stopwatch()..start();
  runApp(
    previewApp(
      PreviewLibrary(
        PreviewClock(() => watch.elapsed),
        sampleCopies: Uri.base.queryParameters['copies'] == '1',
      ),
    ),
  );
}

Widget previewApp(PreviewLibrary library) => ProviderScope(
  overrides: [
    musicProvider.overrideWithValue(library),
    rehearsalTimeProvider.overrideWithValue(library.clock.now),
  ],
  child: App(
    builder: (_, navigator) =>
        PhonePreview(library: library, child: navigator!),
  ),
);
