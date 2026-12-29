"""Writes the casual and formal texts again after a change in styles.py, without preparing the speech again.

    python relabel.py DATA WHAT_THE_UNMODIFIED_MODEL_WRITES_FOR_DATA_CHECK.tsv
"""

import csv
import json
import random
import sys
from pathlib import Path

from styles import casual, formal, is_message


def main() -> None:
    data, written = map(Path, sys.argv[1:])
    entries = [json.loads(line) for line in (data / "texts.jsonl").open(encoding="utf-8")]
    different = []
    for entry in entries:
        before = entry["casual"], entry["formal"]
        entry["casual"], entry["formal"] = (style(entry["text"], entry["language"]) for style in (casual, formal))
        if before != (entry["casual"], entry["formal"]):
            different.append(entry)
    new = data / "texts.new"
    new.write_text("".join(json.dumps(entry, ensure_ascii=False) + "\n" for entry in entries), encoding="utf-8")
    new.replace(data / "texts.jsonl")
    texts = dict(line.split("\t", 1) for line in written.read_text(encoding="utf-8").splitlines())
    path = data / "check" / "list.tsv"
    with path.open(encoding="utf-8") as file:
        rows = list(csv.DictReader(file, delimiter="\t", quoting=csv.QUOTE_NONE))
    lines = ["file\tset\tlanguage\tformal\tcasual"]
    for row in rows:
        text, language = texts[row["file"]], row["language"]
        kind = "message" if is_message(text) else "longer"
        lines.append("\t".join((row["file"], kind, language, formal(text, language), casual(text, language))))
    path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"{len(different)} of {len(entries)} texts changed")
    for language in ("en", "fr"):
        changed = [entry for entry in entries if entry["language"] == language and entry["formal"] != entry["text"]]
        for entry in random.Random(2).sample(changed, 22):
            print(f"{language} | {entry['text'][:150]} | {entry['formal'][:160]}")


if __name__ == "__main__":
    main()
