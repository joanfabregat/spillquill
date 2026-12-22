# SpillQuill: handover brief

This brief is for the agent or developer who builds SpillQuill. It records what was decided before the first version, what was only suggested, and what still needed an answer.

The Mac app now exists and has moved on from this brief in places: it also transcribes with Microsoft, Google or Parakeet on the Mac itself. The iPhone and iPad parts are still plans.

Facts about OpenAI and Apple were checked against their documentation on 2026-12-15. Recheck anything you depend on, especially prices and model names.

> **This repository is public.** Never commit API keys, signing identities, team IDs, personal vocabulary, real transcripts or voice recordings, including in tests, fixtures, screenshots and issues.

## 1. What we are building

SpillQuill is a very small dictation tool for **Mac, iPhone and iPad**. You press a key, speak, and the transcribed text lands where your cursor is.

It is a **bring-your-own-key** app: users enter their own OpenAI API key and pay OpenAI directly. There is no SpillQuill server, account or subscription.

Simple Mac dictation apps already exist. The gap is one equally simple, own-key app that covers Mac, iPhone and iPad. Simplicity is the main feature, so when in doubt, leave it out.

## 2. Decisions

### Settled

| Topic | Decision |
|---|---|
| Name | SpillQuill (spill + quill) |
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
- Build the Mac app first, then prove recording from the iOS keyboard before building the rest of the iOS app.
- On iOS, try **recording inside the keyboard** first, and keep recording in the main app as the fallback. See section 6.

### Out of scope for the first version

- Meeting notes, speaker identification, summaries and file transcription
- AI rewriting or filler-word removal
- Translation: text stays in the language spoken
- History sync between devices
- Autocorrection, suggestions, swipe typing and emoji in the iOS keyboard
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

**Preferred: recording inside the keyboard**

1. The user taps the mic button on the SpillQuill keyboard. Recording starts without leaving the current app.
2. The user taps again to stop.
3. The text is inserted at the cursor.

**Fallback: recording in the main app**

1. The user taps the mic button. If the main app is not ready, the user has to go to it so that it can start a microphone session, then switch back.
2. The main app stays ready in the background for a limited time, configurable, 5 minutes by default.
3. During that time, the keyboard starts and stops recording without leaving the current app.
4. The main app transcribes the audio, and the keyboard inserts the result at the cursor.

Milestone 2 decides which method ships, or whether both do.

The **keyboard** has a mic button, the latest five transcripts (tap to insert), space, delete, return, and a switch-keyboard key when iOS asks for one. Letters open below it with a button: AZERTY or QWERTY, with accents on a long press and no autocorrection.

The **main app** has the history, the fallback microphone session, and settings for the API key, vocabulary and languages. It also asks for microphone permission and guides the user through enabling the keyboard and Full Access.

With the fallback method, while a session is ready, iOS shows its microphone indicator and the app uses some battery. Say so in the app. Only audio between start and stop may be saved or sent.

### Settings on every platform

- OpenAI API key, with a button to test it
- Expected languages (optional; empty means automatic)
- Vocabulary: a short list of names and terms
- Replacements: "heard" → "wanted" pairs, applied after transcription
- Clear history
- Mac only: the global shortcut, and launch at login
- iOS only: how long the fallback microphone session stays ready

## 4. Architecture

| Part | Responsibility |
|---|---|
| `SpillQuillCore` (Swift package) | OpenAI client, history, vocabulary, replacements, settings, Keychain access, recording logic that both platforms share |
| Mac app | Menu bar, global shortcut, paste, permissions |
| iOS app | Settings, history, permissions, onboarding, and the fallback microphone session |
| iOS keyboard extension | Recording (preferred method) or start/stop requests (fallback), inserting text, recent transcripts |

Keep the core free of UI and platform code so that it can be unit-tested without a microphone or network.

On iOS, the keyboard and the app are separate processes. Share data through an **App Group**. For the fallback method, Darwin notifications are a reasonable way to signal "start", "stop" and "result ready", with the shared container holding the actual state. Give each recording an ID so that a result is inserted only once, and never by a keyboard that did not ask for it.

