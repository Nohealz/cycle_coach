# Cycle Coach 0.3.0 (6) · Live timeline

The local restore point for 0.2.0 (5) is Git commit `f1f6ad7`. The library still uses the version 2 backup format. Each track placement can have its own optional theme. Older saves that lack a theme open with their title and artist.

## Approved checklist

- [x] **1 · Cue warning** — Keep the ten-second highlight. In the final five seconds, deepen the pulse and illuminate the border. Respect Reduce Motion and the instructor's warning settings.
- [x] **2 · Song previews** — Open one song at a time and tap it again to collapse it. Allow confirmed playback of previous and upcoming songs, including the first track of the next section.
- [x] **3 · Back to Live** — Replace inactivity timing with a single return as the next cue or song end reaches ten seconds. A deliberate second preview stays open through that same warning. A previous choice to disable automatic return is preserved.
- [x] **4 · Song themes** — Add and clear independent themes in the class builder and before playback. Retain the artist and song title. Preserve themes across duplication, cue edits, song replacements, relaunch and backup.
- [x] **5 · Compact player** — Keep section buttons and clocks above NOW. Move song details below the cue cards. Place Back to Live above the progress bar.
- [x] **6 · Timeline** — Move completed cues out of the live list and promote the next song. Show the remaining queue with section dividers. Keep songs without upcoming cues collapsed.
- [x] **7 · Teaching tools** — Animate the live indicator, show duration and cue counts, protect the current scroll position, display playback status in editors and keep track rows independent of timer updates.
- [x] **8 · Local verification** — Exercise mock playback, editable previews, long queues, phone layouts, storage and the silent rehearsal preview. Native verification is still required.

## On the iPhone

- [ ] Back up your existing classes. Install the update over the earlier beta and confirm titles, artist names and cue times are intact.
- [ ] Repeat one song in a class, give each use a different theme, save and reopen. Clear one theme. Confirm the two placements remain independent.
- [ ] Tap **Classes → Play**. Verify a quiet song check, a paused player and a greyed-out **Start Workout**. Press **Play** in the player. Open Workout and expand a second song. The first should fold closed while the second opens. Tap the open song again and check that both are closed. Confirm the playing song continues. Check the first workout song's **Play this track** button, cancel once, then confirm.
- [ ] Open a song after a long cue list. Its heading should stay visible as the cues fold away. Return to live, collapse the live song, and check that Next and any active cue stay visible. Repeat with Reduce motion enabled.
- [ ] Use **Start Workout** to leave pre-workout. Check that the button disappears and the timeline gets more space. In a class without pre-workout, verify **Classes → Play** opens paused at the first workout song. Press **Play**, pause, leave and rejoin to confirm the ride stays paused.
- [ ] Before pressing Play, seek and mark a cue. Type a different time and slide to another second. Check that both controls agree and that the player position stays unchanged. Save and reopen the cue.
- [ ] Choose a song with a delayed first cue. Check that **NOW** takes no space before the cue, slides in at its start, and disappears when you seek back.
- [ ] Compare the section clocks before and after a pause, seek, preview, and section change. In pre-workout, check that the estimated finish excludes both pre-workout and cooldown. Wait before starting cooldown and confirm **Workout ended** stays fixed. Replay a workout song to restore the estimate.
- [ ] Browse for longer than 30 seconds with no nearby cue. Watch for one return at ten seconds, then reopen the preview during that same warning. Try the last ten seconds of a song without a remaining cue.
- [ ] At a studio viewing distance check the five-second pulse, border and cue movement. Repeat with Reduce Motion on. Check both phone orientations.
- [ ] Start playing and check that editing controls disappear in the live timeline and all section previews. Pause, rejoin and verify they stay hidden. Confirm the last cue closes its row. Tap a cue-free track’s play icon, cancel once, then confirm. End the session and reopen it to check that editing is available again.
- [ ] Check that Back to Live closes expanded previews and restores the current position. Turn off automatic return, repeat a warning and verify that manual return still works.
- [ ] Rehearse the class with both iPhone pickers and your studio output. Test locking, interruption recovery and the mini player. Follow the [MusicKit and Focus checks](class-files-and-music.md#iphone-acceptance-checks) before relying on background playback.
