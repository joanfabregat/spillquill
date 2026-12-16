# Yapparrot: handover brief

This brief is for the agent or developer who builds Yapparrot. It records what was decided, what is only suggested, and what still needs an answer. No code exists yet.

Facts about OpenAI and Apple were checked against their documentation on 2026-12-15. Recheck anything you depend on, especially prices and model names.

> **This repository is public.** Never commit API keys, signing identities, team IDs, personal vocabulary, real transcripts or voice recordings, including in tests, fixtures, screenshots and issues.

## 1. What we are building

Yapparrot is a very small dictation tool for **Mac, iPhone and iPad**. You press a key, speak, and the transcribed text lands where your cursor is.

It is a **bring-your-own-key** app: users enter their own OpenAI API key and pay OpenAI directly. There is no Yapparrot server, account or subscription.

Simple Mac dictation apps already exist. The gap is one equally simple, own-key app that covers Mac, iPhone and iPad. Simplicity is the main feature, so when in doubt, leave it out.

## 2. Decisions

### Settled

| Topic | Decision |
|---|---|
| Name | Yapparrot (yap + parrot) |
| Platforms | macOS, iOS and iPadOS |
| Transcription | OpenAI API, with the user's own key |
| Mac interface | Menu bar app with a global shortcut |
| Mac output | Always try to paste at the cursor |
| Mac fallback | The menu shows the **latest five transcripts**, each one click to copy |
| Input detection | **None.** Do not try to detect whether a text field is focused |
| iPhone and iPad | A main app plus a **custom keyboard** |
| Vocabulary | Users can supply names of software and people to improve recognition |

### Recommended defaults

These were proposed and not objected to. Follow them unless the owner says otherwise.

- Write everything in **Swift**, in one Xcode project, with a shared Swift package. A shared Rust core was considered. It adds a second language and a binding layer for little shared logic, and only pays off if Windows, Linux or Android are planned.
- Use `gpt-transcribe` and send the recording after the user stops. Live transcription costs nearly four times as much.
- Build the Mac app first, then prove the iOS keyboard handoff before building the rest of the iOS app.

### Out of scope for the first version

- Meeting notes, speaker identification, summaries and file transcription
- AI rewriting or filler-word removal
- Translation: text stays in the language spoken
- History sync between devices
- A full typing keyboard on iOS
- On-device transcription: useful later for sensitive content, but not now
- Reading the screen or the surrounding text

## 3. How it should behave

### Mac

1. The user presses the global shortcut. The menu bar icon clearly shows that recording is on.
2. The user presses it again to stop. The icon shows that transcription is in progress.
3. The app sends the audio to OpenAI and receives the text.
4. The app saves the text to the history, **then** pastes it at the cursor.
5. If the paste lands nowhere, the text is still in the menu.

The menu contains the recording state and a start/stop item, the latest five transcripts (shortened for display, copied in full), Settings and Quit.

Pressing Escape to cancel a recording is a suggested addition.

### iPhone and iPad

1. The user taps the mic button on the Yapparrot keyboard.
2. If the main app is not ready, the user has to go to it so that it can start a microphone session. They then switch back to the app they were typing in.
3. The main app stays ready in the background for a limited time, for example 10 minutes, configurable.
4. During that time, the keyboard starts and stops recording without leaving the current app.
5. The main app transcribes the audio, and the keyboard inserts the result at the cursor.

The **keyboard** has a mic button, the latest five transcripts (tap to insert), space, delete, return, and a switch-keyboard key when iOS asks for one. It has no letter keys.

The **main app** has the microphone session, the history, and settings for the API key, vocabulary and languages. It also guides the user through enabling the keyboard and Full Access.

While a session is ready, iOS shows its microphone indicator and the app uses some battery. Say so in the app. Only audio between start and stop may be saved or sent.

### Settings on every platform

- OpenAI API key, with a button to test it
- Expected languages (optional; empty means automatic)
- Vocabulary: a short list of names and terms
- Replacements: "heard" → "wanted" pairs, applied after transcription
- Clear history
- Mac only: the global shortcut, and launch at login
- iOS only: how long the microphone session stays ready

## 4. Architecture

| Part | Responsibility |
|---|---|
| `YapparrotCore` (Swift package) | OpenAI client, history, vocabulary, replacements, settings, Keychain access, recording logic that both platforms share |
| Mac app | Menu bar, global shortcut, paste, permissions |
| iOS app | Microphone session, transcription, settings, onboarding |
| iOS keyboard extension | Start/stop requests, inserting text, recent transcripts |

