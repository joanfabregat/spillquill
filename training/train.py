"""Teaches the writing part of Parakeet Ultra one style, on a GPU. The encoder stays as it is.

    python train.py DATA STYLE OUTPUT.pt [--more DATA] [--steps 3000] [--rate 1e-4]

OUTPUT.pt holds only the parts that changed. transcribe.py takes it with --style.
"""

import argparse
import json
import math
import queue
import random
import threading
import time
from collections import Counter
from pathlib import Path

import numpy
import torch
from transformers import AutoModelForTDT, AutoProcessor
from transformers.models.parakeet.modeling_parakeet import ParakeetEncoderModelOutput

import styles
from pieces import join, split
from styles import is_message, longest_stretch
from transcribe import STOCK, STOCK_REVISION, ULTRA, ULTRA_REVISION

PARTS = ("encoder_projector", "decoder", "joint")
# Limits what the loss needs in memory: recordings x encoder steps x pieces of words.
CELLS = 64_000
# How often to show a short question or exclamation. They are rare: seen once each, they lose their mark along with the
# periods.
MARKED = 4
# A text that the formal style changes: more often when the word that has to go is rare, like "gonna", or it stays.
REWRITTEN, RARE, SEEN = 3, 12, 1200


def lacks_marks(text: str) -> bool:
    """Speech that the unmodified model wrote without the marks it needs. Learned, it spreads to other long texts."""
    return longest_stretch(text) >= 45 or len(text.split()) > 12 and not set(text) & set(".?!…")


