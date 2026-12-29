"""Makes the training data for the styles, on a GPU: real speech, and what the unmodified model writes for it.

    python prepare.py OUTPUT [more]

The speech is YODAS-Granary (https://huggingface.co/datasets/espnet/yodas-granary, CC BY 3.0). The encoder does not
change in training, so what it hears is kept in OUTPUT/heard.bin instead of the sound. One video in 25 is set aside:
OUTPUT/check holds those recordings, with a list.tsv like the one of the test recordings.
"more" takes other files of the dataset, for a second batch.
"""

import hashlib
import io
import json
import random
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import numpy
import pyarrow.parquet
import soundfile
import torch
from huggingface_hub import hf_hub_download
from transformers import AutoModelForTDT, AutoProcessor, GenerationConfig

from score import distance, words
from styles import casual, formal, is_message
from transcribe import SAMPLE_RATE, STOCK, STOCK_REVISION, ULTRA, ULTRA_REVISION

SOURCE = "espnet/yodas-granary"
SOURCE_REVISION = "969944574ea3f37890beaf67ea651e160cfaf043"
SHARDS = {
    "en": [f"data/en000/asr_only/{number:08}.parquet" for number in range(0, 499, 25)],
    "fr": [f"data/fr000/ast/{number:08}.parquet" for number in range(0, 315, 16)]
    + [f"data/fr000/asr_only/{number:08}.parquet" for number in range(0, 315, 4)],
}
MORE = {
    "en": [f"data/en000/asr_only/{number:08}.parquet" for start in (6, 12, 18) for number in range(start, 499, 25)],
    "fr": [f"data/fr000/ast/{number:08}.parquet" for number in range(8, 315, 16)]
    + [f"data/fr000/asr_only/{number:08}.parquet" for number in range(2, 315, 4)],
}
PER_LANGUAGE = 20_000
CHECKS = 300
SECONDS_PER_BATCH = 240


def clips(shards: list[str], chance: random.Random):
    """Recordings of one sentence or more. One in four is several clips of the same video in a row."""
    def download(shard: str) -> str:
        return hf_hub_download(SOURCE, shard, repo_type="dataset", revision=SOURCE_REVISION)

    for path in ThreadPoolExecutor(4).map(download, shards):
        videos: dict[str, list] = {}
        table = pyarrow.parquet.ParquetFile(path)
        for batch in table.iter_batches(256, columns=["audio", "duration", "text", "original_audio_id", "original_audio_offset"]):
            for row in batch.to_pylist():
                if 0.4 <= row["duration"] <= 25 and row["text"]:
                    videos.setdefault(row["original_audio_id"], []).append(row)
        for video, rows in videos.items():
            rows.sort(key=lambda row: row["original_audio_offset"])
            # One long video must not fill the whole set.
            rows = rows[:200]
            while rows:
                count = chance.randint(2, 5) if chance.random() < 0.25 else 1
                taken, rows = rows[:count], rows[count:]
                sound, text = [], []
                for row in taken:
                    samples, rate = soundfile.read(io.BytesIO(row["audio"]["bytes"]), dtype="float32", always_2d=True)
                    if rate != SAMPLE_RATE or sum(map(len, sound)) + len(samples) > 28 * SAMPLE_RATE:
                        break
                    if sound:
                        sound.append(silence(chance.uniform(0.2, 0.8), chance))
                    sound.append(samples[:, 0])
                    text.append(row["text"])
                if sound:
                    # A dictation starts and ends with a moment of silence, of any length.
                    around = [silence(chance.uniform(0, 0.8), chance) for _ in range(2)]
                    yield video, numpy.concatenate([around[0], *sound, around[1]]), " ".join(text)


def silence(seconds: float, chance: random.Random) -> numpy.ndarray:
    noise = numpy.random.default_rng(chance.getrandbits(32))
    return noise.normal(0, chance.choice([0, 0.0003, 0.001]), int(seconds * SAMPLE_RATE)).astype("float32")


def main() -> None:
    output, shards = Path(sys.argv[1]), MORE if sys.argv[2:] == ["more"] else SHARDS
    (output / "check").mkdir(parents=True, exist_ok=True)
    processor = AutoProcessor.from_pretrained(STOCK, revision=STOCK_REVISION)
    model = AutoModelForTDT.from_pretrained(ULTRA, revision=ULTRA_REVISION, dtype=torch.float32).to("cuda").eval()
    model.generation_config = GenerationConfig.from_pretrained(STOCK, revision=STOCK_REVISION)
    position = 0
    checks = ["file\tset\tlanguage\tformal\tcasual"]
    with (output / "heard.bin").open("wb") as heard, (output / "texts.jsonl").open("w", encoding="utf-8") as texts:
        for language in shards:
            chance = random.Random(language)
            start, kept, dropped, checked, messages, seconds = time.perf_counter(), 0, 0, 0, 0, 0.0
            waiting: list = []
            source = clips(shards[language], chance)
            while kept < PER_LANGUAGE:
                waiting = [clip for _, clip in zip(range(2000), source)]
                if not waiting:
                    break
                waiting.sort(key=lambda clip: len(clip[1]))
                while waiting:
                    longest = len(waiting[-1][1]) / SAMPLE_RATE
                    size = max(1, min(64, int(SECONDS_PER_BATCH / longest)))
                    batch, waiting = waiting[-size:], waiting[:-size]
                    inputs = processor([clip[1] for clip in batch], sampling_rate=SAMPLE_RATE).to("cuda", dtype=model.dtype)
                    with torch.inference_mode():
                        found = model.generate(**inputs, return_dict_in_generate=True)
                        encoded = model.get_audio_features(**inputs)
                    written = processor.decode(found.sequences, skip_special_tokens=True)
                    lengths = encoded.attention_mask.sum(-1).tolist()
                    states = encoded.last_hidden_state.half().cpu().numpy()
                    for (video, sound, given), text, length, state in zip(batch, written, lengths, states, strict=True):
                        text, expected = " ".join(text.split()), words(given)
                        # Where the dataset and the model disagree, one of them is wrong. Better not to learn from that.
                        if not text or not expected or distance(expected, words(text)) > 0.15 * len(expected):
                            dropped += 1
                            continue
                        styles = {"casual": casual(text, language), "formal": formal(text, language)}
                        if int(hashlib.sha256(video.encode()).hexdigest(), 16) % 25 == 0:
                            if checked < CHECKS:
                                name = f"{language}-{checked:03}.wav"
                                soundfile.write(output / "check" / name, sound, SAMPLE_RATE, subtype="PCM_16")
                                kind = "message" if is_message(text) else "longer"
                                checks.append("\t".join((name, kind, language, styles["formal"], styles["casual"])))
                                checked += 1
                            continue
                        heard.write(state[:length].tobytes())
                        entry = {"language": language, "start": position, "length": length, "text": text} | styles
                        texts.write(json.dumps(entry, ensure_ascii=False) + "\n")
                        position += length
                        kept += 1
                        messages += is_message(text)
                        seconds += len(sound) / SAMPLE_RATE
            print(f"{language}: {kept} kept ({messages} messages, {seconds / 3600:.1f} hours), {dropped} dropped, "
                  f"{checked} set aside, in {time.perf_counter() - start:.0f} s", flush=True)
    (output / "check" / "list.tsv").write_text("\n".join(checks) + "\n", encoding="utf-8")
    (output / "ready").touch()


if __name__ == "__main__":
    main()
