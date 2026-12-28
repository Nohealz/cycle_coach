# Cycle Coach for iPhone · Privacy notice draft

**Internal review copy** · Prepared from the 0.5.1 source for the [Apple Music release review](apple-music-commercial.md). This document is not published as a privacy policy. Before release, complete the checks below and replace the bracketed fields with verified information.

## Proposed notice

**Effective [date]** · [Legal operator] · [Privacy contact]

Cycle Coach helps you build and rehearse indoor cycling classes on your iPhone. You can try a silent class without connecting your music library. You do not need a Cycle Coach account for these features.

### Your classes

The app saves your class names, tracks, sections, teaching notes, themes, cue times and settings on this device. It uses this information to reopen a class, display coaching instructions and reuse your previous routines. Cycle Coach does not run a class-sync service. Your device backup settings and any files you choose to save separately can affect where copies are kept.

### Your music

If you allow Media & Apple Music access, Cycle Coach reads songs and playlists so you can search, choose a recording, check availability and play it. The app can save information such as title, artist, album, rating, duration, song identifier and source playlist identifier with a class. These details help match your recording when you return. Apple's services handle music authorization and playback and may receive requests for artwork and music.

Choose **Settings → Music & connections → Disconnect** to turn off the in-app connection. To withdraw iPhone permission, use **Open music permissions** in that section and change access in iOS. Disconnecting does not erase classes or their saved song details.

### Your agreement

Cycle Coach stores the accepted music terms version and time on this device. Disconnect keeps this record. Withdraw agreement clears it and disconnects. Neither changes iPhone permission. Agreement records stay out of class files and diagnostics.

### Sharing, backups and recovery

When you export or share a class, the file can contain teaching notes, cue text and times, class names, themes, song order and song details. It excludes music audio, artwork links, sign-in credentials and playable song identifiers. Review your notes before sharing. The people, apps and storage providers you choose can keep copies. Opening an incoming file lets you review it before saving a class.

The recovery screen shows recent changes and deletions from the last 30 days. Space is limited to 40 snapshots or 2 MB, so some versions can disappear earlier. Older information can remain in local storage until the history is rewritten or cleared. Earlier app versions may have left additional local copies for recovery.

To erase your local class library, end any active class and choose **Settings → Library & data → Delete all class data**. This also clears local recovery history and older class storage. It leaves your Music library alone. Use **Reset preferences** for app preferences. Delete files you exported separately through the destination where you stored them.

### Other connections and choices

- On a fresh launch or when you manually check for updates, TestFlight builds request a version file from GitHub. App Store builds check with Apple using the app's identifier and the App Store country. Those requests do not include your class plans or music library. The service receiving a request can see network information such as your IP address.
- If you use the optional Cycle Coach Focus shortcut, the app sends a duration in minutes to Shortcuts. You control the actions in that shortcut.
- If you copy troubleshooting details, the app places a report on your clipboard. It can contain an issue code, timing, content ratings and availability information. Check it before sending it to anyone.

For questions about your data or requests for help, contact [privacy contact]. [Describe the verified handling and retention of support requests, diagnostics and any additional third-party data, including how to request deletion.]

## Publisher checklist

- [ ] Supply the operator, effective date, monitored contact, covered regions, support practices and any other required disclosures. Review separately before adding billing, analytics, team accounts or additional music providers. The browser preview and optional web token service need their own review.
- [ ] Verify network requests, privacy manifests, dependency behavior, crash reporting, artwork caches, imported files, clipboard actions and device backups on a release iPhone. Check cancellation, failure and repeated launches. Test that denied or revoked permission is respected and document what actually persists after disconnect or erasure.
- [ ] Confirm the relevant data practices of Apple, GitHub and any service provider, including retention and protection of information. Check the actual distribution channel. Remove statements about unused channels if appropriate.
- [ ] Use Apple's [App Privacy details](https://developer.apple.com/app-store/app-privacy-details/) to evaluate off-device data and partner collection. Do not infer a “Data Not Collected” label solely from the use of local class storage.
- [ ] Review the final notice for the launch territories. Publish only the completed user notice at a stable public URL. Use the same HTTPS URL in App Store Connect and the release build (`--dart-define=PRIVACY_POLICY_URL=https://…`). The in-app notice remains available offline. Verify the link in Settings without sign-in and check [App Review 5.1.1](https://developer.apple.com/app-store/review/guidelines/). Keep this checklist internal.
