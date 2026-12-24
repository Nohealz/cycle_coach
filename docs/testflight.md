# Cycle Coach beta checklist

For the new library and playback changes, also run the [class file and interruption checks](class-files-and-music.md#iphone-acceptance-checks) on an actual device.

## Windows to TestFlight

1. Rehearse locally in the [phone preview](../README.md#local-iphone-preview-on-windows) and run the Flutter and Node checks from the README. The preview needs no Apple credentials.
2. In [Apple Developer](https://developer.apple.com/account/), check **Membership details** and **Agreements** for outstanding actions. In **Certificates, Identifiers & Profiles → Identifiers**, use the existing Cycle Coach App ID `com.electrotraide.cycle-coach`. In App Store Connect use the matching **Cycle Coach App** record.
3. Use the version in [pubspec.yaml](../pubspec.yaml). The MusicKit and Class Focus beta targets **0.4.0 (7)**. For another upload of this beta, increment only the number after `+`. Check TestFlight for the latest used number before uploading. Leave the public release draft at 1.0 if that is your intended first release. Match the App Store version and chosen binary when preparing the public submission. See [Flutter iOS versioning](https://docs.flutter.dev/deployment/ios#update-the-apps-build-and-version-numbers).
4. In Codemagic, open **Applications → cycle_coach → Workflow Editor → Default Workflow**. For an iPhone-only run, select just **iOS** to avoid extra Android and web builds. Under **Build**, choose Flutter Stable, a current Apple-supported Xcode, project path `.`, Release, and the regular `lib/main.dart` entry point. Leave out any `--build-name` or `--build-number` override if using the source version. The [iOS engine registration](https://docs.flutter.dev/release/breaking-changes/uiscenedelegate) uses UIScene.
5. Under **Distribution → iOS code signing**, use **Automatic**, your App Manager integration, **App store**, and the existing **Cycle Coach** bundle. [Codemagic automatic signing](https://docs.codemagic.io/flutter-code-signing/ios-code-signing/) can create a matching profile when the previous one expires. A development or Ad Hoc profile cannot sign a TestFlight upload. If signing fails, check the signing step for the exact certificate or profile error before changing anything. Other apps may use the same distribution certificate.
6. Under **Distribution → App Store Connect**, enable [App Store Connect publishing](https://docs.codemagic.io/flutter-publishing/publishing-to-app-store/) using the same integration. Keep **Submit to App Store review** off. For internal testing alone you can also turn off **Submit to TestFlight beta review**. Confirm the intended audience in TestFlight before starting a build. Apple's internal distribution settings can share new builds even when Codemagic's **Distribute to beta groups** option is off.
7. Review and commit the intended files, then push the chosen branch when ready to distribute. Check build triggers first. For a manual run select the pushed branch and correct commit in Codemagic. A successful publishing run sends the build to Apple. Local edits alone never reach Codemagic.
8. In **App Store Connect → Cycle Coach App → TestFlight → iOS**, wait for processing and handle any compliance prompts accurately. Confirm the new version and build number. Under **Internal Testing → CB CycleCoach Beta → Builds**, verify delivery. If missing after processing, [add the build to the group](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers). Install from TestFlight and rehearse on an iPhone before teaching.

### TestFlight encryption question

The iPhone app declares [`ITSAppUsesNonExemptEncryption`](https://developer.apple.com/documentation/bundleresources/information-property-list/itsappusesnonexemptencryption) as `false` in [Runner/Info.plist](../ios/Runner/Info.plist). The current iOS implementation relies on Apple's media frameworks and uses no non-exempt encryption. This lets App Store Connect apply the answer to each new upload automatically. Recheck the declaration if the app or a dependency introduces new encryption.

### Which Apple credentials are needed?

For iOS 16+ native playback, open [Apple Developer → Identifiers](https://developer.apple.com/account/resources/identifiers/list) and select the existing Cycle Coach identifier. Enable **App Services → MusicKit** and save. The iPhone app uses [MusicKit automatic tokens](https://developer.apple.com/documentation/musickit/using-automatic-token-generation-for-apple-music-api) and its own playback queue. Grant **Media & Apple Music** access when prompted on the phone. The optional live MusicKit web integration uses a separate [Media Services key](https://developer.apple.com/help/account/capabilities/create-a-media-identifier-and-private-key/) and token service. It is independent of the App Store Connect integration and distribution signing. Keep private keys out of the app and repository.

### Optional troubleshooting on a macOS runner

If you need a compile check outside the publishing workflow, `bash tool/ios_beta.sh check` analyzes the app, runs tests and builds an unsigned release. It needs Flutter, Xcode, CocoaPods and Node 20 or later. The script's separate `archive` mode requires an unused `BUILD_NUMBER`, configured signing and optionally `EXPORT_OPTIONS_PLIST`. It produces an IPA without uploading it. Neither mode is an extra step in the existing release job.

## Rehearse on a physical iPhone

- [ ] Work through the [live timeline checks](timeline-0.3.0.md#on-the-iphone). Start with the silent sample. Browse while playing and return to Home. Rejoin from the mini player. Verify that **End class** releases playback and screen wake.
- [ ] Open **Create Class → Add Song**. On a fresh install, verify that the permission request waits for **Connect**. Deny it. Check that **Use silent demo tracks** works. Return to **Library → Open Settings**, allow Media & Apple Music and switch back. Check for **Library connected** without another prompt.
- [ ] Tap **Open iPhone music picker**. Cancel once and swipe down once. Confirm both return to a usable browser. Pick a downloaded track and a cloud track from your library. Check titles, artist, durations and the count. Artwork should appear when available.
- [ ] Search for a track, switch to **Playlists**, and use **Select all** on a playlist with more than 50 songs if available. Check order, deduplication, total duration, **Deselect all** and **Clear**. Compare the selection to the Music app. Check that revoking permission clears pending library selections and offers Settings again.
- [ ] Add two songs, including a track over three minutes. Place a cue at 01:15 and a second one later. Save, force quit and reopen. Check both timings. Test **Replace track** using one selection in the iPhone picker.
- [ ] In Classes, duplicate a ride. Edit a cue, reset the draft and discard. Confirm both saved copies are unchanged. Back up and restore as a copy.
- [ ] Use the checklist button in the player. Confirm a removed library item gets flagged. Replace that track in the editor without losing its cues.
- [ ] Start a downloaded track and check the first cue. Repeat with a cloud item online. Try the cloud item offline and confirm a playback failure explains how to recover without advancing cues in silence.
- [ ] Route audio to the studio speaker. Check current cue timing after seek, the 10-second warning, 5-second pulse, manual start, optional automatic section changes, replay and the final stop. Watch for delayed starts, especially on cloud tracks.
- [ ] Interrupt with a call, change output, background the app and disconnect the network. Check that playback and the cue clock stay together, and that resume is deliberate.
- [ ] Teach one uninterrupted class at the intended screen brightness. Check wake behavior, battery, text size and visibility. Record the phone model, iOS and build number, track source and any timing errors.

Refer to the [Flutter iOS release guide](https://docs.flutter.dev/deployment/ios) and [Codemagic Flutter build guide](https://docs.codemagic.io/yaml-quick-start/building-a-flutter-app/).
