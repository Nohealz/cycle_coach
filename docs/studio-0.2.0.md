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

**3s fade** means Cycle Coach has per-player gain control. Local, unprotected tracks that iOS exposes to [AVPlayer](https://developer.apple.com/documentation/avfoundation/avplayer/volume) use this path. Short fades stop at the track boundary. Silent rehearsal simulates the transition. **Direct** means the next section starts loading immediately. This applies to Apple Music streams, protected downloads and other tracks handled by [MediaPlayer](https://developer.apple.com/documentation/mediaplayer/mpmusicplayercontroller/volume). Cycle Coach never changes speaker or device volume. Cloud loading can introduce a gap.

Keep Cycle Coach visible for a full class. The default [application queue](https://developer.apple.com/documentation/mediaplayer/mpmusicplayercontroller/applicationqueueplayer) can stop when the screen locks. Compatible local tracks can continue. For protected or streamed tracks, **Use Music app for locked playback** opts into the [system player](https://developer.apple.com/documentation/mediaplayer/mpmusicplayercontroller/systemmusicplayer) on the next load. This replaces the Music app queue. Check that repeat is off in Music. iOS can suspend the class clock and delay automatic advancement. Check the current song and tap Play if needed after returning. Turning **Continue in background** off requests a pause when leaving the app.

## On the iPhone

- [ ] Install the update over the earlier beta. Confirm saved classes, cues and authorized music are intact. Export a backup before testing data management.
- [ ] Confirm a name with OK. Add songs with both pickers. Verify the keyboard stays closed and tapping the title still edits it.
- [ ] Play pre-workout. Open Workout and expand a later song. Check sound, live clock and cues across a track change. Wait 30 seconds or tap Back to Live. Repeat with touch lock on.
- [ ] Start Class while previewing the second workout song. Verify that the first workout song starts, the workout clock starts at zero and the accent turns lime. Check the transition label on a stream and on an eligible local song, if available. Confirm speaker volume stays unchanged.
- [ ] Check the 10- and 5-second warnings, cue movement, blank state, next song and next section. Try Reduce Motion, dim mode, larger type and rotation. Verify that a new cue and an edited future cue survive reopening.
- [ ] Open Home and Settings during playback. Rejoin from the mini player. Try both automatic section switches and global advance off. Start cooldown early. End class and confirm the screen can sleep.
- [ ] Test the phone speaker and the intended studio route. Lock and unlock mid-song with background playback off, then on. Try the optional Music app queue only if willing to replace it. Test an interruption and a track boundary while locked.
- [ ] Disconnect after ending the session. Open a saved class in silent rehearsal. Reconnect, check the class and verify the same songs are available. Try restoring a backup as a separate copy.
- [ ] Record model, iOS, audio route, track type and any timing differences before relying on this build in class.
