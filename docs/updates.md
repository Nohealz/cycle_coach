# Required iPhone updates

Release builds check at launch and when the app returns from the background. **Settings → About Cycle Coach → Check for updates** shows the result and retries immediately. A newer compatible version opens a blocking screen with **Open TestFlight** or **Open App Store** and **Check again**. The user completes installation in Apple's app.

An active or paused class, an open class editor and a transfer can finish first. The app checks while they are open and applies a pending requirement when they close. There is no in-app postponement button on the iPhone.

## Troubleshoot an iPhone check

Open **Settings → About Cycle Coach → Check for updates**. A successful check names the store and the latest listed release, even when the installed version is current. After an error, tap the row to retry and note the exact message. On iOS 17.4 and later the app asks [AppDistributor.current](https://developer.apple.com/documentation/marketplacekit/appdistributor/current) for the installation source. Older devices and failed distributor requests use a verified StoreKit app transaction. An unknown source never defaults to TestFlight.

- For an installation or storefront error, the app could not select the right store. Record the installed version, iOS version and message.
- For a TestFlight network or HTTP error, check the [feed](https://raw.githubusercontent.com/Nohealz/cycle_coach/ios-updates/updates/ios.json) in Safari on the same phone. For an expiry error, check the device clock and the feed's `validUntil`.
- If the feed lists the wrong build, check the internal group's availability and the latest sync run. A successful Safari request alone does not verify the app's installation source.

## One-time setup for the internal TestFlight group

1. Use the existing Cycle Coach App Store Connect record, app ID `6755092147` and bundle `com.electrotraide.cycle-coach`. The supported audience is the internal group **CB CycleCoach Beta**. All devices running a TestFlight build receive the same release metadata. Keep everyone using these builds in that audience. Before adding another group or external testers, ensure the release is installable by everyone or implement separate audience checks.
2. Configure an [App Store Connect API key](https://developer.apple.com/documentation/appstoreconnectapi/creating-api-keys-for-app-store-connect-api) with the least access needed to read Cycle Coach beta groups, builds and build details. Prefer an individual key for a user limited to this app. Keep signing keys, MusicKit keys and App Store Connect keys separate.
3. In [GitHub Actions secrets](https://github.com/Nohealz/cycle_coach/settings/secrets/actions), save `ASC_KEY_ID` and `ASC_PRIVATE_KEY` (the entire multiline .p8 content). For a team key also set `ASC_ISSUER_ID`. For an individual key leave the issuer secret unset. Never place a private key in the repo, the app or a chat. To change the group name, set the Actions **variable** `CYCLE_COACH_BETA_GROUP`.
4. Allow GitHub Actions to write the dedicated `ios-updates` branch. Keep Codemagic triggers limited to the desired app source branches. This generated branch contains a single public JSON file. Configure no publishing triggers for it.
5. After the first push to `main`, check [Sync TestFlight availability](https://github.com/Nohealz/cycle_coach/actions/workflows/testflight-updates.yml) and inspect the [generated feed](https://raw.githubusercontent.com/Nohealz/cycle_coach/ios-updates/updates/ios.json). Confirm that `latest` and `build` match a build installable by that group. A null `testflight` means no eligible build was found. Check for a group name mismatch, missing key permissions, or Apple processing if something is unexpected.
6. Distribute an iOS build containing this checker using [the beta checklist](testflight.md). Install it once via TestFlight. Older binaries still read the [legacy notice](../updates/ios.json) on `main`. Keep that file available for them. This build needs no manual release announcements.

## How it stays current

- **TestFlight.** Every push to `main` starts the [workflow](../.github/workflows/testflight-updates.yml). It publishes the current eligible beta immediately and checks again every three minutes for up to 30 minutes while the pushed version is pending. A newer push takes over. Start Codemagic as usual. The workflow does not start a build or require a manual run.
- **Later uploads and rebuilds.** Scheduled checks cover delayed uploads, new builds with the same version, and withdrawals. They are requested every 15 minutes and can run late. **Run workflow** on `main` remains available for troubleshooting.
- **Release selection.** The [script](../tool/testflight_feed.mjs) reads Apple's [beta groups](https://developer.apple.com/documentation/appstoreconnectapi/get-v1-betagroups) and [builds](https://developer.apple.com/documentation/appstoreconnectapi/get-v1-builds) using a short-lived server-side token. It selects the highest numeric iOS version and build assigned to the internal group with valid processing, active internal testing and an unexpired beta. A commit or a pending upload cannot trigger a required update.
- **App Store.** Public installations use Apple's [software lookup](https://developer.apple.com/library/archive/documentation/AudioVideo/Conceptual/iTuneSearchAPI/LookupExamples.html) for the account storefront. The app checks the app ID, bundle, public version and minimum iOS. Public versions compare numerically and ignore build numbers.
- **Availability.** The check allows five seconds. Without a confirmed requirement a failed check leaves the app usable. A recent requirement is cached for that installation, storefront and OS for at most 24 hours, bounded by beta expiry. A successful withdrawal clears it. If the update is unavailable, retry from the update screen. The destination always comes from the app.
- **Refresh.** The workflow writes only on changes or twice-daily freshness renewals. The schedule and GitHub caching can delay results. [GitHub can disable scheduled jobs after 60 days of inactivity in public repositories](https://docs.github.com/en/actions/reference/workflows-and-actions/events-that-trigger-workflows#schedule). Check the Actions tab and rerun the workflow if the feed is stale. After an access failure the previous feed expires on its own.

## Verification

- Run `flutter test --no-pub test/launch_update_test.dart` and `node --test test/testflight_feed.test.mjs`. The tests use mock store responses and need no Apple credentials.
- The [silent preview](http://127.0.0.1:8743/?update=required) shows the required screen with an exit button reserved for previews.
- On iPhone, try a cold launch, background return, return from TestFlight without installing, and a newer build of the same version. Check that the latest installed build opens normally. Test offline, during a paused class, while editing an unsaved class and while opening a shared file.
