# Releasing

Publishing a GitHub release builds the app, signs it, has Apple notarize it, and adds the `.dmg` to the release. Then it publishes the list of versions in which installed copies look for updates, at <https://joanfabregat.github.io/spillquill/appcast.xml>.

## Set up once

Create an environment named `release` in the repository's settings. Under "Deployment branches and tags", allow only tags that match `v*`. Add these secrets to the environment, not to the repository:

| Secret | What it is |
|---|---|
| `DEVELOPER_ID_CERTIFICATE` | The "Developer ID Application" certificate with its private key, exported from Keychain Access as `.p12`, in Base64. For the [App Store](APP_STORE.md), the same file also holds the two store certificates |
| `DEVELOPER_ID_CERTIFICATE_PASSWORD` | The password chosen for that export |
| `NOTARY_KEY` | The text of an App Store Connect API key (`.p8`) with the Developer role |
| `NOTARY_KEY_ID` | The ID of that key |
| `NOTARY_ISSUER_ID` | The issuer ID shown above the list of keys |
| `PROVISIONING_PROFILE` | The provisioning profile described below, in Base64 |

Never put these in the repository, an issue or a chat. Delete the exported `.p12` afterwards.

### The profile for iCloud

Syncing settings needs a provisioning profile, in which Apple allows the app to use iCloud. At <https://developer.apple.com/account/resources>:

1. Under "Identifiers", open `com.joanfabregat.spillquill`, or register it as an App ID for macOS. Turn on "iCloud" and save.
2. Under "Profiles", create a profile of the type "Developer ID", choose that App ID and the "Developer ID Application" certificate that signs the app, and download it.
3. Give it to GitHub:

   ```bash
   base64 -i ~/Downloads/<profile>.provisionprofile | gh secret set PROVISIONING_PROFILE --env release
   ```

Make a new profile when the certificate changes. The profile contains your team ID, so keep it out of the repository.

### The key for updates

Updates are signed with a key of their own, apart from Apple's. Installed copies use it to check that an update comes from you. Create it in Terminal, in this folder. macOS may ask you to allow access to your Keychain.

1. Create the key. The private part goes into your login Keychain. The account name keeps it apart from the keys of other apps.

   ```bash
   swift package resolve
   keys=.build/artifacts/sparkle/Sparkle/bin/generate_keys
   $keys --account spillquill
   ```

2. Give GitHub both parts. The public part is not a secret, so it is a variable, next to the secret that it belongs to.

   ```bash
   gh variable set SPARKLE_PUBLIC_KEY --env release --body "$($keys --account spillquill -p)"
   folder="$(mktemp -d)"
   $keys --account spillquill -x "$folder/spillquill-updates.key"
   gh secret set SPARKLE_PRIVATE_KEY --env release < "$folder/spillquill-updates.key"
   ```

3. Back it up: run `open "$folder"` and add the file to your password manager. GitHub never shows the secret again.
4. Delete the exported file:

   ```bash
   rm -r "$folder"
   ```

If the key is ever lost, make a new one and keep the same Apple certificate for that release. Installed copies accept a new key only if the app is still signed by the same Apple team. If both change at once, everyone has to install the app by hand.

### The page with the list of versions

1. In the repository's settings, under "Pages", choose "GitHub Actions" as the source.
2. Under "Environments", open `github-pages`. Under "Deployment branches and tags", add a rule for tags that match `v*`, and remove the one for `main`.

## Each release

1. Check that the tests pass on `main`.
2. Create and push a signed tag, such as `v0.1.0-beta.1` or `v0.1.0`.
3. Publish a GitHub release for it with the list of changes. Mark betas as pre-releases.
4. Wait for the Release workflow, then install the `.dmg` on a Mac and dictate once.
5. Open the previous version on a Mac, choose "Check for Updates" under General, and install the update.

The list of changes is shown to people before they update. It is read when the workflow runs, so later edits do not reach them.

If the `package` job fails, fix the cause and run it again from the Actions page. The release has no download until then. If only the `announce` job fails, run just that job again within a week. Until then, the download is there, but nobody is offered the update.

### Betas and stable versions

The list has two entries at most: the newest stable version and the newest beta. Betas are offered only to people who use a beta. A stable version is offered to everyone, so it also moves beta users to stable.

Which version is newer depends on the order in which they are released, not on the version number. So once there is a 0.2.0 beta, do not release 0.1.1: it would replace the beta for the people who use it.

To withdraw a version, release a newer one. Deleting the release only breaks the download.

## Try the packaging locally

```bash
scripts/package.sh 0.1.0-beta.1
```

Without a certificate this only checks that the image can be built. Without `SPARKLE_PUBLIC_KEY` and `SPILLQUILL_PROFILE`, which is the normal case on your own Mac, the app shows nothing about updates or iCloud.

## The Mac App Store edition

See [APP_STORE.md](APP_STORE.md).
