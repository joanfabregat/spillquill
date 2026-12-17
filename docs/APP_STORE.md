# The Mac App Store edition

This edition follows the store's rules, so it differs from the one on GitHub:

| | GitHub | Mac App Store |
|---|---|---|
| The text | Typed at the cursor | Put on the clipboard, to paste with Command-V |
| Recording bubble | Next to the cursor | At the bottom of the screen |
| Globe key | Yes | No, only a keyboard shortcut |
| Updates | By itself | By the App Store |
| Sandbox | No | Yes |

`scripts/package-store.sh 1.0.0` builds `build/store/SpillQuill-1.0.0.pkg`. Without certificates this is only a trial run. Put `SPILLQUILL_EDITION=store` before `scripts/test.sh` or `scripts/bundle.sh` to test this edition or to build only the app.

Both editions have the same bundle ID, so people should install only one of them. Settings, history and keys do not move from one to the other.

## Set up once

1. At <https://developer.apple.com/account/resources>, create the certificates "Apple Distribution" and "Mac Installer Distribution". Export them together with "Developer ID Application" from Keychain Access, with their private keys, as one `.p12`. Both editions are signed from that file: it is the secret `DEVELOPER_ID_CERTIFICATE` in [RELEASING.md](RELEASING.md).
2. There, turn on "iCloud" for the App ID `com.joanfabregat.spillquill`. Then create a profile of the type "Mac App Store Connect" for it, with the "Apple Distribution" certificate.
3. At <https://appstoreconnect.apple.com>, create a new macOS app with that bundle ID.
4. Give the profile to GitHub:

   ```bash
   base64 -i ~/Downloads/<profile>.provisionprofile | gh secret set STORE_PROVISIONING_PROFILE --env release
   ```

5. Delete the exported files.

The upload uses the same App Store Connect API key as the notarization (see [RELEASING.md](RELEASING.md)).

## Upload a version

The store only accepts versions such as `1.0.0`, not betas. After the GitHub release of that version:

```bash
gh workflow run app-store.yml --ref v1.0.0
```

The build appears in App Store Connect after Apple has processed it. Try it with TestFlight, then submit it for review.

## The store page

Keep it in step with the app. Do not mention what only the GitHub edition can do.

- **Name:** SpillQuill
- **Subtitle:** Dictation with your own key
- **Category:** Productivity
- **Price:** Free
- **Keywords:** dictation,speech to text,voice typing,transcribe,transcription,voice,offline,private,menu bar
- **Support:** https://github.com/joanfabregat/spillquill/issues
- **Privacy policy:** https://github.com/joanfabregat/spillquill/blob/main/docs/PRIVACY.md
- **Screenshots:** 1 to 10, of 1280 × 800, 1440 × 900, 2560 × 1600 or 2880 × 1800 pixels. Show no real transcripts or names.

Description:

> SpillQuill turns your voice into text from the menu bar. Hold a shortcut, speak, and let go. The text is on your clipboard, ready to paste into any app.
>
> Choose who transcribes:
> • Parakeet runs on your Mac. It is free, private and works offline, in 25 European languages.
> • OpenAI, Microsoft or Google, with your own API key. You pay them directly, with no subscription and no markup.
>
> Made for everyday writing:
> • A vocabulary for names and unusual words
> • Replacements for what you want written differently
> • Your latest transcripts, one click away
> • Statistics that show how much time you saved
>
> SpillQuill is open source. It has no account and no ads. Your recordings are deleted once they are transcribed.
>
> Parakeet is an optional download of about 615 MB. The online services need an account with that company.

Notes for the review:

> SpillQuill lives in the menu bar and has no Dock icon. To try it without an API key or an account: open SpillQuill, and in the window that appears, click Download next to On this Mac. It downloads about 615 MB and then prepares the model, which can take a few minutes. Then hold Control-Option-D, speak, let go, and press Command-V in any text field.
>
> The microphone is only used while the user dictates. Audio is sent to OpenAI, Microsoft or Google only if the user enters their own API key for it and clicks Allow and Test below the text that explains it. With Parakeet, no audio is sent.
>
> The download contains model data for Core ML and no code.

## Privacy answers

App Store Connect asks what the app collects. Joan Fabrégat only receives the count of launches, if the user turns it on. Apple also counts data that other companies keep after they answered a request, and the transcription services may do that. The careful answers are:

- **Audio Data**, and **Other User Content** for the vocabulary
- Used for **App Functionality** only
- **Linked to the user**, because the request carries the user's own key
- **Not used for tracking**

And for the count of launches:

- **Product Interaction**, and **Coarse Location**, because the server derives the city from the IP address
- Used for **Analytics** only
- **Not linked to the user**, and **not used for tracking**

`macos/PrivacyInfo.xcprivacy` says the same. Change both together.
