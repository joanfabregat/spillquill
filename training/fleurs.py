"""Measures word errors on FLEURS: real people reading sentences in English and French, with texts checked by people.

    python fleurs.py RECORDINGS                        downloads the test recordings
    python fleurs.py --score RECORDINGS TEXTS.tsv ...  scores what transcribe.py or the app's engine wrote

FLEURS is by Google, CC BY 4.0: https://huggingface.co/datasets/google/fleurs. Nothing of it was used for training.
"""

import csv
import sys
import tarfile
from pathlib import Path

from score import distance, words

SOURCE, REVISION = "google/fleurs", "70bb2e84b976b7e960aa89f1c648e09c59f894dd"
LANGUAGES = {"en": "en_us", "fr": "fr_fr"}


def download(output: Path) -> None:
    from huggingface_hub import hf_hub_download

    output.mkdir(parents=True, exist_ok=True)
    lines = ["file\tlanguage\ttext"]
    for language, code in LANGUAGES.items():
        def get(name: str) -> str:
            return hf_hub_download(SOURCE, f"data/{code}/{name}", repo_type="dataset", revision=REVISION)

        with open(get("test.tsv"), encoding="utf-8") as file:
            texts = {row[1]: " ".join(row[2].split()) for row in csv.reader(file, delimiter="\t", quoting=csv.QUOTE_NONE)}
        with tarfile.open(get("audio/test.tar.gz")) as archive:
            for member in archive:
                name = Path(member.name).name
                if member.isfile() and name in texts:
                    (output / f"{language}-{name}").write_bytes(archive.extractfile(member).read())
                    lines.append(f"{language}-{name}\t{language}\t{texts[name]}")
    (output / "list.tsv").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"{len(lines) - 1} recordings")


def score(folder: Path, files: list[Path]) -> None:
    with (folder / "list.tsv").open(encoding="utf-8") as file:
        rows = list(csv.DictReader(file, delimiter="\t", quoting=csv.QUOTE_NONE))
    for path in files:
        written = dict(line.split("\t", 1) for line in path.read_text(encoding="utf-8").splitlines())
        for language in LANGUAGES:
            pairs = [(words(row["text"]), words(written[row["file"]])) for row in rows if row["language"] == language]
            wrong, said = sum(distance(*pair) for pair in pairs), sum(len(text) for text, _ in pairs)
            print(f"{path.stem:24}{language}  {100 * wrong / said:5.2f}% of {said} words, {len(pairs)} recordings")


if __name__ == "__main__":
    if sys.argv[1] == "--score":
        score(Path(sys.argv[2]), [Path(name) for name in sys.argv[3:]])
    else:
        download(Path(sys.argv[1]))