With the preferred method, the main app may not be running, so **the keyboard probably has to call OpenAI itself**. It would then need network access and the API key, read from a Keychain access group shared with the app. Keep the OpenAI client in `SpillQuillCore` small enough to run in the keyboard.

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
  -F 'keywords[]=SpillQuill' \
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
- Text is typed at the cursor as keyboard events, which leaves the clipboard alone. This matters most for passwords: putting a copied password back would stop the password manager from clearing it.
- Text with line breaks is pasted through the clipboard instead, because typing Return could send a message. Save its previous contents, including non-text types, and restore them after the paste. Do not restore if something else changed the clipboard in the meantime. Allow time for slow apps to read it.
- Plan for distribution **outside the Mac App Store**. Automatic paste may not be compatible with its sandbox. Confirm before committing to the store.
- Sign development builds with a stable identity. Otherwise, macOS may ask for the permissions again after each rebuild.
- Password fields can block simulated input. The history covers this case.

### iOS and iPadOS

- **A keyboard extension has no direct microphone access**, according to Apple's documentation. There are two known ways around this, described below.
- **Full Access is required** for the keyboard to use the network or write to the shared container. iOS shows a strong warning when the user enables it. The app should explain exactly what the keyboard sends, and to whom.
- The fallback method needs the audio background mode and an active session. Handle calls, Siri, headphone changes and iOS ending the app.
- `AudioRecordingIntent` can start a recording from the Action Button or Control Center. It needs iOS 18 or later and an active Live Activity for as long as recording lasts. It is another way to start the fallback method.
- iOS replaces custom keyboards in password fields and phone pads, and apps can block them entirely.
- Show a switch-keyboard key when `needsInputModeSwitchKey` is true.
- Keyboard extensions have an unspecified memory limit that varies by device. Keep the extension light. Cap the recording length, and write audio to disk as it arrives instead of holding it in memory.

#### Method A, preferred: record inside the keyboard

The keyboard holds a nearly invisible `WKWebView` whose page records with `getUserMedia`. WebKit captures the audio in a separate process and passes it to the keyboard. Microphone permission is granted once, in the main app. Several open-source keyboards work this way (see section 10).

- **Advantages:** no app switch, no background session.
- **Fragile:** this is a workaround, not a documented feature. An iOS update could break it.
- The open-source examples make the page stop the microphone if the keyboard stops responding. Do the same, so that recording can never continue unseen.
- Their READMEs do not say whether it works on iPad.

#### Method B, fallback: record in the main app

The keyboard opens the main app, which starts a microphone session and stays ready in the background.

- **Apple documents no way for a keyboard to open its main app** on the pages checked. Some projects use a custom URL scheme.
- **There is no public way to find out which app the user came from.** An Apple engineer confirmed this in June 2026. Plan for the user to switch back by hand, and show them how.
- It also covers cases where method A is unavailable. One commercial dictation keyboard documents using the app this way when Lockdown Mode is on.

#### App Review

This matters only for TestFlight's external testers or the App Store, not for personal installs from Xcode. **Read guideline 4.4.1 in full before any public release.** It says keyboards must stay functional without Full Access and must not launch apps other than Settings. Whether the main app counts as another app is unclear, and no Apple statement was found on recording through a web view. Either method could be rejected.

### Apple accounts

- **Full Xcode** is required. The Command Line Tools alone are not enough for the iOS app and keyboard.
- With a free Apple account, apps installed on a device stop working after **7 days** and must be reinstalled.
- The Apple Developer Program costs **$99 a year**, removes that limit, and includes TestFlight.
- Confirm in Xcode that the chosen account can use App Groups. This was not verified for free accounts.

## 7. Reliability and privacy rules

