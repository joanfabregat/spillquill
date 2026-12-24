"""Transcribes recordings with NVIDIA's two Nemotron models, to compare them with Parakeet.

    python nemotron.py streaming RECORDINGS OUTPUT.tsv     Nemotron 3.5 Streaming, 1.12 s behind. Needs transformers.
    python nemotron.py whole RECORDINGS OUTPUT.tsv         Nemotron Unified, whole recordings. Needs nemo_toolkit[asr].
    python nemotron.py manifest RECORDINGS OUTPUT.json     The list that NeMo's own streaming script reads.
    python nemotron.py collect OUTPUT.json OUTPUT.tsv      What that script wrote.
"""

import csv
import json
import sys
from pathlib import Path

STREAMING = "nvidia/nemotron-3.5-asr-streaming-0.6b"
STREAMING_REVISION = "ea30d66debe3740a08b573244286791d423d6b3e"
UNIFIED = "nvidia/nemotron-labs-unified-asr-0.6b"


def rows(folder: Path) -> list[dict[str, str]]:
    with (folder / "list.tsv").open(encoding="utf-8") as file:
        return list(csv.DictReader(file, delimiter="\t", quoting=csv.QUOTE_NONE))


def save(path: Path, texts: dict[str, str]) -> None:
    path.write_text("".join(f"{name}\t{' '.join(texts[name].split())}\n" for name in sorted(texts)), encoding="utf-8")
    print(f"{path.name}: {len(texts)} transcripts, {sum(not text.strip() for text in texts.values())} empty")


def in_steps(model, processor, audio, language: str) -> str:
    """Hears the recording in steps of 1.12 s, as if it came from a microphone."""
    import numpy

    # Silence at the end, so that the last words are in a full step.
    audio = numpy.concatenate([audio, numpy.zeros(2 * processor.num_samples_per_audio_chunk, dtype=audio.dtype)])
    settings = {"sampling_rate": processor.feature_extractor.sampling_rate, "is_streaming": True}
    settings |= {"language": language, "return_tensors": "pt"}
    first = processor(audio[:processor.num_samples_first_audio_chunk], is_first_audio_chunk=True, **settings)
    first = first.to("cuda", dtype=model.dtype)

    def steps():
        frames = processor.num_mel_frames_first_audio_chunk
        yield first.input_features[:, :frames, :]
        hop, window = processor.feature_extractor.hop_length, processor.feature_extractor.n_fft
        while (start := frames * hop - window // 2) + processor.num_samples_per_audio_chunk < len(audio):
            part = audio[start:start + processor.num_samples_per_audio_chunk]
            yield processor(part, is_first_audio_chunk=False, **settings).to("cuda", dtype=model.dtype).input_features
            frames += processor.num_mel_frames_per_audio_chunk

    result = model.generate(**{**first, "input_features": steps()}, return_dict_in_generate=True)
    text = processor.decode(result.sequences, skip_special_tokens=True)
    return text if isinstance(text, str) else text[0]


def streaming(folder: Path, output: Path) -> None:
    import torch
    from transformers import AutoModelForRNNT, AutoProcessor

    from transcribe import SAMPLE_RATE, load

    processor = AutoProcessor.from_pretrained(STREAMING, revision=STREAMING_REVISION)
    model = AutoModelForRNNT.from_pretrained(STREAMING, revision=STREAMING_REVISION, dtype=torch.float32)
    model = model.to("cuda").eval()
    processor.set_num_lookahead_tokens(13)
    print(f"{processor.streaming_latency_ms} ms behind")
    texts = {}
    same = []
    with torch.inference_mode():
        for index, row in enumerate(rows(folder)):
            audio = load(folder / row["file"])
            # Whole recordings are faster and hear just as little ahead, but the model takes 400 seconds at most.
            if len(audio) > 390 * SAMPLE_RATE:
                texts[row["file"]] = in_steps(model, processor, audio, row["language"])
                continue
            inputs = processor(audio, sampling_rate=SAMPLE_RATE, language=row["language"])
            result = model.generate(**inputs.to("cuda", dtype=model.dtype), return_dict_in_generate=True)
            text = processor.decode(result.sequences, skip_special_tokens=True)
            texts[row["file"]] = text if isinstance(text, str) else text[0]
            if index % 10 == 0:
                stepped = in_steps(model, processor, audio, row["language"])
                same.append(stepped.split() == texts[row["file"]].split())
    print(f"Same text in steps as whole: {sum(same)} of {len(same)}")
    save(output, texts)


def whole(folder: Path, output: Path) -> None:
    import nemo.collections.asr as nemo_asr

    model = nemo_asr.models.ASRModel.from_pretrained(model_name=UNIFIED).to("cuda").eval()
    texts = {}
    for language in ("en", "fr"):
        names = [row["file"] for row in rows(folder) if row["language"] == language]
        found = model.transcribe([str(folder / name) for name in names], target_lang=language, batch_size=1)
        texts |= {name: item.text for name, item in zip(names, found, strict=True)}
    save(output, texts)


def manifest(folder: Path, output: Path) -> None:
    import soundfile

    with output.open("w", encoding="utf-8") as file:
        for row in rows(folder):
            path = (folder / row["file"]).resolve()
            entry = {"audio_filepath": str(path), "duration": soundfile.info(path).duration, "text": row["formal"]}
            file.write(json.dumps(entry | {"lang": row["language"]}) + "\n")


def collect(source: Path, output: Path) -> None:
    entries = [json.loads(line) for line in source.read_text(encoding="utf-8").splitlines()]
    save(output, {Path(entry["audio_filepath"]).name: entry["pred_text"] for entry in entries})


if __name__ == "__main__":
    {"streaming": streaming, "whole": whole, "manifest": manifest, "collect": collect}[sys.argv[1]](
        *map(Path, sys.argv[2:])
    )
