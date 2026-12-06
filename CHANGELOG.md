# Changelog

Türkçe: [CHANGELOG.tr.md](CHANGELOG.tr.md)

## 0.2.1

- The app is now called Missing Sound. Your voices, texts, generations and downloaded models stay where they are.
- Mac: on first launch the app file renames itself to "Missing Sound.app" and opens again. If you pinned it to the Dock you may have to pin it once more.
- Windows: the installer is now named `MissingSound-Setup-x.y.z.exe` and the shortcut is "Missing Sound".
- The app is in English by default. Turkish is one choice away: Settings > General > Language. The change applies at once, to the menus and the voice engine's messages too.
- Update notes are shown in the app's language.

## 0.2.0

- New Parts page: once the text is split and generated, the parts wait here. Listen to each one, fix the text of a failed part and regenerate only that one, then press Merge. If you want everything merged by itself as before, turn it on in Settings > Generation.
- Fixed the "MPS backend out of memory" error: GPU memory is capped at 8 GB (it used to swell to 25 GB), at the same speed. If memory still fills up the part is retried, and if that fails it is generated on the CPU.
- A failed part no longer stops the job or loses what was generated: the failed part is shown in red and regenerates with one click.
- Emotions: on the My Voices page, add recordings read in a mood (happy, sad, excited...) under each voice. The new "Split into parts" button on the Generate page splits the text without generating; choose an emotion for each part, then press "Generate". A part with an emotion is cloned from that recording, a part without one from the main recording.
- Windows version: the same pages, the same voice engine. Install it with `SesStudyosu-Setup-0.2.0.exe` from the Releases page; it updates itself. It uses an NVIDIA graphics card when there is one. The installer is unsigned, so on first run Windows shows "Windows protected your PC": choose "More info" > "Run anyway".
- History is grouped by day (Today, Yesterday, ...) and days fold. Generations without a name show the first words of the text instead of "Seslendirme".

## 0.1.3

- Model files download over Hugging Face's xet path (measured at 2 to 20 MB/s; the previous path dropped below 0.5 MB/s).
- If the fast path stalls or fails, the download continues over the old path from where it stopped.
- A file stopped while downloading over the fast path starts over; a file that is mostly there is finished over the old path.

## 0.1.2

- Model downloads are much faster: a file is split into pieces fetched over 8 connections at once (measured at 7 MB/s instead of 0.4 MB/s). The Hugging Face server limited the speed per connection.
- Stop and resume also continue from where they stopped with the split download.
- Settings and Update sit at the bottom left: the Update row shows the version, and a red "Yeni" (New) badge appears when there is a new one.

## 0.1.1

- A model download that is stopped and resumed now really continues from where it stopped; large files used to start over.
- The download speed no longer drops to zero and stays there: progress is computed from the bytes that actually arrived, not from old partial files.
- The same model cannot be downloaded by two processes at once.
- A downloaded model file is verified against its checksum.

## 0.1.0

- First version: on first launch the voice engine installs itself, and the model is downloaded from inside the app.
- Read a text aloud with the chosen voice, language and model; stop, continue from where it stopped, listen in the app.
- Clone a voice from a file, by dragging, or with the microphone; listen to the reference, delete the voice.
- History: listen to generations, show them in Finder, drag them into another app, reopen their text, delete them.
- Save and open texts, load .txt and .md files, see the word count, part count and time estimate.
- Settings: generation settings, models, import from an old folder, updates from GitHub.
- Downloads are shown at the bottom left with speed (MB/s) and time left.
