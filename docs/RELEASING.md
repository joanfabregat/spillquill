# Releasing

SpillQuill ships through the Mac App Store only.

Push a signed version tag, such as `v0.1.0-beta.2` or `v0.1.0`. The [TestFlight workflow](../.github/workflows/testflight.yml) runs the tests, builds the [store edition](APP_STORE.md), signs it and sends it to App Store Connect, where it becomes a TestFlight build. It appears there as the plain version, such as 0.1.0, with the number of commits as its build: a tag such as `v0.1.0-beta.2` is a TestFlight build of 0.1.0 too.

Once Apple has processed it, `scripts/testflight.sh` sets the note that testers see, from `macos/WhatToTest.txt`, adds the build to every external TestFlight group, and sends it to Beta App Review. The internal group gets each build by itself.

Nothing is submitted for App Store review automatically: that is done by hand in App Store Connect.

The workflow can also be started by hand for a tag, from the Actions tab or with `gh workflow run testflight.yml --ref v0.1.0-beta.2`. Apple refuses a build number twice, so a second run on the same commit fails to upload.

## Set up once

### The app

1. At <https://developer.apple.com/account/resources>, under "Identifiers", open `com.joanfabregat.spillquill`, or register it as an App ID for macOS. Turn on "iCloud" and save.
2. At <https://appstoreconnect.apple.com>, create a new macOS app with that bundle ID.
3. Under TestFlight, create the external groups, such as a public beta with a public link. Every build goes to all of them.

### The environment

In the repository's settings, create an environment named `release`. Under "Deployment branches and tags", allow only tags that match `v*`. Its secrets:

| Secret | What it is |
|---|---|
| `APP_STORE_P12` | The "Apple Distribution" and "Mac Installer Distribution" certificates with their key, in Base64 |
| `APP_STORE_P12_PASSWORD` | The password of that file |
| `STORE_PROVISIONING_PROFILE` | The Mac App Store profile described below, in Base64 |
| `APPLE_API_KEY_P8` | The text of an App Store Connect API key (`.p8`) with the App Manager role, which may upload builds and manage TestFlight |
| `APPLE_API_KEY_ID` | The ID of that key |
| `APPLE_API_ISSUER_ID` | The issuer ID shown above the list of keys |

Never put these in the repository, an issue or a chat.

### The certificates

Run this in Terminal, in this folder:

```bash
scripts/store-certificates.sh
```

It writes a certificate request to `~/Downloads` and waits. At <https://developer.apple.com/account/resources>, create an "Apple Distribution" and a "Mac Installer Distribution" certificate from that request, and download both. The script finds them, stores them in the environment with a random password, and deletes the key from your Mac. When they expire, or if the secret is lost, revoke both and run it again.

### The profile

Under "Profiles", create a profile of the type "Mac App Store Connect" for `com.joanfabregat.spillquill`, with the "Apple Distribution" certificate made above, and download it. Then:

```bash
base64 -i ~/Downloads/<profile>.provisionprofile | gh secret set STORE_PROVISIONING_PROFILE --env release
```

Make a new profile when the certificate changes. The profile contains your team ID, so keep it out of the repository, and delete the download.

### The API key

At <https://appstoreconnect.apple.com/access/integrations/api>, create a team key with the App Manager role and download it. Then:

```bash
gh secret set APPLE_API_KEY_P8 --env release < ~/Downloads/AuthKey_<key ID>.p8
gh secret set APPLE_API_KEY_ID --env release --body <key ID>
gh secret set APPLE_API_ISSUER_ID --env release --body <issuer ID>
```

Apple lets you download the key only once. Delete the download afterwards.

## Each beta

1. Check that the tests pass on `main`.
2. Update `macos/WhatToTest.txt` if testers should try something new.
3. Create and push a signed tag, such as `v0.1.0-beta.2`.
4. Wait for the TestFlight workflow, then install the build with TestFlight and dictate once.

## Try the packaging locally

```bash
scripts/package-store.sh 0.1.0-beta.2
```

Without certificates this only checks that the package can be built.
