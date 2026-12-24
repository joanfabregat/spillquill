"""Turns a transcript into the casual or the formal way of writing it, to make training texts. Not used by the app.

    python styles.py      Checks the examples below.
"""

import re

# A single sentence of up to this many words is a short message, and has no final period in the casual style.
SHORT = 20
FLAGS = re.IGNORECASE


def is_message(text: str) -> bool:
    """One short sentence."""
    text = re.sub(r"\b(Dr|Mr|Mrs|Ms|St|M|Mme)\.", r"\1", text)
    return len(text.split()) <= SHORT and not re.search(r"[.?!…][\"»”)]*\s+\w", text)


def longest_stretch(text: str) -> int:
    """The most words in a row without a . ? or ! after them."""
    return max(len(part.split()) for part in re.split(r"[.?!…][\"»”)]*(?:\s|$)", text))


def casual(text: str, language: str) -> str:
    text = re.sub(r"^(yeah|yep|nah|ouais|ouaip),", r"\1", text, flags=FLAGS)
    text = re.sub(r",(?= (?:and|but|et|mais)\b)", "", text, flags=FLAGS)
    if is_message(text) and not text.endswith(".."):
        # Not the last dot of "p.m." or "U.S.".
        text = re.sub(r"(?<!\.\w)\.$", "", text)
    return text


def like(source: str, text: str) -> str:
    return text[0].upper() + text[1:] if source[:1].isupper() else text


def replace(pattern: str, text: str, by: str) -> str:
    return re.sub(pattern, lambda match: like(match[0], match.expand(by)), text, flags=FLAGS)


# After these, "'s" stands for "has": "it's been", "she's got".
DONE = r"(?=(?: \w+ly| already| just| never| always| not)? (?:been|got|had)\b)"
ENGLISH = [
    (r"\byeah\b|\byep\b", "yes"), (r"\bnah\b|\bnope\b", "no"),
    (r"\b(i'm|you're|we're|they're|he's|she's|it's) gonna\b", r"\1 going to"), (r"\bgonna\b", "going to"),
    (r"\bwanna\b", "want to"), (r"\b(?<!')(i|you|we|they) gotta\b", r"\1 have got to"), (r"\bgotta\b", "got to"),
    (r"\bkinda\b", "kind of"), (r"\bsorta\b", "sort of"), (r"\bdunno\b", "do not know"),
    (r"\blemme\b", "let me"), (r"\bgimme\b", "give me"), (r"(?<!\w)'cause\b|\bcuz\b", "because"),
    # Not in questions, where the words would change places: "don't you" is "do you not".
    (r"\bcan't\b(?! (?:i|you|he|she|it|we|they|there)\b)", "cannot"),
    (r"\bwon't\b(?! (?:i|you|he|she|it|we|they|there)\b)", "will not"),
    (r"\b(do|does|did|is|are|was|were|have|has|had|would|could|should|must|need)n't\b(?! (?:i|you|he|she|it|we|they|there)\b)",
     r"\1 not"),
    (r"\bi'm\b", "I am"), (r"\b(you|we|they|there|what|who)'re\b", r"\1 are"),
    (r"\b(i|you|we|they|would|could|should|might|must)'ve\b", r"\1 have"),
    (r"\b(i|you|he|she|it|we|they|that|there|who|what)'ll\b", r"\1 will"),
    (rf"\b(he|she|it|that|there|what|who|where|how)'s\b{DONE}", r"\1 has"),
    (r"\b(he|she|it|that|there|what|who|where|how|here)'s\b", r"\1 is"),
]
# Not after "ne", where "nous" and "vous" are not the subject: "ça ne vous fait pas".
SUBJECT = r"(?<!\bne )(?:je|tu|il|elle|on|nous|vous|ils|elles|ce|ça|cela)"
OBJECT = r"(?:(?:me|te|se|le|la|les|lui|leur|nous|vous|y|en) |[mtsl]')"
# Not "plus": "nous sommes plus tolérants" can mean "more" as well as "no longer".
NOT = r"(?= (?:\w+ment )?(?:pas(?! mal\b)|jamais|rien)\b)"
VOWEL = "aeiouyhéèêâàîôœ"
FRENCH = [
    (r"\bouais\b|\bouaip\b", "oui"), (r"\bj'sais\b", "je sais"), (r"\bchuis\b|\bj'suis\b", "je suis"),
    (r"(?<!\btu )(?<!\bne )(?<!\bje )\bt'(?=(?:es|as|avais|étais|auras|aurais|aimes|arrives|attends)\b)", "tu "),
    (r"(?<!il )(?<!')\by'?\s?a\b", "il y a"), (r"(?<!il )(?<!-)\bfaut\b", "il faut"),
    # "C'est pas", "j'ai pas": the "ne" that people leave out.
    (rf"\bc'(est|était){NOT}", r"ce n'\1"),
    (rf"\bj'([{VOWEL}]\w+){NOT}", r"je n'\1"), (rf"\bj'(y|en) (\w+){NOT}", r"je n'\1 \2"),
    (rf"\b({SUBJECT}) (?!ne |n'|{OBJECT})([{VOWEL}]\w*){NOT}", r"\1 n'\2"),
    (rf"\b({SUBJECT}) (?!ne |n'|{OBJECT})(\w+){NOT}", r"\1 ne \2"),
    (rf"\b({SUBJECT}) (?!ne |n')((?:me|te|se|le|la|les|lui|leur) \w+){NOT}", r"\1 ne \2"),
    (rf"\b({SUBJECT}) (?!ne |n')([mtsl]'\w+){NOT}", r"\1 ne \2"),
    (rf"\b({SUBJECT}) (?!ne |n')((?:y|en) \w+){NOT}", r"\1 n'\2"),
]


