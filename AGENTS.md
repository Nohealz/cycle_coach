# Cycle Coach development

Cycle Coach is a Flutter and Riverpod app for building and teaching indoor cycling classes. An instructor can leave the player screen without ending a live session. Keep the active class, clock, music and cues consistent across navigation.

## Start here

- Check the branch, working tree and relevant diffs. Preserve existing work and distinguish it from your changes. Stage only the intended files. Keep secrets, signing files, logs, archives and build outputs out of commits.
- Use `README.md` for setup and previews, `docs/class-files-and-music.md` for class data and music behavior, and `docs/testflight.md` for releases. Read `ios/AGENTS.md` for native playback, signing or TestFlight work. Treat `docs/archive/` as history.
- Use `lib/main.dart` for the app and release builds. Reserve `lib/main_preview.dart` and `lib/preview/` for the silent simulator. Keep preview controls and fictional library overrides out of the production entry point.

## Preserve these behaviors

- **Class data.** Use immutable rides and entries in `lib/features/classes/domain/ride.dart`. Go through `ClassRepo` for saved edits. Preserve recovery data and older snapshots. Never overwrite a failed load with an empty library. Exercise round trips and invalid input when changing storage.
- **Backups.** Keep device IDs, playable links, audio and credentials out of exports. An imported recording with a known rating needs a matching rating to link automatically. Leave missing or ambiguous matches available for review. Preserve cues and themes on replacement.
- **Playback.** In `lib/shared/services/`, keep session commands in `audio_player_service.dart`, queue policy in `playback_queue.dart`, time calculations in `playback_clock.dart` and native ownership in `playback_connection.dart`. Keep the session recoverable if stopping fails. Identify each queue placement separately, even when the recording repeats.
- **Instructor controls.** In the player, allow editing the opening cue at 00:00 before playback. Keep editing locked once playback has started, including pauses. Exercise small screens, text scaling and accessibility labels for changed controls.

## Verify and deliver

1. Add a regression test for a bug and run the affected tests while editing. Use `test/fixtures.dart` and `test/widget_helpers.dart` for isolated data. Regenerate affected model outputs from their source definitions.
2. For app changes, format changed Dart sources and run the following from the checkout. Restore dependencies with `flutter pub get --enforce-lockfile` when needed.

   ```sh
   flutter analyze --no-pub
   flutter test --no-pub
   node --test test/music_kit_helper.test.cjs
   git diff --check
   ```

3. For visible changes, verify the affected flow in a fresh preview. Check that saving, leaving and reopening preserve the draft or saved class as intended. Report checks run, failures and remaining device checks.
4. When a commit is requested, check `git config --get core.hooksPath` for `.githooks`. The hook advances the patch version unless a higher version is staged. Verify the committed `pubspec.yaml`. For a requested push, verify the remote branch and commit afterward. Check for an existing build before starting a publishing run.
