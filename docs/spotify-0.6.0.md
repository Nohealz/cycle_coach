# Spotify technical appendix — private rehearsal

**Deferred** · The [Spotify backlog](spotify-backlog.md) records the product decision and commercial requirements. The filename refers to the original proposal. No release is assigned.

Research as of December 27, 2026 · Baseline 0.5.1 (`5c960cc`) · Proposed scope, pending Spotify clarification and iPhone testing

## Decision

Aim for **private, individual rehearsal on iPhone**. The user chooses Apple Music or Spotify, with one provider per class. Keep existing Apple classes intact. Start with a three-track playback test before building the picker. A successful sign-in alone is insufficient.

Spotify would own the audio, queue and output. Cycle Coach would request playback, observe the result and, if permitted, show the corresponding coaching cues. This changes what we can guarantee when the screen locks, another device takes over or a track repeats.

| Approach | What the user gets | Decision |
| --- | --- | --- |
| Spotify iOS App Remote plus Web API | Browse saved music, start an ordered set of tracks, control the installed Spotify app and observe playback changes | Preferred candidate after policy clarification. Prove control and recovery on iPhone first. |
| Web API alone | Library and Spotify Connect controls using a network connection | Useful for loading tracks and checking devices. Network delays, quotas and command ordering make it a poor clock for cues. |
| Browse in Cycle Coach and hand off to Spotify | Pick accessible music, then use Spotify for playback | Consider only if Spotify permits the browsing integration. No dependable cue following or class stop. |
| Independent rehearsal | Start music separately and use a user-controlled timer without any Spotify data or controls | Fallback if integration is unavailable. Describe this as manual practice. It does not meet the connected-player goal. |

