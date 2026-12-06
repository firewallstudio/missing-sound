# Voice engine protocol

The engine is a Python process with no interface. The app starts it and talks to it over standard input/output, with messages where every line is one JSON object.

## Starting

```
<runtime>/venv/bin/python -m ses_engine serve      # working directory: engine/
```

| Environment variable | Meaning |
| --- | --- |
| `SES_KLASOR` | Data folder (voices, texts, outputs, cache). If not given, `~/Library/Application Support/SesStudyosu` on macOS, `%APPDATA%\SesStudyosu` on Windows. |
| `HF_HOME` | Folder where the model files live. If not given, `~/.cache/huggingface`. |
| `SES_CIHAZ` | `mps`, `cpu` or `cuda`. If not given, it is chosen automatically. |
| `SES_LANG` | Language of every text made for the user: `en` (default) or `tr`. An unknown value means `en`. See "Language". |

- stdout carries only protocol lines. Library output and tracebacks go to stderr: the app should write stderr to a log file.
- As soon as the process starts, `{"event":"ready","engine_version":"1.4.0","lang":"en"}` arrives.
- List calls (voices, history, texts, model status) answer right away. `ping` and the first generation can take a few seconds because they load torch.
- If stdin closes or `shutdown` arrives, the engine stops the running job and exits.

## Message format

```
Request:   {"id": 7, "method": "voices.list", "params": {}}
Response:  {"id": 7, "result": [...]}
Error:     {"id": 7, "error": {"message": "Give the voice a name.", "kind": "user"}}
Event:     {"event": "generate.progress", "job": "a1b2c3d4", "done": 3, "total": 144}
```

`error.kind`: if `user`, the message is shown to the user as it is (in the current language, actionable). If `internal`, it is an unexpected error.

Only one long job runs at a time (generation or model download). If a second job is started while one is running, an error is returned. Short calls are answered while a job is running too.

## Language

The engine speaks English (`en`, the default) and Turkish (`tr`). The language is read from `SES_LANG` when the process starts and changed while it runs with `language.set {"lang": "en"|"tr"}`, which answers `{"lang": "<lang>"}`; any other value is a `user` error and changes nothing. The switch takes effect at once for everything produced afterwards. The engine does not save the language: the app passes `SES_LANG` at every start.

What follows the language: error messages, `generate.log` lines, `models.error` messages, the names in `options` (`languages`, `models`, `styles`) and in `models.status`, `device_name` in `ping`, the name of the built-in voice (`voice` of a work or history entry with an empty `voice_slug`: "Built-in voice" / "Hazır ses"), the fallback title "Voiceover" / "Seslendirme", the usage text of `python -m ses_engine`, and the step messages of `bootstrap.sh` and `bootstrap.ps1` (they read `SES_LANG` too).

What never changes: JSON keys, status values (`hazir`, `bekliyor`, `hata`), pause kinds, folder and file names, model keys (`otomatik`, `standart`, `turbo`, `cokdilli`), language codes, environment variable names, and what the user typed (voice, emotion and project names). Texts already stored keep the language they were made in: the `error` of a failed part, and lines already sent.

Names are not pushed: after `language.set` the app calls `options` and `models.status` again, and reloads the lists that show a voice name (`works.list`, `works.get`, `history.list`).

In the code both texts stand at the call site, `t("Voice not found.", "Ses bulunamadı.")` (`ses_engine/i18n.py`); there are no key tables.

## Methods

### General

| Method | Parameters | Result |
| --- | --- | --- |
| `ping` | | `engine_version`, `device`, `device_name`, `data_dir`, `lang`, `python`, `busy`, `job_kind` |
| `options` | | `lang`, `languages` [{code, name}], `models` [{key, name}], `styles` [name], `defaults`, `min_ref_seconds`, `max_ref_seconds`. Names are in the current language |
| `language.set` | `lang` (`en` or `tr`) | `{lang}` |
| `settings.get` | | Saved generation settings |
| `settings.set` | Setting fields | Merged settings |
| `job.stop` | | `stopping`, `job_kind` |
| `shutdown` | | `true`, then the process exits |

