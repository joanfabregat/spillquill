"""Transcribes the long recordings on a CPU with several piece lengths, in float32 or with int8 weights.

    python cuts.py MOBIUS HF_FOLDER RECORDINGS OUTPUT_FOLDER float|int8 SHARD/SHARDS LIMIT...    (seconds, 0 is whole)
"""

import csv
import sys
import time
from pathlib import Path

mobius, weights, recordings, output = map(Path, sys.argv[1:5])
sys.path[:0] = [str(mobius / "models/stt/parakeet-tdt-v3-0.6b/coreml"), str(mobius / "models/stt/parakeet-redux/coreml")]

import nemo.collections.asr as nemo_asr
import numpy as np
import soundfile
import soxr
import torch
from individual_components import DecoderWrapper, JointWrapper
from redux_weights import load_into_nemo

kind, (shard, shards), limits = sys.argv[5], map(int, sys.argv[6].split("/")), list(map(int, sys.argv[7:]))
RATE, BLANK = 16_000, 8192
torch.set_num_threads(3)
model = nemo_asr.models.EncDecRNNTBPEModel.from_pretrained("nvidia/parakeet-tdt-0.6b-v3", map_location="cpu").eval()
load_into_nemo(model, weights, verbose=False)
if kind == "int8":
    with torch.no_grad():
        for module in model.encoder.modules():
            weight = getattr(module, "weight", None)
            if isinstance(module, (torch.nn.Linear, torch.nn.Conv1d, torch.nn.Conv2d)) and weight.numel() > 2048:
                scale = weight.abs().amax(dim=tuple(range(1, weight.dim())), keepdim=True).clamp_min(1e-12) / 127
                weight.copy_((weight / scale).round().clamp(-127, 127) * scale)
model.decoder._rnnt_export = True
decoder, joint = DecoderWrapper(model.decoder), JointWrapper(model.joint)


def pieces(audio, limit):
    """The same cuts as the Swift program: the quietest 240 ms in the last third."""
    start, step, width = 0, RATE // 50, 12
    while limit and len(audio) - start > limit:
        first = start + limit * 2 // 3
        count = (limit - step - limit * 2 // 3 + step - 1) // step
        energy = (audio[first:first + count * step].reshape(count, step) ** 2).sum(1)
        sums = np.convolve(energy, np.ones(width), "valid")
        best = len(sums) - 1 - int(np.argmin(sums[::-1]))
        cut = first + (best + width // 2) * step
        yield audio[start:cut]
        start = cut
    yield audio[start:]


def tokens(audio):
    mel, length = model.preprocessor(input_signal=torch.from_numpy(audio.copy())[None], length=torch.tensor([len(audio)]))
    encoded, frames = model.encoder(audio_signal=mel, length=length)
    h = c = torch.zeros(2, 1, 640)
    one = torch.tensor([1])
    prediction, h, c = decoder(torch.tensor([[BLANK]]), one, h, c)
    frame = symbols = 0
    result = []
    while frame < int(frames[0]):
        logits = joint(encoded[:, :, frame:frame + 1], prediction[:, :, :1]).flatten()
        token, duration = int(logits[:BLANK + 1].argmax()), int(logits[BLANK + 1:].argmax())
        if token == BLANK:
            frame, symbols = frame + max(duration, 1), 0
            continue
        result.append(token)
        prediction, h, c = decoder(torch.tensor([[token]]), one, h, c)
        symbols = symbols + 1 if duration == 0 else 0
        frame += duration
        if symbols >= 10:
            frame, symbols = frame + 1, 0
    return result


rows = list(csv.DictReader((recordings / "list.tsv").open(encoding="utf-8"), delimiter="\t", quoting=csv.QUOTE_NONE))
lengths = {row["file"]: soundfile.info(recordings / row["file"]).duration for row in rows}
order = sorted(lengths, key=lengths.get, reverse=True)[shard::shards]
lines = {limit: [] for limit in limits}
start = time.time()
with torch.no_grad():
    for name in order:
        audio, rate = soundfile.read(recordings / name, dtype="float32", always_2d=True)
        audio = soxr.resample(audio[:, 0], rate, RATE) if rate != RATE else audio[:, 0]
        done = {}
        for limit in limits:
            key = tuple(len(piece) for piece in pieces(audio, limit * RATE))
            if key not in done:
                texts = [model.tokenizer.ids_to_text(tokens(piece)) for piece in pieces(audio, limit * RATE)]
                done[key] = " ".join(" ".join(texts).split())
            lines[limit].append(f"{name}\t{done[key]}")
for limit in limits:
    (output / f"{kind}-{limit}.{shard}.part").write_text("\n".join(lines[limit]) + "\n", encoding="utf-8")
print(kind, shard, "done in", round(time.time() - start), "s")
