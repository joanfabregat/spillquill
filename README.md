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
2. Open SpillQuill and set up a service under **Transcription**.
3. Allow the microphone, to record you, and Accessibility, to type the text for you.

There are no automatic updates yet, so check Releases for new versions.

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
- You can sync your vocabulary, replacements and languages between your Macs with iCloud, under **General**. It is off until you turn it on. API keys are never synced.

## Build it yourself

You need Swift 6.2 or later. These commands run the tests and build `build/SpillQuill.app`:

```bash
scripts/test.sh
scripts/bundle.sh
```

## Credits

Parakeet Ultra is by NVIDIA and Moondream ([CC BY 4.0](https://huggingface.co/moondream/parakeet-ultra)), and runs with [FluidAudio](https://github.com/FluidInference/FluidAudio) (Apache 2.0).

## License

SpillQuill is open source under the [MIT License](LICENSE). The Parakeet model and FluidAudio have their own licenses.
