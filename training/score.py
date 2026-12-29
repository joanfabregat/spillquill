"""Scores transcripts of the recordings made by scripts/make-benchmark-recordings.swift. Needs only Python itself.

    python score.py RECORDINGS TRANSCRIPTS.tsv [MORE.tsv ...]
"""

import csv
import re
import sys
from collections import defaultdict
from pathlib import Path

CONDITIONS = ("clean", "fan", "rumble", "voice", "quiet", "short")
# Numbers count as right in words and in digits.
NUMBERS = {
    "thirty": "30", "fourteenth": "14th", "two": "2", "three": "3", "six": "6", "deux": "2", "huit": "8",
    "dix": "10", "quatorze": "14",
}


def words(text: str) -> list[str]:
    text = text.lower().replace("’", "'")
    text = text.replace("one hundred and forty two over eighty eight", "142 88")
    text = re.sub(r"\b142 ?(?:over|/) ?88\b", "142 88", text)
    text = re.sub(r"\b(\d+) ?h\b", r"\1 heures", text)
    return [NUMBERS.get(word, word) for word in re.findall(r"\w+", text)]


def distance(expected: list[str], heard: list[str]) -> int:
    """How many words are missing, added or wrong."""
    row = list(range(len(heard) + 1))
    for i, a in enumerate(expected, 1):
        following = [i]
        for j, b in enumerate(heard, 1):
            following.append(min(row[j] + 1, following[-1] + 1, row[j - 1] + (a != b)))
        row = following
    return row[-1]


def error_rate(pairs: list[tuple[str, str]]) -> str:
    errors = sum(distance(words(a), words(b)) for a, b in pairs)
    return f"{100 * errors / sum(len(words(a)) for a, _ in pairs):.1f}%"


def share(values: list[bool]) -> str:
    return f"{sum(values)}/{len(values)}"


def report(rows: list[dict[str, str]], texts: dict[str, str]) -> list[tuple[str, str]]:
    missing = [row["file"] for row in rows if row["file"] not in texts]
    if missing:
        raise SystemExit(f"{len(missing)} transcripts are missing, such as {missing[0]}")
    sets = defaultdict(list)
    for row in rows:
        sets[row["set"]].append((row, texts[row["file"]]))
    lines = []
    noisy = [pair for name in ("clean", "fan", "rumble", "voice") for pair in sets[name]]
    lines.append(("Word errors, the 100 of ACCURACY.md", error_rate([(row["formal"], text) for row, text in noisy])))
    for name in CONDITIONS:
        for language in ("en", "fr"):
            pairs = [(row["formal"], text) for row, text in sets[name] if row["language"] == language]
            lines.append((f"Word errors, {name}, {language}", error_rate(pairs)))
    short = sets["short"]
    statements = [text for row, text in short if row["formal"].endswith(".")]
    lines.append(("Short statements that end with a period", share([text.endswith(".") for text in statements])))
    for mark in "?!":
        marked = [text for row, text in short if row["formal"].endswith(mark)]
        lines.append((f"Short messages that keep their {mark}", share([text.endswith(mark) for text in marked])))
    lines.append(("Long texts that end with a period", share([text.endswith(".") for _, text in sets["clean"]])))
    for style in ("formal", "casual"):
        for language in ("en", "fr"):
            pairs = [(row[style], text) for row, text in sets["style"] if row["language"] == language]
            lines.append((f"Word errors against the {style} text, {language}", error_rate(pairs)))
            same = [" ".join(a.split()) == b.replace("’", "'") for a, b in pairs]
            lines.append((f"Exactly the {style} text, {language}", share(same)))
    return lines


def main() -> None:
    folder, *files = map(Path, sys.argv[1:])
    with (folder / "list.tsv").open(encoding="utf-8") as file:
        rows = list(csv.DictReader(file, delimiter="\t", quoting=csv.QUOTE_NONE))
    reports = []
    for path in files:
        lines = path.read_text(encoding="utf-8").splitlines()
        texts = {name: text for name, _, text in (line.partition("\t") for line in lines)}
        reports.append(report(rows, texts))
    print(" " * 44 + "".join(f"{path.stem:>16}" for path in files))
    for entries in zip(*reports, strict=True):
        print(f"{entries[0][0]:44}" + "".join(f"{value:>16}" for _, value in entries))


if __name__ == "__main__":
    main()
