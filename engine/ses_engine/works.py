"""Works: the parts of a text, before they are merged.

Generating writes every text into a "work" (calismalar/<id>/calisma.json + part WAVs). Parts
can be played one by one, their text fixed and generated again; "merge" makes one WAV of them
and adds it to history. If a part fails the job goes on: the part is marked "hata", the rest continues.

A work can also be opened without generating (prepare): the text is split into parts, each part
gets one of the voice's emotion recordings (set_style), then it is generated. A part with no emotion is read with the main recording.
"""
from __future__ import annotations

import gc
import hashlib
import json
import shutil
import time
import uuid
from datetime import datetime
from pathlib import Path
from typing import Callable, Iterator

import numpy as np
import soundfile as sf

from . import core
from .core import StudioError

WORKS = core.ROOT / "calismalar"
WORKS.mkdir(parents=True, exist_ok=True)

DEFAULT_PROJECT = "Seslendirme"


def title_from(text: str, words: int = 3) -> str:
    """The first few words of the text: shown as the name in history and in works."""
    items = core.parse_script(text or "", 280, True)
    first = items[0][0] if items else (text or "").strip()
    out = " ".join(first.split()[:words]).strip(" .,;:!?…\"'“”’()[]-")
    return (out[:40] or DEFAULT_PROJECT)


def _dir(work_id: str) -> Path:
    name = Path(work_id or "").name
    if not name or name != work_id:
        raise StudioError("Çalışma bulunamadı.")
    return WORKS / name


def _load(work_id: str) -> dict:
    data = core._read_json(_dir(work_id) / "calisma.json", None)
    if not isinstance(data, dict):
        raise StudioError("Çalışma bulunamadı.")
    return data


def _save(work: dict) -> None:
    d = _dir(work["id"])
    d.mkdir(parents=True, exist_ok=True)
    core._write_json(d / "calisma.json", work)


def _part_view(work: dict, i: int) -> dict:
    p = work["parts"][i]
    path = _dir(work["id"]) / p["file"] if p.get("file") else None
    ready = path is not None and path.exists()
    status = "hazir" if ready else ("hata" if p.get("error") else "bekliyor")
    return {"index": i, "text": p["text"], "pause": p["pause"], "status": status,
            "seconds": p.get("seconds", 0) if ready else 0, "path": str(path) if ready else "",
            "error": p.get("error", "") if not ready else "", "style": p.get("style", "")}


def _summary(work: dict) -> dict:
    parts = [_part_view(work, i) for i in range(len(work["parts"]))]
    return {
        "id": work["id"], "title": work["title"], "created": work["created"],
        "voice": work.get("voice_name", ""), "voice_slug": work.get("voice", ""),
        "lang": work.get("lang", ""), "model": work.get("model", ""),
        "total": len(parts), "ready": sum(p["status"] == "hazir" for p in parts),
        "failed": sum(p["status"] == "hata" for p in parts),
        "seconds": round(sum(p["seconds"] for p in parts), 1), "merged": work.get("merged", ""),
    }


def list_works() -> list[dict]:
    out = []
    for f in WORKS.glob("*/calisma.json"):
        data = core._read_json(f, None)
        if isinstance(data, dict) and data.get("id") == f.parent.name:
            out.append(_summary(data))
    return sorted(out, key=lambda w: w["id"], reverse=True)


def get_work(work_id: str) -> dict:
    work = _load(work_id)
    return {**_summary(work), "parts": [_part_view(work, i) for i in range(len(work["parts"]))]}


def remove_work(work_id: str) -> None:
    shutil.rmtree(_dir(work_id), ignore_errors=True)


def set_text(work_id: str, index: int, text: str) -> dict:
    """Changes the text of a part; its old audio is deleted and the part waits to be generated again."""
    work = _load(work_id)
    text = " ".join((text or "").split())
    if not 0 <= index < len(work["parts"]):
        raise StudioError("Parça bulunamadı.")
    if not text:
        raise StudioError("Parçanın metni boş olamaz.")
    p = work["parts"][index]
    if text != p["text"]:
        if p.get("file"):
            (_dir(work_id) / p["file"]).unlink(missing_ok=True)
        p.update(text=text, file="", seconds=0, error="")
        work["merged"] = ""
        work["edited"] = True
        _save(work)
    return _part_view(work, index)


