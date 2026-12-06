# Missing Sound: user stories

The voice engine is ready and tested (docs/ENGINE.md). These stories cover only the Mac app. Screen names are snapshot pages.

## M1 Core loop

### S-001 Start the engine and connect
As a user, I open the app, the voice engine starts in the background and the window becomes usable.
Screens: main-empty
Acceptance:
- [unit] `EngineClient` parses JSON lines, matches the response by `id`, and streams events separately.
- [self] At launch the `ready` event and the `ping` response are received; the device name appears in the status line.
- [self] If the engine process dies, the app restarts it once; if it dies a second time, it shows an error.
- [unit] When the app quits it sends `shutdown` and the process exits.
Status: done

### S-002 First setup
As a user, on first launch I download the required packages from inside the app without opening Terminal.
Screens: setup-running, setup-error
Depends: S-001
Acceptance:
- [self] If there is no runtime, the setup screen opens and `engine/bootstrap.sh` is run.
- [snap] Five steps (tool, Python, environment, packages, verification) are checked off in order; the packages step shows the last output line.
- [snap] On error the step's message and the "Tekrar dene" (Try again) button appear.
- [self] When setup finishes, the engine starts and the main window opens; on later launches the setup screen does not appear.
Status: done

### S-003 Download a model
As a user, if the model I picked is not downloaded, I download it from inside the app and see its progress.
Screens: model-download
Depends: S-001
Acceptance:
- [self] Pressing "Seslendir" (Read aloud) with a model that is not downloaded opens the download window, which shows the model name and size.
- [snap] The progress bar shows the downloaded and total size in GB.
- [self] "Durdur" (Stop) cuts the download; starting again continues from where it stopped.
- [self] When the download finishes, generation starts automatically.
Status: done

### S-004 Read the text aloud
As a user, I paste the text, pick the voice, the language and the model, and press "Seslendir".
Screens: generate-idle, generate-running
Depends: S-001
Acceptance:
- [snap] The "Seslendir" page has the project name, the voice, language and model choices, and the text area.
- [self] `generate.start` is sent; the progress bar fills in the form "12 / 144 parça" (12 / 144 parts) and the remaining time appears.
- [snap] While generation is running the settings are locked and "Durdur" is enabled.
- [self] When it finishes, the new record arrives selected at the top of "Geçmiş" (History).
- [self] The `generate.error` user message is shown as a warning.
- [manual] Command-Return starts generation.
Status: done

### S-005 Stop and resume
As a user, I stop a long generation, then resume from where it stopped.
Screens: generate-running
Depends: S-004
Acceptance:
- [self] "Durdur" sends `job.stop`; the button becomes "Duruyor..." (Stopping...), and when `generate.stopped` arrives the page goes back to idle.
- [self] Starting again with the same text, the generated parts pass as "önbellekten" (from cache).
- [manual] Quitting the app while generation is running asks for confirmation.
Status: done

### S-006 Listen to the result
As a user, I play the generated audio from the app and seek back and forth.
Screens: player
Depends: S-004
Acceptance:
- [self] Play/pause, the seek bar and the "1:23 / 24:05" time work.
- [manual] The Space key toggles playback (when the text area is not focused).
Status: done

## M2 Voices

### S-007 See the voice library
As a user, I see all the voices I cloned in a list with name, language, duration and date.
Screens: voices-list, voices-empty
Acceptance:
- [snap] Every row has the name, language, duration and date; "Hazır ses" (Built-in voice) sits at the top.
- [snap] When there are no voices, the empty state text and the "Ses klonla" (Clone a voice) button appear.
- [self] The selected voice is reflected in the voice choice on the "Seslendir" page and is remembered at launch.
Status: done

### S-008 Clone a voice from a file
As a user, I add a new voice by choosing a recording file or dragging it onto the window.
Screens: voice-add-sheet
Depends: S-007
Acceptance:
- [snap] The sheet has the name, file, language and note fields and a short recording tip.
- [self] wav, mp3, m4a are accepted; after `voices.add` the voice arrives selected in the list.
- [self] For a recording shorter than 6 seconds the engine's message is shown in the sheet, the sheet does not close.
- [manual] Dragging a file from Finder onto the voice list opens the sheet with the file filled in.
Status: done

