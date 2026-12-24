# Class files and music playback

## Using a .cyclecoach file

In **Classes**, open the menu beside a class and choose **Share class**. Send the file through the iPhone share sheet, or save it to Files. Use **Settings → Library & data → Back up or restore → Save library to Files** to export every class. Choose iCloud Drive for a copy outside the phone. The date shown records a successful export to Files. It cannot confirm that a storage provider has finished uploading.

Open the file on an iPhone with Cycle Coach installed. If the sending app previews the attachment, choose Cycle Coach from the share sheet or open the file from inside **Back up or restore**. Expand a class to inspect each section, select the classes you want and tap **Match my songs** to search the connected library. Import adds independent copies. Cancel leaves the library unchanged.

Files contain the class name, song titles, artists, albums, durations, order, section shuffle settings, themes, cues and teaching notes. Only share them with people who should see those notes. A file never supplies audio, sign-in tokens, artwork URLs or playable provider IDs. The format also accepts earlier version 2 text backups. A match requires one recording in the selected library with matching title and artist, matching album if provided, duration within one second and room for every cue. A missing or ambiguous song can be replaced in **Edit → track menu → Replace track**. Rehearse the timing with the new recording.

### Recovery and playback

- An open class owns the session until **End class**, including pauses, silent rehearsals and visits to Settings. Class edits are saved normally. File sharing, export, import and recovery writes wait outside that session. An incoming file waits in memory and opens for review after the session ends. If iOS terminates the app, reopen the file.
- Recently deleted classes and previous versions share a local limit of 40 snapshots or 2 MB. The recovery screen excludes items older than 30 days. Recovery of live cue edits keeps the version from before the first live edit and writes it once the session ends. Force-quitting before then can lose that recovery copy.
- **Delete all class data** also erases local recovery history. Exports already saved to Files are independent. Recovery on the same device cannot protect against a lost phone. Automatic cloud backup and device sync are outside this release.
- The iPhone file size limit is 8 MB. If a whole library is too large, share individual classes. Classes and local history use app storage. Apple handles Files and the [custom document type](https://developer.apple.com/documentation/uniformtypeidentifiers/defining-file-and-data-types-for-your-app) without a dedicated iCloud container.

## Keeping class audio running

**Recommendation for a separate TestFlight trial** — use [MusicKit ApplicationMusicPlayer](https://developer.apple.com/documentation/musickit/applicationmusicplayer) for supported Apple Music songs. Its queue is separate from the Music app. Apple documents background audio support and demonstrates queue control in [Integrate MusicKit into your app](https://developer.apple.com/videos/play/wwdc2026/254/). The iOS target already declares background audio.

The current native bridge still plays local, unprotected media with AVPlayer and queues other library songs individually with MediaPlayer. The optional system player uses the user's Music queue. Dart checks the clock every 250 ms, so the next song can be delayed when iOS suspends the app. Enabling background audio alone cannot guarantee correct transitions.

1. For the trial, check **Apple Developer → Identifiers → com.electrotraide.cycle-coach → App Services → MusicKit**. Apple describes [automatic token generation](https://developer.apple.com/documentation/musickit/using-automatic-token-generation-for-apple-music-api). Keep the existing picker, local playback path and existing class files usable. Validate library authorization, subscription status, cloud songs, imported tracks and offline availability separately.
2. Resolve library items to their actual MusicKit equivalents. Keep per-occurrence IDs so repeated songs can have different cues. A MediaPlayer persistent ID is device-specific and must never be treated as an Apple Music catalog ID.
3. Give iOS the ordered run of songs up to the next manual stop. Honor shuffle order, loops, start-workout and start-post preferences. Use native queue state for current entry and time. On returning to the app, rejoin the correct cue without replaying missed transitions. Test a local-to-streamed boundary specifically. Keep the existing local fade where supported and avoid any change to system speaker volume.
4. Test with another app open, with the screen locked and for several song transitions. Check manual boundaries, repeat songs, loss of connectivity, headphone removal, Bluetooth route changes, accepted calls and returning to the correct cue. Keep a working fallback until device results are reliable.

### Reducing interruptions

Set up **Settings → Focus → + → Custom** on the iPhone. Create a Class Focus. Leave the people and app allow lists empty, restrict calls to allowed people, and turn off repeated calls, time-sensitive notifications and intelligent breakthrough if available. Review emergency exceptions, timers and alarms before teaching. Select the Focus in Control Center for the whole class, so switching apps does not end it. See [Apple's Focus controls](https://support.apple.com/guide/iphone/allow-or-silence-notifications-for-a-focus-iph21d43af5b/ios).

The app requests [fewer system audio interruptions](https://developer.apple.com/documentation/avfaudio/avaudiosession/setprefersnointerruptionsfromsystemalerts(_:)) during local AVPlayer class playback and restores the previous preference when paused or stopped. Banner-style incoming calls can be less disruptive. The preference cannot silence the device, suppress haptics or prevent an accepted call, a full-screen call, an alarm or another app taking audio focus. Rehearse on the actual studio speaker. A dedicated device without calls and messaging reduces risk further.

## One music service at a time

The selected provider must own all playable IDs. Shared plans are independent of the service. An instructor who switches services would end the current session, choose the new service in Settings and confirm any song matches. The app must never start playback through a different provider automatically.

**Spotify approval needed.** The [developer policy, section III](https://developer.spotify.com/policy) covers products that integrate another service's content, synchronization with visual media and products targeted at businesses. The [public-use guidance](https://support.spotify.com/us/article/spotify-public-commercial-use/) specifically mentions studios. A single-service selection does not by itself resolve those restrictions. [Business developer access](https://developer.spotify.com/business) is an access review and does not itself grant public playback rights.

Ask Spotify to confirm in writing whether Cycle Coach can offer an optional Spotify-only connection inside a product that also offers Apple Music, search and display library metadata, use timed instructor cues, and support instructors in group classes. Describe the distinction between personal rehearsals and studio use, how class files exclude audio and playback IDs, and any commercial distribution plans. Confirm what rights the venue and instructor need before using any subscription for group instruction. [Apple's consumer terms](https://www.apple.com/legal/internet-services/itunes/us/terms.html) also generally limit use to personal, noncommercial purposes.

If approved, the [iOS App Remote SDK](https://developer.spotify.com/documentation/ios) controls the Spotify app. Spotify [recommends disconnecting the remote while inactive](https://developer.spotify.com/documentation/ios/concepts/application-lifecycle). Test provider-side queue ownership, background transitions and resynchronization before promising uninterrupted classes. No Spotify SDK, credentials or live sign-in are included in this release.

## iPhone acceptance checks

Use [studio-check.cyclecoach](studio-check.cyclecoach) to try importing without library authorization. Expect **Studio sound check**, 1 minute 30 seconds, four silent tracks and six cues. Tap **Start Class** when ready to leave the opening section if pre-workout is set to loop.

- [ ] Send a themed class to another iPhone. Open it with Cycle Coach closed and again with it open. Cancel once and confirm nothing was added.
- [ ] Match against the recipient's library, including a different recording, duplicate candidates and a missing song. Import selected classes only. Check themes, shuffle, section order, cue times and originals.
- [ ] Cancel an export, then save to Files and open the backup. Verify the date changes only on success. Confirm a damaged file leaves existing classes untouched.
- [ ] Start a class, switch apps and open a shared file. Check there is no import sheet or backup during play or pause. Edit a cue. End the class and confirm the import appears and the earlier version is recoverable.
- [ ] Delete a test copy and restore it from Recently deleted. Confirm that an ordinary edit creates a prior version. Check that restoring always creates a separate copy.
- [ ] Rehearse with Class Focus and the studio audio route. Try an incoming banner call using a local song, then an Apple Music song. Check behavior after taking a call and after returning from another app.
