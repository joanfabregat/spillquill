# Parakeet Ultra on Core ML, without a library

How we measured our own engine, [`ParakeetCore`](../../ParakeetCore), against FluidAudio 0.18.7. Nothing here is part of the app.

- `convert/export_length.py` makes the preprocessor and the encoder for one length, and `convert/combine.py` joins the encoders into one package that stores the shared weights once. They need the environment of `training/convert.sh`.
- `convert/export_style.py` makes the decoder and the joint for one style of writing, from what `training/train.py` saved. The encoder stays the same.
- `convert/cuts.py` tries piece lengths on a server's CPU, in full precision or int8.
- `measure` runs any length on the Neural Engine, the GPU or the CPU. `engine` runs the engine as the apps do.
- `phone` is an app that measures an iPhone. Copy the compiled models, `parakeet_v3_vocab.json`, `short.wav` and `long.wav` into `phone/Models` first.

## Results

Mac with an M6, macOS 27.2, December 2026. Computer voices, so read them as a comparison and not as a promise.

| | FluidAudio | ParakeetCore |
|---|---:|---:|
| Word errors, 88 long recordings, English | 3.3% | 2.7% |
| Word errors, 88 long recordings, French | 7.4% | 4.6% |
| Longest run of missing words, English / French | 4 / 7 | 1 / 6 |
| Word errors, the 100 recordings of ACCURACY.md | 4.9% | 4.1% |
| Word errors, quiet speech, English / French | 3.2% / 8.1% | 3.6% / 5.7% |
| Word errors, very short messages, French (41 words) | 17.1% | 14.6% |
| Word errors, 120 more very short messages, French | 23.1% | 11.1% |
| Time for the long recordings, 142 minutes | 25 to 28 s | 30 to 31 s |
| Time for the 237 short recordings | 9.4 to 10.7 s | 10.6 to 11.7 s |
| Time for one dictation of 12 s | 0.06 s | 0.06 s |
| Preparing for the Neural Engine, once per app | 43 s | 97 s, once about 4 minutes |
| Before the first dictation works, meanwhile | waits for it | 3 s |
| Later loads | 0.1 to 0.3 s | 0.2 to 0.3 s |
| Most memory of the process, long recordings | 102 MB | 211 to 237 MB |
| Most memory of the process, short recordings | 60 to 71 MB | 57 MB |
| Size of the model | 615 MB | 656 MB |

The process memory leaves out what the Neural Engine holds itself.

macOS prepares the model again for each app, and may do so after an update. Until it is done, the engine runs on the processor (`Loader`): 0.1 s for a short message, and 3 of 150 short messages came out differently. Core ML loads one model at a time, so the processor version has to load first.

### Length of the pieces

Before the engine listened again to gaps. int8, on the Neural Engine, except 120 s, which ran on the GPU.

| Piece | English | French | Encoder, per piece | First load |
|---|---:|---:|---:|---:|
| 15 s | 3.6% | 5.4% | 0.02 s | 55 s |
| 30 s | 2.6% | 4.5% | 0.05 s | 54 s |
| 60 s | not run | not run | 0.14 s | 57 s or more |
| 120 s | 3.4% | 4.5% | 0.26 s | did not finish within the time we gave it |
| Whole, float32, RTX 5070 | 3.6% | 3.6% | | |

So the engine uses 15 and 30 s. Longer pieces cost more and were not more accurate. More than 99% of the operations run on the Neural Engine at 15, 30 and 60 s.

### Very short messages

In French, the engine first made more mistakes than FluidAudio in the 41 words we had: 22.0% against 17.1%. That is two words, so we made 120 more messages of one to a few words. Half a second of silence before and after the recording brought the errors there from 21.2% to 11.1%. The engine does this below 5 s; up to 14 s it changed nothing. In English, 30 short messages had no mistake with either engine. Of 56 short statements, 52 end with a period; with FluidAudio, 55.

### Personal Dictionary

Times each word was spelled right:

| | FluidAudio | ParakeetCore |
|---|---:|---:|
| PostgreSQL | 1 of 20 | 12 of 20 |
| bisoprolol | 15 of 20 | 14 of 20 |
| Philippe | 33 of 35 | 32 of 35 |
| Grenoble | 11 of 15 | 14 of 15 |

### Styles

