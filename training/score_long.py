"""Scores transcripts of the recordings made by long.py. Needs only Python itself.

    python score_long.py RECORDINGS TRANSCRIPTS.tsv [MORE.tsv ...]

Shows, per length: word errors, words missing and added, and the longest run of missing words.
"""

import csv
import sys
from collections import defaultdict
from pathlib import Path

from score import words


def compare(expected: list[str], heard: list[str]) -> tuple[int, int, int, int]:
    """Wrong, missing and added words, and the longest run of missing ones."""
    rows = [list(range(len(heard) + 1))]
    for i, a in enumerate(expected, 1):
        above, row = rows[-1], [i]
        for j, b in enumerate(heard, 1):
            row.append(min(above[j] + 1, row[-1] + 1, above[j - 1] + (a != b)))
        rows.append(row)
    i, j = len(expected), len(heard)
    wrong = missing = added = run = longest = 0
    while i or j:
        if i and j and rows[i][j] == rows[i - 1][j - 1] + (expected[i - 1] != heard[j - 1]):
            wrong += expected[i - 1] != heard[j - 1]
            i, j, run = i - 1, j - 1, 0
        elif i and rows[i][j] == rows[i - 1][j] + 1:
            i, missing, run = i - 1, missing + 1, run + 1
            longest = max(longest, run)
        else:
            j, added, run = j - 1, added + 1, 0
    return wrong, missing, added, longest


def main() -> None:
    folder, *files = map(Path, sys.argv[1:])
    with (folder / "list.tsv").open(encoding="utf-8") as file:
        rows = list(csv.DictReader(file, delimiter="\t", quoting=csv.QUOTE_NONE))
    for path in files:
        texts = dict(line.split("\t", 1) for line in path.read_text(encoding="utf-8").splitlines())
        groups = defaultdict(list)
        for row in rows:
            said = words(row["formal"])
            result = (len(said), *compare(said, words(texts[row["file"]])))
            for key in (f"{row['language']} {row['set']}", f"{row['language']} all"):
                groups[key].append(result)
        print(f"\n{path.stem:20}{'errors':>8}{'wrong':>8}{'missing':>9}{'added':>7}{'longest gap':>13}")
        for key in sorted(groups):
            said, wrong, missing, added, _ = map(sum, zip(*groups[key], strict=True))
            gap = max(result[4] for result in groups[key])
            rate = 100 * (wrong + missing + added) / said
            print(f"{key:20}{rate:7.1f}%{wrong:8}{missing:9}{added:7}{gap:13}")


if __name__ == "__main__":
    main()
