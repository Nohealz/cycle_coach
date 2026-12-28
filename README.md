# Cycle Coach

Plan indoor cycling classes, add timed coaching cues and rehearse on your phone.

**Release focus** · Paid planning tools and personal rehearsal. The [Apple Music review](docs/apple-music-commercial.md) covers optional listening, timed cues, sharing and pricing. Live studio playback and the [Spotify integration](docs/spotify-backlog.md) are deferred.

## Try it

Use **Try sample class** on a fresh installation for a 13-minute silent ride. The sample saves locally. Use **Create Class** to start a new ride. **Classes** holds saved rides, duplication, editing and backup.

### Add music on iPhone

1. Tap **Create Class → Add Song → Connect**. Read the Music Terms and Privacy Policy, then choose **I agree**. **Connect Apple Music** is a separate step. It requests Media & Apple Music permission if needed and never starts playback. If permission was denied, use **Open Settings** and return to the app. **Continue without music** leaves your draft intact.
2. Search **Songs** by title, artist or album, open **Playlists**, or choose **Open iPhone music picker** to browse with [Apple's picker](https://developer.apple.com/documentation/mediaplayer/displaying-a-media-picker-from-your-app). To find a song outside your library, add it in Music, then refresh Cycle Coach.
3. Tap songs in the order you want or choose **Select all** in a playlist. The selection count and duration follow you across searches. Each song is selected once. Tap **Add** to check the tracks before they enter your class. The iPhone app saves the exact MusicKit recording from **Songs** or **Playlists**. Search inside a playlist to narrow the list, or tap **Songs** to search the whole library. If the original recording cannot be verified and there are alternatives, choose one and tap **Use this copy**. You can retry an unavailable song or **Skip song** in a batch. Cancel keeps your selection in the picker. When connected, this check also runs on **Replace track** and **Paste Song**, even with the pre-playback check turned off.

### Reuse songs from saved classes

You can also connect from **Settings → Music & connections**. **Disconnect** keeps your agreement. **Withdraw agreement** clears it and disconnects. End any playing or paused session first. Neither action deletes classes or changes the iPhone permission. The Music Terms and Privacy Policy can be read offline.

Without a connection, use **Prior Classes** to reuse locally saved song references and cues or choose **Use silent demo tracks**. Music checks for local copies wait until you connect and request playback. Opening a saved music class offers **Rehearse silently**. The silent sample needs no agreement.

With a connection, **Add Song** opens **Songs**. Search **Prior Classes** by title, artist, theme or class name to see one row per recording in your other saved classes. Silent demos are available without connecting. Each distinct theme and cue sequence appears once, with the most recently edited source first. A track with no prior cues can still be added.

After the recording check, preview a matching set and choose **Use cues and theme** or **Add without cues**. For a batch, choose sets for individual tracks on **Review cues** and leave the rest blank. Different recording IDs and ratings stay separate. The copy keeps the newly chosen recording. Renaming, moving or deleting its cues leaves the original unchanged. Saving a variation in another class makes it available alongside the original. Removing the last class with a set removes it from suggestions. **Replace track** keeps the current theme and cues.

On iOS 16 or later the native connection uses MusicKit and the iPhone's authorized Music library. Enable the MusicKit App Service on the existing Apple Developer App ID. It needs no MusicKit web token. Cloud tracks depend on the signed-in account and connectivity. Check each track before class. The library browser follows familiar [djay browsing patterns](https://help.algoriddim.com/user-manual/djay-ios/music-library/navigating), with artwork, search and a source switch. Spotify and file uploads are unsupported.

Tap a section header to collapse or expand it. The duration, song count and cue count remain visible. Each section opens independently, and saving includes songs in collapsed sections.

Use **Copy song** in the track menu to copy the song, theme and cues once. Tap **↑ Paste** on a song to insert above it, or **Paste Song** at the bottom of a section to append. The copy is independent. Drag the handle to reorder songs. The menu also lets you replace or remove a song.

Open **Track cues** and tap **Mark cue** as the song plays. Each tap marks the current second with a number and keeps the music playing. A second can hold one cue. Tap a cue to seek to it. Use **−1** or **+1** to shift it by a second and hear the new position. The controls stop at neighboring cues and song boundaries. Tap the underlined timestamp to type `mm:ss` or move the slider without seeking. Tap the pencil to rename in place. Use the checkmark or keyboard Done to keep it, or the X to cancel. Drag a cue to place it one second before or after the cue it crosses. If that spot is taken or outside the song, adjacent cues shift only as far as necessary to make room. Save the class to keep your changes. Choose **Back to editing** to stay at the same spot in the builder. Saving again updates the same class. Use **OK** beside the class title to close the keyboard. Tap the name to edit it again.

Each placement has an optional **Song theme**. Type a coaching goal such as “Standing climb” for the primary player label. The title and artist stay visible beneath it. Clear the field to restore the original display. Themes travel with copies, replacements and backups.

### Rehearse a class

Check [music playback, file sharing and Class Focus](docs/class-files-and-music.md) before rehearsing. Use **Settings → Playback → Set up Class Focus** for the optional timed iPhone shortcut. Check alarms and emergency exceptions separately.

- **Classes → Play** opens a paused class. By default it quietly checks songs in all three sections and flags any problems inline. Press **Play** in the player to start pre-workout or, if there is none, the first workout song.
- If a song matches more than one Apple Music recording, tap **Review** beside the warning, choose the version you want, then tap **Use this copy**. This checks the selection and keeps your cues and theme. If the song still fails, tap **Review → Copy details** for a diagnostic report you can share.
- **Start Workout** is enabled while pre-workout plays. Scroll past **Pre-workout repeats** to preview the workout and cooldown. Tap the repeat icon to turn off looping for this and future classes. With automatic workout starts off, the playlist then waits for **Continue** at the end of pre-workout.
- **Start Workout** switches directly to the first workout song. **Settings → Playback → Repeat post-workout** is on by default. It repeats only the cooldown until you end the class. Tap **Post-workout repeats** to turn it off and finish the current pass. **Start cooldown automatically** controls when cooldown begins, independently of repeat.
- Scroll below the cue cards to browse upcoming songs. **NOW** appears only when a cue is active. **NEXT CUE** stays above the current song. After the last cue, the song moves into a small row under the instruction. The next panel shows the upcoming song, its first cue and the time until the song starts. A later first cue has its own timestamp. The entire panel pulses in the final ten seconds by default. Tap it to reveal the remaining cues. Only songs with upcoming cues expand. Open a different song to close the previous one, or tap the open song to collapse it. The last cue closes the song row and stays visible in **NOW**. Tap **Pre**, **Workout** or **Post** to review the section. The play icon on a song with no upcoming cues asks for the same confirmation as **Play this track**. Use the lock to prevent accidental playback changes.
- **Back to Live** above the progress bar closes previews and follows the current cue. By default the player returns when the next cue or song end reaches ten seconds remaining. You can turn this off under **Settings → Playback**.
- Before playback, use **Mark cue**, tap a cue or edit a song theme. Use the pencil menu on songs without upcoming cues. Edits save directly. Once playback begins the player stays read-only for cues and themes, including during pauses and section breaks. End the session to edit again.
- The left clock counts playing time in the live section. Pauses stop it, and moving to a different section resets it. **Time left** follows your position in this section, including seeks and skips. During pre-workout and post-workout loops it counts down the current pass.
- **Workout ends** estimates the finish if you start the workout now during pre-workout. During the workout, it adds just the remaining workout music to the current time. **Workout ended** holds the finish time through cooldown. Replaying workout music restores the estimate. A dash means there is no workout time to show.
- Go back to Home or Classes and tap the mini player to return. In Classes, tap the red **End class** button beside **Back to Live** to stop and release the session. The player lock and confirmation setting apply here too. Use **Classes → Rehearse silently** to practice with an existing music class without connecting.
- Open the gear on Home to change cue warnings, pulse and motion, text size, section colors, screen wake, and playback behavior. **Disconnect** blocks library access within Cycle Coach until you reconnect. To revoke iOS permission too, use **Open music permissions**.
- The [live timeline checklist](docs/timeline-0.3.0.md) covers instructor controls, transition support and iPhone checks.

## iPhone updates

The iPhone app checks for updates automatically only on a fresh launch. A newer compatible release must be installed before continuing. Returning to an open app keeps your place without another check. **Settings → About Cycle Coach → Check for updates** shows the last result and lets you check manually. A class, draft or transfer can finish before a manual check blocks access. Follow the [one-time TestFlight setup](docs/updates.md) before distributing a build with automatic checks.

## Local iPhone preview on Windows

Run `python tool/phone_preview.py` to open [the phone preview](http://127.0.0.1:8743/). It builds on first use, then reuses the compiled version. Keep the terminal open. This uses Python 3 and Flutter, with no Apple login, network music requests or iOS build.

- Start **Try sample class**, press **Play** and switch from **1×** to **4×** or **12×** to rehearse cue transitions. Tap **Start Workout** to leave the pre-workout loop. To run the whole 13-minute sample automatically in about 65 seconds, enable **Start workout automatically** and turn off **Repeat post-workout** first.
- Choose **Create Class → Add Song → Open test library**. On first connection, tap **I agree → Connect test library**. This choice stays in that browser. You can browse 30 fictional tracks and four playlists. Choose **Morning Arc**, then **Playlists → Climbs & endurance → Select all**. Look for **Add (8)** and 41:16. Search for “ridge” to check that the song stays checked. Turn off **Silent library** and refresh the library to try denied access. Turn it back on and retry.
- To try [two versions in a playlist](http://127.0.0.1:8743/?versions=1), open **Add Song** and connect the test library. Open **Playlists** and choose **Warm-up spins**. Tap either or both versions of **Morning Arc**. Check the order and ratings in the builder. Neither selection needs an extra confirmation.
- To try the chooser, [open the sample copies preview](http://127.0.0.1:8743/?copies=1). Add **Morning Arc** from the test library and choose between two available versions. The regular preview keeps a single match.
- Tap the current model to choose from nine sizes and use **Rotate** to change orientation without leaving a draft. The default is 402 × 874 points. The preview approximates safe areas and uses Flutter's iOS theme. See [iPhone sizes in points](https://useyourloaf.com/blog/iphone-17-screen-sizes/), [Apple's 18 Pro specifications](https://www.apple.com/iphone-18-pro/specs/) and [Duo measurements](https://randyventures.com/blog/iphone-duo-screen-sizes-and-layout-notes-for-developers/). Native permissions, Apple's picker, audio, routing, background behavior and touch input need a physical device.
- Edit with `python tool/phone_preview.py --live` to launch [Flutter hot reload in Chrome](https://docs.flutter.dev/platform-integration/web/building) on port 8744. Press `r` after editing Dart and `q` to exit. Refresh the regular preview with `python tool/phone_preview.py --build` and reload the tab.

Each port and browser profile has its own saved classes. Use Classes → backup to move a plan. On your iPhone use **Replace track** to match fictional tracks with your own songs. The preview entry point is `lib/main_preview.dart`. Keep Codemagic and regular web builds on `lib/main.dart`.

## Development

After cloning, run `git config --local core.hooksPath .githooks` once to enable versioning for this checkout. Each regular commit increments the patch in `pubspec.yaml` (for example, `0.4.1` to `0.4.2`). Stage a higher version for a planned release such as `0.5.0` and the hook keeps it. If Git pauses an automatic merge for versioning, finish with `git commit --no-edit` to include the bump in the merge commit. Check the version before pushing commits made outside this checkout or with hooks disabled. Codemagic assigns a separate build number on every run.

The local verification setup used Flutter 3.38.0-0.2.pre with Dart 3.10 beta on Windows and Node 24. Use a compatible Flutter SDK with Dart 3.9.2 or newer and the checked-in lockfile. For Codemagic, use a stable Flutter release with [UIScene and the implicit engine delegate](https://docs.flutter.dev/release/breaking-changes/uiscenedelegate), preferably 3.41 or newer. Run from this directory.

```sh
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
node --test test/music_kit_helper.test.cjs test/testflight_feed.test.mjs
flutter run -d chrome
```

The widget tests use mock preferences, simulated music and the Flutter SDK fonts. Set FLUTTER_ROOT to the SDK directory if your runner does not set it. Run the [iPhone release checklist](docs/testflight.md) for verification and signing.

### Android builds

Debug builds use the normal development key. Release builds are unsigned unless the ignored local file `android/key.properties` provides `storeFile` (absolute or relative to `android/app`), `storePassword`, `keyAlias` and `keyPassword`. Keep the keystore and passwords outside version control.

## Data and recovery

Saved classes are local to the device or browser profile. There is no account sync. In **Classes**, tap the backup icon, copy the JSON and save it in a private text file. Paste that text in the same screen to restore independent copies. Audio and developer credentials are excluded. IDs from other devices or providers can require **Replace track**.

The first load converts legacy classes, songs and cues into a single versioned snapshot. The three original storage keys are kept for recovery until you explicitly delete all class data. Each placement owns its cues. Older catalog preview links are retired. Reconnect old tracks with **Replace track**. The app blocks writes when loading fails. Preserve the app data when investigating a load failure.

## Web

`flutter build web --release` creates the silent demo by default. To enable the web music picker, configure the [token service](server/README.md), then use `--dart-define=APPLE_MUSIC_TOKEN_URL=https://your-host/v1/apple-music/token`. Set the same environment variable in Netlify. Match the exact origin in `web/_headers` and restrict CORS to the web app's origin. Check the deployed headers, sign-in popup, user library access, queue and playback clock in staging. No browser session or developer token is required by the tests.

The browser bridge uses MusicKit JS and requests the authorized user's library only. The native player uses [MusicKit ApplicationMusicPlayer](https://developer.apple.com/documentation/musickit/applicationmusicplayer). The availability check verifies references and permission. Cloud availability, subscription and audio routing still need an actual rehearsal.
