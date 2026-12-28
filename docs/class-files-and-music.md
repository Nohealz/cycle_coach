# Class files and music playback

## Using a .cyclecoach file

In **Classes**, open the menu beside a class and choose **Share class**. Send the file through the iPhone share sheet, or save it to Files. Use **Settings → Library & data → Back up or restore → Save library to Files** to export every class. Choose iCloud Drive for a copy outside the phone. The date shown records a successful export to Files. It cannot confirm that a storage provider has finished uploading.

Open the file on an iPhone with Cycle Coach installed. If the sending app previews the attachment, choose Cycle Coach from the share sheet or open the file from inside **Back up or restore**. Expand a class to inspect each section, select the classes you want and tap **Match my songs** to search the connected library. Import adds independent copies. Cancel leaves the library unchanged.

Files contain the class name, song titles, artists, albums, known Clean or Explicit ratings, durations, order, section shuffle settings, themes, cues and teaching notes. Only share them with people who should see those notes. A file never supplies audio, sign-in tokens, artwork URLs or playable provider IDs. The format also accepts earlier version 2 text backups. A match requires one recording in the selected library with matching title and artist, matching album if provided, duration within one second and room for every cue. If the original has a rating, automatic matching requires the same rating. Missing or conflicting ratings leave the song unlinked. A missing or ambiguous song can be replaced in **Edit → track menu → Replace track**. Rehearse the timing with the new recording.

### Recovery and playback