Keep the core free of UI and platform code so that it can be unit-tested without a microphone or network.

On iOS, the keyboard and the app are separate processes. Share data through an **App Group**. Darwin notifications are a reasonable way to signal "start", "stop" and "result ready", with the shared container holding the actual state. Give each recording an ID so that a result is inserted only once, and never by a keyboard that did not ask for it.

## 5. OpenAI integration

**Endpoint:** `POST https://api.openai.com/v1/audio/transcriptions` (multipart form)

| Field | Use |
|---|---|
| `model` | `gpt-transcribe` |
| `file` | The recording |
| `keywords[]` | Exact terms the user may say |
| `prompt` | Optional free-text context |
| `languages[]` | Expected languages, such as `en`. **Do not also send `language`** |

```bash
curl https://api.openai.com/v1/audio/transcriptions \
  -H "Authorization: Bearer $OPENAI_API_KEY" \
  -F model=gpt-transcribe \
  -F file=@recording.m4a \
  -F 'keywords[]=Yapparrot' \
  -F 'languages[]=en'
```

**Limits**

- Files can be up to 25 MB. Accepted formats include `m4a`, `wav`, `mp3`, `flac`, `ogg` and `webm`. Mono AAC in `m4a` at a speech bitrate keeps long recordings well under the limit.
- A keyword must fit on one line and cannot contain `<` or `>`. One invalid keyword makes OpenAI reject the whole request, so validate on entry.
- OpenAI does not state a maximum number of keywords.

**Keywords are hints, not guarantees.** OpenAI warns that they can make unspoken terms appear. Keep the list short, and never send a whole contact list. The replacements list handles mistakes that keep coming back.

**Do not use** `whisper-1`, `gpt-4o-transcribe`, `gpt-4o-mini-transcribe` or `/v1/audio/translations`. They shut down on 2027-02-26, although many tutorials still use them.

**Cost:** `gpt-transcribe` is listed at $0.0045 per minute, about $0.27 per hour of recorded audio. `gpt-live-transcribe` is $0.017 per minute.

**Data:** OpenAI states that API data is not used for training by default, and lists no abuse-monitoring or application-state retention for this endpoint.

## 6. Platform constraints

### macOS

- **Microphone** permission is needed to record, and **Accessibility** permission to paste into other apps by simulating ⌘V. Explain each one before macOS asks.
- Without Accessibility permission, the app must still work: save the transcript, put it on the clipboard and tell the user.
- Pasting goes through the clipboard. Save its previous contents, including non-text types, and restore them after the paste. Do not restore if something else changed the clipboard in the meantime. Allow time for slow apps to read it.
- Plan for distribution **outside the Mac App Store**. Automatic paste may not be compatible with its sandbox. Confirm before committing to the store.
- Sign development builds with a stable identity. Otherwise, macOS may ask for the permissions again after each rebuild.
- Password fields can block simulated input. The history covers this case.

### iOS and iPadOS

- **A keyboard extension cannot use the microphone.** Apple's documentation lists no microphone access for custom keyboards. Recording must happen in the main app.
- **Full Access is required** for the keyboard to write to the shared container. iOS shows a strong warning when the user enables it. The keyboard itself must make no network requests, and the app should say so.
- **Apple documents no way for a keyboard to open its main app** on the pages checked, and no way to send the user back automatically. This is the largest unknown: see milestone 2.
- Background recording needs the audio background mode and an active session. Handle calls, Siri, headphone changes and iOS ending the app.
- `AudioRecordingIntent` can start a recording from the Action Button or Control Center. It needs iOS 18 or later and an active Live Activity for as long as recording lasts. It is a good fallback if the keyboard cannot open the app.
- iOS replaces custom keyboards in password fields and phone pads, and apps can block them entirely.
- Show a switch-keyboard key when `needsInputModeSwitchKey` is true.
- Keyboard extensions have an unspecified memory limit that varies by device. Keep the extension light and never load audio in it.

### Apple accounts

- **Full Xcode** is required. The Command Line Tools alone are not enough for the iOS app and keyboard.
- With a free Apple account, apps installed on a device stop working after **7 days** and must be reinstalled.
- The Apple Developer Program costs **$99 a year**, removes that limit, and includes TestFlight.
- Confirm in Xcode that the chosen account can use App Groups. This was not verified for free accounts.