1. **Never lose a dictation.** Save the transcript before pasting. If a request fails, keep the audio and offer a retry.
2. Delete the audio once its transcript is saved, or when the user discards it.
3. Store the API key in the **Keychain** only. Never put it in preferences, logs, the App Group container or error messages. Share it with the keyboard through a Keychain access group only if the keyboard calls OpenAI itself.
4. Send audio only to OpenAI. No analytics, telemetry or other network calls. The keyboard must never send anything the user types. A recording web page must be bundled with the app and load nothing from the internet.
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

### Milestone 2: iOS recording test

Build the smallest app and keyboard that can answer these questions **on a real iPhone and iPad**. The simulator is not enough.

**Method A, test first**

1. Can the keyboard record through a web view on the current iOS and iPadOS versions?
2. Does it work in Messages, Mail, Notes and a browser?
3. Does it work on iPad, including in split view?
4. Can the keyboard send a recording to OpenAI and insert the text without exceeding its memory limit? Test a five-minute recording.
5. Can it read the API key from a shared Keychain group?
6. Does the microphone always stop when the keyboard is hidden, the app changes, the device locks or a call arrives?

**Method B**

7. Can the keyboard open the main app? If not, how awkward is it to open the app by hand or with the Action Button?
8. Can the main app keep its microphone session alive in the background, and for how long?
9. Can the keyboard reliably start and stop recording, and receive the text?
10. What happens after a call, a lock, a force-quit or low memory?

If method A works well on both devices, test only enough of method B to judge whether it is worth keeping as a fallback.

**Stop here and report the results to the owner**, with a recommendation: method A, method B or both. They decide whether the experience is good enough to continue. Do not use private Apple APIs to get around a limit.

### Milestone 3: full iOS app and keyboard

Done when:

- A new user can add a key, enable the keyboard and dictate, following only the in-app guidance.
- Dictation works in Messages, Mail, Notes and a browser, on iPhone and iPad.
- Each transcript is inserted exactly once.
- The microphone indicator goes away when recording stops or, with the fallback method, when the session ends at the chosen time.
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

These open-source Mac apps describe a similar idea. None of the code in this section has been reviewed. Check the license before reusing anything.

- [Dictate](https://github.com/minchenlee/dictate)
- [Speaklet](https://github.com/DhayanandBaskar/speaklet)
- [OpenDictate](https://github.com/HerrStolzier/OpenDictate)

These MIT-licensed iOS keyboards are useful for milestone 2. Only their READMEs were read.

- [ios-keyboard-dictation](https://github.com/stephancill/ios-keyboard-dictation): method A
- [parakeet-keyboard](https://github.com/tgrozier25/parakeet-keyboard): method A. The author reports daily use on iOS 27, although this standalone version had not been run on a device
- [muesli-ios](https://github.com/Muesli-HQ/muesli-ios): method B by default, with method A available

## 11. References

- [OpenAI speech-to-text guide](https://developers.openai.com/api/docs/guides/speech-to-text)
- [OpenAI transcription API reference](https://developers.openai.com/api/reference/resources/audio/subresources/transcriptions/methods/create)
- [OpenAI pricing](https://developers.openai.com/api/docs/pricing)
- [OpenAI data controls](https://developers.openai.com/api/docs/guides/your-data)
- [Apple: creating a custom keyboard](https://developer.apple.com/documentation/uikit/creating-a-custom-keyboard)
- [Apple: open access for a custom keyboard](https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard)
- [Apple: AudioRecordingIntent](https://developer.apple.com/documentation/appintents/audiorecordingintent)
- [Apple: developer membership comparison](https://developer.apple.com/support/compare-memberships/)
- [Apple forum: returning to the host app after keyboard dictation](https://developer.apple.com/forums/thread/826851)
- [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/), section 4.4.1
- [Wispr Flow: how its iOS keyboard records](https://docs.wisprflow.ai/articles/6269634092-adapting-to-ios-26-4)
- [How KeyboardKit records inside a keyboard](https://dev.to/dishant0406/the-invisible-web-view-that-broke-ios-keyboard-dictation-open-2pac)