Technical references include the [Spotify iOS SDK](https://developer.spotify.com/personal/documentation/ios), [native player commands](https://spotify.github.io/ios-sdk/html/Protocols/SPTAppRemotePlayerAPI.html), [Web API playback request](https://developer.spotify.com/personal/documentation/web-api/reference/start-a-users-playback) and [request limits](https://developer.spotify.com/personal/documentation/web-api/concepts/rate-limits-personal).

## Phase 1 — Confirm the permitted product

Spotify limits [consumer playback to private, noncommercial use](https://support.spotify.com/us/article/spotify-public-commercial-use/). Exclude public studio playback. A trainer using the app at home still leaves the product's intended audience and other features to evaluate. The [Developer Policy, sections II–IV](https://developer.spotify.com/personal/documentation/policy) restricts products aimed at businesses, integration with other services' content and synchronizing recordings with visual media. It does not specifically resolve user-written, timed text cues. The [Developer Terms, sections II–IV](https://developer.spotify.com/personal/documentation/terms) count remote control as streaming and restrict persistent storage of Spotify content. Plan against the [updated terms that apply to existing developers on January 7, 2027](https://developer.spotify.com/blog/2026-12-08-updates-to-spotify-for-developers).

**Questions for Spotify** — draft for review, unsent

> Cycle Coach is an iPhone app for indoor cycling instructors. We plan to sell class planning tools and support personal rehearsal. Live studio playback is outside our release scope. We would limit Spotify playback to a single person rehearsing privately at home with Spotify Premium. Would Spotify permit this commercial model? The Spotify app would play the music. Cycle Coach would send controls and display track information, attribution and artwork.
>
> 1. Is this rehearsal feature permitted in an instructor app that also offers Apple Music, with one provider per class, no mixed queues and no transfer between providers? Would a separate Spotify-only rehearsal app change the answer?
> 2. May the app display the user's own text instructions, such as “Stand” at 00:45, and highlight an upcoming cue based on playback position? If that is excluded, would untimed notes and playback controls be permitted?
> 3. May we retain Spotify track identifiers on the device to reopen the user's own cue sets, refresh metadata when needed and omit Spotify data from shared files? What must be removed on disconnect?
> 4. Which access and review path applies to a small, private iPhone test and later wider distribution?

Use the [developer community](https://developer.spotify.com/community) to locate the right contact. Seek an authoritative answer before relying on ambiguous permissions. A forum opinion or working token does not establish authorization.

The [Personal tier](https://developer.spotify.com/personal/documentation/web-api/concepts/access-tiers) covers personal, noncommercial projects. A Premium owner can [allowlist up to five other accounts](https://developer.spotify.com/personal/documentation/web-api/concepts/user-management). Require Premium for on-demand playback. Wider end-user access requires a registered business, verification and [integration review](https://developer.spotify.com/business/apply). Business access does not grant public playback rights. Keep evidence of authorization for [Apple review, sections 2.2 and 5.2.2](https://developer.apple.com/app-store/review/guidelines/).

## Phase 2 — Prove playback with a small beta

- [ ] After confirming scope, register the app in the [Spotify Developer Dashboard](https://developer.spotify.com/dashboard). Use the existing bundle ID `com.electrotraide.cycle-coach` and a [dedicated callback](https://developer.spotify.com/personal/documentation/web-api/concepts/redirect_uri). Preserve the existing scene delegate's `.cyclecoach` file handling.
- [ ] Use [PKCE](https://developer.spotify.com/personal/documentation/web-api/concepts/authorization-code-pkce-flow) for Web API authorization, iOS Keychain for tokens and the official Spotify SDK for native control. No client secret in the app. Confirm access with a real library request since OAuth can succeed for a tester whose requests will be rejected.
- [ ] Connecting, browsing and checking songs must stay silent. Request audio only after Play. Test when Spotify is closed, suspended, already playing and missing. Verify that the selected output is the intended iPhone before sending playback commands. Avoid taking over a different Spotify Connect device.
- [ ] Try the ordered sequence **A → B → A** with different instructions on each A, then **A → A**. Try a seek, pause, manual skip, lock spanning two transitions and a return after a call. Compare the observed track, time and cue set against Spotify. End class must confirm that the correct playback paused before releasing control.
- [ ] If playback identity is uncertain, stop advancing cues, show **Resync** and let the user pick the correct occurrence. Never guess or interrupt an unrelated Spotify session. If background recovery fails, limit the beta to foreground rehearsal with a clearly tested pause policy or hold the feature.

The [native player state](https://spotify.github.io/ios-sdk/html/Protocols/SPTAppRemotePlayerState.html) reports track, context, playback position and pause state. It does not document a Cycle Coach placement ID. Spotify's [iOS guidance](https://github.com/spotify/ios-sdk) recommends disconnecting App Remote in the background. Audio may continue independently. Test this through Codemagic and TestFlight on real phones, including the iPhone 16 and 17 if available. The silent preview can validate screens and simulated events only.

## Phase 3 — Build the approved experience

- **Settings → Music** — Choose Apple Music or Spotify. Keep Apple Music as the default for existing users. Disable provider changes during an active or paused rehearsal. Show Connect, Reconnect and Disconnect with clear recovery messages.
- **Add Song** — Keep Songs, Playlists and Prior Classes. Start with [Liked Songs](https://developer.spotify.com/personal/documentation/web-api/reference/get-users-saved-tracks) and [accessible user playlists](https://developer.spotify.com/personal/documentation/web-api/reference/get-playlists-items). Spotify editorial playlists can return 404. Explain access failures instead of displaying an empty playlist. Handle local files, unavailable tracks, podcasts and restricted versions before saving.
- **Saved classes** — Keep placement IDs separate from provider recording IDs. Match only the verified recording within the same provider. Respect version and rating differences. Preserve user-authored themes and cues. Recheck eligibility when adding tracks and before rehearsal. Opening a class from the other provider should offer a deliberate switch without converting it.
- **Player** — Display required artwork, attribution, metadata and links. Test the three sections, manual starts, pre/post repeat, disabled advance, shuffle, autoplay, Bluetooth, loss of connectivity and final stop. Expose only controls shown to work. Defer playlist writes, provider conversion, offline promises and crossfade.
- **Data** — Store only permitted references. Separate user notes from provider data. Review snapshots, Recently Deleted, backups, diagnostics and sharing. Clear credentials and Spotify-derived data on disconnect without deleting the user's own coaching work.

## Phase 4 — Integration and release checks

| Existing code | Work needed |
| --- | --- |
| `lib/shared/music/connectors/` | Reuse the existing connector. Replace Apple-only registration, track lookup and error messages. Separate library authorization from playback readiness. |
| `lib/shared/services/` | Keep class and section policy in the existing queue. Feed the 250 ms clock from local state, corrected by native observations. Never call Spotify's Web API four times a second. Confirm position and playback before advancing. |
| `lib/features/classes/domain/prior_songs.dart` | Add provider-specific identity for approved Spotify references. Test two cue sets for one recording, consecutive duplicates and unrelated same-title songs. |
| `lib/features/backup/class_files.dart` | Exports already strip IDs and artwork URLs but retain descriptive fields. Prevent unapproved Spotify metadata from entering durable backups or shared files. |
| `ios/Runner/ClassFiles.swift` and native bridge | Route authorization and file-open callbacks independently. Leave MusicKit playback isolated. |

Run Flutter analysis, Flutter and Node regression tests, mock provider failures and an Apple Music regression pass. Use an allowlisted iPhone test group. Check that an Apple-only user can still open, edit and play a 0.5.1 class without a Spotify prompt. Keep experimental builds out of mandatory update notices for other testers until ready.
