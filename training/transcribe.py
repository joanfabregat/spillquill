"""Transcribes every recording in a list.tsv with Parakeet, on a GPU when there is one.

    python transcribe.py RECORDINGS OUTPUT.tsv [--model FOLDER_OR_NAME] [--batch 16] [--int8]

Writes one line per recording: file name, tab, transcript.
"""

import argparse
import csv
import time
from pathlib import Path

import soundfile
import soxr
import torch
from transformers import AutoModelForTDT, AutoProcessor, GenerationConfig

ULTRA = "moondream/parakeet-ultra"
ULTRA_REVISION = "73175eb7aeb0d82f1e2a6b53b3aabc10a90bcd0b"
# Ultra ships no processor or generation settings. It uses the ones of the model it was made from.
STOCK = "nvidia/parakeet-tdt-0.6b-v3"
STOCK_REVISION = "541d1f99c6b0c3cd0b11a95167540bb8edefd82b"
SAMPLE_RATE = 16_000


def load(path: Path):
    samples, rate = soundfile.read(path, dtype="float32", always_2d=True)
    samples = samples[:, 0]
    return samples if rate == SAMPLE_RATE else soxr.resample(samples, rate, SAMPLE_RATE)


def compress(encoder: torch.nn.Module) -> None:
    """Rounds the weights to 8 bits, one scale per channel, as in the Core ML version of the app."""
    with torch.no_grad():
        for module in encoder.modules():
            if isinstance(module, (torch.nn.Linear, torch.nn.Conv1d, torch.nn.Conv2d)) and module.weight.numel() > 2048:
                weight = module.weight
                scale = weight.abs().amax(dim=tuple(range(1, weight.dim())), keepdim=True).clamp_min(1e-12) / 127
                weight.copy_((weight / scale).round().clamp(-127, 127) * scale)


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("recordings", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--model", default=ULTRA)
    parser.add_argument("--batch", type=int, default=16)
    parser.add_argument("--style", type=Path, help="the parts that train.py made")
    parser.add_argument("--int8", action="store_true", help="compress the encoder as in the app")
    arguments = parser.parse_args()

    device = "cuda" if torch.cuda.is_available() else "cpu"
    revision = {ULTRA: ULTRA_REVISION, STOCK: STOCK_REVISION}.get(arguments.model)
    processor = AutoProcessor.from_pretrained(STOCK, revision=STOCK_REVISION)
    model, report = AutoModelForTDT.from_pretrained(
        arguments.model, revision=revision, dtype=torch.float32, output_loading_info=True
    )
    # The voice detector that comes with Ultra is not part of this model, and may be left out. Nothing else may.
    unexpected = [key for key in report["unexpected_keys"] if not key.startswith("vad_head.")]
    if report["missing_keys"] or report["mismatched_keys"] or unexpected:
        raise SystemExit(f"The weights do not fit: {report}")
    model.generation_config = GenerationConfig.from_pretrained(STOCK, revision=STOCK_REVISION)
    if arguments.style:
        found = model.load_state_dict(torch.load(arguments.style, weights_only=True), strict=False)
        if found.unexpected_keys or any(not key.startswith("encoder.") for key in found.missing_keys):
            raise SystemExit(f"The style does not fit: {found}")
    if arguments.int8:
        compress(model.encoder)
    model = model.to(device).eval()

    with (arguments.recordings / "list.tsv").open(encoding="utf-8") as file:
        names = [row["file"] for row in csv.DictReader(file, delimiter="\t", quoting=csv.QUOTE_NONE)]
    audio = {name: load(arguments.recordings / name) for name in names}
    names.sort(key=lambda name: len(audio[name]))

    texts: dict[str, str] = {}
    start = time.perf_counter()
    with torch.inference_mode():
        for index in range(0, len(names), arguments.batch):
            batch = names[index:index + arguments.batch]
            inputs = processor([audio[name] for name in batch], sampling_rate=SAMPLE_RATE)
            inputs = inputs.to(device, dtype=model.dtype)
            output = model.generate(**inputs, return_dict_in_generate=True)
            decoded = processor.decode(output.sequences, skip_special_tokens=True)
            texts |= {name: " ".join(text.split()) for name, text in zip(batch, decoded, strict=True)}
    seconds = time.perf_counter() - start

    arguments.output.parent.mkdir(parents=True, exist_ok=True)
    arguments.output.write_text("".join(f"{name}\t{texts[name]}\n" for name in sorted(texts)), encoding="utf-8")
    minutes = sum(map(len, audio.values())) / SAMPLE_RATE / 60
    print(f"{len(texts)} recordings, {minutes:.1f} minutes, in {seconds:.1f} s on {device}")
    if device == "cuda":
        print(f"{torch.cuda.get_device_name()}, {torch.cuda.max_memory_allocated() / 1e9:.1f} GB at most")


if __name__ == "__main__":
    main()