### Models

| Method | Parameters | Result |
| --- | --- | --- |
| `models.status` | | [{`kind`, `name`, `downloaded`, `files_present`, `files_total`, `bytes_on_disk`, `approx_bytes`}]; `name` is in the current language |
| `models.download` | `kind` | `{job}`; then events |

Events: `models.progress` {job, kind, downloaded, total, file}, `models.done`, `models.stopped`, `models.error` {message}.

The engine does the download itself (`models._fetch`) and writes to the Hugging Face cache layout: `blobs/<etag>` and the `snapshots/<commit>/<file>` link. Because Hugging Face's CDN limits the speed per connection (measured: one connection ~0.4 MB/s, 8 connections ~9 MB/s), files larger than 16 MB are split into 32 MB chunks and downloaded in parallel over 8 connections. A partial file stays as `blobs/<etag>.ses.part` with a fixed name, and how much of each chunk is downloaded is kept in `blobs/<etag>.ses.json`; when called again, every chunk continues from the byte where it stopped with HTTP Range. When it finishes, the sha256 is verified. huggingface_hub 1.x's own download is not used because on every attempt it opens a new temporary file with a random name and starts from the beginning; the `.incomplete` files it leaves behind are deleted at the start of the download. Two processes cannot download the same model at once (`.locks/ses-download.lock`); the second one gets `models.error`. Large files live in the xet store on Hugging Face and the plain HTTPS address goes through a bridge abroad; the speed per connection can drop to 0.03-0.4 MB/s. For this reason a file that has not been downloaded at all, or that has more than 128 MB left, is first downloaded directly with the xet client (`models._fetch_xet`, measured 2-20 MB/s, varies by server), under the temporary name `blobs/<etag>.ses.xet`. Xet cannot resume a file that was cut off: if it is stopped, `.ses.xet` is deleted and the next attempt starts from the beginning. If xet returns an error or makes no progress for 90 s, the download continues over the chunked HTTPS path above. A file that was mostly downloaded over HTTPS finishes over HTTPS. `HF_HUB_DISABLE_XET=1` stays so that huggingface_hub's own download does not use xet; `SES_NO_XET=1` turns xet off completely.

Model kinds: `standart` (English), `turbo` (English, fast), `cokdilli` (23 languages). If a download is cut off, it continues from where it stopped when called again. Generation loads only from downloaded files, it does not go to the network.

### Voices

| Method | Parameters | Result |
| --- | --- | --- |
| `voices.list` | | [{`slug`, `name`, `lang`, `note`, `seconds`, `created`, `file`, `path`, `styles`}] |
| `voices.add` | `name`, `path`, `lang`, `note` | The added voice |
| `voices.remove` | `slug` | `{name}` (emotion recordings are deleted too) |
| `voices.add_style` | `slug`, `name`, `path` | Voice (with the new `styles`). If an emotion with the same name exists, its recording is replaced |
| `voices.remove_style` | `slug`, `style` | Voice |

**Emotions.** Each voice can have emotion recordings under it: `styles` = [{`key`, `name`, `seconds`, `created`, `file`, `path`}]. An emotion is a separate reference recording that the same person read with that emotion (`sesler/<slug>--<key>-<random>.wav`); it goes through the same rules as the main recording (trimming, 6-40 s). If an emotion is chosen for a part, that part is cloned from this recording; parts with no choice are read with the main recording. `options.styles` gives the suggested names in the current language (Happy, Sad, Angry, Excited, Calm, Whisper; in Turkish Mutlu, Üzgün, Kızgın, Heyecanlı, Sakin, Fısıltı); the name is free and is stored as typed.

`voices.add` reads the recording (wav, mp3, flac; macOS `afconvert` for m4a), trims the silence at the start and the end, cuts it if it is longer than 40 seconds, and returns a `user` error if it is shorter than 6 seconds.

