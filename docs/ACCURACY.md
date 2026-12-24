# How we compared the engines

SpillQuill shows how accurate each engine was in a test we ran in December 2026. This page explains that test, so that you can judge the numbers yourself.

| Engine | Accuracy |
|---|---|
| Microsoft (MAI-Transcribe) | 99.2% |
| Google (Gemini) | 97.3% |
| OpenAI (GPT Transcribe) | 95.9% |
| Parakeet, on your Mac | 94.4% |

## The recordings

- 100 recordings of about 12 seconds each, 20 minutes in all.
- Seven short texts, four in English and three in French: a server problem, a meeting with names and dates, a medical note with a drug name and a blood pressure, and instructions for a programmer.
- Spoken by the computer voices that come with macOS, four for English and three for French.
- Most have noise added: a fan, a low rumble, or another voice talking in the background. A quarter are clean.
- [`scripts/make-benchmark-recordings.swift`](../scripts/make-benchmark-recordings.swift) makes them again on a Mac. It was rewritten after the test, so the noise is of the same kind but not identical.

## How we scored them

- Each engine got the same recordings, in the format SpillQuill sends it, and was told the language.
- Accuracy is the share of words that came out right. We count every word that is missing, added or wrong, and ignore capital letters and punctuation.
- If an engine returned nothing, every word of that recording counts as missing. This happened once, to Google, on a French recording with another voice in the background.
- A number written in digits counts as right, so "thirty" and "30" are the same word.

## What the numbers do and do not say

- Computer voices are clearer than people, so you will see more mistakes with your own voice, with every engine. Read the numbers as a ranking, not as a promise.
- Microsoft is ahead of every other engine by more than chance, and Google is ahead of Parakeet. Google and OpenAI are close: their gap could be chance.
- Most of Parakeet's mistakes are on unusual words, such as the name of a drug. Adding them under **Personal Dictionary** helps every engine.
- Engines change over time, so we will run the test again from time to time.