### S-009 Record a voice with the microphone
As a user, I take the reference recording with the microphone from inside the app.
Screens: voice-record-sheet
Depends: S-008
Acceptance:
- [self] During recording the time counts and the level meter moves; before 6 seconds "Kaydet" (Save) is disabled.
- [self] The recording is written as WAV to a temporary folder and added with `voices.add`.
- [manual] Microphone permission is asked on the first recording; if it is denied, a message pointing to System Settings appears.
Status: done

### S-010 Listen to the reference and delete the voice
As a user, I listen to a voice's reference recording and delete a voice I do not want.
Screens: voices-list
Depends: S-007
Acceptance:
- [self] Double-clicking the row or "Dinle" (Listen) plays the reference recording.
- [self] "Sil" (Delete) asks for confirmation; after `voices.remove` the voice leaves the list.
Status: done

## M3 History and texts

### S-011 See the history
As a user, I see all the audio I generated, newest first.
Screens: history-list, history-empty
Acceptance:
- [snap] Every row has the project name, date, duration and the voice used; the selected record shows the language, model and word count.
- [snap] When there are no generations, the empty state text appears.
Status: done

### S-012 Export from the history
As a user, I show a generation in Finder or drag it to another app.
Screens: history-list
Depends: S-011
Acceptance:
- [self] "Finder'da göster" (Show in Finder) opens the file selected.
- [manual] When the row is dragged to DaVinci Resolve or Finder, the WAV file is dropped.
Status: done

### S-013 Open a generation's text again
As a user, I load the text of an old generation back into the "Seslendir" page.
Screens: history-list
Depends: S-011
Acceptance:
- [self] "Metnini aç" (Open its text) puts the text and the project name into the "Seslendir" page with `history.text`.
- [snap] For old records whose text is not saved, the button is disabled.
Status: done

### S-014 Delete a generation
As a user, I delete a generation I do not want.
Screens: history-list
Depends: S-011
Acceptance:
- [self] "Sil" asks for confirmation; after `history.remove` the record leaves the list, and if it is playing, playback stops.
Status: done

### S-015 Save and open texts
As a user, I save my voiceover texts by name, then open them from the list.
Screens: generate-idle
Acceptance:
- [self] "Metni kaydet" (Save text) calls `texts.save` with the project name; it appears in the saved texts menu.
- [self] The text picked from the menu fills the text area and the project name.
- [self] A .txt or .md file is loaded with "Dosyadan aç" (Open from file) or by dragging.
Status: done

### S-016 See the text statistics
As a user, while typing I see the word count, the part count and the estimated duration.
Screens: generate-idle
Acceptance:
- [self] Shortly after typing stops, the `text.stats` result appears in the form "3615 kelime · 144 parça · yaklaşık 24.1 dk" (3615 words · 144 parts · about 24.1 min).
Status: done

## M4 Settings and updates

### S-017 Generation settings
As a user, I set the emotion, pace, variety, seed and pause durations.
Screens: settings-generation
Acceptance:
- [snap] The "Ayarlar" (Settings) > "Üretim" (Generation) tab has the generation fields in docs/ENGINE.md.
- [self] The values are stored with `settings.set` and loaded at launch with `settings.get`.
Status: done

### S-018 Manage models
As a user, I see which models are downloaded and how much space they take, and download the missing one.
Screens: settings-models
Depends: S-003
Acceptance:
- [snap] Three models are listed with name, status ("İndirildi 3,2 GB" (Downloaded 3.2 GB) or "İndirilmedi, yaklaşık 4 GB" (Not downloaded, about 4 GB)) and an "İndir" (Download) button.
- [self] The download progress appears in the row.
Status: done