def repeats(entries: list[dict]) -> list[dict]:
    """The texts that the formal style changes, as many times as they should come on top of the first."""
    changed = [(entry, set(entry["text"].lower().split()) - set(entry["formal"].lower().split()))
               for entry in entries if entry["formal"] != entry["text"]]
    count = Counter(word for _, gone in changed for word in gone)
    return [entry for entry, gone in changed
            for _ in range(max([REWRITTEN, *(min(RARE, SEEN // count[word]) for word in gone)]) - 1)]


def batches(entries: list[dict], chance: random.Random):
    while True:
        chance.shuffle(entries)
        for start in range(0, len(entries), 2048):
            group = sorted(entries[start:start + 2048], key=lambda entry: entry["length"])
            ready, batch, steps, pieces = [], [], 0, 0
            for entry in group:
                longer, more = max(steps, entry["length"]), max(pieces, len(entry["labels"]) + 1)
                if batch and (len(batch) == 64 or (len(batch) + 1) * longer * more > CELLS):
                    ready.append(batch)
                    batch, longer, more = [], entry["length"], len(entry["labels"]) + 1
                batch.append(entry)
                steps, pieces = longer, more
            ready.append(batch)
            chance.shuffle(ready)
            yield from ready


def tensors(batch: list[dict], heard: list[numpy.ndarray], blank: int, pad: int) -> tuple[torch.Tensor, ...]:
    longest, most = max(entry["length"] for entry in batch), max(len(entry["labels"]) for entry in batch)
    states = torch.zeros(len(batch), longest, 1024)
    mask = torch.zeros(len(batch), longest, dtype=torch.long)
    targets = torch.full((len(batch), most), pad)
    given = torch.full((len(batch), most + 1), pad)
    for row, entry in enumerate(batch):
        length, ids = entry["length"], torch.tensor(entry["labels"])
        sound = numpy.concatenate([heard[folder][start:start + count] for folder, start, count in entry["parts"]])
        states[row, :length] = torch.from_numpy(sound.astype("float32"))
        mask[row, :length] = 1
        targets[row, :len(ids)] = ids
        given[row, 0], given[row, 1:len(ids) + 1] = blank, ids
    return tuple(tensor.pin_memory() for tensor in (states, mask, targets, given))


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("data", type=Path)
    parser.add_argument("style", choices=("casual", "formal"))
    parser.add_argument("output", type=Path)
    parser.add_argument("--more", type=Path, nargs="*", default=[], help="other folders that prepare.py made")
    parser.add_argument("--marked", type=int, default=MARKED)
    parser.add_argument("--short", type=int, default=1, help="how often to show each short message")
    parser.add_argument("--steps", type=int, default=3000)
    parser.add_argument("--rate", type=float, default=1e-4)
    arguments = parser.parse_args()

    torch.manual_seed(0)
    chance = random.Random(0)
    tokenizer = AutoProcessor.from_pretrained(STOCK, revision=STOCK_REVISION).tokenizer
    model = AutoModelForTDT.from_pretrained(ULTRA, revision=ULTRA_REVISION, dtype=torch.float32)
    del model.encoder
    model = model.to("cuda").train()
    blank, pad = model.config.blank_token_id, model.config.pad_token_id
    entries, heard = [], []
    for folder in (arguments.data, *arguments.more):
        with (folder / "texts.jsonl").open(encoding="utf-8") as file:
            for entry in map(json.loads, file):
                entries.append(entry | {"parts": [(len(heard), entry["start"], entry["length"])]})
        heard.append(numpy.memmap(folder / "heard.bin", dtype="float16", mode="r").reshape(-1, 1024))
    total = len(entries)
    entries = [entry for entry in entries if not lacks_marks(entry["text"])]
    print(f"{total - len(entries)} of {total} texts left out for their missing marks", flush=True)
    for entry in entries:
        entry["labels"] = split(tokenizer, entry[arguments.style])
    lost = sum(join(tokenizer, entry["labels"]) != " ".join(entry[arguments.style].split()) for entry in entries)
    if lost:
        raise SystemExit(f"{lost} texts change when they are split into pieces")
    before = len(entries)
    entries = [entry for entry in entries if entry["labels"] and entry["length"] * (len(entry["labels"]) + 1) <= CELLS]
    print(f"{before - len(entries)} recordings left out because they are too large", flush=True)
    marked = [entry for entry in entries if is_message(entry["text"]) and entry["text"].endswith(("?", "!"))]
    changed = sum(entry[arguments.style] != entry["text"] for entry in entries)
    print(f"{arguments.style}: {len(entries)} recordings, {changed} with a text that changes, "
          f"{len(marked)} short with ? or !", flush=True)
    short = [entry for entry in entries if is_message(entry["text"]) and entry["text"].endswith(".")]
    entries += short * (arguments.short - 1)
    entries += marked * (arguments.marked - 1) + (repeats(entries) if arguments.style == "formal" else [])

    optimizer = torch.optim.AdamW(model.parameters(), lr=arguments.rate, weight_decay=0.01)
    warm = min(200, arguments.steps // 10)
    schedule = torch.optim.lr_scheduler.LambdaLR(optimizer, lambda step: min(1, (step + 1) / warm) * (
        0.05 + 0.95 * (1 + math.cos(math.pi * min(1, step / arguments.steps))) / 2))
    # Another thread reads the next recordings while the GPU works.
    waiting = queue.Queue(maxsize=8)

    def read() -> None:
        for batch in batches(entries, chance):
            waiting.put(tensors(batch, heard, blank, pad))

    threading.Thread(target=read, daemon=True).start()
    start, total = time.perf_counter(), 0.0
    for step in range(1, arguments.steps + 1):
        states, mask, targets, given = (tensor.to("cuda", non_blocking=True) for tensor in waiting.get(timeout=300))
        encoded = ParakeetEncoderModelOutput(last_hidden_state=states, attention_mask=mask)
        encoded.pooler_output = model.encoder_projector(states)
        loss = model(encoder_outputs=encoded, decoder_input_ids=given, labels=targets).loss
        loss.backward()
        torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
        optimizer.step()
        optimizer.zero_grad(set_to_none=True)
        schedule.step()
        total += loss.item()
        if step % 100 == 0 or step == 10:
            print(f"{step}: loss {total / (step % 100 or 100):.4f}, {time.perf_counter() - start:.0f} s", flush=True)
            total = 0.0 if step % 100 == 0 else total
    parts = {name: weight.cpu() for name, weight in model.state_dict().items() if name.startswith(PARTS)}
    # Under its real name only when it is complete.
    unfinished = arguments.output.with_suffix(".part")
    torch.save(parts, unfinished)
    unfinished.replace(arguments.output)
    print(f"{arguments.output}: {torch.cuda.max_memory_allocated() / 1e9:.1f} GB at most")


if __name__ == "__main__":
    main()
