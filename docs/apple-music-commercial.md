# Apple Music design for paid planning and personal rehearsal

**Product direction confirmed · Agreement draft 2 for review · US launch assumed**

Keep the beta's song-synchronized cue editor and player. Offer optional Apple Music for personal, noncommercial rehearsal. Sell planning features that work without music. The specific paid tools and pricing remain proposals. The local connection flow uses the [reviewed music agreement](music-terms-draft.md).

**Out of scope** · Live studio playback, music for group instruction, livestreamed or recorded classes, and Spotify. [Commercial music research](spotify-backlog.md#4-commercial-alternatives-and-cost-research) stays in the backlog. Studio licensing and vendor negotiations are outside this release.

See the [seven-phase agreement implementation record](music-agreement-implementation.md) for local results and remaining device checks.

## Design decision

1. Keep the current playback clock, recording identity, cue timestamps, seeking, section transitions and repeat behavior. The independent timer proposal is retired. Silent rehearsal remains an option.
2. Keep access to Apple Music and synchronized rehearsal free of Cycle Coach purchase requirements. Offer the [proposed terms](music-terms-draft.md) on voluntary connection. Keep payment, agreement acceptance and iOS library permission separate.
3. Use the published terms as the baseline. No preliminary request to Apple is planned. Before commercial launch, establish the permissions for the actual integration and paid offering. The decision to keep synchronization is a product requirement. User consent and another app's listing cannot grant the developer music rights.

## Evidence and limits

| Question | Finding | Product consequence |
| --- | --- | --- |
| Can an app use MusicKit during an individual workout? | Apple's [MusicKit session](https://developer.apple.com/videos/play/wwdc2026/254/) demonstrates a bike workout with a stopwatch and music selection. [MusicKit](https://developer.apple.com/musickit/) supports authorized library and subscription playback. | Independent music and a workout clock are a useful example. The demo does not settle cue synchronization or paid features. |
| Can we monetize Apple Music? | [App Review 4.5.2(i)](https://developer.apple.com/app-store/review/guidelines/) and [Program License Agreement §3.3.6(D)](https://developer.apple.com/support/terms/apple-developer-program-license-agreement/) restrict direct and indirect monetization of service access. | Keep authorization, browsing, playback and related controls out of paid entitlements, ad gates and lead collection. Verify that an unpaid user can reach every music feature, including basic playback controls, without buying or starting a trial. |
| Can cues follow a track? | The [MusicKit terms](https://developer.apple.com/support/terms/apple-developer-program-license-agreement/) restrict synchronizing MusicKit content with other content unless permitted in Apple documentation. [4.5.2(ii)](https://developer.apple.com/app-store/review/guidelines/) also addresses rights for deeper integrations. | Keep synced cues as a requirement. The cited text does not specifically resolve user-written coaching prompts. Review cue display, marking, seeking and queue control with qualified music counsel before commercial release. |
| Is all solo practice personal use? | [US Apple Media Services terms](https://www.apple.com/legal/internet-services/itunes/us/terms.html) generally limit use to personal, noncommercial purposes. | The app can support professional planning. Do not represent private preparation for paid work as automatically covered by the user's subscription. Limit the music connection to personal, noncommercial rehearsal. |
| What can a shared plan contain? | [4.5.2(ii–iii), 5.1.1 and 5.2](https://developer.apple.com/app-store/review/guidelines/) address music data uses, privacy and authorization. | Describe the current file accurately. Verify the permitted use of each exported field before commercial distribution. Do not include audio, artwork links, credentials or playable library IDs. |

## Review of 0.5.1 (`5c960cc`)

| Area | Existing implementation | Next check |
| --- | --- | --- |
| Permission | [Purpose string](../ios/Runner/Info.plist) discloses songs, playlists and timed cues. [AppDelegate](../ios/Runner/AppDelegate.swift) handles MusicAuthorization and the system picker. [Settings](../lib/features/settings/presentation/settings_screen.dart) disconnects locally and links to system permission. | Check first authorization, denial, restriction, revocation while backgrounded, reconnect and deletion. Label the difference between app disconnect and revoking iOS permission. |
| Recording choice | [MusicKitBrowser](../ios/Runner/MusicKitBrowser.swift) reads the authorized library. [Transport](../ios/Runner/MusicKitTransport.swift) checks IDs and play parameters and can ask for a copy choice. | Permission is not a subscription guarantee. Distinguish unavailable streams from missing or local songs. Keep purchased or synced tracks usable when appropriate. Reject silent substitution of covers, edits, remasters or live versions. |
| Playback | The app uses ApplicationMusicPlayer, queues by occurrence and supports manual play, pause, skip and seek. The first class check does not start music. [RidePlayer](../lib/shared/services/audio_player_service.dart) manages starts and section changes. | Verify controls while locked/unlocked, user initiation, failed stop recovery, Bluetooth, repeats and interruptions on a physical phone. No new signing key or token can establish commercial rights. |
| Cue linkage | [Cue controls](../lib/features/class_player/presentation/controls.dart) allow marking and seeking. The [playback clock](../lib/shared/services/playback_clock.dart) follows the recording and handles repeated tracks. | Preserve the timing relationship during pause, resume, seek, repeated tracks and transitions. Review the exact interactions alongside the proposed terms. |
| Artwork and backups | [Portable files](../lib/features/backup/class_files.dart) omit audio, credentials, playable IDs and artwork links. Titles, artists, albums, ratings, durations, ordering and notes can still travel. [Prior Classes](../lib/features/classes/domain/prior_songs.dart) uses local identities. | Verify permission for playlist management vs exports. Prepare an instructor-only template containing original user text, timing and structure without provider data. Preserve local originals, recovery and older imports. Never insert audio into shared files. |
| Privacy | [Music checks](../lib/shared/music/song_review.dart) can copy diagnostic summaries. [Update checks](../lib/features/updates/launch_update.dart) contact a GitHub feed or Apple, and optional [Focus](../lib/shared/services/class_focus.dart) passes time to Shortcuts. | Document each destination and the optional web token service separately. Check dependencies and actual network behavior. No public privacy policy link was found in the app UI. Complete the [iPhone privacy draft](ios-privacy-draft.md), publish it under the real operator and link it in Settings and App Store Connect. Verify App Privacy answers against the build. |
| Marketing and payments | [Settings](../lib/features/settings/presentation/settings_screen.dart) says “Plan and teach” and includes “Teaching live”. There is no checkout. The existing player can also **Rehearse silently**. | Before release, align the app, onboarding, help and store listing with planning and solo practice. Show how to practice silently. Keep music out of the paid offer. Review [Apple's identity rules](https://marketing.services.apple/apple-music-identity-guidelines) and use fictional material in marketing. |

## Synchronized rehearsal

- Preserve exact song selection, user-initiated playback, marking and seeking to cue times. Show upcoming cues, countdowns and alerts relative to playback position. Keep edits on each class entry independent, including repeated uses of the same song.
- Keep the saved library, earlier imports and recovery history intact. No conversion to independent intervals is planned. Silent rehearsal remains available without a music connection.
- Continue to separate the authorized recording from the instructor's work. Verify what leaves the device during a share or backup. Keep the [privacy draft](ios-privacy-draft.md) aligned with the shipped data flow.
- [Struct Club's public listing](https://apps.apple.com/us/app/struct-club-fitness-workouts/id1355517668) and [terms](https://www.structclub.com/tos) illustrate a comparable product and account model. Its private terms with Apple and music rights holders are unknown.

## Music agreement and connection

The local preview includes the [short notice and full terms](music-terms-draft.md). Device testing and the release review remain open.

| Event | Expected behavior |
| --- | --- |
| First launch, planning without music, silent practice, opening a class file | No automatic prompt. Request a decision when the user explicitly chooses to connect or use a connected service for the first time. Prior iOS permission alone cannot establish acceptance. |
| User chooses to connect | Offer the readable terms with **I agree** and **Continue without music**. Declining or dismissing leaves the class and draft intact. |
| User accepts | Save the current revision and time on device. A separate **Connect Apple Music** action requests iOS permission. If saving fails, stay disconnected and offer retry. |
| iOS denies or revokes access | Keep planning and silent rehearsal available. Show the system settings link only when the user returns to music. Avoid repeated prompts. |
| Terms change, user declines or withdraws | Keep local plans available. Require the user to end a session before withdrawal. Withdrawal clears acceptance and disconnects, leaving iOS permission unchanged. Request renewed acceptance at the next voluntary connection. |
| User revisits Settings | Allow review, withdrawal, reconnection and access to the privacy notice. Keep acceptance outside shared plans, backups and diagnostics. |

Apply one common check to every music path, including restored users, prior classes, external pickers, previews and older imports. The paid planner must never require this check.

## Product scope and proposed feature split

The scope is settled. The following feature split is for validation. It does not change the installed beta.

| Experience | What an instructor gets | What must be true before release |
| --- | --- | --- |
| Paid planning candidate | Organize a teaching week and reuse instructor-authored interval routines. | Demonstrate the complete workflow with Apple Music access denied. Keep all music access, song limits and playback controls outside the paid entitlement. |
| Silent rehearsal | Practice without music or authorization. | Preserve existing classes, cue sets and silent playback. |
| Synchronized personal rehearsal | Play a selected recording with notes, countdowns and cue seeking. | Check the integration and the business model against applicable terms and rights. Keep music access and synced cues outside paid tiers. |

### First commercial test

Ask an instructor to plan two rides for the week with library permission denied. Have them reuse a routine, adjust its cues and practice in silence. Compare the work with their usual planning process. Record time saved and willingness to pay for the organizer alone.

Evaluate a one-time StoreKit unlock for a fixed tool. Only consider a subscription if the product supplies ongoing value. Review [App Review 3.1.1 and 3.1.2](https://developer.apple.com/app-store/review/guidelines/) for the actual storefront and sales model before implementing payments. Compare net receipts after taxes and store fees against support, hosting and refunds.

### Acceptance checklist

- [ ] **Scope and review** — Confirm launch regions, operator, app ID and paid features. Check current applicable terms. Review onboarding, help, screenshots, agreement and listing against the build. No live studio promises.
- [ ] **Music-independent coaching** — On a fresh install without a subscription or permission, create, edit, save, reopen, run, pause and end a custom class. Rehearse entirely offline. Prove that a purchase or expiration cannot disrupt an active ride or lock away personal class data.
- [ ] **Synchronized rehearsal** — Test cue marking at the intended second, seeking, pause, resume, skip, loops, repeated recordings and track boundaries. Verify that browsing and editing never unintentionally interrupt playback.
- [ ] **Rights review** — Document the basis for the proposed timing, controls, metadata handling and paid features. A user acknowledgment cannot substitute for this review.
- [ ] **Music choices** — Test accept, dismiss, decline, retry, storage failure, already-authorized upgrade, denial, withdrawal, revoked permission, revision change and reconnection. Compare paid and free access on a physical iPhone with authorized, missing and unavailable recordings.
- [ ] **Sharing and privacy** — Inspect exported files and diagnostics with fictional fixtures, test legacy imports and remove any unapproved fields from new exports. Verify account disconnect, data deletion and public policy links. Recheck the privacy answers and App Review notes against a release build.
- [ ] **Commercial validation** — Test the planner with instructors, estimate operating costs, and run StoreKit purchase, restore and entitlement-loss cases if payments are added.

### Baseline evidence

On 0.5.1, 84 tests passed across the Flutter suites below. They exercise the software and simulated platform responses. They cannot validate MusicKit entitlements, an individual subscription, audio behavior on iOS or licensing.

```sh
flutter test --no-pub test/apple_music_connector_test.dart test/native_queue_test.dart test/backup_test.dart test/studio_test.dart test/song_review_test.dart test/playback_test.dart test/prior_songs_test.dart
```

## Decision record

Record the applicable version of the terms and test results for the build under review. Keep signed documents, credentials and personal information out of this repository.

| Item | State | Decision or next step |
| --- | --- | --- |
| First commercial release | Decided | Paid planning tools and personal rehearsal. Live studio playback excluded. |
| Music use | Proposed restriction | Personal, noncommercial rehearsal only. Professional planning tools work without music. |
| MusicKit timed cues and seek | Keep current behavior | Confirm the rights for a commercial release separately. |
| Music agreement | Local version 1 | [Reviewed wording](music-terms-draft.md) is available for testing. User agreement cannot grant additional rights. |
| Paid planning | Proposed | Validate the independent planner without an account, library permission or purchase for music. |
| Exports and privacy | Open | Verify the shipped schema, policy owner and public URL |
| Pricing and cost | Open | Test willingness to pay for the planner and estimate net proceeds after store fees and support |
| Spotify | Deferred | [Reopen only from the backlog](spotify-backlog.md) |
