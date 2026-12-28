# Spotify backlog

**Deferred · No target release** · Research checked December 27, 2026 · US launch assumed

The current release focuses on [paid planning and personal rehearsal](apple-music-commercial.md). Live studio playback and the vendor inquiries below are deferred. Spotify was originally considered for 0.6.0. That number is no longer reserved. No Spotify sign-in, registration, vendor commitment or commercial approval is recorded. Recheck the dated policies and quotes when reopening this backlog.

## Product decisions to keep

- Sell instructor software. Instructors want original artists **and the specific recordings they picked**. A cover, clean edit, live version, remaster or alternate take cannot silently stand in for the original.
- One active provider per class. Keep existing Apple classes and cues intact. Never mix providers, transfer the account's queue, rewrite a recording or switch services during an active or paused session.
- Evaluate three separate requests. Import the user's playlist references, control private rehearsal playback, and provide music for paid in-person classes. Permission for one does not establish permission for the others.
- Preserve Songs, Playlists and Prior Classes, search within the selected source, choice of theme and cue set, repeated placements, preflight, explicit stop and recoverable interruption handling.

## 1. Resolve authorization before building

- [ ] Re-read [Business developer policy III–IV](https://developer.spotify.com/business/documentation/policy) and [Developer Terms II–IV](https://developer.spotify.com/business/documentation/terms). Remote control of the Spotify app counts as streaming. The standard terms constrain paid streaming apps, business-directed products, synchronization with visual media, integration with another service's content, and durable storage. A free connection in a paid app or a one-provider switch does not resolve those questions.
- [ ] Exclude public studio use of consumer Spotify under its [commercial use rules](https://support.spotify.com/us/article/spotify-public-commercial-use/). Require explicit permission for any proposed exception. Ask about private individual rehearsal, including timed user-authored text. Present the actual paid products, audience and Apple integration during review.
- [ ] Evaluate a standalone, user-initiated transfer of **metadata from the user's own playlists** under III.9. Check applicable business, storage and attribution rules too. Do not assume followed or editorial playlists qualify. Importing references provides no audio or performance rights.
- [ ] Get answers to the [technical appendix's questions](spotify-0.6.0.md#phase-1--confirm-the-permitted-product). Treat its private rehearsal design as conditional. No vendor or platform has been contacted on the project's behalf.

## 2. Prepare Spotify Business access

The [December 8 announcement](https://developer.spotify.com/blog/2026-12-08-updates-to-spotify-for-developers) removed the 250,000 monthly active user threshold. New developers must comply at signup. January 7, 2027 is the transition date for existing developers. Reapply for pending Extended Quota Access requests. [Personal access](https://developer.spotify.com/personal/documentation/web-api/concepts/access-tiers) is for personal noncommercial use with a Premium owner and up to five other allowlisted accounts. Business requires verification and integration review. [Partner](https://developer.spotify.com/partner) is by invitation.

- [ ] **Confirm eligibility.** Spotify's [Business FAQ](https://developer.spotify.com/business) refers to registered companies or organizations with a public product. Ask whether a TestFlight beta qualifies. The [December 22 forum update](https://community.spotify.com/forum/en/discussion/7564912/changes-to-spotify-for-developers-new-tiers-and-updated-terms) left sole traders under review. Verify whether a US sole proprietor with a business registration and EIN qualifies and which documents Spotify accepts. No LLC requirement or guarantee of acceptance was established.
- [ ] **Identify the actual owner.** Confirm jurisdiction, existing business, domain and contact. The bundle ID does not establish ownership of an entity called Electrotraide. US sole proprietorships and single-member LLCs differ in liability and registration. Check [SBA guidance](https://www.sba.gov/counseling/launch-your-business/) and local requirements. A free [IRS EIN](https://www.irs.gov/businesses/small-businesses-self-employed/get-an-employer-identification-number) identifies a taxpayer and alone does not establish Spotify eligibility.
- [ ] **Gather verification evidence privately.** Legal name, jurisdiction, registration number, matching address, authorized representative, contact email and supporting business registration, tax or address documents as requested. These are preparation suggestions. Keep documents, addresses, tax numbers, tokens and secrets out of this repository.
- [ ] **Prepare the public product page.** Show actual availability, company identity, support, privacy policy, terms, screenshots, use case, data retention, disconnect/deletion and free vs paid functionality.
- [ ] **Register only when ready.** Follow the [Dashboard application guide](https://developer.spotify.com/business/documentation/web-api/concepts/apps). Use Cycle Coach, an accurate product description, a website and bundle ID `com.electrotraide.cycle-coach`. Proposed callback `cyclecoach-spotify://callback` is unimplemented. Register the exact redirect, preserve Focus and file handling, and accept terms only with authority. Use PKCE and Keychain. Request minimum scopes, starting with playlist reads if that is the approved design. Add library and playback scopes only if required and permitted.
- [ ] **Apply for [Business review](https://developer.spotify.com/business/apply).** Identify the app, complete business verification, explain the whole business model, demonstrate the user flow and justify permissions. Monitor Web API tier in the Dashboard. The client ID stays the same. There is no promised review time. Resolve any verification mismatch before reapplying. The [developer forum](https://community.spotify.com/forum/en/categories/spotify-for-developers) can clarify process but cannot preapprove an integration.

## 3. Choose and test the architecture

| Candidate | What to verify |
| --- | --- |
| App Remote + Web API | Preferred only for authorized personal playback. The installed Spotify app owns output. Check the intended iPhone, Premium, permission, account eligibility and a real API request. Sign-in alone can succeed while requests return 403. |
| Web API alone | Useful for browsing and device checks. Network latency, rate limits and unordered commands make it a poor cue clock. |
| Playlist import or handoff | Preserve order and repetitions. Never represent a link to Spotify as synchronized playback. No implicit transfer of rights. |
| Independent rehearsal | A local timer works without a streaming account. No remote playback or position guarantee. |

- [ ] **Import proof.** Test both user-owned Spotify and Apple Music playlists with authorized metadata access. Verify recording identifier (ISRC where supplied), version, artist, rating, duration and cue bounds. Flag missing or uncertain matches, including “good 4 u” clean and explicit, without changing the original. Recheck availability at add and before use.
- [ ] **Playback proof.** Follow [iPhone test cases and code map](spotify-0.6.0.md#phase-2--prove-playback-with-a-small-beta). Require silent connect, exact A → B → A and A → A playback with different cues, resync on uncertainty, screen lock, app switches, interruptions, section loops and confirmed end. The public SDK does not identify our queue placement. Use native observations with a local clock. Never poll the Web API on each 250 ms UI tick.
- [ ] **Protect existing data.** Preserve user-created coaching when disconnecting. Remove provider data as required, including caches and recovery history. Review metadata in shared files, diagnostics, privacy disclosures and attribution. Confirm no new permissions are requested for Apple-only users.
- [ ] **Release gate.** Record applicable authorization, territory, permitted audience and expiry. Run regressions, Codemagic and TestFlight on a restricted audience before a wider rollout. Protect other testers from premature mandatory update prompts.

## 4. Commercial alternatives and cost research

Prices and form ranges below were observed during research. Obtain written terms and current quotes before budgeting.

| Lead | Evidence and open issue |
| --- | --- |
| [Tuned Global](https://solutions.tunedglobal.com/music-playlist-for-video-fitness-classes-wellness) | Ordered playback and exact [ISRC search](https://docs.tunedglobal.com/api-docs/search/search-operations/match-songs). [Psycle](https://www.tunedglobal.com/case-study/psycle-fitness-provides-music-playlisting-app-to-gym-instructors) negotiated major-label licenses for digital classes. Verify rights for independent US studios. No confirmed built-in two-provider import. [Sandbox](https://www.tunedglobal.com/streaming-services/streaming-music-api-for-apps) uses test content. |
| [MusicAPI](https://musicapi.com/docs/get-started/overview) | Candidate for user-authorized references from both services. Control matching in our app. [Published pricing](https://musicapi.com/pricing) starts at €0.60 per 1,000 source requests for the first 5 million, €500 monthly minimum with managed credentials, no minimum with own credentials. Verify permissions independently. |
| [Soundtrack](https://www.soundtrack.io/legal/general-terms-and-conditions/) and [Custom Channels](https://www.custom-channels.com/blog/instructor-led-fitness-classes-music-licensing/) | Standard Soundtrack terms exclude synchronized instructed classes. Custom Channels controls song order and may match clean versions. Neither satisfies our requirement as offered. |
| [FitRadio](https://p.fitradio.com/) and [Feed Originals](https://www.feed.fm/originals-faq) | Mix-based partner API with play reporting, or a commissioned catalog with custom app licensing. Neither demonstrates exact mainstream originals in arbitrary order. |
| Instructor-supplied files | Consider original, lawfully supplied recordings only with appropriate use rights. Never extract streams or distribute audio in a class file. |

Tuned Global's [inquiry form](https://www.tunedglobal.com/contact) uses technology-only monthly budget bands below $2,500, $2,500–5,000, $5,000–10,000, $10,000–15,000 and above $15,000. These are qualification questions. [Actual offers are private](https://aws.amazon.com/marketplace/pp/prodview-mlmqzbr7ostt6). At a hypothetical $14.99 monthly price, $2,500 in fixed technology costs alone would take 167 monthly subscribers before taxes, store fees, licensing, transfer or support.

**Deferred studio playback research** · The [BMI fitness guidance](https://www.bmi.com/licensing/fitness-club) discusses venue licensing. [Mood Media's licensing FAQ](https://support.moodmedia.com/licensing/licensing-faqs/) excludes instructor-led exercise from its standard background music offering. If studio playback returns to scope, verify coverage for the exact recordings, territories, on-demand control, timed instructions, repetitions and venue responsibilities.

**Unsent request for a commercial provider**

> Cycle Coach is an iPhone class planner for independent cycling instructors. Can you provide original label recordings, in a user-selected order, for paid in-person classes in US studios? We need pause, per-track seek, section repeats, timed text cues, offline options and precise playlist matching from Spotify and Apple Music. Please distinguish what you supply from agreements we or venues must obtain. Quote setup, minimums, per-use royalties, reporting, transfer costs and total annual commitments at 100, 500 and 1,000 paying instructors. Can we test our actual recordings in a sandbox? What happens if a recording leaves the catalog?

## 5. Competitive evidence

- [Struct Club](https://apps.apple.com/us/app/struct-club-fitness-workouts/id1355517668) advertises Spotify Premium and Apple Music, timed cues, BPM, reuse, sharing, Spotify-to-Apple class conversion, simulated playback and team libraries. Its [pricing](https://www.structclub.com/pricing) offers two free classes, then unlimited plans, templates, sharing and storage. The US App Store listed $14.99 monthly or $129.99 annually. A [separate membership page](https://www.structclub.com/instructor-membership) differed on monthly price.
- [Instructor walkthrough](https://www.tealconroy.com/blog/build-your-first-class-on-struct-club-using-bpm) shows selection from an existing playlist, song markings and synced prompts. Release notes suggest reliance on Spotify app behavior. The SDK and private agreements are unconfirmed. [Terms §§1.1 and 2.3](https://www.structclub.com/tos) distinguish the app license and third-party accounts. [Apple Entrepreneur Camp](https://www.apple.com/newsroom/2019/10/first-year-of-apple-entrepreneur-camp-offers-invaluable-experiences-to-100-innovators/) and [Stages Cycling](https://stagescycling.com/en_us/content/stages-studio-integration-struct-club-for-seamless-group-classes) establish relationships, not rights for Cycle Coach.
- [MyFitnessDJ](https://apps.apple.com/us/app/myfitnessdj/id375582324) uses Apple playlists with timed cues. [On the Beat](https://apps.apple.com/us/app/on-the-beat-ride-builder/id6775976351) describes Apple rehearsal and Spotify handoff. [iClass Builder](https://apps.apple.com/us/app/iclass-builder-player/id1199667339) lists multiple music sources. [Feelment](https://www.feelment.com/en/services/music/fitness-instruction) advertises ordered Spotify imports and offline use in Finland at €59/month, with additional licensing. Use these as examples of product workflows only.
