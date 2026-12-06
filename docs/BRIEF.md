# SesStudyosu

A Mac app for the faceless YouTube creator that clones your own voice and reads long texts aloud on your computer. Its display name is "Missing Sound".

## Replaces
An ElevenLabs subscription and a Python interface run from Terminal.

## Main jobs
1. Paste the text, pick the voice and the language, generate. Including a 24-minute text.
2. Clone a voice: upload a recording or record with the microphone, keep it in the library.
3. History: listen to every generated audio, show it in Finder, open its text again.

## Data
The voice engine holds the data, the app reads it through the engine's protocol (docs/ENGINE.md). SwiftData is not used.
- Voice: name, language, note, duration, date added, reference recording
- Text: name, content
- Generation: project name, voice, language, model, duration, word count, date, WAV file, its text
- Model: kind, whether it is downloaded, size on disk

## Shape
One window with a sidebar: "Seslendir" (Read aloud), "Seslerim" (My voices), "Geçmiş" (History). Settings window: "Üretim" (Generation), "Modeller" (Models), "Güncelleme" (Update). macOS 26 or later.
Data is local. Generation works offline. The internet is needed only for the first setup, model downloads and updates. No account.

## System hooks
Generation progress on the Dock icon, a notification when generation finishes, drag and drop to Finder. Nothing else.

## Reference
Missing (firewallstudio/Missing).

## Look
Same as Missing: dark glass surfaces, capsule buttons, the selected row look. The `Sources/GlassUI.swift` and `Sources/Brand.swift` parts are taken as they are. The accent color starts as Missing red (#E90102); it is the agent's decision, the user can change it.

## Not in version one
- Multi-voice dialogue, sound effects, music
- Video generation or subtitles
- Cloud sync, accounts, sharing
- Intel Mac support