def _styles(work: dict) -> dict:
    """Emotion recordings of the work's voice: key -> {name, path, ...}."""
    v = core.load_voices().get(work.get("voice") or "")
    return {s["key"]: s for s in core.voice_styles(v)} if v else {}


def set_style(work_id: str, index: int, style: str) -> dict:
    """Sets the emotion of a part ("" is the main recording); its audio, if any, is deleted and the part waits to be generated again."""
    work = _load(work_id)
    style = style or ""
    if not 0 <= index < len(work["parts"]):
        raise StudioError("Parça bulunamadı.")
    if style and style not in _styles(work):
        raise StudioError("Bu sesin böyle bir duygu kaydı yok.")
    p = work["parts"][index]
    if style != p.get("style", ""):
        if p.get("file"):
            (_dir(work_id) / p["file"]).unlink(missing_ok=True)
        p.update(style=style, file="", seconds=0, error="")
        work["merged"] = ""
        _save(work)
    return _part_view(work, index)


def prepare(job: dict) -> dict:
    """Splits the text into parts and opens the work without generating, so emotions can be chosen first."""
    return get_work(create(job)["id"])


def create(job: dict) -> dict:
    text = job.get("text") or ""
    items = core.parse_script(text, int(job.get("max_chars", 280)), bool(job.get("skip_headings", True)))
    if not items:
        raise StudioError("Seslendirilecek metin yok.")
    lang = job.get("lang") or "en"
    voice_slug = job.get("voice") or ""
    voice_name = "Hazır ses"
    if voice_slug:
        db = core.load_voices()
        if voice_slug not in db:
            raise StudioError("Seçilen ses bulunamadı.")
        voice_name = db[voice_slug]["name"]
    project = (job.get("project") or "").strip()
    if not project or project == DEFAULT_PROJECT:
        project = title_from(text)
    work = {
        "id": datetime.now().strftime("%Y%m%d-%H%M%S") + "-" + uuid.uuid4().hex[:4],
        "title": project, "created": datetime.now().strftime("%Y-%m-%d %H:%M"),
        "voice": voice_slug, "voice_name": voice_name, "lang": lang,
        "choice": job.get("model") or "otomatik",
        "model": core.resolve_model(job.get("model") or "otomatik", lang),
        "params": {"exaggeration": float(job.get("exaggeration", 0.5)), "cfg": float(job.get("cfg", 0.5)),
                   "temperature": float(job.get("temperature", 0.8)), "seed": int(job.get("seed") or 0)},
        "pauses": {"cumle": float(job.get("pause_sentence", 220)), "paragraf": float(job.get("pause_para", 550)),
                   "uzun": float(job.get("pause_long", 1100)), "son": 300.0},
        "parts": [{"text": c, "pause": k, "file": "", "seconds": 0, "error": "", "style": ""} for c, k in items],
        "merged": "", "text": text, "edited": False,
    }
    _save(work)
    return work


def _is_oom(exc: BaseException) -> bool:
    return "out of memory" in str(exc).lower()


def _free_gpu() -> None:
    gc.collect()
    try:
        import torch
        if core.device() == "mps":
            torch.mps.empty_cache()
        elif core.device() == "cuda":
            torch.cuda.empty_cache()
    except Exception:
        pass


