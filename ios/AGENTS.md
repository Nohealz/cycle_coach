# Cycle Coach iPhone and beta releases

## Native behavior

- The app targets iOS 16 and uses the existing bundle ID `com.electrotraide.cycle-coach`. Gate APIs introduced later and keep a working fallback for supported versions.
- Trace changes across `Runner/MusicKitBrowser.swift`, `Runner/MusicKitTransport.swift` and `../lib/shared/music/connectors/apple_music_connector.dart`. Keep channel arguments, error codes, recording identity and placement IDs consistent. Keep native MusicKit authorization separate from the optional web token service.
- For file changes, compare `Runner/ClassFiles.swift` with the Dart import and export code in `../lib/features/backup/`. An incoming file must wait for an active class to end. Import review must preserve any pending song selection.
- Cover relevant behavior in `test/native_queue_test.dart`, `test/apple_music_connector_test.dart`, `test/song_review_test.dart` or `test/file_inbox_test.dart` from the repo root. On a configured Mac, `bash tool/ios_beta.sh check` builds an unsigned release. Record device-only checks separately, especially interruptions, screen lock, repeat loops, speaker routing and the final stop.

## TestFlight

1. Follow `docs/testflight.md` from the repository root. Verify the requested branch, commit, committed version and current Codemagic runs. Avoid duplicate builds. A manual publishing run can distribute to testers, so stay within the requested release audience.
2. For the existing beta workflow, verify the iOS release entry point `lib/main.dart` and Codemagic build number `$PROJECT_BUILD_NUMBER`. Keep signing credentials out of source control. Leave public App Store review off for internal testing.
3. Report GitHub push, Codemagic build, Apple processing and TestFlight availability as separate milestones. Confirm the version and build for the intended tester group before calling it installable. Include the build link or the failing step when available.
4. Follow `docs/updates.md` for update notices. Change `updates/ios.json` only for an intended announcement once the audience can install that build. Preserve the other channel.
