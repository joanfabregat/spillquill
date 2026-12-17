# SpillQuill

A small dictation app for the Mac menu bar. Hold a key, speak, let go: the text appears at your cursor, in any app.

SpillQuill is in beta. Expect rough edges, and please [report them](../../issues).

## What you need

- A Mac with Apple silicon and macOS 15 or later
- One transcription service. You can set up several and switch in the menu.

| Service | Where your voice goes | What it costs |
|---|---|---|
| Parakeet | Nowhere: it runs on your Mac, also offline | Free, after a download |
| OpenAI, Google or Microsoft | To that company, with your own API key | You pay them for what you use |

There is no SpillQuill account, server or subscription.

## Install

1. Download the latest `.dmg` from [Releases](../../releases), open it and drag SpillQuill to Applications.
2. Open SpillQuill. It helps you set up a service and choose a dictation key.
3. Allow the microphone, to record you, and Accessibility, to type the text for you and to use the Globe key.

## Updates

SpillQuill looks for a new version when it opens and then once a day. When there is one, its menu shows **Update to …**. Nothing is installed until you choose that, and SpillQuill never restarts while you dictate.

You can check yourself, or turn the daily check off, under **General**. If you use a beta, you are offered later betas too. Otherwise you only get finished versions.

Version 0.1.0 beta 1 cannot update itself. Install the next version by hand.

## Use

- Hold **⌃⌥D** while you speak, or press it twice to keep your hands free. Press it again to stop, or Escape to cancel.
- You can use the Globe key or another shortcut instead, under **General**.
- Add names and unusual words under **Vocabulary**, so that they are spelled right.
- Your latest transcripts are in the menu. Click one to copy it.

## Privacy

- Recordings are deleted once they are transcribed. If that fails, SpillQuill keeps the audio for an hour so that you can retry.
- The latest 5 transcripts are kept on your Mac. You can delete them under **Privacy**.
- **Statistics** are kept on your Mac too. They are only numbers: words and time for each day and service.
- API keys are kept in your Mac's Keychain.
- The check for updates reads a file on GitHub, which sees your IP address and your version of SpillQuill, and nothing else about you.
- When it opens, SpillQuill tells the developer's own [Umami](https://umami.is) server its version, to count how many people use it. The server sees your IP address, but nothing that you say, write or set. You can turn this off under **Privacy**. Copies you build yourself do not do it.
- You can sync your vocabulary, replacements and languages between your Macs with iCloud, under **General**. It is off until you turn it on. API keys are never synced.

The full text is in the [privacy policy](docs/PRIVACY.md).

## Build it yourself

You need Swift 6.2 or later. These commands run the tests and build `build/SpillQuill.app`:

```bash
scripts/test.sh
scripts/bundle.sh
```

An app you build yourself does not look for updates.

There is also an edition for the Mac App Store. It is sandboxed and does not use the Accessibility permission, so it puts the text on the clipboard instead of typing it, and has no Globe key. [More about it](docs/APP_STORE.md).

## Credits

Parakeet Ultra is by NVIDIA and Moondream ([CC BY 4.0](https://huggingface.co/moondream/parakeet-ultra)), and runs with [FluidAudio](https://github.com/FluidInference/FluidAudio) (Apache 2.0). Updates are installed by [Sparkle](https://sparkle-project.org) (MIT).

## License

SpillQuill is open source under the [MIT License](LICENSE). The Parakeet model, FluidAudio and Sparkle have their own licenses.