A style is another decoder and joint for the same encoder: 36.3 MB, or 33.4 MB zipped. The layer after the encoder, `encoder_projector`, is part of the joint. The first dictation in a style takes about 0.08 s longer, and going back and forth after that takes no time that we could measure.

`WritingStyle` names a style and its files, `ParakeetRunner.download` fetches it into `styles` in the model's folder, and `use(style:)` takes that folder. If a style is missing or broken, the engine writes in the standard one, and `styleFailed` says so. The apps offer the ones listed in `StyleOption`.

Casual is the sixth version we trained, and Formal the average of the seventh and the eighth. Both are published as [Parakeet Quill](https://huggingface.co/joanfabregat/parakeet-quill). "Do not" for "don't" counts as an error here, so Formal looks worse than it hears. On the Mac, on the Neural Engine. In brackets, the same weights on a GPU, which hears each recording whole.

| | Standard | Casual | Formal |
|---|---:|---:|---:|
| Word errors, the 100 recordings of ACCURACY.md | 4.1% (4.2%) | 3.9% (4.1%) | 5.2% (5.2%) |
| Word errors, very short messages, French (41 words, two voices) | 14.6% (17.1%) | 15.9% (17.1%) | 12.2% (17.1%) |
| Word errors, 88 long recordings, English | 2.7% (3.6%) | 2.6% (3.5%) | 4.1% (5.1%) |
| Word errors, 88 long recordings, French | 4.6% (3.6%) | 4.6% (3.8%) | 4.7% (3.9%) |
| Words missing, long recordings, English / French | 10 / 54 (3 / 44) | 11 / 47 (2 / 44) | 12 / 55 (1 / 69) |
| Longest run of missing words, English / French | 1 / 6 (1 / 5) | 1 / 2 (1 / 2) | 1 / 6 (1 / 24) |
| Short statements that end with a period | 52 of 56 (56) | 0 of 56 (0) | 53 of 56 (55) |
| Short questions that keep their ? | 16 of 16 (16) | 15 of 16 (14) | 16 of 16 (16) |
| Short exclamations that keep their ! | 0 of 8 (2) | 0 of 8 (1) | 0 of 8 (3) |
| Long texts of the short set that end with a period | 25 of 25 (25) | 25 of 25 (25) | 25 of 25 (25) |
| Long recordings that end with a period | 88 of 88 (88) | 87 of 88 (88) | 88 of 88 (88) |
| Long recordings with 45 words or more without a . ? or ! | 2 (0) | 1 (0) | 0 (0) |

Real speech, 1,200 recordings from YODAS-Granary that were kept out of the training. The short messages are the single sentences of up to 20 words that the unmodified model ends with a period.

| | Standard | Casual |
|---|---:|---:|
| Short messages that end with a period, first 600 | 228 of 229 (229) | 15 of 229 (12) |
| Short messages that end with a period, other 600 | 223 of 223 (223) | 24 of 223 (27) |
| Word errors, first 600, English / French | 0.4% / 1.2% | 0.7% / 1.7% |
| Word errors, other 600, English / French | 0.6% / 0.6% | 1.3% / 1.1% |

These word errors count from the text of the unmodified model on the GPU, so they favour the standard style, and only show how much changes. We wanted casual to stay within 0.5 points of standard. In English, the other 600 are at 0.7. We read those differences: most are an "um" left out, another spelling of a name, or words found by listening again to a gap. So we accepted it.

About 9% of real short messages still get their period. Casual writes a single sentence as a short message. A long recording used to be cut so that its last sentence could be on its own, and 4 of 88 lost their period. Now the last piece is at least 10 s, and 1 does.

### Memory

Four recordings of 10 minutes. The engine used to hold three copies of the sound while it read a file; now it reads in small parts. The rest is mostly the number of pieces it works on at once.

| | Memory | Time |
|---|---:|---:|
| FluidAudio | 87 MB | 5.8 s |
| 1 piece at once | 139 MB | 12.7 s |
| 2 pieces at once, as in the engine | 162 MB | 6.6 s |
| 3 pieces at once | 193 MB | 5.7 s |

### iPhone

Not measured. In the iOS simulator the engine builds, loads and transcribes, through `RealModelTests` of `ParakeetCore`. The simulator has no Neural Engine, so this says nothing about speed or memory on an iPhone.
