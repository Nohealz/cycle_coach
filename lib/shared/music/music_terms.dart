/// Only change the revision for material updates, independently of releases.
const musicTermsRevision = 1;
const appleTermsUrl = 'https://www.apple.com/legal/internet-services/itunes/';
const privacyPolicyUrl = String.fromEnvironment('PRIVACY_POLICY_URL');

const musicSummary = [
  'I’m authorized to connect this music account.',
  'I’ll use Apple Music for personal, noncommercial rehearsal and follow Apple’s terms.',
  'I won’t use this connection to play music for group classes, public events or broadcasts.',
  'Buying Cycle Coach planning tools gives me no additional music rights.',
];

typedef NoticeSection = (String, String);

const musicTerms = <NoticeSection>[
  (
    'Planning and playback',
    "You may use Cycle Coach to plan classes, including classes you teach professionally. Connecting Apple Music is optional. You can plan and rehearse silently without accepting these music terms.\n\nCycle Coach does not charge for connecting Apple Music, playing songs or following your cues during playback. Any purchase of planning tools covers those tools only. It does not include an Apple Music subscription or grant rights to music.",
  ),
  (
    'Your music account',
    "You confirm you’re authorized to use the account and allow Cycle Coach to access its music library. You agree to follow the Apple Media Services Terms that apply to your account. Apple controls access to its service. Some songs require an active subscription and may become unavailable.",
  ),
  (
    'Personal rehearsal',
    "Use the Apple Music connection only for personal, noncommercial rehearsal. Do not use it to provide music for group classes, businesses, public events, livestreams or recordings. A venue’s music license does not change your agreement with Apple.\n\nDo not use Cycle Coach to capture, extract, alter or distribute Apple Music audio. This agreement gives you no additional rights in any song or recording.",
  ),
  (
    'How synchronized cues work',
    "With your permission, Cycle Coach reads your songs and playlists and saves details about your selections on this device. When you start playback, Cycle Coach uses the song’s current position to display coaching notes and countdowns. You can mark a cue at the current second or tap a cue in the editor to move playback to that point. These actions leave the recording unchanged.",
  ),
  (
    'Your plans and shared files',
    "You keep the rights you have in your original plans, themes and notes. You allow Cycle Coach to store and display them and to export them when you choose. Share only material you have the right to share.\n\nA shared class file can include your notes, cue times, song titles, artists, albums, ratings, durations and order. It contains no music audio, sign-in credentials or playable library IDs. Recipients need their own access to the recordings.",
  ),
  (
    'Disconnecting',
    "Choose Settings → Music & connections → Disconnect to stop using the connection. To revoke iPhone access, choose Open music permissions. Disconnecting leaves your saved plans, cues and song details on the device. See the Privacy Policy for storage and deletion options.",
  ),
];

const privacySections = <NoticeSection>[
  (
    'Your classes',
    "The app saves your class names, tracks, sections, teaching notes, themes, cue times and settings on this device. It uses this information to reopen a class, display coaching instructions and reuse your previous routines. Cycle Coach does not run a class-sync service. Your device backup settings and any files you choose to save separately can affect where copies are kept.",
  ),
  (
    'Your music',
    "If you allow Media & Apple Music access, Cycle Coach reads songs and playlists so you can search, choose a recording, check availability and play it. The app can save information such as title, artist, album, rating, duration, song identifier and source playlist identifier with a class. These details help match your recording when you return. Apple's services handle music authorization and playback and may receive requests for artwork and music.\n\nChoose Settings → Music & connections → Disconnect to turn off the in-app connection. To withdraw iPhone permission, use Open music permissions in that section and change access in iOS. Disconnecting does not erase classes or their saved song details.",
  ),
  (
    'Your agreement',
    "Cycle Coach stores the accepted music terms version and time on this device. Disconnect keeps this record. Withdraw agreement clears it and disconnects. Neither changes iPhone permission. Agreement records stay out of class files and diagnostics.",
  ),
  (
    'Sharing, backups and recovery',
    "When you export or share a class, the file can contain teaching notes, cue text and times, class names, themes, song order and song details. It excludes music audio, artwork links, sign-in credentials and playable song identifiers. Review your notes before sharing. The people, apps and storage providers you choose can keep copies. Opening an incoming file lets you review it before saving a class.\n\nThe recovery screen shows recent changes and deletions from the last 30 days. Space is limited to 40 snapshots or 2 MB, so some versions can disappear earlier. Older information can remain in local storage until the history is rewritten or cleared. Earlier app versions may have left additional local copies for recovery.\n\nTo erase your local class library, end any active class and choose Settings → Library & data → Delete all class data. This also clears local recovery history and older class storage. It leaves your Music library alone. Use Reset preferences for app preferences. Delete files you exported separately through the destination where you stored them.",
  ),
  (
    'Other connections and choices',
    "On a fresh launch or when you manually check for updates, TestFlight builds request a version file from GitHub. App Store builds check with Apple using the app's identifier and the App Store country. Those requests do not include your class plans or music library. The service receiving a request can see network information such as your IP address.\n\nIf you use the optional Cycle Coach Focus shortcut, the app sends a duration in minutes to Shortcuts. You control the actions in that shortcut.\n\nIf you copy troubleshooting details, the app places a report on your clipboard. It can contain an issue code, timing, content ratings and availability information. Check it before sending it to anyone.",
  ),
];
