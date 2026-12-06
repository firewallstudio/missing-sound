# Missing Sound

The app is called "Missing Sound" (until 0.2.0: "Ses Stüdyosu"). The first name stays in the code and on
disk: the Swift targets `SesStudyosu` / `SesStudyosuKit`, the executable, the bundle id
`com.firewallstudio.sesstudyosu`, the data folder `Application Support/SesStudyosu`, the engine's Turkish
folder and status names. Do not rename those: installed copies find their data and updates by them.
The installed bundle is `Missing Sound.app`; the GitHub repo is `firewallstudio/missing-sound`.

A native macOS app in SwiftUI that clones a voice and reads long texts aloud on
this Mac. The voice engine is Python (`engine/`); the app starts it and talks to
it over stdin/stdout (`docs/ENGINE.md`). The engine owns all data: no SwiftData,
and the app never reads or writes the engine's JSON files itself.

Read first: `docs/HANDOFF.md`, `docs/BRIEF.md`, `docs/STORIES.md`, `docs/ENGINE.md`.

## Layout

- `Sources/SesStudyosu/` the app.
  - `App.swift` window, menus, quit confirmation. `ContentView.swift` setup screen or sidebar + pages.
  - `Engine/` `EngineClient` (process, calls by id, events, one restart), `BootstrapRunner` (bootstrap.sh), `Paths`.
  - `Model/` `AppModel` (all window state, engine events), `Player`, `Records` (Voice, Entry, ModelStatus).
  - `Views/` one file per page or overlay. `UI/` shared look.
- `Sources/SesStudyosuKit/` protocol parsing, routing, setup steps, formatting. No SwiftUI. Tests in `Tests/SesStudyosuKitTests/`.
- `engine/` the Python engine. `build.sh` copies it to `Contents/Resources/engine` (without tests).
- `windows/` the Windows app (Electron, plain JS, no bundler): `main.js` (setup, engine process, updater, menu), `preload.js` (the `studio` bridge), `lib/engine.js`, `renderer/` (`app.js` pages, `format.js` shared wording, `style.css` the same look in CSS, `sample.js` screenshot data, `selftest.js`). It runs the same `engine/`; first launch runs `engine/bootstrap.ps1`.
- `build.sh` builds, signs, installs. Install path: `tools/app-path.sh` (`~/Applications` if writable, else `~/Library/Developer/SesStudyosu/Applications`).

## Build and check

This Mac has Command Line Tools only (no Xcode). `build.sh` and `tools/test.sh` handle it: native SwiftPM
build system, the macOS 26.5 SDK (the newer SDK needs a SwiftUI macro plugin CLT lacks), and the CLT
Testing.framework path. No SwiftData or other macros that need Xcode plugins. Without actool the icon is the classic `Resources/AppIcon.icns` drawn by `tools/classic_icon.swift`.

- Build and install: `./build.sh` (`--open` restarts the app). Fix warnings.
- Unit tests: `tools/test.sh`.
- Self-test with the real engine: `tools/selftest.sh`. Uses a /tmp data folder, the installed runtime and models. Exit 0 when every check passes. Add checks for every story with logic in `SelfTest.swift`.
- Engine tests: `<runtime>/venv/bin/python -m pytest engine/tests` (add `SES_TEST_MODEL=1` for real generation).
- After every UI change: `tools/snap.sh` writes `/tmp/SesStudyosu-shots/<scene>.png` for every scene in `Snapshot.Scene` (sample state, no engine) and `settings-general.png`. Look at them. `APP_SNAPSHOT_PAGES=player,generate-idle tools/snap.sh` limits the scenes. Add a scene for every new screen in `docs/STORIES.md`.
- Windows app: `tools/win-dev.sh` runs it on this Mac (node_modules lives in `~/Library/Developer/SesStudyosu/windows-dev` because exFAT has no symlinks); `test` unit tests, `shots` writes `/tmp/SesStudyosu-win-shots/<scene>.png` (look at them after every change in `windows/renderer/`), `selftest` runs the real engine with /tmp data. A change to a page on the Mac app needs the same change in `windows/renderer/`, and the other way round. The installer is built only by `.github/workflows/windows.yml` (on every published release it adds `MissingSound-Setup-x.y.z.exe`, blockmap and `latest.yml` to the release; on pushes to `windows/` or `engine/` it builds and runs the engine tests on Windows). After pushing such a change check the run: `gh run list --workflow windows.yml`.
- Release: bump `VERSION`, add `## x.y.z` to `CHANGELOG.md` (English) and `CHANGELOG.tr.md` (Turkish), commit, push, then `./release.sh` (`--dry-run` first). It signs with "Missing Code Signing" (the firewallstudio certificate Missing uses) and publishes `MissingSound.zip` to GitHub Releases, plus `SesStudyosu.zip` (the same app under its first name, for the updaters of 0.2.0 and older). The release notes are the English section, then the Turkish one under `## Türkçe`; the apps show the part in their own language. The updater (`Engine/Updater.swift`), `install.sh` and `release.sh` share one signature rule; change all three together.
- Never test against the real data in `~/Library/Application Support/SesStudyosu/`. Tests set `APP_DATA` to /tmp.

