"""Scores a style on the real recordings that prepare.py set aside. Needs only Python itself.

    python score_styles.py DATA/check TRANSCRIPTS.tsv [MORE.tsv ...]
"""

import csv
import sys
from pathlib import Path

from score import error_rate, share


def main() -> None:
    folder, *files = map(Path, sys.argv[1:])
    with (folder / "list.tsv").open(encoding="utf-8") as file:
        rows = list(csv.DictReader(file, delimiter="\t", quoting=csv.QUOTE_NONE))
    columns = []
    for path in files:
        texts = dict(line.split("\t", 1) for line in path.read_text(encoding="utf-8").splitlines())
        lines = []
        for language in ("en", "fr"):
            for kind in ("message", "longer"):
                group = [(row, texts[row["file"]]) for row in rows if (row["language"], row["set"]) == (language, kind)]
                said = [text for row, text in group if row["formal"].endswith(".")]
                asked = [text for row, text in group if row["formal"].endswith("?")]
                name = f"{kind}, {language}"
                lines.append((f"Ends with a period, {name}", share([text.endswith(".") for text in said])))
                lines.append((f"Keeps its ?, {name}", share([text.endswith("?") for text in asked])))
                for style in ("casual", "formal"):
                    pairs = [(row[style], text) for row, text in group]
                    lines.append((f"Word errors against {style}, {name}", error_rate(pairs)))
                    same = [a.replace("’", "'") == b.replace("’", "'") for a, b in pairs]
                    lines.append((f"Exactly the {style} text, {name}", share(same)))
        columns.append(lines)
    print(" " * 48 + "".join(f"{path.stem:>16}" for path in files))
    for entries in zip(*columns, strict=True):
        print(f"{entries[0][0]:48}" + "".join(f"{value:>16}" for _, value in entries))


if __name__ == "__main__":
    main()
