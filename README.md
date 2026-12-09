# BolDraft · Wispr Flow alternative for Mac

BolDraft is an independent, source-available dictation app for Apple Silicon Macs. Use a shortcut to dictate in English, Hindi, or Hinglish wherever you type. BolDraft saves each transcript before trying to paste it into the original text field.

[See the BolDraft homepage](https://boldraft.chiragsaini.pro/) or read the [Hinglish dictation setup guide](https://boldraft.chiragsaini.pro/hinglish-dictation-mac/).

[Buy me a coffee](https://buymeacoffee.com/chiragsaini) if you’d like to support development.

## On-device Hindi and Hinglish dictation

Hinglish mode runs Apple’s Hindi and Indian English recognizers on the same recording, so you can switch languages mid-sentence. The first use of a language may download an Apple speech model. After setup, **Offline** mode keeps both speech recognition and text processing on your Mac. You can also enable AI polishing and keep the raw and polished versions in History.

## Build and open

You’ll need an Apple Silicon Mac and Xcode or Command Line Tools with the macOS 26 SDK or newer. The app runs on macOS 14 and later, with long-form and Hinglish recognition available on macOS 26 and later.

```sh
git clone https://github.com/ChiragSaini/boldraft.git
cd boldraft
./build.sh
```

The script builds, locally signs, and opens `build/BolDraft.app`. Use `./build.sh --no-open` to build without launching. If you move the app to Applications, grant permissions after moving it. If you’re upgrading from the local prototype, quit it before opening BolDraft. Existing preferences and History use the same storage location.

In BolDraft, click **Grant permissions**. Allow Microphone and Speech Recognition when prompted. For automatic paste, enable the app under **System Settings → Privacy & Security → Accessibility**. This may appear as **Device Control and Data Access** on newer macOS versions. If shortcuts don’t register, check **Input Monitoring**. After a local rebuild, macOS may require you to remove the old permission entry and add the rebuilt app.

## Dictate and recover text

- In **Shortcuts**, configure one shortcut to hold while talking and a second to tap once to start and again to stop. Both keyboard shortcuts and supported mouse buttons can be configured. The menu bar also has a start and stop control.
- In **Dictation**, choose a language or **Hinglish (Hindi + English)**. Add names or technical terms to your personal dictionary, one per line.
- The raw transcript is saved before paste. Automatic paste requires the original field and selection to stay focused. If you switch fields or tabs, use **Copy latest raw** in the menu bar or recover the text in **History**.
- **AI providers** lets you use optional polishing through Claude Code, Codex, or the OpenAI API. Set up your chosen CLI or API account separately. Provider terms and charges apply. When polishing finishes, the polished text goes onto the clipboard if it hasn’t been changed since BolDraft copied the raw text. Both versions are available in **History**.
- If recognition fails, open **History → Recordings to recover → Retry transcription** to process the saved audio again.

## Privacy and permissions

Microphone access records audio only during active dictation. Speech Recognition supports on-device transcription. Accessibility checks whether the original field is still focused and lets BolDraft insert text there. Input Monitoring may be needed for global shortcuts.

Recorded audio stays on your Mac. Saved transcripts are stored locally in `~/Library/Application Support/VoiceFlow/History.json`. Failed or interrupted recordings stay in the `Pending Recordings` folder beside it. Successful recordings are removed after the transcript is saved. **Clear history** clears saved transcripts. Use **Show Recording** to manage recovery audio in Finder. The optional OpenAI API key is stored in macOS Keychain.

When a remote polishing provider is selected, that provider receives the raw transcript, personal dictionary, and any alternative text readings supplied by Apple’s recognizer. Select **Offline** to keep that text processing on your Mac.

## Checks

```sh
swiftc Sources/ShortcutGesture.swift Tests/main.swift -o /tmp/boldraft-shortcut-check
/tmp/boldraft-shortcut-check
swiftc Sources/Recognition.swift Sources/RecordingTranscriber.swift Tests/RecordingTranscriberCheck.swift -o /tmp/boldraft-recording-check
/tmp/boldraft-recording-check
```

The recording checks require macOS 26 or later and use generated audio to check long recordings, Hindi-English language switches, conversational Hindi, and fast speech.

## Homepage source

The static homepage lives in [`site/`](site/). Netlify publishes that folder without a build command. For a manual deploy, upload the contents of `site/` with `index.html` at the top level.

## License

The [BolDraft Personal Use License](LICENSE) lets anyone build, install, and run the unmodified app for their own personal, noncommercial use, including installing official updates. Commercial use, modifications, and redistribution require prior written permission. [Contact Chirag Saini](https://chiragsaini.pro/#contact) to request permission.

Versions published under the previous license remain under the terms that accompanied those versions. [Previous license](https://github.com/ChiragSaini/boldraft/blob/e7d41a0783451d7a20c9132ec99ac5c34754c28e/LICENSE)
