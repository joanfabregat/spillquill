"""Joins the test recordings into long ones, from 20 seconds to 10 minutes. Needs only Python itself.

    python long.py RECORDINGS OUTPUT

Each length exists with pauses between the texts and without any. Every run gives the same files.
"""

import array
import csv
import sys
import wave
from pathlib import Path

# Seconds, and how many recordings of that length to make per language and kind of pause.
LENGTHS = {20: 6, 30: 6, 60: 4, 120: 3, 300: 2, 600: 1}
PAUSES = {"pauses": 0.7, "tight": 0.05}
SETS = ("clean", "voice", "fan", "rumble")
QUIET = 0.01


def load(path: Path) -> tuple[array.array, int]:
    with wave.open(str(path)) as file:
        if file.getsampwidth() != 2 or file.getnchannels() != 1:
            raise SystemExit(f"{path.name} is not 16-bit mono")
        return array.array("h", file.readframes(file.getnframes())), file.getframerate()


def trim(samples: array.array) -> array.array:
    """Cuts the silence at both ends."""
    limit = QUIET * max(map(abs, samples))
    loud = [index for index, sample in enumerate(samples) if abs(sample) > limit]
    return samples[loud[0]:loud[-1] + 1]


def main() -> None:
    source, output = map(Path, sys.argv[1:])
    output.mkdir(parents=True, exist_ok=True)
    with (source / "list.tsv").open(encoding="utf-8") as file:
        rows = list(csv.DictReader(file, delimiter="\t", quoting=csv.QUOTE_NONE))
    lines = ["file\tset\tlanguage\tformal\tcasual"]
    for language in ("en", "fr"):
        texts = [row for name in SETS for row in rows if row["set"] == name and row["language"] == language]
        clips = []
        rate = 0
        for row in texts:
            samples, rate = load(source / row["file"])
            clips.append((trim(samples), row["formal"]))
        for pause, gap in PAUSES.items():
            silence = array.array("h", bytes(2 * int(gap * rate)))
            position = 0
            for length, count in LENGTHS.items():
                for number in range(count):
                    joined, said = array.array("h"), []
                    # Stops at the text that comes closest to the length, but never before two texts are joined.
                    while len(said) < 2 or len(joined) + len(clips[position % len(clips)][0]) / 2 < length * rate:
                        samples, text = clips[position % len(clips)]
                        joined += silence + samples if said else samples
                        said.append(text)
                        position += 1
                    name = f"{language}-{length:03}-{pause}-{number}.wav"
                    with wave.open(str(output / name), "wb") as file:
                        file.setnchannels(1)
                        file.setsampwidth(2)
                        file.setframerate(rate)
                        file.writeframes(joined.tobytes())
                    lines.append("\t".join((name, f"{length:03}-{pause}", language, " ".join(said), "")))
    (output / "list.tsv").write_text("\n".join(lines) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