def run_generation(job: dict, should_stop: Callable[[], bool] = lambda: False) -> Iterator[tuple]:
    """Generates the parts of a work.

    job: for a new work, the generation fields in core (text, voice, lang, ...); for an existing one
    {"work": id, "parts": [indexes] (if empty, every part that is not ready)}. "auto_merge" in both.
    Yields: ("log", str), ("progress", i, n), ("part", work_id, part), ("done", info), ("stopped", i, n).
    """
    if job.get("work"):
        work = _load(job["work"])
        wanted = [int(i) for i in (job.get("parts") or [])]
        if any(not 0 <= i < len(work["parts"]) for i in wanted):
            raise StudioError("Parça bulunamadı.")
        todo = wanted or [i for i in range(len(work["parts"])) if _part_view(work, i)["status"] != "hazir"]
        fresh = bool(wanted) or bool(job.get("fresh"))
    else:
        work = create(job)
        todo = list(range(len(work["parts"])))
        fresh = bool(job.get("fresh"))
    wid, wdir = work["id"], _dir(work["id"])
    yield ("work", wid)
    if not todo:
        yield ("done", _finish(work, job))
        return

    ref_path = None
    if work["voice"]:
        db = core.load_voices()
        if work["voice"] not in db:
            raise StudioError("Bu çalışmanın sesi silinmiş. Yeni bir seslendirme başlat.")
        ref_path = core.VOICES / db[work["voice"]]["file"]
    kind, lang = work["model"], work["lang"]
    if work.get("choice") in ("standart", "turbo") and lang != "en":
        yield ("log", "Not: İngilizce dışı dil seçildiği için Çok dilli model kullanılıyor.")
    p = core.Params(**work["params"])

    yield ("log", f"Model yükleniyor: {core.MODEL_NAMES[kind]}.")
    yield ("progress", 0, len(todo))
    t0 = time.time()
    try:
        core.ENGINE.load(kind)
    except StudioError:
        raise
    except Exception as exc:
        raise StudioError(f"Model yüklenemedi: {str(exc)[:300]}") from exc
    sr = core.ENGINE.sr
    yield ("log", f"Model hazır ({core.fmt_time(time.time() - t0)}). Ses: {work['voice_name']}. "
                  f"Parça sayısı: {len(todo)}.")
    styles = _styles(work)
    main_sig = core.file_sig(ref_path) if ref_path else "hazir"
    try:
        core.ENGINE.set_voice(ref_path, p.exaggeration)
    except AssertionError as exc:
        raise StudioError(f"Referans kayıt bu model için uygun değil: {exc}") from exc

    gen_time, done_fresh, failed = 0.0, 0, 0
    for n, i in enumerate(todo):
        if should_stop():
            yield ("log", f"Durduruldu. Üretilen {n} parça Parçalar'da duruyor; oradan sürdürebilirsin.")
            yield ("stopped", n, len(todo))
            return
        part = work["parts"][i]
        chunk = part["text"]
        # A part with an emotion is read with that recording, otherwise (or if the recording was deleted) with the main one
        style = styles.get(part.get("style") or "")
        part_ref = Path(style["path"]) if style else ref_path
        voice_sig = core.file_sig(part_ref) if style else main_sig
        key_src = json.dumps([kind, voice_sig, lang, chunk, p.exaggeration, p.cfg, p.temperature, p.seed],
                             ensure_ascii=False)
        cpath = core.CACHE / (hashlib.sha1(key_src.encode("utf-8")).hexdigest() + ".wav")
        preview = chunk if len(chunk) <= 64 else chunk[:61] + "..."
        note = ""
        try:
            if cpath.exists() and not fresh:
                wav, _ = sf.read(str(cpath), dtype="float32")
                note = "önbellekten"
            else:
                t1 = time.time()
                wav = None
                try:
                    core.ENGINE.set_voice(part_ref, p.exaggeration)
                except AssertionError as exc:
                    raise ValueError(f"Referans kayıt bu model için uygun değil: {exc}") from exc
                for line, w in _synth_safely(chunk, lang, p, part_ref):
                    if line:
                        yield ("log", line)
                    wav = w
                wav = core.tidy(wav, sr)
                dt = time.time() - t1
                sf.write(str(cpath), wav, sr, subtype="PCM_16")
                gen_time += dt
                done_fresh += 1
                note = f"{dt:.0f} sn"
            if style:
                note += f" · {style['name']}"
            elif part.get("style"):
                note += " · duygu kaydı silinmiş, ana ses"
            if part.get("file"):
                (wdir / part["file"]).unlink(missing_ok=True)
            # The name changes on every generation: the player must not play the old audio from its cache
            name = f"{i + 1:04d}-{uuid.uuid4().hex[:6]}.wav"
            sf.write(str(wdir / name), wav, sr, subtype="PCM_16")
            part.update(file=name, seconds=round(len(wav) / sr, 1), error="")
        except StudioError:
            raise
        except Exception as exc:   # this part failed: mark it, go on with the rest
            failed += 1
            note = "HATA"
            part.update(file="", seconds=0, error=_short_error(exc))
            yield ("log", f"[{n + 1}/{len(todo)}] Parça {i + 1} üretilemedi: {part['error']}")
        work["merged"] = ""
        work["sr"] = sr
        _save(work)
        _free_gpu()

        eta = ""
        remaining = len(todo) - (n + 1)
        if done_fresh and remaining:
            eta = f" · kalan yaklaşık {core.fmt_time(gen_time / done_fresh * remaining)}"
        if note != "HATA":
            yield ("log", f"[{n + 1}/{len(todo)}] {note}{eta} · {preview}")
        yield ("part", wid, _part_view(work, i))
        yield ("progress", n + 1, len(todo))

    if failed:
        yield ("log", f"{failed} parça üretilemedi. Parçalar'da kırmızı olanları yeniden üretebilirsin.")
    yield ("done", _finish(work, job))