## Design rules

The look is Missing's (firewallstudio/Missing, cloned at `../Missing`), not stock macOS:

- `UI/GlassUI.swift` and `UI/Brand.swift` are copied from Missing unchanged. Do not edit them; copy again if Missing changes.
- Windows: `.glassWindow()` (transparent title bar, `GlassBlur` + 32% black, white text, dark scheme, Brand red tint and accent).
- Sidebar like Missing's Settings: 210 pt, black 18%, selected page is a red pill. Page title 22 pt bold, 26 pt side padding, 40 pt top.
- Surfaces: `Panel` (white 6%, 16 pt radius, white 10% border). Lists: `SelectionLook`. Overlays: `.darkGlass(radius:)`.
- Buttons: `BrandButtonStyle` for the main action, `GlassButtonStyle` for the rest. Switches: `BrandToggle`.
- Draw overlays inside the window (like `DownloadOverlay`), not as sheets, so snapshots capture them.
- Spacing from `Space` in `UI/Grid.swift`.
- UI text is English by default and Turkish when chosen in Settings > General (S-030). Every user-visible string is written with both texts at the call site: `L("Generate", "Seslendir")` (Swift: `SesStudyosuKit/Language.swift`; Windows: `renderer/format.js`; engine: `t(en, tr)` in `ses_engine/i18n.py`). Never add a string in one language only, and keep the two apps' wording the same. The Mac app stores the choice in UserDefaults (`app.language`), the Windows app in `language.json` in its userData folder. `APP_LANG=tr` runs snapshots, shots and self-tests in Turkish (`tools/snap.sh`, `tools/selftest.sh`, `tools/win-dev.sh` default to English); look at both languages after a UI change. The engine gets the language through `SES_LANG` and `language.set`; its errors of kind `user` are shown as they are. Everything on GitHub (README, docs, changelog, comments, commit messages, workflow names) is English; `README.tr.md` and `CHANGELOG.tr.md` are the Turkish copies and change together with the English ones.
- Every action has a menu item and a shortcut (Seslendirme menu: ⌘↩ Seslendir, ⌘⇧↩ Parçalara Böl, ⌘. Durdur, ⌘B Parçaları Birleştir, ⌘R Eksik Parçaları Üret; ⌘1-4 pages; Space plays).
- Deleting a voice, a generation or a work's parts always asks first.
- Generating fills a work on the Parçalar page (`engine/ses_engine/works.py`, `AppModel+Works.swift`); nothing reaches Geçmiş until "Birleştir" (or the auto-merge setting). "Parçalara böl" makes the work without generating, so an emotion (a voice's extra reference recording, `styles`) can be chosen per part first.

## Git

- One story per commit, message says what the user can now do. Update `Status:` in `docs/STORIES.md` in the same commit.
- The repo lives on an exFAT disk that creates `._*` files, also inside `.git`. They are ignored; if git complains about a "non-monotonic index", run `find .git -name '._*' -delete`.
- User data (sesler, metinler, ciktilar, modeller) and signing secrets never go into the repo.