def formal(text: str, language: str) -> str:
    # The model writes both kinds of apostrophe.
    text = text.replace("’", "'")
    for pattern, by in ENGLISH if language == "en" else FRENCH:
        text = replace(pattern, text, by)
    return text


EXAMPLES = [
    # language, transcript, casual, formal
    ("en", "Yes.", "Yes", "Yes."),
    ("en", "Really?", "Really?", "Really?"),
    ("en", "Yes, thank you.", "Yes, thank you", "Yes, thank you."),
    ("en", "I'm gonna be late, sorry.", "I'm gonna be late, sorry", "I am going to be late, sorry."),
    ("en", "Yeah, we're gonna try it on Monday.", "Yeah we're gonna try it on Monday",
     "Yes, we are going to try it on Monday."),
    ("en", "I gotta finish this report first.", "I gotta finish this report first",
     "I have got to finish this report first."),
    ("en", "Let me check the calendar. I'll tell you tonight.", "Let me check the calendar. I'll tell you tonight.",
     "Let me check the calendar. I will tell you tonight."),
    ("en", "They're not ready, and we can't wait any longer.", "They're not ready and we can't wait any longer",
     "They are not ready, and we cannot wait any longer."),
    ("en", "Don't you think it's been long?", "Don't you think it's been long?", "Don't you think it has been long?"),
    ("en", "It costs 3.5 euros.", "It costs 3.5 euros", "It costs 3.5 euros."),
    ("en", "John's car is there.", "John's car is there", "John's car is there."),
    ("fr", "Oui.", "Oui", "Oui."),
    ("fr", "J'sais pas, faut voir.", "J'sais pas, faut voir", "Je ne sais pas, il faut voir."),
    ("fr", "T'es où ? On t'attend.", "T'es où ? On t'attend.", "Tu es où ? On t'attend."),
    ("fr", "Y a pas de souci, on fait ça demain.", "Y a pas de souci, on fait ça demain",
     "Il n'y a pas de souci, on fait ça demain."),
    ("fr", "C'est pas grave, je le ferai ce soir.", "C'est pas grave, je le ferai ce soir",
     "Ce n'est pas grave, je le ferai ce soir."),
    ("fr", "J'ai pas eu le temps, mais on ira.", "J'ai pas eu le temps mais on ira", "Je n'ai pas eu le temps, mais on ira."),
    ("fr", "Je ne sais pas.", "Je ne sais pas", "Je ne sais pas."),
    ("fr", "Il faut qu'on parle.", "Il faut qu'on parle", "Il faut qu'on parle."),
    ("fr", "Je le vois pas.", "Je le vois pas", "Je ne le vois pas."),
    ("fr", "On est pas prêts.", "On est pas prêts", "On n'est pas prêts."),
    ("fr", "Il n'y a pas de souci.", "Il n'y a pas de souci", "Il n'y a pas de souci."),
    ("fr", "Nous sommes plus tolérants.", "Nous sommes plus tolérants", "Nous sommes plus tolérants."),
    ("fr", "Papa, ne nous impute pas.", "Papa, ne nous impute pas", "Papa, ne nous impute pas."),
    ("fr", "Ça ne vous fait pas gagner ?", "Ça ne vous fait pas gagner ?", "Ça ne vous fait pas gagner ?"),
    ("fr", "Il se passe pas mal de choses.", "Il se passe pas mal de choses", "Il se passe pas mal de choses."),
    ("fr", "Nous sommes pas prêts.", "Nous sommes pas prêts", "Nous ne sommes pas prêts."),
    ("en", "Why isn't there a train?", "Why isn't there a train?", "Why isn't there a train?"),
    ("fr", "Y'a personne là ?", "Y'a personne là ?", "Il y a personne là ?"),
    ("en", "It's made with decaf.", "It's made with decaf", "It is made with decaf."),
    ("en", "See you at 10 p.m.", "See you at 10 p.m.", "See you at 10 p.m."),
    ("en", "Thank you, Dr. Ewing.", "Thank you, Dr. Ewing", "Thank you, Dr. Ewing."),
    ("fr", "Tu t'es trompé.", "Tu t'es trompé", "Tu t'es trompé."),
    ("fr", "Tu ne t'es pas trompé.", "Tu ne t'es pas trompé", "Tu ne t'es pas trompé."),
    ("fr", "Je crois que t'as raison.", "Je crois que t'as raison", "Je crois que tu as raison."),
]

if __name__ == "__main__":
    wrong = 0
    for language, text, *expected in EXAMPLES:
        for style, right in zip((casual, formal), expected, strict=True):
            if (made := style(text, language)) != right:
                wrong += 1
                print(f"{style.__name__}: {text!r} gave {made!r}, not {right!r}")
    print(f"{2 * len(EXAMPLES) - wrong} of {2 * len(EXAMPLES)} right")
    raise SystemExit(wrong > 0)
