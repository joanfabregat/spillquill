# Privacy policy

SpillQuill is a free, open-source dictation app by Joan Fabrégat. It has no account and no ads, and it does not follow you across apps or websites. Joan Fabrégat receives none of your recordings, texts, settings or keys. The only thing SpillQuill sends to Joan Fabrégat is a count of how often it is opened, which you can turn off.

Last changed on December 17, 2026.

## What SpillQuill handles, and where it goes

**Your voice.** SpillQuill uses the microphone only while you dictate. What happens next depends on the engine you choose under **Dictation Engine**:

- **Parakeet** turns your speech into text on your Mac. Nothing is sent.
- **OpenAI**, **Microsoft** or **Google** receive the audio of each dictation, your languages and your vocabulary, over an encrypted connection and with your own key. SpillQuill asks for your permission before it uses one of them. The service handles this data under its own terms and your agreement with it: [OpenAI](https://openai.com/policies/privacy-policy/), [Microsoft](https://www.microsoft.com/privacy/privacystatement), [Google](https://ai.google.dev/gemini-api/terms). On Google's free plan, Google may use your recordings to improve its products.

If you chose OpenAI, Microsoft or Google and Parakeet is also downloaded, Parakeet transcribes on your Mac whenever the Mac has no connection, so nothing is sent. If the connection drops while a dictation is being sent, the service may already have received it before Parakeet transcribes it again on your Mac. Statistics and transcripts then name Parakeet.

The audio is deleted from your Mac once it is transcribed. If that fails, it is kept for an hour, so that you can try again.

**Your transcripts and statistics.** The latest transcripts stay on your Mac, 5 unless you choose more under **Privacy**,, and so do the statistics, which are only numbers.

**Your settings.** Your vocabulary, replacements and languages stay on your Mac. If you turn on syncing, they are also kept in your own iCloud account. Syncing is off until you turn it on, and some copies of SpillQuill do not offer it.

**Your API keys.** They are kept in your Mac's Keychain. Each one is only sent to the service that it belongs to.

## Other connections

- If you turn on Parakeet, SpillQuill downloads it from Hugging Face, which sees your IP address.
- The copy of SpillQuill downloaded from GitHub looks for updates once a day, unless you turn that off under **General**. It reads the list of versions from GitHub, which sees your IP address and the version of SpillQuill that you use. New versions are downloaded from GitHub too. The App Store updates the other copy.

## Your choices

- Delete the transcripts under **Privacy**, and the statistics under **Statistics**.
- Stop sending audio to a service by choosing another one, or by removing its key under **Dictation Engine**. To have data deleted that a service already received, ask that service.
- Stop syncing under **General**.

## Questions

Ask in an [issue on GitHub](https://github.com/joanfabregat/spillquill/issues). Issues are public, so leave out anything private. Changes to this policy are listed in the [history of this page](https://github.com/joanfabregat/spillquill/commits/main/docs/PRIVACY.md).
