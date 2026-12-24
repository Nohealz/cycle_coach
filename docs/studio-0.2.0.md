# Studio player · 0.2.0 (5)

## Implemented

- [x] **1 · Class name** — Confirm with OK or Done. The field stays unfocused after adding music until tapped again.
- [x] **2 · Live browsing** — Read ahead by section and song while the original session runs. Back to Live returns to the current track and cue, even after a song change.
- [x] **3 · Coaching cues** — Blank current cue when empty, ten-second highlight, slow pulse in the last five seconds and animated cue changes. Track, section, repeat and finish indicators use distinct labels and icons.
- [x] **4 · Dark room** — Blue pre-workout, lime workout and lavender cooldown. Optional dimming, contrast, motion and text controls.
- [x] **5 · Transitions** — Start Class, Start Cooldown, optional pre-workout repeat, per-section automatic starts and a global track advance switch. Manual starts use a three-second fade on supported tracks. See the limits below.
- [x] **6 · Settings** — Music access, artwork, music check, default demo source, playback, shuffle defaults for new classes, screen wake, display, orientation, cue timing, data management, backup, troubleshooting and version. Resetting preferences preserves classes and disconnection.
- [x] **7 · Teaching tools** — Separate workout clock, planned time remaining, estimated finish, touch lock, live cue editing, configurable automatic return, silent rehearsal, mini player and background options.
- [x] **8 · Local verification** — Exercise player state and the channel contract with fakes, test responsive layouts and rehearse the silent Windows preview. The physical checks below are pending.

## Playback limits

The iOS 16+ MusicKit cutover supersedes the original audio instructions for this release. Manual starts switch directly. See the [current playback and Focus guide](class-files-and-music.md#iphone-playback).

Use **Continue in background** to allow MusicKit to follow a preloaded queue through automatic boundaries. Turn it off to request a pause when leaving the app.

## On the iPhone

- [ ] Install the update over the earlier beta. Confirm saved classes, cues and authorized music are intact. Export a backup before testing data management.
- [ ] Confirm a name with OK. Add songs with both pickers. Verify the keyboard stays closed and tapping the title still edits it.
- [ ] Play pre-workout. Open Workout and expand a later song. Check sound, live clock and cues across a track change. Wait 30 seconds or tap Back to Live. Repeat with touch lock on.
- [ ] Start Class while previewing the second workout song. Verify that the first workout song starts, the workout clock starts at zero and the accent turns lime. Check the transition label on a stream and on an eligible local song, if available. Confirm speaker volume stays unchanged.
- [ ] Check the 10- and 5-second warnings, cue movement, blank state, next song and next section. Try Reduce Motion, dim mode, larger type and rotation. Verify that a new cue and an edited future cue survive reopening.
- [ ] Open Home and Settings during playback. Rejoin from the mini player. Try both automatic section switches and global advance off. Start cooldown early. End class and confirm the screen can sleep.
- [ ] Test the phone speaker and intended audio route. Lock and unlock mid-song with background playback off, then on. Test an interruption and a song boundary while locked.
- [ ] Disconnect after ending the session. Open a saved class in silent rehearsal. Reconnect, check the class and verify the same songs are available. Try restoring a backup as a separate copy.
- [ ] Record model, iOS, audio route, track type and any timing differences before relying on this build in class.
