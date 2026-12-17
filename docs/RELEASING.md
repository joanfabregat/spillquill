# Releasing

Publishing a GitHub release builds the app, signs it, has Apple notarize it, and adds the `.dmg` to the release.

## Set up once

Create an environment named `release` in the repository's settings. Under "Deployment branches and tags", allow only tags that match `v*`. Add these secrets to the environment, not to the repository:

| Secret | What it is |
|---|---|
| `DEVELOPER_ID_CERTIFICATE` | The "Developer ID Application" certificate with its private key, exported from Keychain Access as `.p12`, in Base64 |
| `DEVELOPER_ID_CERTIFICATE_PASSWORD` | The password chosen for that export |
| `NOTARY_KEY` | The text of an App Store Connect API key (`.p8`) with the Developer role |
| `NOTARY_KEY_ID` | The ID of that key |
| `NOTARY_ISSUER_ID` | The issuer ID shown above the list of keys |

Never put these in the repository, an issue or a chat. Delete the exported `.p12` afterwards.

## Each release

1. Check that the tests pass on `main`.
2. Create and push a signed tag, such as `v0.1.0-beta.1` or `v0.1.0`.
3. Publish a GitHub release for it with the list of changes. Mark betas as pre-releases.
4. Wait for the Release workflow, then install the `.dmg` on a Mac and dictate once.

If the workflow fails, fix the cause and run it again from the Actions page. The release has no download until then.

## Try the packaging locally

```bash
scripts/package.sh 0.1.0-beta.1
```

Without a certificate this only checks that the image can be built.
