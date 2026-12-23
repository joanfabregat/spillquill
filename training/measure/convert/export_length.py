"""Exports the preprocessor and the encoder of Parakeet Ultra for one length, as fp16 and as int8.

    python export_length.py MOBIUS HF_FOLDER OUTPUT SECONDS
"""

import sys
import time
from pathlib import Path

mobius, weights, output, seconds = Path(sys.argv[1]), Path(sys.argv[2]), Path(sys.argv[3]), int(sys.argv[4])
v3 = mobius / "models/stt/parakeet-tdt-v3-0.6b/coreml"
sys.path[:0] = [str(v3), str(mobius / "models/stt/parakeet-redux/coreml")]

import coremltools as ct
import coremltools.optimize.coreml as cto
import nemo.collections.asr as nemo_asr
import numpy as np
import soundfile
import torch
from individual_components import EncoderWrapper, PreprocessorWrapper
from redux_weights import load_into_nemo


def convert(module, inputs, names, precision):
    traced = torch.jit.trace(module, tuple(value for _, value in inputs), strict=False).eval()
    return ct.convert(
        traced,
        convert_to="mlprogram",
        inputs=[ct.TensorType(name=name, shape=tuple(value.shape), dtype=np.float32 if value.is_floating_point() else np.int32)
                for name, value in inputs],
        outputs=[ct.TensorType(name=names[0], dtype=np.float32), ct.TensorType(name=names[1], dtype=np.int32)],
        compute_units=ct.ComputeUnit.CPU_ONLY,
        minimum_deployment_target=ct.target.iOS18,
        compute_precision=precision,
        skip_model_load=True,
    )


torch.set_num_threads(3)
start = time.time()
model = nemo_asr.models.EncDecRNNTBPEModel.from_pretrained("nvidia/parakeet-tdt-0.6b-v3", map_location="cpu").eval()
load_into_nemo(model, weights, verbose=False)
clip, rate = soundfile.read(v3 / "audio/yc_first_minute_16k_15s.wav", dtype="float32", always_2d=True)
assert rate == 16_000
samples = seconds * rate
audio = torch.from_numpy(np.resize(clip[:, 0], samples))[None]
length = torch.tensor([samples], dtype=torch.int32)
preprocessor, encoder = PreprocessorWrapper(model.preprocessor.eval()), EncoderWrapper(model.encoder.eval())
with torch.no_grad():
    mel, mel_length = preprocessor(audio, length)
    mel_length = mel_length.to(torch.int32)
    encoded, encoded_length = encoder(mel, mel_length)
mel, mel_length = mel.clone(), mel_length.clone()
print(seconds, "mel", tuple(mel.shape), "encoder", tuple(encoded.shape), encoded_length.tolist(), flush=True)
np.savez(output / f"reference_{seconds}.npz", audio=audio.numpy(), mel=mel.numpy(), encoder=encoded.numpy())

# Full precision: this part is tiny, and takes the logarithm of very small numbers.
convert(preprocessor, [("audio_signal", audio), ("audio_length", length)], ("mel", "mel_length"), ct.precision.FLOAT32) \
    .save(str(output / f"Preprocessor_{seconds}.mlpackage"))
fp16 = convert(encoder, [("mel", mel), ("mel_length", mel_length)], ("encoder", "encoder_length"), ct.precision.FLOAT16)
fp16.save(str(output / f"fp16_{seconds}.mlpackage"))
print(seconds, "fp16 saved after", round(time.time() - start), "s", flush=True)
int8 = cto.linear_quantize_weights(fp16, config=cto.OptimizationConfig(global_config=cto.OpLinearQuantizerConfig(
    mode="linear_symmetric", dtype="int8", granularity="per_channel", weight_threshold=2048)))
int8.save(str(output / f"int8_{seconds}.mlpackage"))
print(seconds, "done after", round(time.time() - start), "s", flush=True)
