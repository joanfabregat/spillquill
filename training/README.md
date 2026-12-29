# Fine-tuning Parakeet

An experiment for [issue 45](https://github.com/joanfabregat/spillquill/issues/45): teaching Parakeet Ultra a casual and a formal style. Nothing here is part of the app.

The result is [Parakeet Quill](https://huggingface.co/joanfabregat/parakeet-quill), which also holds the training texts with the clips they come from, and a copy of these scripts.

1. `swift scripts/make-benchmark-recordings.swift` makes the test recordings, on a Mac.
2. `baseline.sh` transcribes them on a GPU with `transcribe.py` and scores them with `score.py`.
3. `convert.sh` makes Core ML packages, with the scripts of [möbius](https://github.com/FluidInference/mobius). On a Mac, `xcrun coremlcompiler compile` turns each into the `.mlmodelc` that the app loads. The preprocessor and the word lists stay those of the published model.
4. `measure` transcribes the recordings with the engine of the app. Score that too: the converted model can differ from the one on the GPU, and the engine listens again where a style skips a passage.

The test recordings are never used for training.

## Styles

`styles.sh` does the whole job on a GPU, after `baseline.sh`:

1. `prepare.py` downloads real speech in English and French and keeps the recordings where Parakeet Ultra agrees with the published text. It writes down what the encoder hears, and sets some videos aside for testing.
2. `styles.py` turns each text into a casual and a formal one. These rules only prepare the training texts: the app never uses them.
3. `train.py` teaches one style to the parts that write (projector, decoder and joint). The encoder stays the same, so a style is a file of 73 MB. `pieces.py` splits the texts, because the tokenizer in Transformers loses the space before a number.
4. `transcribe.py --style` listens with a style. `score_styles.py`, `score.py` and `score_long.py` compare it with the unmodified model. `long.py` makes the long recordings.

`NAME`, `STEPS` and the other settings are at the top of `styles.sh`. Casual was trained with `STEPS=6000 MARKED=8 SHORT=2`, Formal with `STEPS=8000 RATE=2e-4`, both with a second batch from `prepare.py styles/more more` as `MORE`. The published Formal is the average of that version and a second one, trained for 12,000 steps with about 24,600 more recordings of informal speech, whose texts are not published yet.

`fleurs.py` measures word errors on [FLEURS](https://huggingface.co/datasets/google/fleurs), people reading, which anyone can download. `transcribe.py --int8` rounds the encoder to 8 bits, as in the app.

After a change in `styles.py`, `relabel.py` writes the texts again without preparing the speech again.

`nemotron.py` and `compare.sh` compared Parakeet with NVIDIA's streaming models, which made more mistakes.

The speech comes from [YODAS-Granary](https://huggingface.co/datasets/espnet/yodas-granary), CC BY 3.0. [Parakeet Ultra](https://huggingface.co/moondream/parakeet-ultra) is CC BY 4.0. A published style must credit both.