### S-019 Import from the old folder
As a user, I choose the old Python version's folder and move my voices and generations over.
Screens: settings-generation
Acceptance:
- [self] When the folder is chosen, `library.import` is called; the result appears as "2 ses, 1 metin, 5 üretim aktarıldı" (2 voices, 1 text, 5 generations imported).
- [self] Choosing the same folder a second time does not create duplicate records.
Status: done

### S-020 Update from inside the app
As a user, when a new version is out the app tells me and updates itself.
Screens: update-popup, settings-update
Acceptance:
- [unit] The version comparison ("2.10.0" > "2.9.3") gives the same result as `Updater.isNewer` in Missing.
- [self] The updater follows the layout of Missing's `Updater.swift`: check, download, verify the signature against the fixed rule, replace, reopen.
- [self] After an update the runtime setup runs again; if the requirements have not changed, it passes instantly.
- [manual] Voices, generations and models stay in place after an update.
Status: done

### S-021 Publish a release
As a developer, I publish a signed release with one command.
Screens: none
Depends: S-020
Acceptance:
- [manual] `./release.sh` builds, signs, verifies and publishes with the layout of the script in Missing.
- [manual] `install.sh` downloads the latest release, verifies the signature and installs it to /Applications.
Status: done

## M5 Polish

### S-022 Tell me when generation finishes
As a user, I switch to other work while a long generation runs, and a notification arrives when it finishes.
Screens: none
Depends: S-004
Acceptance:
- [manual] While generation is running, progress appears on the Dock icon.
- [manual] A generation that finishes while the app is not in front sends a notification; clicking the notification opens "Geçmiş".
Status: done

### S-023 App icon
As a user, I see Missing Sound in the Dock with its own icon.
Screens: none
Acceptance:
- [manual] The icon carries a sound wave motif and is readable in the light, dark and tinted looks.
- Note: Because there is no Xcode, it is the classic AppIcon.icns (`tools/classic_icon.swift`, iconutil). When Xcode arrives, switch to a Liquid Glass icon with Icon Composer.
Status: done

### S-024 See and fix the parts before merging
As a user, after my text is split into parts and generated, I listen to the parts one by one, fix the text of a faulty one and have only that one regenerated, then merge them myself.
Screens: parts-list, parts-running, parts-empty
Depends: S-004
Acceptance:
- When "Seslendir" finishes, the "Parçalar" (Parts) page opens; nothing is added to "Geçmiş".
- Every part can be listened to; a part whose text changed appears orange and is read with the new text when regenerated.
- If a part fails, the job does not stop: the part appears red, the others are generated.
- "Eksikleri üret" (Generate missing) generates only the parts that have no audio; "Birleştir" (Merge) works when all parts are ready and adds a single audio to "Geçmiş".
- Deleting the parts asks first. If "Bitince kendiliğinden birleştir" (Merge automatically when done) is turned on in "Ayarlar", the old behavior returns.
Status: done

### S-025 History is split into days, the name comes from the text
As a user, in "Geçmiş" I see the generations day by day under collapsible headers; a generation I did not name is called by the first words of its text.
Screens: history-list
Depends: S-011
Acceptance:
- If the project name is empty or "Seslendirme" (Voiceover), the title is the first three words of the text (for old records too).
- Days are grouped under the headers "Bugün" (Today), "Dün" (Yesterday), "1 Aralık" (1 December); clicking a header collapses or expands the day.
Status: done

### S-026 Generate without running out of memory
As a user, I generate long texts without getting the "MPS backend out of memory" error.
Screens: none
Acceptance:
- GPU memory is limited (8 GB by default); in a 22-part generation the usage does not go above 6.5 GB.
- If memory still fills up, the part is first retried after freeing memory, then generated on the CPU; the job does not stop.
Status: done