- An open class owns the session until **End class**, including pauses, silent rehearsals and visits to Settings. Class edits are saved normally. File sharing, export, import and recovery writes wait outside that session. An incoming file waits in memory and opens for review after the session ends. If iOS terminates the app, reopen the file.
- Recently deleted classes and previous versions share a local limit of 40 snapshots or 2 MB. The recovery screen excludes items older than 30 days. For edits made in the player before starting, recovery keeps the version from before the first edit and writes it once the session ends. Force-quitting before then can lose that recovery copy.
- **Delete all class data** also erases local recovery history. Exports already saved to Files are independent. Recovery on the same device cannot protect against a lost phone. Automatic cloud backup and device sync are outside this release.
- The iPhone file size limit is 8 MB. If a whole library is too large, share individual classes. Classes and local history use app storage. Apple handles Files and the [custom document type](https://developer.apple.com/documentation/uniformtypeidentifiers/defining-file-and-data-types-for-your-app) without a dedicated iCloud container.

## iPhone playback

[Music Terms](music-terms-draft.md) acceptance, in-app disconnect and iOS authorization are separate. The revision and UTC timestamp live only in local preferences. Settings reset preserves the music decision. An ordinary version bump does not ask again. Change `musicTermsRevision` only when the agreement changes materially. Do not migrate this record into class storage or exports.

[LibraryConnection](../lib/shared/music/connectors/library_connection.dart) checks access at the connector boundary. The instance stays stable across preference changes so a session keeps its queue and playback clock. When testing a new provider, override `platformMusicProvider` so the same checks still apply. Before connecting, silent rehearsal uses the existing player. Prior Classes and Paste Song can reuse saved references without looking them up. Verify availability at connected playback.

On iOS 16 and later the built-in **Songs** and **Playlists** tabs read the authorized [MusicKit library](https://developer.apple.com/documentation/musickit/musiclibraryrequest). [MusicKit ApplicationMusicPlayer](https://developer.apple.com/documentation/musickit/applicationmusicplayer) plays class music and cue previews. In a playlist, search stays within that list. Tap **Songs** to search the entire library.

Cycle Coach saves the selected [song ID](https://developer.apple.com/documentation/musickit/song/id) and, when applicable, the source playlist ID on this iPhone. It reads the song from the [playlist tracks](https://developer.apple.com/documentation/musickit/playlist/tracks), so changing the playlist order does not change a saved class. When available, the picker shows the album and Clean or Explicit rating. The class builder also shows this rating.

The app checks the saved song ID, title, artist, duration and any known rating. If the song is missing from Songs, Cycle Coach checks the original playlist and searches the library for the same ID. A different ID with the same song details requires confirmation. If the saved song still plays, you can leave it alone.

**Open iPhone music picker** remains a separate MediaPlayer option. This picker and older classes can have only a MediaPlayer reference. When that reference no longer resolves, a single matching recording can be recovered by title, artist, duration and album when known. A song theme never affects matching. All searches stay within the authorized library.

When adding songs from either picker, replacing a track or pasting a song, Cycle Coach checks MusicKit before changing the draft. This step is independent of the optional check at playback. You can skip individual unavailable songs when adding a batch. Cancel returns to the picker without adding any of the selected songs.

Repeated results with the same valid MusicKit library ID count as one song. For distinct matches, tap **Review** next to the warning or **Choose copy** on the song before starting playback. Compare the album, duration, rating and date added when available. Select a version and tap **Use this copy**. The app checks it again before saving. This choice applies only to that song in the class and stays on this device. It keeps the theme and cues and does not start playback. If you have already started the class, end it and open it again before changing the recording.

If the song still fails, open **Review** and tap **Copy details**. You can also tap a flagged song in **Check class**. The report includes the error, lookup results or playback stage, and any available durations, ratings and playback availability. It excludes song names, class names and library IDs. It goes to your clipboard only when you tap the button.

Enable **MusicKit** on the existing Apple Developer App ID under **Identifiers → com.electrotraide.cycle-coach → App Services**. Apple describes [automatic token generation](https://developer.apple.com/documentation/musickit/using-automatic-token-generation-for-apple-music-api). The iPhone app does not need a web token or private key. A successful library check cannot guarantee that a stream will load. Rehearse with the same phone and output you plan to use.

MusicKit gets the ordered queue through the next manual stop. A pre-workout loop has its own queue. During automatic cooldown the player removes the completed sections from the native queue before switching on repeat. With **Continue in background** enabled, the system can advance while the phone is locked. Returning to the app updates the cue and clock from the current queue entry. A change to or from silent tracks can require returning to the app.

**Repeat pre-workout** and **Repeat post-workout** are separate switches in **Settings → Playback**. Both default to on and require automatic track advance. **Start workout automatically** takes priority over repeat in Pre. **Start cooldown automatically** determines when Post begins. Once started, Post loops until you end the class or turn off repeat. The workout end time stays fixed. Turning off repeat with the button below the last song also saves that preference and lets the current pass finish. Other playback settings apply when the next queue loads.

**Classes → Play** checks every song in the saved class when **Check all class songs** is enabled. The player stays paused. Missing or unavailable songs have an inline message, and the checklist button shows the entire report. Pressing **Play** in the player retries a failed check and can request library permission. A successful check verifies the library match and cue timing. The connection and playback rights can still change.

**Start Workout** is available during pre-workout playback. It switches directly to the first workout song for both rehearsal and Apple Music. Apple Music can take time to load the new queue. Cycle Coach leaves system volume alone.

### Reducing interruptions

1. In iPhone **Settings → Focus → + → Custom**, create **Class**. Leave the People and Apps allow lists empty, restrict calls to allowed people, and turn off repeated calls, time-sensitive notifications and intelligent breakthrough if available. See [Apple's Focus controls](https://support.apple.com/guide/iphone/allow-or-silence-notifications-for-a-focus-iph21d43af5b/ios).
2. Create a shortcut named **Cycle Coach Focus**. Add **Get Numbers from Input** using the **Shortcut Input** variable. Add **Adjust Date** and add that number of minutes to the current date. Add **Set Focus** and turn Class on until **Time**, using **Adjusted Date** as the time. Save it.
3. In **Cycle Coach → Settings → Playback → Set up Class Focus**, run the one-minute test. Check Control Center. If it works, enable **Run Class Focus shortcut**. Alternatively, leave it off and use Control Center to turn on a Focus manually.
4. The first **Play** in the player opens Shortcuts when Class Focus is enabled. Opening a class leaves Shortcuts closed. Cycle Coach sends only the rounded remaining minutes plus ten minutes, capped at 24 hours. The [callback](https://support.apple.com/guide/shortcuts/apdcd7f20a6f/ios) confirms completion of the shortcut. Cycle Coach cannot verify Focus status. On cancellation, error or timeout, check Control Center before pressing Play again to continue manually. Silent rehearsals and editor previews do not launch Shortcuts.

**Focus can expire during pauses or repeats.** Ending early leaves it active until the chosen time, unless you turn it off manually. Alarms, emergency bypass contacts, critical alerts, allowed callers and app exceptions can still make sounds or vibrate. Accepted calls, a lost audio route or competing audio can stop music. The app requests [fewer interruptions](https://developer.apple.com/documentation/avfaudio/avaudiosession/setprefersnointerruptionsfromsystemalerts(_:)) on its audio session. That preference cannot block incoming calls or control device-wide alerts.

## Music permissions and commercial use

The [Apple Music review](apple-music-commercial.md) covers paid planning, personal rehearsal, timed cues and the song details carried by a shared plan. Live studio playback is outside this release. A class file supplies no audio or music rights. Use silent fixtures for timing and import tests.

Spotify login, remote playback and playlist transfer are deferred. See the [Spotify backlog](spotify-backlog.md) for provider terms, commercial alternatives, business verification and the conditional technical plan.

## iPhone acceptance checks

Use [studio-check.cyclecoach](studio-check.cyclecoach) to try importing without library authorization. Expect **Studio sound check**, 1 minute 30 seconds, four silent tracks and six cues. Tap **Start Workout** when ready to leave the opening section if pre-workout is set to loop.

- [ ] Send a themed class to another iPhone. Open it with Cycle Coach closed and again with it open. Cancel once and confirm nothing was added.
- [ ] Match against the recipient's library, including a different recording, duplicate candidates and a missing song. Import selected classes only. Check themes, shuffle, section order, cue times and originals.
- [ ] Cancel an export, then save to Files and open the backup. Verify the date changes only on success. Confirm a damaged file leaves existing classes untouched.
- [ ] Start a class, switch apps and open a shared file. Check there is no import sheet or backup during play or pause. Edit a cue. End the class and confirm the import appears and the earlier version is recoverable.
- [ ] Delete a test copy and restore it from Recently deleted. Confirm that an ordinary edit creates a prior version. Check that restoring always creates a separate copy.
- [ ] Test the shortcut with Focus off. Cancel or remove the shortcut and verify that music stays paused until you opt to continue manually. Verify that editing a cue, pausing and resuming do not launch it again.
- [ ] Use an authorized library class with a repeated song and different cues on each occurrence. Lock the phone through two track changes and switch to another app. Confirm the correct song, position, cue and workout time on return. Try both shuffle options, manual boundaries, pre-workout looping and immediate section starts.
- [ ] Turn off **Continue in background**. Confirm that leaving the app pauses playback, and that returning from Shortcuts during setup still allows a deliberate start.
- [ ] Test the real speaker route, a banner call, an accepted call, headphones disconnecting and a network outage. Confirm that interrupted playback doesn't falsely advance. Verify the Music app's own queue is unchanged.
- [ ] In **Add Song** open **Playlists** and select a song that has Clean and Explicit versions. Choose the one in the playlist, save the class and reopen it. Confirm the correct version plays in a cue preview and in the class without a chooser. Reorder the playlist in Music and repeat. Also try a song saved only in the playlist. If the recording becomes unavailable, confirm that another version never replaces it without permission.
- [ ] Test saved classes from the earlier build, including locally imported music, cloud songs and downloaded songs offline. Check a saved song with a changed library ID and a song with duplicate versions. Confirm that a unique match plays and ambiguous versions prompt you to choose. Choose **Review → Use this copy**. Check the theme and cue times, then end the session from Classes and reopen it. Confirm the selected version plays. If verification fails, check **Copy details** and confirm that the saved song did not change. To switch recordings manually, use **Classes → End class → Edit → Track options → Replace track**.