def _short_error(exc: BaseException) -> str:
    if _is_oom(exc):
        return "Bellek yetmedi. Başka uygulamaları kapatıp bu parçayı yeniden üret."
    return f"{type(exc).__name__}: {str(exc)[:160]}"


def _synth_safely(chunk: str, lang: str, p, ref_path) -> Iterator[tuple]:
    """Generates the part. If graphics memory runs out it first frees memory and retries, then switches to the CPU.

    Yields (log line or "", audio or None); the last one yielded holds the audio.
    """
    try:
        yield ("", core.ENGINE.synth(chunk, lang, p))
        return
    except RuntimeError as exc:
        if not _is_oom(exc) or core.device() == "cpu":
            raise
    _free_gpu()
    yield ("Bellek doldu, boşaltılıp tekrar deneniyor.", None)
    try:
        yield ("", core.ENGINE.synth(chunk, lang, p))
        return
    except RuntimeError as exc:
        if not _is_oom(exc):
            raise
    yield ("Ekran kartı belleği yetmiyor; işlemciyle devam ediliyor (biraz daha yavaş).", None)
    core.ENGINE.move_to_cpu()
    core.ENGINE.set_voice(ref_path, p.exaggeration)
    yield ("", core.ENGINE.synth(chunk, lang, p))


def _finish(work: dict, job: dict) -> dict:
    info = _summary(work)
    entry = None
    if job.get("auto_merge") and info["ready"] == info["total"]:
        entry = merge(work["id"])
    return {"work": work["id"], "ready": info["ready"], "total": info["total"],
            "failed": info["failed"], "entry": entry}


def merge(work_id: str) -> dict:
    """Makes one WAV of the parts with their pauses, adds it to history and returns the record."""
    work = _load(work_id)
    wdir = _dir(work_id)
    views = [_part_view(work, i) for i in range(len(work["parts"]))]
    missing = [v["index"] + 1 for v in views if v["status"] != "hazir"]
    if missing:
        raise StudioError(f"{len(missing)} parça hazır değil (ilk: {missing[0]}). Önce onları üret.")
    pieces, sr = [], int(work.get("sr") or 0)
    for v in views:
        wav, file_sr = sf.read(v["path"], dtype="float32")
        sr = sr or int(file_sr)
        pieces.append(wav)
        pieces.append(core.silence(work["pauses"].get(v["pause"], 300.0), sr))
    full = np.concatenate(pieces)
    peak = float(np.max(np.abs(full))) or 1.0
    if peak > 0.98:
        full = full / peak * 0.98
    stamp = datetime.now().strftime("%Y%m%d-%H%M%S")
    slug = core.slugify(work["title"])
    out_path = core.OUT / f"{slug}_{stamp}.wav"
    n = 2
    while out_path.exists():          # two merges that finish in the same second must not overwrite each other
        out_path = core.OUT / f"{slug}_{stamp}-{n}.wav"
        n += 1
    sf.write(str(out_path), full, sr, subtype="PCM_16")
    seps = {"cumle": " ", "paragraf": "\n\n", "uzun": "\n\n\n", "son": ""}
    text = work.get("text") or ""
    if work.get("edited") or not text:   # edited parts: build the text from the parts
        text = "".join(v["text"] + seps.get(v["pause"], " ") for v in views).strip() + "\n"
    out_path.with_suffix(".txt").write_text(text, encoding="utf-8")
    entry = {
        "file": out_path.name, "project": work["title"], "voice": work["voice_name"],
        "voice_slug": work["voice"], "lang": work["lang"], "model": work["model"],
        "seconds": round(len(full) / sr, 1), "words": sum(len(v["text"].split()) for v in views),
        "seed": work["params"]["seed"], "created": datetime.now().strftime("%Y-%m-%d %H:%M"),
        "work": work_id,
    }
    core._add_history(entry)
    work["merged"] = out_path.name
    _save(work)
    return {**entry, "title": work["title"], "path": str(out_path),
            "text_path": str(out_path.with_suffix(".txt"))}
