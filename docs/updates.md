# iPhone update notices

An iPhone release build checks [the public notice file](../updates/ios.json) once at startup. Only a fresh launch starts another check. Returning from another app, visiting Settings or opening a class uses the existing result. The entire check has a 2.5 second deadline. Offline launches, unreadable data, incompatible iOS versions and unknown store environments all let the user continue. An instructor already running a class will never see a new prompt.

## Announce a release

1. Confirm the update is installable by the audience first. For TestFlight, check the version, build number and expiration in TestFlight. All beta users see the same notice, so wait until all intended groups can install the build. A successful Codemagic upload alone is insufficient.
2. In [updates/ios.json](../updates/ios.json), replace the appropriate `null` with the release details. Keep the other channel unchanged. The example below uses fictional numbers and a sample expiry. Use the actual version and Codemagic build from TestFlight, even if the repository has advanced since.
3. Publish that file on `main`. The next fresh launch reads the new notice once the GitHub cache refreshes. To withdraw a notice, change its channel back to `null`. This data change doesn't require a new iPhone build. The first app build that contains the checker needs to be installed normally.

```json
{
  "schema": 1,
  "bundle": "com.electrotraide.cycle-coach",
  "testflight": {
    "latest": "0.5.0",
    "build": 42,
    "prompt": "recommended",
    "minOS": "16.0",
    "expiresAt": "2027-02-01T00:00:00Z",
    "notes": "Fold a section to see the rest of your ride."
  },
  "appStore": null
}
```

- **Recommended** is the default. The user can open TestFlight or the App Store, or choose **Remind me next launch**.
- **Optional** uses `"prompt": "optional"` for a Home banner. Tap the banner to read the notes. It stays hidden while a session is open.
- **Required** applies only below an explicit `"minimum"`. For example, add `"minimum": "0.4.5"` to require updates below 0.4.5 while leaving 0.4.5 and newer on the normal prompt. Set the minimum equal to the latest version to require all older versions to update. For rebuilds of that minimum beta version, set `"minimumBuild"` to the lowest allowed build number. Include an expiry at or before the beta build expires. Required notices only apply when the check succeeds.
- **App Store** uses `"appStore"` with the same fields except `build` and `minimumBuild`. Publish after the update is available in all intended storefronts. Never point users to a release their iOS version cannot install.

The app reads only the two channel records. GitHub hosts the public file, so keep the release notes public and exclude credentials, class details and tester names. The iPhone uses [StoreKit's signed app transaction](https://developer.apple.com/documentation/storekit/apptransaction/shared) to select the channel. The app constructs the store destination locally. If TestFlight doesn't open automatically, open it manually and choose Cycle Coach.

## Verification

- For the silent browser preview, use [optional](http://127.0.0.1:8743/?update=optional), [recommended](http://127.0.0.1:8743/?update=recommended) or [required](http://127.0.0.1:8743/?update=required). These are sample notices. Only preview mode offers **Exit update preview**.
- On iPhone, install a build with this check, then make a newer build available and announce it. Confirm the older build opens the right store, the current build stays quiet and a later build never suggests a downgrade.
- Dismiss the recommended prompt, start a class, leave the app and return. Verify the prompt remains gone until the next cold launch. Test launching offline and opening a shared class file as well.