### Texts

| Method | Parameters | Result |
| --- | --- | --- |
| `texts.list` | | [name] |
| `texts.load` | `name` | `{name, text}` |
| `texts.save` | `name`, `text` | `{name}` |
| `texts.remove` | `name` | `true` |
| `text.stats` | `text`, `max_chars`, `skip_headings` | `{words, chunks, minutes}` |

### Generation

`generate.start` parameters:

| Field | Default | Meaning |
| --- | --- | --- |
| `text` | required | The text to read aloud |
| `project` | "" | Appears in the output name and in the history. Empty, "Voiceover" or "Seslendirme" means: use the first words of the text |
| `voice` | "" | Voice `slug`; if empty, the model's built-in voice |
| `lang` | "en" | Language code |
| `model` | "otomatik" | `otomatik`, `standart`, `turbo`, `cokdilli`. For a language other than English, `cokdilli` is always used |
| `exaggeration` | 0.5 | Emotion intensity (no effect in Turbo) |
| `cfg` | 0.5 | Pace control |
| `temperature` | 0.8 | Variety |
| `seed` | 0 | 0 is random; a fixed number gives the same result |
| `max_chars` | 280 | Maximum characters per part |
| `pause_sentence`, `pause_para`, `pause_long` | 220, 550, 1100 | Pauses (ms) |
| `skip_headings` | true | Do not read lines that start with `#` |
| `fresh` | false | Ignore the cache |
| `auto_merge` | setting | Merge automatically when the parts are done (if not given, the value in `ayarlar.json`; default `false`) |
| `work`, `parts` | | Continue an existing work: `work` is the id, `parts` the indexes of the parts to regenerate (if empty, all that have no audio). In this case `text` is not needed |

Events: `generate.work` {work}, `generate.log` {line}, `generate.progress` {done, total}, `generate.part` {work, part}, `generate.done` {work, ready, total, failed, entry}, `generate.stopped` {done, total}, `generate.error` {message, kind}.

Generation writes the text into a **work** (`calismalar/<id>/calisma.json` + the part WAVs). The `entry` in `generate.done` is filled only when `auto_merge` is on and all parts are ready; otherwise it is `null` and the parts wait until `works.merge` is called. If a part fails, the job does not stop: the part moves to the `hata` status (the `error` field) and is counted in `failed`. If the project name is empty, "Voiceover" or "Seslendirme" (the names the apps fill in, in either language), the title is the first three words of the text.

### Works (parts)

| Method | Parameter | Result |
| --- | --- | --- |
| `works.list` | | Work summaries, newest first: `id`, `title`, `created`, `voice`, `voice_slug`, `lang`, `model`, `total`, `ready`, `failed`, `seconds`, `merged` |
| `works.get` | `id` | Summary + `parts`: `index`, `text`, `pause`, `status` (`hazir`, `bekliyor`, `hata`), `seconds`, `path`, `error`, `style` |
| `works.create` | `generate.start` fields (`text`, `voice`, `lang`, ...) | Same as `works.get`. Splits the text into parts, **does not generate**: all parts are `bekliyor`. They are then generated with `generate.start {work}` |
| `works.set_text` | `id`, `index`, `text` | Part; its old audio is deleted, it becomes `bekliyor`, `merged` is cleared |
| `works.set_style` | `id`, `index`, `style` | Part. `style` is an emotion key of the work's voice or `""` (main recording); if it changes, its old audio is deleted and it becomes `bekliyor` |
| `works.merge` | `id` | `entry` (+ `work`); a `user` error if not all parts are ready. The work is not deleted, `merged` holds the output name |
| `works.remove` | `id` | `true` (the part audio is deleted; the outputs in the history stay) |

While generation is running, `works.set_text`, `works.set_style`, `works.merge`, `works.remove`, `voices.remove_style` return a `user` error. During generation each emotion recording is prepared once and kept in memory for the whole job; the parts are generated in order. A part whose emotion recording was deleted is read with the main recording (noted in the log).

