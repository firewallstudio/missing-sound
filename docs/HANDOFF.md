# Handoff note: for the agent that will write the Mac app

The voice engine is ready and tested. The job is to write a native SwiftUI app on top of the engine with BAMA and make it look the same as Missing. Read this file first, then `docs/BRIEF.md`, `docs/STORIES.md` and `docs/ENGINE.md`.

## Status

| Part | Status |
| --- | --- |
| Voice engine (`engine/ses_engine`) | Ready. Tested on Linux and on CPU: 13 tests pass. |
| Setup script (`engine/bootstrap.sh`) | Ready. A setup from scratch on Linux was verified in 64 seconds. |
| Model download | Ready. A 3.2 GB download with progress events was verified. |
| SwiftUI app | Does not exist. To be written in the order of `docs/STORIES.md`. |
| Updater, signing, release scripts | Do not exist. The layout in Missing will be taken. |

## First things to verify on the Mac

The engine has never been run on a Mac. Try these before starting the interface, and if there is a problem fix the engine first:

1. Does `bash engine/bootstrap.sh /tmp/ses-runtime engine` run to the end on Apple Silicon.
2. `SES_TEST_MODEL=1 /tmp/ses-runtime/venv/bin/python -m pytest engine/tests` (install pytest into that environment): does generation run on the `mps` device. If it does not, try with `SES_CIHAZ=cpu` and note the difference.
3. `voices.add` with an m4a recording: does the `afconvert` path work.
4. Does the Turbo model generate with a reference recording. There is a float32 fix for Turbo in `core.py`, do not remove it.

## Architecture

```
SesStudyosu.app
  Contents/Resources/engine/        build.sh copies the repo's engine/ folder here (except tests and __pycache__)

~/Library/Application Support/SesStudyosu/
  runtime/                          uv, Python and packages installed by bootstrap.sh
  modeller/                         HF_HOME: model files
  sesler/ metinler/ ciktilar/ onbellek/    SES_KLASOR: user data

~/Library/Logs/SesStudyosu/engine.log      the engine's stderr output
```

Launch order:

1. Run `bootstrap.sh <runtime> <Resources/engine>`. If it is installed it returns `skip` in a few seconds; if not, show the setup screen (S-002). If an update changed `requirements.txt`, it installs what is missing itself.
2. Start the engine: `<runtime>/venv/bin/python -m ses_engine serve`, working directory `Resources/engine`, environment: `SES_KLASOR`, `HF_HOME`.
3. Wait for the `ready` event, fill the lists right away (`voices.list`, `history.list`, `texts.list`, `models.status`). Call `ping` in the background because it loads torch.

The app talks to the engine only through the `docs/ENGINE.md` protocol. The engine holds the data: do not open a SwiftData model, do not read or write the JSON files from Swift.

## What to take from Missing

Clone Missing next to the project: `gh repo clone firewallstudio/Missing ../Missing`. To compare the look with screenshots, use BAMA's `design-from-app` skill on Missing.

| Need | Source in Missing |
| --- | --- |
| Glass surfaces, selected row look | `Sources/GlassUI.swift`: `GlassBlur`, `.glass(radius:)`, `.darkGlass(radius:)`, `SelectionLook` |
| Brand color, buttons, switch | `Sources/Brand.swift`: `Brand.red`, `BrandButtonStyle`, `GlassButtonStyle`, `BrandSwitchStyle` |
| Settings window layout | `Sources/Settings.swift` |
| Updater and update window | `Sources/Updater.swift`, `Sources/UpdatePopup.swift` |
| Release notes | `Sources/Changelog.swift`, `CHANGELOG.md`, `VERSION` |
| Localization | `Sources/Localization.swift`: `L("...")` |
| Build, release, install | `build.sh`, `release.sh`, `install.sh`, `signing/` |

The interface language is Turkish. The engine's error messages of kind `user` are already in Turkish and are shown to the user as they are.

## Identity

- App name: `SesStudyosu`, display name "Missing Sound"
- Bundle identifier: `com.firewallstudio.sesstudyosu`
- Local folder: `~/Developer/SesStudyosu`, GitHub: `firewallstudio/ses-studyosu` (private)
- Signing: its own certificate as in Missing ("Ses Studyosu Code Signing"); the updater's fixed signature rule is written for this identity

## Open decision: where updates are pulled from

The source repo is private, so the anonymous GitHub Releases check in Missing does not work as it is. There are two ways, the repo owner will decide. Do not publish anything public before the decision is made.

| Way | How | Cost |
| --- | --- | --- |
| Public release repo | The `firewallstudio/booksquare-releases` layout: the code stays private, the signed zip goes into a separate public repo. Missing's updater works almost unchanged. | The Python engine code inside the zip becomes public. |
| Private release | Releases stay in the private repo; the updater downloads with `gh auth token` or an access token in the Keychain. | Every user needs GitHub access. |

S-020 can wait until this decision. When writing the updater, keep the repo name and the authorization in a single configuration point.

## Rules

- Do not port the engine to Swift. If an engine change is needed, make it in `engine/`, `pytest engine/tests` must pass, if the protocol changed `docs/ENGINE.md` must be updated, and `engine/VERSION` must go up.
- `engine/requirements.txt` pins a fixed version (`chatterbox-tts==0.1.7`). Upgrading is a separate job: the file lists in `models.py` and the Turbo fix depend on the version.
- User data (voices, texts, outputs) and signing secrets do not go into the repo.
- Deletions (voice, generation) always ask for confirmation.
- When a story is finished, update the `Status` line in `docs/STORIES.md`.

## Leftovers from the old Python version

The old `ses-studyosu` folder may still be on the user's computer (with `sesler`, `metinler`, `ciktilar` inside). S-019 imports it. After the import is verified, tell the user that the old folder can be deleted; do not delete it yourself.
