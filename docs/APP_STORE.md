# The Mac App Store edition

SpillQuill ships in two editions: this one, through the Mac App Store, and the full edition, as a download from GitHub that you can also build yourself. This edition follows the store's rules, so it differs:

| | Full edition | Mac App Store |
|---|---|---|
| The text | Typed at the cursor | Put on the clipboard, to paste with Command-V |
| Recording bubble | Next to the cursor | At the bottom of the screen |
| Globe key | Yes | No, only a keyboard shortcut |
| Sandbox | No | Yes |
| Updates | Sparkle, from GitHub | The App Store |

Put `SPILLQUILL_EDITION=store` before `scripts/test.sh` or `scripts/bundle.sh` to test this edition or to build the app. Both editions have the same bundle ID, so install only one of them.

How both get released, from one tag, is in [RELEASING.md](RELEASING.md).

## The store page

Keep it in step with the app. Do not mention what only the full edition can do.

- **Name:** SpillQuill
- **Subtitle:** Dictation with your own key
- **Category:** Productivity
- **Price:** Free
- **Keywords:** dictation,speech to text,voice typing,transcribe,transcription,voice,offline,private,menu bar
- **Support:** https://github.com/joanfabregat/spillquill/issues
- **Privacy policy:** https://spillquill.joanfabregat.com/privacy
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
> • Optional corrections by a language model on your Mac, in English and French, with macOS 27.2 or later
> • Statistics that show how much time you saved
>
> SpillQuill is open source. It has no account and no ads. Your recordings are deleted once they are transcribed.
>
> Parakeet is an optional download of about 656 MB, and the model for corrections one of about 496 MB. The online services need an account with that company.

Notes for the review:

> SpillQuill lives in the menu bar and has no Dock icon. To try it without an API key or an account: open SpillQuill, and in the window that appears, click Download next to On this Mac. It downloads about 615 MB and then prepares the model, which can take a few minutes. Then hold Control-Option-D, speak, let go, and press Command-V in any text field.
>
> The microphone is only used while the user dictates. Audio is sent to OpenAI, Microsoft or Google only if the user enters their own API key for it and clicks Allow and Test below the text that explains it. With Parakeet, no audio is sent.
>
> The downloads contain model data for Core ML and Core AI, and no code. Corrections are off until the user turns them on, and are made on the Mac: no text is sent.

## Privacy answers

App Store Connect asks what the app collects. Joan Fabrégat receives nothing from the app. Apple also counts data that other companies keep after they answered a request, and the transcription services may do that. The careful answers are:

- **Audio Data**, and **Other User Content** for the vocabulary
- Used for **App Functionality** only
- **Linked to the user**, because the request carries the user's own key
- **Not used for tracking**

`macos/PrivacyInfo.xcprivacy` says the same. Change both together.
