# Apple Music agreement implementation plan

**Local preview ready · iPhone testing pending · Baseline 0.5.1 (`5c960cc`)**

Give users a clear choice when they connect Apple Music. Preserve synchronized cue editing and playback, saved classes, and silent rehearsal. Complete and test one phase at a time. Record results and remaining device checks before moving on.

[Agreement draft 2](music-terms-draft.md) · [Privacy notice draft](ios-privacy-draft.md) · [Commercial review](apple-music-commercial.md) · [iPhone release checks](testflight.md)

## Local verification record

The checkmarks in phases 1–6 refer to local implementation and automated or browser checks. Native permission dialogs, audio routing, lock-screen behavior, VoiceOver, release disclosures and the commercial rights decision remain in phase 7.

| Phase | Local result |
| --- | --- |
| 1. Baseline and wording | 254 Flutter tests passed before implementation. [Version 1](../lib/shared/music/music_terms.dart) bundles the four-point summary, full terms and privacy notice. A new app version alone does not change the agreement. |
| 2. Local choice | Validated restart, reset, old and malformed records, failed reads and writes, retry, disconnect and withdrawal. The local record contains a revision and UTC timestamp. It stays outside portable files. |
| 3. Connection | Verified voluntary entry, cancellation, terms and privacy navigation, large text at 320 × 568, reduced motion and double-tap protection. Acceptance and connection require separate actions. |
| 4. Access paths | Checked saved classes, silent rehearsal, the picker, prior cue reuse, preflight, imports, device artwork, queued playback and stale responses. The native player, playback clock, cue calculation and class format are unchanged. |
| 5. Settings | Verified disconnect, reconnect and withdrawal without losing classes. A playing or paused session must be ended first. A user can read the terms while paused and return to the same session. |
| 6. Regression | 270 Flutter tests passed, all 3 MusicKit helper tests passed, Flutter analysis was clean and the preview compiled. Native-queue fixtures verified a transition from a cue at 00:45 to a different cue at 00:00 on a second occurrence of the same recording. |
| 7. Release preparation | [Device test checklist](testflight.md#rehearse-on-a-physical-iphone) updated. No build was published. Confirm the release operator, contact, regions, effective date, public policy URL, disclosures and rights for the actual product before sale. |

In fresh Chrome profiles, the local and private Tailscale previews served the same compiled app. The local walkthrough covered decline, reconnect and withdrawal. The private HTTPS walkthrough used the host’s Tailscale IPv6 address because its IPv4 request to itself timed out. It covered a two-song workout, marking cues at 00:00 and 00:03, saving, reloading, playing through the change and pausing. The preview is silent. Compare cue timing with audible playback on an iPhone.

## Review checkpoints

| After | Ready for review | Evidence |
| --- | --- | --- |
| Phase 3 | Connection experience | First-time, returning and declined paths in the phone preview |
| Phase 6 | Candidate for an internal build | Full test results, preview links and unchanged synchronization behavior in automated tests |
| Phase 7 | Commercial release decision | Physical device results, verified privacy disclosures and documented rights review |

## Product decisions

- Keep music connection, playback, song selection and synchronized rehearsal free of Cycle Coach purchase requirements. Paid planning tools must work without a music account.
- Keep the exact recording, per-occurrence cues, cue seeking, countdowns, transitions and section repeats. No independent replacement timer or conversion of existing classes.
- Limit the proposed Apple Music use to personal, noncommercial rehearsal. Professional class planning is separate. Live studio music, Spotify, billing, cloud accounts and a custom app license are outside this implementation.
- No prompt on startup, app resume, background checks, silent rehearsal or return to an active player. Never interrupt a playing or paused session. Never start music just because someone agreed.
- The acceptance record is a local preference. It does not grant iOS access, authorize the integration or prove a person's identity.

## Phase 1 — Finalize the words and protect the baseline

- [x] Use one approved short summary and one full agreement. Reconcile the first-connection text in the [draft](music-terms-draft.md#first-connection) with the reviewed four points, including the separation of paid planning and music rights. Keep internal notes out of the app.
- [x] Give the terms their own revision, independent of app version and Codemagic build number. Decide which revisions require renewed acceptance. Bundle the exact displayed terms so they can be read offline.
- [x] Record existing behavior for an authorized iPhone, a new user, an explicitly disconnected user, a silent sample and a saved class with the same song twice. Use fictional data in fixtures.
- [x] Start the commercial review of timed cues, seeking, exports and monetization in parallel. Identify the operator, support contact, countries, effective date and public privacy URL needed before publication. No preliminary Apple inquiry is planned.

**Pass when** the displayed words match the proposed music behavior, existing tests have a recorded baseline and the team can distinguish a failed regression from a new acceptance requirement.

## Phase 2 — Remember the decision safely

- [x] Model three separate facts. Has this device accepted the current agreement? Has the user disconnected in Cycle Coach? Has iOS granted library permission? Keep the app's choice separate from the device permission.
- [x] Save acceptance revision and UTC time together using the existing [preference store](../lib/shared/settings/preferences.dart) or a small dedicated local record. Wait for loading and durable writes before allowing new music access. Do not store Apple account details. Exclude acceptance from class files, diagnostics and exported backups.
- [x] Treat missing, unreadable, newer unknown or superseded records as requiring a decision on the next explicit connection. An upgrade with prior iOS approval starts here. Keep library data and the user's existing disconnect preference.
- [x] A normal app update or preference reset must not silently accept, disconnect or reconnect music. Prevent access on failed writes, show a retry and leave silent use available.

**Pass when** unit tests cover first use, upgrade, restart, unchanged and changed revisions, reset, conflicting states, simultaneous taps, malformed data and read/write failures. A valid record plus iOS denial must never count as a connection.

## Phase 3 — Build the voluntary connection flow

- [x] Present the same dark, accessible sheet from Settings and Add Song. Show the summary, full terms, applicable Apple terms and privacy notice before the choice. Use **I agree** and **Continue without music**. Keep dismissal equivalent to declining for that attempt.
- [x] After acceptance, save the decision and offer **Connect Apple Music** as a separate action. Request iOS access only if still needed. Reuse existing system authorization without showing a second permission request. Never interpret iOS approval as acceptance.
- [x] Return users to the task they started. Preserve the title, song selection, section, search, cue edits or import review. If they decline, leave the silent route available. A denied or restricted permission gets a clear explanation and only applicable recovery actions.
- [x] Use a fictional connector to preview fresh, previously authorized, denied and declined states. Keep preview controls out of production.

**Pass when** widget tests cover both entry points, full-text navigation, cancellation, re-entry, double taps and iOS denial. Review layouts at 320 and 390 logical pixels, extra-large text, reduced motion and screen-reader focus. Share local and Tailscale preview links at this checkpoint.

## Phase 4 — Cover every path to music

- [x] Use one access decision for the [connector](../lib/shared/music/connectors/apple_music_connector.dart) and its device library and queue interfaces. UI can invite connection after a deliberate action. A background service must never open a dialog. Keep stop, cleanup and system permission management available.
- [x] Keep [musicProvider](../lib/shared/music/connectors/connector_registry.dart) stable. The [session controller](../lib/features/class_player/domain/live_session.dart) watches it. Changing agreement state must not recreate the player. Ignore stale asynchronous results after cancellation or withdrawal.
- [x] Apply the following behavior to existing and new users.

| Path | Expected behavior without current acceptance |
| --- | --- |
| [Songs, Playlists and iPhone picker](../lib/features/create_class/presentation/song_picker.dart) | Show Connect before authorization, browsing, artwork requests or opening the native picker. Keep demo songs accessible. |
| Prior Classes, copy, replace, selected-song checks and cue preview | Keep local work available. Require connection before resolving recordings or playing music. Preserve the selection and original cues on cancellation. |
| Home or Classes → Play and [automatic song checks](../lib/shared/data/song_repository.dart) | Offer **Connect** or **Rehearse silently** for a new music session. Only Connect opens the terms. Preflight stays silent. Never mark every song missing or autoplay after acceptance. |
| [Player](../lib/features/class_player/presentation/class_player_screen.dart), Back to Live, resume, queued transitions | Preserve the session, music controls and exit path. No consent UI. A system revocation must leave the session recoverable. |
| [Import review](../lib/features/backup/import_review.dart) and Match my songs | Opening and reviewing a file stay local. Require connection for a requested library match. Preserve the pending import if declined. |
| Silent sample, silent rehearsal and unsupported devices | No agreement, MusicKit call or sign-in required. Preserve existing preview and web behavior. |

**Pass when** connector spies show zero protected music calls before acceptance, after withdrawal or on the silent path. Exercise already-authorized upgrades, disconnected users and duplicate recording choices. Verify that a failed request can be retried without losing work.

## Phase 5 — Give users control in Settings

- [x] In [Music & connections](../lib/features/settings/presentation/settings_screen.dart), show status and access to the accepted agreement, revision and date. Keep the full terms readable after withdrawal.
- [x] **Disconnect** stops app access while retaining acceptance. **Withdraw agreement** clears acceptance and disconnects. **Open music permissions** manages iOS access separately. Explain the effect before confirmation. Preserve classes, notes, cue sets and song references in all three cases.
- [x] Follow the existing safeguard for an open class, including pauses. Allow reading during a session. Ask the user to end it before disconnecting or withdrawing. Never stop it automatically or clear state if ending fails.
- [x] Link the privacy policy from Settings and the agreement. Review Settings, troubleshooting and store copy for claims about public teaching with Apple Music. Preserve functional player controls.
- [x] Verify actual backup fields and deletion behavior against the privacy notice. Include the new local acceptance record. Ensure shared files carry no audio, credentials, playable IDs, artwork links or acceptance data.

**Pass when** tests prove disconnect and withdrawal have distinct reconnect behavior, settings survive a restart, access stays blocked after revocation, and classes still open silently. Verify file round trips, older imports and failed-stop recovery.

## Phase 6 — Prove synchronization and upgrade safety

- [x] Run the focused suites for preferences, agreement UI, Apple Music, song review, queue, playback, imports and backups. Format changed Dart files. Run the complete checks in [AGENTS.md](../AGENTS.md).
- [x] Test one recording twice with different cues, cue zero, marking at an exact second, tap-to-seek, ±1 second edits, ten-second emphasis, five-second pulse, first cue across a track boundary, repeats, background return, pause, resume and End class.
- [x] Confirm no re-prompt on routine updates or returning to the foreground. Test no agreement on a silent run and exactly one decision on a material revision. Check for conflicts with the cold-start update flow, incoming files and unsaved drafts.
- [x] Review the phone-sized preview locally and over Tailscale. Record what must still be checked on a physical iPhone. A browser cannot verify native MusicKit, iOS permission dialogs or audio routing.

**Pass when** automated checks and preview walkthroughs pass, there are no changes to saved class identity or playback timing, and the device checklist is ready for the owner.

## Phase 7 — TestFlight and commercial release decision

- [ ] On a separate request to publish, follow the project's versioning hook, verify shared main and coordinate the [update feed](updates.md) with the test audience. The owner runs Codemagic. Avoid forcing a test build on other users prematurely.
- [ ] On physical iPhones, test one clean install and one upgrade with existing authorization and saved songs. Test denial, restriction where available, reconnection, system revocation, already accepted terms, withdrawal, airplane mode, interruptions, speaker changes, locked playback and return to the player.
- [ ] Test a revised agreement with a controlled fixture or test build. Do not change the public revision just to test the prompt. If access or synchronization regresses, hold distribution, preserve saved data and correct the affected path before continuing.
- [ ] Before public sale, verify the actual release build and pricing against the [MusicKit agreement §3.3.6(D)](https://developer.apple.com/support/terms/apple-developer-program-license-agreement/), [App Review 4.5.2, 5.1.1 and 5.2.2](https://developer.apple.com/app-store/review/guidelines/) and [applicable service terms](https://www.apple.com/legal/internet-services/itunes/us/terms.html). Resolve the legal review of synchronized prompts, seeking, metadata sharing and the free versus paid features. A user's acceptance cannot supply missing rights.
- [ ] Publish the verified privacy policy and add its URL in the app and App Store Connect. Check privacy disclosures, screenshots and review notes against the build. Keep commercial distribution on hold if the required permissions are unresolved.

**Pass when** native playback and upgrade results are recorded, the agreement matches the shipping app and the commercial review is complete. Billing and any paid planning tools are a separate project decision.