### S-027 Use it on Windows
As a user, I install the same app on my Windows computer, generate with the same pages as on the Mac, and get updates from GitHub.
Screens: `tools/win-dev.sh shots` (generate-idle, generate-running, voices, voice-form, parts-list, parts-running, history, settings-*, setup, failed, download-confirm, update-available)
Depends: S-024, S-025
Acceptance:
- The `windows/` Electron app runs the same Python engine; on first launch `engine/bootstrap.ps1` sets up the environment (PyTorch with CUDA if there is an NVIDIA card).
- "Seslendir", "Seslerim" (My voices) (from a file and with the microphone), "Parçalar", "Geçmiş", "Ayarlar" and model download work with the same text and flow as on the Mac.
- On every release GitHub Actions adds the `SesStudyosu-Setup-x.y.z.exe` and `latest.yml` files to the release; the installed app downloads and installs the new version itself.
- `tools/win-dev.sh selftest` generates with the real engine, fixes a part, merges, deletes (runs on the Mac).
Status: done (verified on the Mac with the real engine and on GitHub's Windows machine with the build and engine tests; not tried by hand on a real Windows computer)

### S-028 Choose an emotion for the parts
As a user, I first split my text into parts and choose one of my voice's emotions (happy, sad...) for each part; that part is cloned from the recording I read with that emotion.
Screens: voices-list, voice-style-sheet, parts-split (Windows: voices, voice-style-form, parts-split)
Depends: S-024, S-008
Acceptance:
- In "Seslerim" each voice shows its emotions under it; "Duygu ekle" (Add emotion) adds a recording for that emotion from a file or with the microphone, the recording can be listened to, deleting asks first.
- On the "Seslendir" page, "Parçalara böl" (Split into parts) (⌘⇧↩) splits the text into "Parçalar" without generating; nothing is read aloud, nothing is added to "Geçmiş".
- If the voice has an emotion, the emotion choice appears on every part; a part with no choice is read with "Ana ses" (Main voice). "Üret" (Generate) generates all the parts.
- If the emotion of a ready part changes, its audio is deleted and only that part is regenerated.
Status: done

### S-029 The app is called Missing Sound
As a user, I see the name "Missing Sound" in the window, the menu bar, the Dock, the Start menu and on GitHub, and my voices, texts and generations are still there after the rename.
Screens: every scene (the sidebar title)
Depends: S-020, S-021, S-027
Acceptance:
- [snap] The sidebar, the setup screen and the update page say "Missing Sound".
- The Mac bundle is "Missing Sound.app"; a copy still named SesStudyosu.app renames itself on launch and opens again.
- The bundle id, the Windows appId and the data folder keep the first name, so data, permissions and updates carry over.
- A release carries MissingSound.zip and, for the updaters of 0.2.0 and older, SesStudyosu.zip; the Windows installer is MissingSound-Setup-x.y.z.exe.
- [unit] Release notes are English then Turkish under "## Türkçe"; the apps show the part in their own language.
- README, docs, changelog, comments and workflow names are English; README.tr.md and CHANGELOG.tr.md are the Turkish copies.
Status: done (the self-rename of an installed SesStudyosu.app and the update from 0.2.0 are not tried yet; they need a published release)

### S-030 Use the app in English or Turkish
As a user, I open the app in English and can switch it to Turkish in Settings; everything I read changes at once.
Screens: settings-general (and every scene in both languages: `APP_LANG=tr`)
Depends: S-017, S-029
Acceptance:
- [snap] Settings > General has a "Language" row with "English" and "Türkçe"; English is the default.
- [self] Switching changes the pages, the menus, the status line and the formats (counts, dates, decimals) without a restart, and back.
- [self] The engine follows: `SES_LANG` at start, `language.set` on change; language names, model names, emotion suggestions and error messages come back in the chosen language.
- [unit] Every formatter and day title has both languages; an empty project name, "Voiceover" and "Seslendirme" all mean "no name".
- The Windows app does the same, with the same wording.
- Texts the engine stored earlier (a failed part's error) stay in the language they were written in.
Status: done

## Dropped
- Accounts, sharing, cloud sync: single user, data is local.
- Porting the voice engine to Swift: the engine stays in Python, the app talks over the protocol.
- Intel Mac: Apple Silicon only.

## Later
- Multi-voice dialogue
- Offline setup package
