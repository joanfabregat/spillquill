"""Exports the two small parts of Parakeet Ultra that write the text, the decoder and the joint, for one style.

    python export_style.py MOBIUS HF_FOLDER OUTPUT_FOLDER [STYLE.pt]

STYLE.pt comes from training/train.py. Without it, these are the parts of the model itself. The encoder is not touched:
encoder_projector, which a style changes too, is the first layer of the joint.
"""

import sys
from pathlib import Path

mobius, weights, output, *style = sys.argv[1:]
sys.path.insert(0, str(Path(mobius) / "models/stt/parakeet-redux/coreml"))

import export_decoder_joint as exporter
import torch
from redux_weights import hf_to_nemo_name

load_model = exporter.load_into_nemo


def load(model, folder):
    result = load_model(model, folder, verbose=False)
    if style:
        parts = {hf_to_nemo_name(key): value.float() for key, value in torch.load(style[0], weights_only=True).items()}
        wanted = {key for key in model.state_dict() if key.startswith(("decoder.", "joint."))}
        if set(parts) != wanted:
            raise SystemExit(f"The style does not fit: {sorted(set(parts) ^ wanted)}")
        before = model.state_dict()
        for key, value in parts.items():
            print(f"{key:45} changed by at most {(before[key] - value).abs().max():.4f}")
        model.load_state_dict(parts, strict=False)
    return result


exporter.load_into_nemo = load
# Its last step runs the parts, which only works on a Mac. They are saved by then.
exporter.ct.models.MLModel.predict = lambda *_: sys.exit(0)
sys.argv = ["export", "--hf-dir", weights, "--out", output, "--name", "ultra"]
exporter.main()
