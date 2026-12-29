"""Cuts long recordings into pieces the way the app does (ParakeetCore's Cutter), and counts pieces that lost their marks.

    python cut.py RECORDINGS OUTPUT             makes the pieces
    python cut.py --score TRANSCRIPTS.tsv ...   counts the ones with a long stretch without . ? or !
"""

import csv
import sys
from pathlib import Path

from styles import longest_stretch

RATE, STEP, PAUSE = 16_000, 320, 12
LIMIT, OVERLAP = 30 * RATE, RATE
# Words in a row without a . ? or !, from which something is wrong in these texts.
LONG = 45


def pieces(samples):
    """The first and last sample of each piece."""
    import numpy

    def loudness(part):
        count = len(part) // STEP
        return numpy.sqrt((part[:count * STEP].reshape(count, STEP) ** 2).mean(1))

    start = 0
    while len(samples) - start > LIMIT:
        last = min(start + LIMIT - OVERLAP, len(samples) // STEP * STEP - LIMIT // 3)
        first = last - (LIMIT // 3 - OVERLAP)
        sums = numpy.convolve(loudness(samples[first:last]), numpy.ones(PAUSE), "valid")
        best = len(sums) - 1 - int(numpy.argmin(sums[::-1]))
        cut = first + (best + PAUSE // 2) * STEP
        usual = numpy.sort(loudness(samples[start:last]))
        is_pause = sums[best] / PAUSE <= 0.25 * usual[len(usual) * 3 // 4]
        yield start, cut if is_pause else cut + OVERLAP
        start = cut if is_pause else cut - OVERLAP
    yield start, len(samples)


def main() -> None:
    if sys.argv[1] == "--score":
        for path in map(Path, sys.argv[2:]):
            texts = dict(line.split("\t", 1) for line in path.read_text(encoding="utf-8").splitlines())
            bad = [name for name, text in texts.items() if longest_stretch(text) >= LONG]
            plain = [name for name, text in texts.items() if len(text.split()) > 12 and not set(text) & set(".?!…")]
            print(f"{path.stem}: {len(bad)} of {len(texts)} pieces have {LONG} words or more without a mark, "
                  f"{len(plain)} have no mark at all: {' '.join(sorted(bad))}")
        return

    import soundfile

    from transcribe import load

    source, output = map(Path, sys.argv[1:])
    output.mkdir(parents=True, exist_ok=True)
    with (source / "list.tsv").open(encoding="utf-8") as file:
        rows = list(csv.DictReader(file, delimiter="\t", quoting=csv.QUOTE_NONE))
    lines = ["file\tlanguage"]
    for row in rows:
        samples = load(source / row["file"])
        for number, (start, end) in enumerate(pieces(samples)):
            name = f"{Path(row['file']).stem}.{number:02}.wav"
            soundfile.write(output / name, samples[start:end], RATE, subtype="PCM_16")
            lines.append(f"{name}\t{row['language']}")
    (output / "list.tsv").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"{len(rows)} recordings, {len(lines) - 1} pieces")


if __name__ == "__main__":
    main()
