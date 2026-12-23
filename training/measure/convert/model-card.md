---
license: cc-by-4.0
base_model: moondream/parakeet-ultra
base_model_relation: quantized
pipeline_tag: automatic-speech-recognition
library_name: coreml
tags:
  - coreml
  - parakeet
  - speech-recognition
---

# Parakeet Ultra for Core ML

[Parakeet Ultra](https://huggingface.co/moondream/parakeet-ultra), converted to Core ML for [SpillQuill](https://github.com/joanfabregat/spillquill), a dictation app. The model was not trained further.

## Credits and license

Parakeet Ultra is by Moondream, trained from NVIDIA's [parakeet-tdt-0.6b-v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3). Both are under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), and so are these files. NVIDIA and Moondream have not endorsed this version. It was converted with the help of [möbius](https://github.com/FluidInference/mobius).

## What was changed

- The model was converted to compiled Core ML models (`.mlmodelc`).
- The encoder's weights were reduced to 8 bits. The decoder and the joint use 16-bit numbers.
- The encoder accepts pieces of 15 or 30 seconds, as the functions `s15` and `s30`, which share one copy of the weights.

## Files

| File | Role |
|---|---|
| `Preprocessor_15.mlmodelc`, `Preprocessor_30.mlmodelc` | Turn 16 kHz mono sound into the encoder's input |
| `Encoder.mlmodelc` | Listens to the sound |
| `Decoder.mlmodelc`, `JointDecisionv3.mlmodelc` | Write the text |
| `parakeet_v3_vocab.json` | The pieces of words the model writes with |

The files are laid out for SpillQuill's own engine. Other programs that run Parakeet on Core ML may not accept them.
