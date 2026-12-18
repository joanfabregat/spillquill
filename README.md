# SpillQuill

A small dictation app for the Mac menu bar. Hold a key, speak, let go: the text is on your clipboard, ready to paste in any app.

SpillQuill is in beta. Expect rough edges, and please [report them](../../issues).

## What you need

- A Mac with Apple silicon and macOS 15 or later
- One transcription service. You can set up several and switch in the menu.

| Service | Where your voice goes | What it costs |
|---|---|---|
| Parakeet | Nowhere: it runs on your Mac, also offline | Free, after a download |
| OpenAI, Google or Microsoft | To that company, with your own API key | You pay them for what you use |

If you use an online service and have also downloaded Parakeet, Parakeet takes over when the connection is gone, one dictation at a time, until the service can be reached again. The menu says "Offline" while that is the case.

There is no SpillQuill account, server or subscription.

## Install

SpillQuill comes from the Mac App Store, which also keeps it up to date. During the beta, it is on TestFlight.

Open SpillQuill. It helps you set up a service and choose a dictation shortcut, then asks to use the microphone.

## Use

- Hold **⌃⌥D** while you speak, or press it twice to keep your hands free. Press it again to stop, or Escape to cancel. Then paste with **⌘V**.
- You can choose another shortcut, and the microphone, under **Dictation**.
- Add names and unusual words under **Personal Dictionary**, so that they are spelled right.
- Your latest transcripts are in the menu. Click one to copy it.

## Privacy

- Recordings are deleted once they are transcribed. If that fails, SpillQuill keeps the audio for an hour so that you can retry.
- The latest transcripts are kept on your Mac: 5, unless you choose more under **Privacy**, where you can also delete them.
- **Statistics** are kept on your Mac too. They are only numbers: words and time for each day and service.
- API keys are kept in your Mac's Keychain.
- You can sync your personal dictionary, replacements and languages between your Macs with iCloud, under **General**. It is off until you turn it on. API keys are never synced.

The full text is in the [privacy policy](docs/PRIVACY.md).

## Build it yourself

You need Swift 6.2 or later. These commands run the tests and build `build/SpillQuill.app`:

```bash
scripts/test.sh
scripts/bundle.sh
```

That is the full edition. It is not sandboxed: with the Accessibility permission, it types the text at your cursor and can use the Globe key. To build the edition from the Mac App Store, put `SPILLQUILL_EDITION=store` before both commands. [More about the store edition](docs/APP_STORE.md), and [how it is released](docs/RELEASING.md).

## Credits

Parakeet Ultra is by NVIDIA and Moondream ([CC BY 4.0](https://huggingface.co/moondream/parakeet-ultra)), and runs with [FluidAudio](https://github.com/FluidInference/FluidAudio) (Apache 2.0).

## License

SpillQuill is open source under the [MIT License](LICENSE). The Parakeet model and FluidAudio have their own licenses.
