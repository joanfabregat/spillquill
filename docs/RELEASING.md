| `IOS_APP_PROFILE`, `IOS_KEYBOARD_PROFILE`, `IOS_WATCH_PROFILE` | TestFlight | The three iOS App Store profiles described below, in Base64 |
# Releasing

SpillQuill ships in two editions for the Mac, and as an app for iPhone and iPad with a keyboard and an Apple Watch app. One tag releases all of them.

Push a signed version tag, such as `v0.1.0-beta.2` or `v0.1.0`. Two workflows start:

- The [Release workflow](../.github/workflows/release.yml) builds the full edition, signs it with Developer ID, has Apple notarize it and publishes a GitHub release with the disk image. Then it publishes the list of versions in which installed copies look for updates, at <https://joanfabregat.github.io/spillquill/appcast.xml>.
- The [TestFlight workflow](../.github/workflows/testflight.yml) builds the [store edition](APP_STORE.md), signs it and sends it to App Store Connect, where it becomes a TestFlight build. It appears there as the plain version, such as 0.1.0, with the number of commits as its build: a tag such as `v0.1.0-beta.2` is a TestFlight build of 0.1.0 too. Its `ios` job does the same for the iPhone and iPad app, which carries the keyboard and the Apple Watch app inside it. Both are the same app in App Store Connect, one build per platform.

Both use the number of commits as the build number.

Each workflow runs the tests on a Mac of their own, while other Macs build. Nothing is published, or uploaded to Apple, until the tests of that workflow have passed. The release workflows reuse the packages that the [Test workflow](../.github/workflows/test.yml) downloaded on `main`, but always build everything again.

## The GitHub release

The release is named after the version, and its notes are the tag's message. They are shown to people before they update, and read when the workflow runs, so later edits do not reach them.

It has two copies of the same disk image: `SpillQuill-<version>.dmg`, which installed copies download, and `SpillQuill.dmg`. The link to the newest one never changes:

<https://github.com/joanfabregat/spillquill/releases/latest/download/SpillQuill.dmg>

Betas are published as normal releases, not as pre-releases, because GitHub's "latest" skips pre-releases and SpillQuill is in beta. So the link gives the newest beta too. Installed copies are only offered a beta if they already run one.

Before anything is published, the workflow also starts the signed app, to check that macOS accepts it.

If the `test` or `package` job fails, fix the cause and run the failed jobs again from the Actions page. The release has no download until then. If only the `publish` or `announce` job fails, run just the failed jobs again within a week. If only `announce` failed, the download is there, but nobody is offered the update until then.

### Betas and stable versions

The list of versions has two entries at most: the newest stable version and the newest beta. Betas are offered only to people who use a beta. A stable version is offered to everyone, so it also moves beta users to stable.

Which version is newer depends on the order in which they are released, not on the version number. So once there is a 0.2.0 beta, do not release 0.1.1: it would replace the beta for the people who use it.

To withdraw a version, release a newer one. Deleting the release only breaks the download.

## The TestFlight build

Once Apple has processed it, `scripts/testflight.sh` sets the note that testers see, from `macos/WhatToTest.txt`, or `ios/WhatToTest.txt` for the iPhone build, adds the build to every external TestFlight group, and sends it to Beta App Review. The internal group gets each build by itself. This runs on Linux, in the `testers` and `ios-testers` jobs, because Apple can take long and GitHub runs only a few Macs at once. If only one of these jobs fails, run just that job again: it uploads nothing.

Apple reviews one build of each version at a time, and a review can wait for days. So, before it submits, the script expires any older build of the same version and platform that is still waiting for review, or in review, which withdraws that review. Its testers get the new build instead. If Apple still refuses the new build, the workflow warns, and the build waits in its groups to be submitted by hand.

Nothing is submitted for App Store review automatically: that is done by hand in App Store Connect.

The workflow can also be started by hand for a tag, from the Actions tab or with `gh workflow run testflight.yml --ref v0.1.0-beta.2`. Apple refuses a build number twice, so a second run on the same commit skips the upload when App Store Connect already has the build, and only finishes giving it to the groups and to Beta App Review. A run uses the workflow from its tag, so a fix to this workflow reaches only later tags.