### Memory

On Apple Silicon, PyTorch's GPU pool, when unlimited, grew to 25 GB on a single part and returned "MPS backend out of memory" (real usage ~3 GB). Before torch is loaded, the engine limits the pool with `PYTORCH_MPS_HIGH_WATERMARK_RATIO`: 8 GB by default (never more than half of the RAM), changed with `SES_GPU_GB`. Measured (24 GB Mac, 22 parts): same speed, 6.3-6.5 GB. The pool is emptied after every part. If memory still fills up, the part is first retried after emptying, then the model is moved to the CPU (`Engine.move_to_cpu`, it stays that way for the life of the process; ~1.4 times slower, ~4 GB).

`entry`: `file`, `path`, `text_path`, `title`, `project`, `voice`, `voice_slug`, `lang`, `model`, `seconds`, `words`, `seed`, `created`.

Text rules: an empty line is a paragraph pause; a double empty line or a `[beat]` line on its own is a long pause; other lines in square brackets are not read. Every part is written to the `onbellek` folder: when a stopped or interrupted job is started again, it skips the parts already generated.

### History and maintenance

| Method | Parameters | Result |
| --- | --- | --- |
| `history.list` | | List of `entry`, newest first (+ `path`, `text_path`) |
| `history.text` | `file` | `{text}` |
| `history.remove` | `file` | `true` (the audio and the text file are deleted) |
| `cache.clear` | | `{removed}` |
| `library.import` | `path` | `{voices, texts, outputs}`: imports from an older Ses Stüdyosu folder, does not overwrite what exists |

## Runtime setup

`engine/bootstrap.sh <runtime_folder> [engine_folder]` sets up the environment without looking for Python or Homebrew on the system: it downloads uv, uv installs its own Python 3.11, it installs the `requirements.txt` packages and verifies.

Every step is one JSON line on stdout:

```
{"step":"uv|python|venv|deps|verify","status":"start|done|skip|log|error","message":"..."}
{"step":"all","status":"done","message":"<path to python inside the venv>"}
```

The `message` of a step is English, or Turkish when `SES_LANG=tr` is in the environment; `step` and `status` are the same in both. Exit code 0 is success, 1 is an error. Running it again is safe: if the requirements have not changed, it returns `{"step":"all","status":"skip"}` and exits in a few seconds. The app can run it at every launch; if an engine update changed `requirements.txt`, what is missing is installed automatically.

## Windows

The engine runs on Windows with the same protocol too (`<runtime>\venv\Scripts\python.exe -m ses_engine serve`); the Electron app in the `windows/` folder starts it.

- Setup: `engine/bootstrap.ps1 <runtime_folder> [engine_folder]` emits the same JSON lines as `bootstrap.sh`. If `nvidia-smi` runs, it first installs PyTorch with CUDA (`torch==2.6.0`, the `cu124` index; the Windows wheel on PyPI is CPU only). `SES_TORCH=cpu` or `cuda` forces the choice. The file is saved as UTF-8 with BOM (Windows PowerShell 5.1 reads a file without BOM as ANSI).
- The download lock uses `msvcrt.locking` instead of `fcntl`, chunk writing uses `lseek` + `write` instead of `os.pwrite`.
- A symbolic link needs a privilege: if the `snapshots/<commit>/<file>` link cannot be created, the blob is moved there; the next call finds the file with the right size there and skips the download.
- m4a recordings are read only if `ffmpeg` is on PATH; the app suggests wav, mp3, flac and ogg on Windows.
- The memory limit (`PYTORCH_MPS_HIGH_WATERMARK_RATIO`) is applied only on macOS.

## Tests

```
pytest engine/tests                      # fast, needs no model
SES_TEST_MODEL=1 pytest engine/tests     # real generation, resuming from cache, stopping
```

`engine/tests/client.py` is a small client for trying the protocol by hand.