## 7. Reliability and privacy rules

1. **Never lose a dictation.** Save the transcript before pasting. If a request fails, keep the audio and offer a retry.
2. Delete the audio once its transcript is saved, or when the user discards it.
3. Store the API key in the **Keychain** only. Never put it in preferences, logs, the App Group container or error messages. The keyboard does not need it.
4. Send audio only to OpenAI. No analytics, telemetry or other network calls.
5. Never log transcripts, vocabulary or audio content.
6. Recording must always be visible to the user, and must only start from their action.
7. Show errors in plain words, with separate messages for: no network, invalid key, no credit or rate limit, missing permission, recording too long, and no speech detected.
8. Ignore very short accidental recordings instead of sending them.

## 8. Build plan

### Milestone 1: shared package and Mac app

Done when:

- Pressing the shortcut, speaking and pressing it again pastes the text in a native app, a browser and an Electron app.
- With no text field focused, the transcript is still in the menu and can be copied.
- The menu shows the latest five transcripts, newest first, and keeps them after a restart.
- The previous clipboard contents are restored after a paste.
- A failed request keeps the audio, and retrying it works.
- Vocabulary and replacements work, and invalid keywords are refused on entry.
- The API key is only in the Keychain.
- Denying either permission gives a clear explanation, not a silent failure.
- Unit tests cover the request format, error handling, history limit, replacements and keyword validation, without calling OpenAI.

### Milestone 2: iOS handoff test

Build the smallest app and keyboard that can answer these questions **on a real iPhone and iPad**. The simulator is not enough.

1. Can the keyboard open the main app by a supported method? If not, how awkward is it to open the app by hand or with the Action Button?
2. Can the main app keep its microphone session alive in the background while the user types elsewhere, and for how long?
3. Can the keyboard reliably start and stop recording, and receive the text?
4. What happens after a call, a lock, a force-quit or low memory?
5. Does the keyboard work the same way on iPad, including in split view?

**Stop here and report the results to the owner.** They decide whether the experience is good enough to continue. Do not use private Apple APIs to get around a limit, and report any method that App Review might reject.

### Milestone 3: full iOS app and keyboard

Done when:

- A new user can add a key, enable the keyboard and dictate, following only the in-app guidance.
- Dictation works in Messages, Mail, Notes and a browser, on iPhone and iPad.
- Each transcript is inserted exactly once.
- The session ends at the chosen time, and the microphone indicator goes away.
- The latest five transcripts are available in both the app and the keyboard.

## 9. Open questions for the owner

| Question | Suggested default |
|---|---|
| Which global shortcut, and press-to-toggle or hold-to-talk? | Configurable, press-to-toggle |
| Oldest supported versions? | macOS 15, iOS 18 and iPadOS 18 |
| Is a paid Apple Developer membership available? | Needed before daily use on iOS |
| Personal use only, or public release? | Personal first |
| Which license? The repository is public but has none | Owner must choose before outside contributions |
| What is the bundle identifier? | Owner must choose |

Only the membership and bundle identifier can block work, and only from milestone 2. Use the defaults for the rest of milestone 1.

A trademark search for the name has not been done. Do one before any public release.

## 10. Prior art

These open-source Mac apps describe a similar idea. Their code has **not** been reviewed. Check the license before reusing anything.

- [Dictate](https://github.com/minchenlee/dictate)
- [Speaklet](https://github.com/DhayanandBaskar/speaklet)
- [OpenDictate](https://github.com/HerrStolzier/OpenDictate)

## 11. References

- [OpenAI speech-to-text guide](https://developers.openai.com/api/docs/guides/speech-to-text)
- [OpenAI transcription API reference](https://developers.openai.com/api/reference/resources/audio/subresources/transcriptions/methods/create)
- [OpenAI pricing](https://developers.openai.com/api/docs/pricing)
- [OpenAI data controls](https://developers.openai.com/api/docs/guides/your-data)
- [Apple: creating a custom keyboard](https://developer.apple.com/documentation/uikit/creating-a-custom-keyboard)
- [Apple: open access for a custom keyboard](https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard)
- [Apple: AudioRecordingIntent](https://developer.apple.com/documentation/appintents/audiorecordingintent)
- [Apple: developer membership comparison](https://developer.apple.com/support/compare-memberships/)