## Set up once

### The app

1. At <https://developer.apple.com/account/resources>, under "Identifiers", open `com.joanfabregat.spillquill`, or register it as an App ID for macOS. Turn on "iCloud" and save.
2. At <https://appstoreconnect.apple.com>, create a new macOS app with that bundle ID.
3. Under TestFlight, create the external groups, such as a public beta with a public link. Every build goes to all of them.

### The environment

In the repository's settings, create an environment named `release`. Under "Deployment branches and tags", allow only tags that match `v*`. Its secrets:

| Secret | Used by | What it is |
|---|---|---|
| `DEVELOPER_ID_CERTIFICATE` | Release | The "Developer ID Application" certificate with its private key, exported from Keychain Access as `.p12`, in Base64 |
| `DEVELOPER_ID_CERTIFICATE_PASSWORD` | Release | The password chosen for that export |
| `PROVISIONING_PROFILE` | Release | The Developer ID profile described below, in Base64 |
| `SPARKLE_PRIVATE_KEY` | Release | The private key that signs updates, described below |
| `APP_STORE_P12` | TestFlight | The "Apple Distribution" and "Mac Installer Distribution" certificates with their key, in Base64 |
| `APP_STORE_P12_PASSWORD` | TestFlight | The password of that file |
| `STORE_PROVISIONING_PROFILE` | TestFlight | The Mac App Store profile described below, in Base64 |
| `APPLE_API_KEY_P8` | Both | The text of an App Store Connect API key (`.p8`) with the App Manager role, which may upload builds, manage TestFlight and notarize |
| `APPLE_API_KEY_ID` | Both | The ID of that key |
| `APPLE_API_ISSUER_ID` | Both | The issuer ID shown above the list of keys |

And one variable, which is not secret: `SPARKLE_PUBLIC_KEY`, the public part of the key for updates, which goes into the app.

Never put the secrets in the repository, an issue or a chat. Delete exported `.p12` files afterwards.

### The certificates for the App Store

Run this in Terminal, in this folder:

```bash
scripts/store-certificates.sh
```

It writes a certificate request to `~/Downloads` and waits. At <https://developer.apple.com/account/resources>, create an "Apple Distribution" and a "Mac Installer Distribution" certificate from that request, and download both. The script finds them, stores them in the environment with a random password, and deletes the key from your Mac. When they expire, or if the secret is lost, revoke both and run it again.

### The Developer ID certificate

Create a "Developer ID Application" certificate, export it with its key from Keychain Access as `.p12`, and then:

```bash
base64 -i ~/Downloads/<certificate>.p12 | gh secret set DEVELOPER_ID_CERTIFICATE --env release
gh secret set DEVELOPER_ID_CERTIFICATE_PASSWORD --env release
```

The second command asks for the password, so it does not end up in your shell history.

### The profiles

Syncing settings needs a provisioning profile, in which Apple allows the app to use iCloud. Under "Profiles", create two, both for `com.joanfabregat.spillquill`, and download them:

- Of the type "Developer ID", with the "Developer ID Application" certificate:

  ```bash
  base64 -i ~/Downloads/<profile>.provisionprofile | gh secret set PROVISIONING_PROFILE --env release
  ```

- Of the type "Mac App Store Connect", with the "Apple Distribution" certificate:

  ```bash
  base64 -i ~/Downloads/<profile>.provisionprofile | gh secret set STORE_PROVISIONING_PROFILE --env release
  ```

Make a new profile when its certificate changes. Profiles contain your team ID, so keep them out of the repository, and delete the downloads.

### The API key

At <https://appstoreconnect.apple.com/access/integrations/api>, create a team key with the App Manager role and download it. Then:

```bash
gh secret set APPLE_API_KEY_P8 --env release < ~/Downloads/AuthKey_<key ID>.p8
gh secret set APPLE_API_KEY_ID --env release --body <key ID>
gh secret set APPLE_API_ISSUER_ID --env release --body <issuer ID>
```

Apple lets you download the key only once. Delete the download afterwards.

### The iPhone, iPad and Apple Watch app

The iPhone app uses the Mac app's bundle ID, so that both are one app on the App Store. Its keyboard and its Watch app have IDs of their own. The `ios` job is skipped, with a warning, until its three profiles are set.

