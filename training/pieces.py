"""Splits a text into the pieces of words that Parakeet writes.

The tokenizer that Transformers makes for the model loses the space before a number: "to 30" becomes "to30". This gives
each word to the vocabulary itself, which has it right.
"""


def split(tokenizer, text: str) -> list[int]:
    backend = tokenizer.backend_tokenizer
    ids = []
    for word in backend.normalizer.normalize_str(text).split():
        ids += [token.id for token in backend.model.tokenize("▁" + word.lstrip("▁"))]
    return ids


def join(tokenizer, ids: list[int]) -> str:
    return "".join(tokenizer.convert_ids_to_tokens(ids)).replace("▁", " ").strip()
