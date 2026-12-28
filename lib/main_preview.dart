import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app.dart';
import 'features/updates/launch_update.dart';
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
        sampleVersions: Uri.base.queryParameters['versions'] == '1',
      ),
      update: Uri.base.queryParameters['update'],
    ),
  );
}

Widget previewApp(PreviewLibrary library, {String? update}) => ProviderScope(
  overrides: [
    platformMusicProvider.overrideWithValue(library),
    if (update == 'required')
      launchUpdateProvider.overrideWith(
        (_) => const UpdateCheckResult(
          testFlight: true,
          requiredUpdate: LaunchUpdate(
            version: '0.5.0',
            build: 42,
            testFlight: true,
            preview: true,
          ),
        ),
      ),
    rehearsalTimeProvider.overrideWithValue(library.clock.now),
  ],
  child: App(
    builder: (_, navigator) =>
        PhonePreview(library: library, child: navigator!),
  ),
);