At <https://developer.apple.com/account/resources>:

1. Under "Identifiers", choose "App Groups" in the menu on the right and register `group.com.joanfabregat.spillquill`. The app and the keyboard share the settings and the key through it.
2. Open `com.joanfabregat.spillquill`, turn on "App Groups", choose that group, and save. Apple then marks the two Mac profiles as invalid: make them again, as described above, and update `PROVISIONING_PROFILE` and `STORE_PROVISIONING_PROFILE`.
3. Register two App IDs: `com.joanfabregat.spillquill.keyboard` with "App Groups" and the same group, and `com.joanfabregat.spillquill.watchkitapp` with nothing turned on.
4. Under "Profiles", create three of the type "App Store Connect" for iOS, one for each of these IDs, with the "Apple Distribution" certificate, and download them. Then:

   ```bash
   base64 -i ~/Downloads/<app profile>.mobileprovision | gh secret set IOS_APP_PROFILE --env release
   base64 -i ~/Downloads/<keyboard profile>.mobileprovision | gh secret set IOS_KEYBOARD_PROFILE --env release
   base64 -i ~/Downloads/<watch profile>.mobileprovision | gh secret set IOS_WATCH_PROFILE --env release
   ```

At <https://appstoreconnect.apple.com>, open SpillQuill and add the iOS platform next to macOS. The TestFlight groups are shared: their testers get the iPhone build too. To install it, open TestFlight on the iPhone. The Watch app comes with it; if the Watch does not install it by itself, open TestFlight on the Watch.

To try the build on your own Mac without these profiles:

```bash
scripts/package-ios.sh 0.1.0-beta.2
```

It only checks that the app builds.

### The key for updates

Updates are signed with a key of their own, apart from Apple's. Installed copies use it to check that an update comes from you. Create it once, in Terminal, in this folder:

```bash
scripts/setup-update-key.sh
```

It creates the key in your login Keychain, sets `SPARKLE_PRIVATE_KEY` and `SPARKLE_PUBLIC_KEY` in the environment, and never prints the private part. macOS may ask for your Keychain password. At the end it shows a copy in Finder, in case you want a backup, and deletes it once you press Return.

A backup is optional. If the key is lost, make a new one with the same script: installed copies accept a new key as long as the app is still signed by the same Apple team. Only if both changed at once would everyone have to install the app by hand.

### The page with the list of versions

1. In the repository's settings, under "Pages", choose "GitHub Actions" as the source.
2. Under "Environments", open `github-pages`. Under "Deployment branches and tags", add a rule for tags that match `v*`, and remove the one for `main`.

## Each release

1. Check that the tests pass on `main`.
2. Update `macos/WhatToTest.txt` and `ios/WhatToTest.txt` if testers should try something new.
3. Create and push a signed tag, such as `v0.1.0-beta.2`. Its message is the list of changes.
4. Wait for both workflows.
5. Download `SpillQuill.dmg` from the link above, install it on a Mac and dictate once. Open the previous version on another Mac, choose "Check for Updates" under General, and install the update.
6. Install the TestFlight builds and dictate once on the Mac, the iPhone, in the keyboard, and on the Apple Watch.

## Try the packaging locally

```bash
scripts/package.sh 0.1.0-beta.2
scripts/package-store.sh 0.1.0-beta.2
```

Without certificates this only checks that both can be built. Without `SPARKLE_PUBLIC_KEY` and `SPILLQUILL_PROFILE`, which is the normal case on your own Mac, the app shows nothing about updates or iCloud.

To look at the disk image's window, run:

```bash
scripts/dmg-preview.sh
```

It builds an unsigned image, has Finder lay out its window and opens it. The first time, macOS asks whether Terminal may control Finder.

The window's background is drawn by `scripts/dmg-background.swift`. After changing the drawing, run `swift scripts/dmg-background.swift macos/dmg` and commit both pictures.

If Finder cannot lay out the window on GitHub's Mac, the release uses `macos/dmg/DS_Store` instead, a copy of the layout saved on a Mac where it can. Make it with `SPILLQUILL_SAVE_LAYOUT=1 scripts/dmg-preview.sh` and commit it.
