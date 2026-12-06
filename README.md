# Missing Sound

**English** | [Türkçe](README.tr.md)

Clone a voice and read long texts aloud, entirely on your own computer. Missing Sound is a native
macOS app (SwiftUI) and a Windows app (Electron) on top of one local voice engine built on
[Chatterbox](https://github.com/resemble-ai/chatterbox). Your text and your recordings never leave
the machine, there is no account and no subscription.

![The Generate page](docs/images/generate-idle.png)

> The app's interface is Turkish. This page explains every screen in English and gives the
> Turkish label next to it.

## Contents

- [What it does](#what-it-does)
- [Install](#install)
- [First launch](#first-launch)
- [How to use it](#how-to-use-it)
- [Models](#models)
- [Keyboard shortcuts](#keyboard-shortcuts)
- [Where your data lives](#where-your-data-lives)
- [Updates](#updates)
- [How it is built](#how-it-is-built)
- [Build from source](#build-from-source)
- [Contributors](#contributors)

## What it does

- **Reads long texts.** Paste a script of any length; a 24-minute text is split into about 140
  parts, generated one by one and joined into a single WAV file.
- **Clones a voice** from 6 to 40 seconds of audio: a file, a drag and drop, or a microphone
  recording. 15 to 20 seconds of clean speech works best.
- **Emotions per part.** Add extra recordings of the same voice read in a mood (happy, sad,
  excited, whisper...). Split the text first, pick an emotion for each part, then generate: each
  part is cloned from the recording you chose.
- **Review before merging.** Parts wait on their own page. Listen to each, fix the text of a bad
  one, regenerate only that part, then merge.
- **Survives interruptions.** Stop a job, quit the app or lose power: finished parts are kept and
  the job continues from where it stopped. A failed part does not stop the others.
- **23 languages** with the multilingual model, English with the standard and turbo models.
- **History** grouped by day: listen, reveal the file, drag it into your editor, reopen its text.
- **Runs offline** after the first setup and model download.

## Install

Everything is on the [Releases page](https://github.com/firewallstudio/missing-sound/releases/latest).

### macOS

Requires an Apple Silicon Mac with macOS 26 or later.

Download `MissingSound.zip`, unzip it and move **Missing Sound** to Applications. Or, from Terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/firewallstudio/missing-sound/master/install.sh | bash
```

The script downloads the latest release, installs it only if it is signed with the firewallstudio
certificate, and opens it.

### Windows

Requires Windows 10 or 11, 64-bit. An NVIDIA graphics card is used when there is one; without it
the CPU does the work, which is slower.

Download `MissingSound-Setup-x.y.z.exe` and run it. The installer is not code-signed yet, so
Windows shows "Windows protected your PC": choose **More info**, then **Run anyway**.

## First launch

1. **Setup.** The app downloads its own Python and the engine's packages (no Terminal, nothing
   installed system-wide). This takes a few minutes once.
2. **Model.** The first time you generate, the app offers to download the model (3 to 4 GB). The
   download shows speed and time left at the bottom left, and can be stopped and resumed.

## How to use it

The sidebar has four pages and, at the bottom, Settings and Update.

### Generate ("Seslendir")

Give the project a name, choose a voice, a language and a model, and paste the text.

- An empty line starts a new paragraph (a longer pause).
- A line that says `[beat]`, or two empty lines, makes a long pause.
- Markdown headings (`# Chapter 1`) can be skipped instead of read (Settings).
- Under the text you see the word count, the number of parts and the estimated length.
- `.txt` and `.md` files can be opened or dropped onto the text; texts can be saved by project name.

**Seslendir** (Generate) splits the text and starts generating. **Parçalara böl** (Split into
parts) only splits, so you can choose emotions first.

### My voices ("Seslerim")

![The My voices page](docs/images/voices-list.png)

**Ses klonla** (Clone a voice) takes a recording from a file or the microphone, plus a name and a
language. Under each voice, **Duygu ekle** (Add emotion) takes another recording of the same
person read in that mood. Each recording can be played and deleted; deleting always asks first.

### Parts ("Parçalar")

![Parts split, with an emotion chosen for two of them](docs/images/parts-split.png)

Every job is a "work" made of parts. For each part you can:

- play it,
- edit its text and regenerate just that part,
- choose an emotion ("Ana ses" means the main recording),
- see why it failed, in red, and try again.

**Üret** (Generate) makes the missing parts, **Birleştir** (Merge) joins the ready parts into one
file and adds it to History. If you prefer merging by itself, turn on auto-merge in Settings.

### History ("Geçmiş")

![The History page](docs/images/history-list.png)

Merged files, grouped by day. Play them in the built-in player, show them in Finder or Explorer,
drag them into another app, reopen the text they were made from, or delete them.

### Settings ("Ayarlar")

- **General:** import voices, texts and generations from an older folder.
- **Generation:** expressiveness, pace (CFG), temperature, seed, the longest part in characters,
  the pauses after a sentence, a paragraph and a `[beat]`, skipping headings, auto-merge.
- **Models:** download or remove each model, with sizes.
- **Update:** current version, check now, automatic checks.

## Models

| Model | Languages | Download | Notes |
| --- | --- | --- | --- |
| Standart | English | about 3.2 GB | The default for English. |
| Turbo | English | about 4.0 GB | Faster. |
| Çok dilli (Multilingual) | 23 languages, Turkish included | about 3.2 GB | Used for every language other than English. |

"Otomatik" (Automatic) picks the model from the language. The models are
[Chatterbox](https://huggingface.co/ResembleAI/chatterbox) and Chatterbox Turbo by Resemble AI,
downloaded from Hugging Face. Audio made with them carries Resemble AI's inaudible Perth watermark.

## Keyboard shortcuts

On Windows use Ctrl instead of ⌘.

| Shortcut | Action |
| --- | --- |
| ⌘↩ | Generate |
| ⌘⇧↩ | Split into parts |
| ⌘. | Stop |
| ⌘B | Merge the parts |
| ⌘R | Generate the missing parts |
| ⌘N | Clone a voice |
| ⌘O / ⌘S | Open a text file / save the text |
| ⌘1 to ⌘4 | Switch page |
| Space | Play / pause |

## Where your data lives

| | macOS | Windows |
| --- | --- | --- |
| Voices, texts, works, generated audio | `~/Library/Application Support/SesStudyosu` | `%APPDATA%\SesStudyosu` |
| Models and the Python runtime | the same folder (`modeller`, `runtime`) | the same folder |

The folder keeps the app's first name, "Ses Stüdyosu", so that existing installs keep their data.
Removing the app does not remove this folder.

## Updates

Both apps check GitHub Releases and update themselves. The Mac app only installs a download that
is signed with the firewallstudio release certificate. Release notes are in
[CHANGELOG.md](CHANGELOG.md).

## How it is built

```
Sources/SesStudyosu      the Mac app (SwiftUI)
Sources/SesStudyosuKit   protocol parsing, formatting, setup steps (no UI, unit tested)
windows/                 the Windows app (Electron, plain JavaScript)
engine/                  the voice engine (Python, Chatterbox), shared by both apps
docs/                    brief, user stories, engine protocol
```

The apps start the engine as a child process and talk to it over stdin/stdout, one JSON object per
line ([docs/ENGINE.md](docs/ENGINE.md)). The engine owns all data; the apps never touch its files.
Internal names (the Swift targets, the bundle id, folder and status names inside the engine) still
use the first name or Turkish words; they are identifiers and are kept so that installed copies
keep working.

More: [docs/BRIEF.md](docs/BRIEF.md) (what the app is for),
[docs/STORIES.md](docs/STORIES.md) (every feature with its acceptance checks),
[CLAUDE.md](CLAUDE.md) (build, test and design rules).

## Build from source

**Mac** (Command Line Tools are enough, Xcode is not needed):

```bash
./build.sh --open        # build, sign, install, open
tools/test.sh            # unit tests
tools/selftest.sh        # the app drives the real engine on a /tmp data folder
tools/snap.sh            # a PNG of every screen, with sample data
```

**Engine** on its own:

```bash
bash engine/bootstrap.sh /tmp/ses-runtime engine
/tmp/ses-runtime/venv/bin/python -m pip install pytest
/tmp/ses-runtime/venv/bin/python -m pytest engine/tests
```

**Windows app:** `cd windows && npm ci && npm start` on Windows, or `tools/win-dev.sh` on a Mac.
The installer is built by GitHub Actions ([windows.yml](.github/workflows/windows.yml)) on every
published release.

## Contributors

- [Ahmet Debelemez](https://github.com/debelemez) ([firewallstudio](https://github.com/firewallstudio)): idea, design, direction, testing
- [Claude](https://claude.com/claude-code) (Anthropic): code, written with Claude Code

The look comes from [Missing](https://github.com/firewallstudio/Missing), firewallstudio's other
Mac app. The voice models are [Chatterbox](https://github.com/resemble-ai/chatterbox) by Resemble AI.
