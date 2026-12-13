---
name: ios-app
description: Use when building, signing, installing or publishing an iOS app, putting one on David's iPhone, or adding installs and updates over the air to one.
---

# iOS app development

David's iOS apps never go through the App Store or TestFlight. They're signed for development and install over the air from a site on the tailnet, with no cable, also for the first install. After that, the app offers each new build itself. `~/code/dog-walks` does all of it and is the reference: `tools/phone.sh`, `tools/publish.sh`, `DogWalks/App/Updates.swift` and `project.yml`.

## The team and the phone

- Team `T7C44MC7U8` ("David Pedersen", a paid individual membership).
- David's iPhone, UDID `00008150-001E64820A44401C`, is registered with the team and has Developer Mode on. Every development profile the team makes lists it, so a new app can install over the air without the phone ever being connected.
- The phone is on the tailnet, so it reaches `https://<name>.tailbfde08.ts.net`.

## Signing

Build with `xcodebuild` and automatic signing, authenticated with the App Store Connect API key:

```sh
source ~/.appstoreconnect/key.env
xcodebuild -project App.xcodeproj -scheme App -configuration Release -destination generic/platform=iOS \
    -derivedDataPath build/DerivedData-phone -allowProvisioningUpdates \
    -authenticationKeyPath "$ASC_KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID" \
    CURRENT_PROJECT_VERSION="$(date +%y%m%d%H%M)" build
```

- Set `DEVELOPMENT_TEAM: T7C44MC7U8` and `CODE_SIGN_STYLE: Automatic` in the project. Use XcodeGen's `project.yml` and gitignore the `.xcodeproj`.
- With the key, xcodebuild registers bundle IDs and makes or renews certificates and profiles by itself. It never needs Xcode's Accounts settings.
- Never let a script fall back to the Apple ID in Xcode's settings. Provisioning through that account while the screen is locked can't read its token and signs Xcode out. Make the build script fail with a clear message when `key.env` or the `.p8` is missing.
- `~/.appstoreconnect/key.env` holds plain `KEY=value` lines with absolute paths and no quotes: `ASC_KEY_PATH`, `ASC_KEY_ID`, `ASC_ISSUER_ID`, and `APNS_KEY_PATH`, `APNS_KEY_ID`, `APNS_TEAM_ID` for push. Some readers take values literally, so keep it that way. It's safe to `source` from bash.
- The App Store Connect key only exists on the Mac, so iOS builds run there. butbox has only the APNs key.
- Never print, copy into a repo or commit a `.p8`. Both keys are backed up in 1Password: "App Store Connect API key remote-builds (GRFXH9CV3S)" and "APNs key agent push (MV62DZYAWL)".
- Use `-destination generic/platform=iOS` for builds you publish. The profile then covers every registered iPhone.
- To build for a connected or Wi-Fi paired phone that isn't registered yet, use `-destination id=<udid> -allowProvisioningDeviceRegistration`, then install with `xcrun devicectl device install app --device <udid> <App.app>`.
- Use a new, higher build number for every build. The build's time as `yymmddHHMM` works.
- Development profiles last a year, and each build renews them when needed. An installed build stops launching when its profile expires, so publish again before then. `security cms -D -i App.app/embedded.mobileprovision` shows `ExpirationDate` and `ProvisionedDevices`.
- Capabilities such as push, app groups or Live Activities go in the entitlements file and Info.plist, and automatic signing adds them to the App ID and profile. For push, sign the app's server requests with the APNs key from `key.env`. One key works for every app of the team, in both the sandbox and production.
- Signing for development, not distribution, needs no notarization and no review.

## Publishing over the air

iOS installs an app from an `itms-services` link to a manifest served over HTTPS with a trusted certificate. `ax site` (see the ax skill) gives every folder on butbox a tailnet URL with a real certificate.

1. Build as above, then zip the app as an ipa: `mkdir Payload && cp -R App.app Payload/ && zip -qry App-<build>.ipa Payload`.
2. Write `manifest.plist` with one item. Its `assets` has a `software-package` whose `url` is the ipa's full URL, and its `metadata` has `bundle-identifier`, `bundle-version` (the build number), `kind` (`software`) and `title`.
3. The install link is `itms-services://?action=download-manifest&url=<the manifest's URL, percent-encoded>`.
4. Write `build.json` with `build` (a number) and `installURL` (that link), for the app's update check.
5. Write an `index.html` with an Install button that opens the link. It's for the first install.
6. `rsync -a --delete` the folder to butbox, and run `ssh butbox ax site publish <name> ~/<folder>` the first time, after checking `ax site list --json`. The site serves the folder in place, so later publishes only need the rsync.

Wrap this in `just publish`. For the first install, tell David to open `https://<name>.tailbfde08.ts.net` on the phone and tap Install. After that, he doesn't need the site.

## Updates inside the app

- Put the site's URL in Info.plist under a key of the app's own, such as `DogWalksBuildsURL`.
- Each time the scene becomes active, fetch `<site>/build.json` with `.reloadIgnoringLocalCacheData`, and compare `build` with the running `CFBundleVersion`.
- If the published build is newer, show a banner. Tapping it opens `installURL` with `UIApplication.shared.open`.
- iOS asks whether to install, then only replaces the app once it leaves the screen. When the scene goes inactive and then active again after the prompt, suspend the app with `UIApplication.shared.perform(#selector(NSXPCConnection.suspend))` so the install goes ahead.

## Testing

You can't drive the phone. Test logic with unit tests and UI in the simulator, on a simulator of the project's own, never one David uses. Only ask David to try something on the phone when the simulator can't show it, and say exactly what to tap.

## Removing a test app

`ssh butbox ax site rm <name>`, then delete the folder on butbox and the project. David removes the app from the phone himself. A test app that used the wildcard profile left no App ID in the developer portal.
