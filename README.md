# SpillQuill

A small dictation app for the Mac menu bar. Hold a key, speak, let go: your words appear where you're typing, in any app. The App Store edition can't type into other apps, so it puts them on the clipboard instead, ready for ⌘V.

SpillQuill is in beta. Expect rough edges, and please [report them](../../issues).

## What you need

- A Mac with Apple silicon and macOS 15 or later
- One transcription service. You can set up several and switch in the menu.

| Service | Where your voice goes | What it costs |
|---|---|---|
| Parakeet | Nowhere: it runs on your Mac, also offline | Free, after a download |
| OpenAI, Google or Microsoft | To that company, with your own API key | You pay them for what you use |

If you use an online service and have also downloaded Parakeet, Parakeet takes over when the connection is gone, one dictation at a time, until the service can be reached again. The menu says "Offline" while that is the case.

Parakeet can also write in two other styles. **Casual** gives a single short sentence no final period. **Formal** writes shortened words in full, such as "I am going to" for "I'm gonna". Choose one under **Speech to Text**, in Parakeet's details. Each is a small extra download.

On macOS 27.2 or later, **Corrections** can improve each dictation with a small language model on your Mac. It fixes small mistakes, keeps only the last word when you correct yourself ("on Tuesday, no, Wednesday"), and turns "thumbs up emoji" into 👍. It is off until you turn it on, works with every service, and always keeps the original text. The download is about 496 MB, and macOS keeps a prepared copy of about the same size. **It only knows English and French.** In other languages it can damage the text, so leave it off if you dictate in those.

There is no SpillQuill account, server or subscription.

## Install

There are two ways to get SpillQuill. Install only one: both have the same name.

- **From the Mac App Store**, which keeps it up to date. During the beta, it is on TestFlight.
- **From GitHub:** [download SpillQuill](https://github.com/joanfabregat/spillquill/releases/latest/download/SpillQuill.dmg), open the disk image and drag SpillQuill to Applications. This link always gives the newest version. SpillQuill then looks for updates once a day and can install them by itself, under **General**.

The App Store's rules leave out three things that the copy from GitHub can do, with the Accessibility permission:

- It types the text at your cursor, so that you don't have to paste it.
- It shows the recording bubble next to the text cursor, instead of at the bottom of the screen.
- It can use the Globe key as the dictation shortcut.

Open SpillQuill. It helps you set up a service, allow and choose the microphone, and pick a dictation shortcut. AirPods and other Bluetooth microphones start with a delay, so your Mac’s own microphone is the better choice.

## Use

- Hold **⌃⌥D** while you speak, or press it twice to keep your hands free. Press it again to stop, or Escape to cancel. Then paste with **⌘V**.
- If a transcription takes too long, Escape cancels it too. The recording is kept, so that you can retry it from the menu.
- You can choose another shortcut, and the microphone, under **Dictation**.
- Add names and unusual words under **Personal Dictionary**, so that they are spelled right.
- Your latest transcripts are in the menu. Click one to copy it.
- Escape also stops a correction and uses the original text. To see the original later, choose **Show Original** on the transcript in the window, or hold Option in the menu to copy it.
- The SpillQuill window has them all, with this week's numbers. Click the microphone at the bottom to dictate into the window, or **Add More** on a transcript to continue it. The settings are in a window of their own: **⌘,**.

## Privacy

- Recordings are deleted once they are transcribed. If that fails, or you cancel it, SpillQuill keeps the audio for an hour so that you can retry.
- The latest transcripts are kept on your Mac: 5, unless you choose more under **Privacy**, where you can also delete them.
- **Corrections** are made on your Mac. The text is not sent anywhere for them.
- **Statistics** are kept on your Mac too. They are only numbers: words and time for each day and service.
- API keys are kept in your Mac's Keychain.
- With **Context awareness**, under **Dictation**, the copy from GitHub reads the last few characters before your cursor, to add a space or a capital letter where needed. They stay on your Mac. You can turn it off.
- You can sync your personal dictionary, replacements and languages between your Macs, iPhone and iPad with iCloud, under **General**. It is on unless you turn it off.
- With it, your API keys sync too, through iCloud Keychain, which encrypts them end to end so that Apple cannot read them. Turn off **Include API keys** to keep them on each device. The copy you build yourself has no team ID and always keeps them on your Mac.

The full text is in the [privacy policy](https://spillquill.joanfabregat.com/privacy).

## Build it yourself

You need Xcode 27.2 or later, or its Command Line Tools. The dark icon also needs the full Xcode, not only the Command Line Tools. These commands run the tests and build `build/SpillQuill.app`:

```bash
scripts/test.sh
scripts/bundle.sh
```

That is the full edition, as on GitHub. It is not sandboxed: with the Accessibility permission, it types the text at your cursor and can use the Globe key. A build of your own does not update itself. To build the edition from the Mac App Store, put `SPILLQUILL_EDITION=store` before both commands. [More about the store edition](docs/APP_STORE.md), and [how it is released](docs/RELEASING.md).

## Credits

Parakeet Ultra is by NVIDIA and Moondream ([CC BY 4.0](https://huggingface.co/moondream/parakeet-ultra)), and runs with our own code on Core ML. It was converted with [möbius](https://github.com/FluidInference/mobius), and what the makers of [FluidAudio](https://github.com/FluidInference/FluidAudio) wrote down about Parakeet helped a lot. Its writing styles are our own [Parakeet Quill](https://huggingface.co/joanfabregat/parakeet-quill) (CC BY 4.0), trained from Parakeet Ultra with speech from [YODAS-Granary](https://huggingface.co/datasets/espnet/yodas-granary) (CC BY 3.0).

The model behind Corrections is our own [SpillCheck](https://huggingface.co/joanfabregat/spillcheck-0.8b), made from Qwen3.5 0.8B. It runs with our own code on Core AI.

## License

SpillQuill is open source under the [MIT License](LICENSE). The models have their own licenses.
