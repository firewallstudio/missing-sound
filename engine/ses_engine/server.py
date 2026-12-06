"""Voice engine server: a JSON line protocol over standard input/output.

Every line is one JSON object.
  Request:  {"id": 7, "method": "voices.list", "params": {...}}
  Reply:    {"id": 7, "result": ...}   or   {"id": 7, "error": {"message": "..."}}
  Event:    {"event": "generate.progress", ...}   (has no id, arrives while a job runs)

Protocol reference: docs/ENGINE.md
"""
from __future__ import annotations

import json
import os
import sys
import threading
import traceback
import uuid
from pathlib import Path

from . import i18n
from .i18n import t

ENGINE_VERSION = (Path(__file__).resolve().parent.parent / "VERSION").read_text().strip()


class Channel:
    """Writes protocol lines to the real stdout; all other output goes to stderr."""

    def __init__(self) -> None:
        self._lock = threading.Lock()
        fd = os.dup(1)
        os.dup2(2, 1)                      # fd 1 is now stderr, including C-level writes
        self._out = os.fdopen(fd, "w", buffering=1, encoding="utf-8")
        sys.stdout = sys.stderr

    def send(self, obj: dict) -> None:
        line = json.dumps(obj, ensure_ascii=False, separators=(",", ":"))
        with self._lock:
            self._out.write(line + "\n")
            self._out.flush()


class Server:
    def __init__(self) -> None:
        self.ch = Channel()
        self.job: threading.Thread | None = None
        self.job_kind = ""
        self.job_id = ""
        self._stop = threading.Event()
        self.core = None
        self.models = None
        self.works = None

    # ---------- plumbing ----------
    def _load(self) -> None:
        if self.core is None:
            from . import core, models, works
            self.core, self.models, self.works = core, models, works

    def busy(self) -> bool:
        return self.job is not None and self.job.is_alive()

    def _start_job(self, kind: str, target) -> str:
        if self.busy():
            raise ValueError(t("Another job is running right now.", "Şu an başka bir iş sürüyor."))
        self._stop.clear()
        self.job_kind, self.job_id = kind, uuid.uuid4().hex[:8]
        self.job = threading.Thread(target=target, args=(self.job_id,), daemon=True)
        self.job.start()
        return self.job_id

    def serve(self) -> int:
        self.ch.send({"event": "ready", "engine_version": ENGINE_VERSION, "lang": i18n.lang()})
        for raw in sys.stdin:
            raw = raw.strip()
            if not raw:
                continue
            req_id = None
            try:
                req = json.loads(raw)
                req_id = req.get("id")
                method = req.get("method", "")
                params = req.get("params") or {}
                if method == "shutdown":
                    self._stop.set()
                    self.ch.send({"id": req_id, "result": True})
                    break
                handler = getattr(self, "m_" + method.replace(".", "_"), None)
                if handler is None:
                    raise ValueError(t(f"Unknown method: {method}", f"Bilinmeyen yöntem: {method}"))
                self.ch.send({"id": req_id, "result": handler(params)})
            except Exception as exc:
                self._load_safe()
                user_error = self.core is not None and isinstance(exc, self.core.StudioError)
                if not user_error and not isinstance(exc, (ValueError, KeyError)):
                    traceback.print_exc(file=sys.stderr)
                self.ch.send({"id": req_id, "error": {"message": str(exc) or type(exc).__name__,
                                                      "kind": "user" if user_error else "internal"}})
        if self.busy():
            self._stop.set()
            self.job.join(timeout=60)
        return 0

    def _load_safe(self) -> None:
        try:
            self._load()
        except Exception:
            pass

    # ---------- general ----------
    def m_ping(self, _p: dict) -> dict:
        self._load()
        c = self.core
        dev = c.device()   # loads torch: the first call can take a few seconds
        return {
            "engine_version": ENGINE_VERSION, "device": dev,
            "device_name": c.device_names().get(dev, dev), "data_dir": str(c.ROOT), "lang": i18n.lang(),
            "python": sys.version.split()[0], "busy": self.busy(), "job_kind": self.job_kind if self.busy() else "",
        }

    def m_options(self, _p: dict) -> dict:
        self._load()
        c = self.core
        return {
            "lang": i18n.lang(),
            "languages": [{"code": k, "name": v} for k, v in c.language_names().items()],
            "models": [{"key": k, "name": v} for k, v in c.model_choices()],
            "defaults": c.DEFAULT_SETTINGS,
            "min_ref_seconds": c.MIN_REF_SECONDS, "max_ref_seconds": c.MAX_REF_SECONDS,
            "styles": c.style_suggestions(),
        }

    def m_language_set(self, p: dict) -> dict:
        """Switches the language of everything produced from now on (names, errors, log lines)."""
        self._load()
        try:
            return {"lang": i18n.set_lang(p.get("lang"))}
        except ValueError:
            raise self.core.StudioError(t('The language must be "en" or "tr".',
                                          'Dil "en" ya da "tr" olmalı.')) from None

    def m_settings_get(self, _p: dict) -> dict:
        self._load()
        return self.core.load_settings()

    def m_settings_set(self, p: dict) -> dict:
        self._load()
        merged = {**self.core.load_settings(), **{k: v for k, v in p.items() if k in self.core.DEFAULT_SETTINGS}}
        self.core.save_settings(merged)
        return merged

    # ---------- models ----------
    def m_models_status(self, _p: dict) -> list:
        self._load()
        names = self.core.model_names()
        return [{**m, "name": names[m["kind"]]} for m in self.models.status()]

    def m_models_download(self, p: dict) -> dict:
        self._load()
        kind = p.get("kind", "")
        if kind not in self.models.FILES:
            raise ValueError(t("Invalid model.", "Geçersiz model."))

        def run(job: str) -> None:
            last = [0.0]

            def progress(done: int, total: int, name: str) -> None:
                import time
                now = time.time()
                if done < total and now - last[0] < 0.4:
                    return
                last[0] = now
                self.ch.send({"event": "models.progress", "job": job, "kind": kind,
                              "downloaded": done, "total": total, "file": name})
            try:
                self.models.download(kind, progress, self._stop.is_set)
                self.ch.send({"event": "models.done", "job": job, "kind": kind})
            except self.models.DownloadStopped:
                self.ch.send({"event": "models.stopped", "job": job, "kind": kind})
            except Exception as exc:
                self.ch.send({"event": "models.error", "job": job, "kind": kind, "message": str(exc)})

        return {"job": self._start_job("models", run)}

    # ---------- voices ----------
    def m_voices_list(self, _p: dict) -> list:
        self._load()
        return self.core.list_voices()

    def m_voices_add(self, p: dict) -> dict:
        self._load()
        return self.core.add_voice(p.get("name", ""), p.get("path", ""), p.get("lang", "en"), p.get("note", ""))

    def m_voices_remove(self, p: dict) -> dict:
        self._load()
        return {"name": self.core.remove_voice(p.get("slug", ""))}

    def m_voices_add_style(self, p: dict) -> dict:
        self._load()
        return self.core.add_style(p.get("slug", ""), p.get("name", ""), p.get("path", ""))

    def m_voices_remove_style(self, p: dict) -> dict:
        self._load()
        if self.busy() and self.job_kind == "generate":
            raise self.core.StudioError(t("An emotion recording cannot be deleted while generating.",
                                          "Üretim sürerken duygu kaydı silinemez."))
        return self.core.remove_style(p.get("slug", ""), p.get("style", ""))

    # ---------- texts ----------
    def m_texts_list(self, _p: dict) -> list:
        self._load()
        return self.core.list_texts()

    def m_texts_load(self, p: dict) -> dict:
        self._load()
        return {"name": p.get("name", ""), "text": self.core.load_text(p.get("name", ""))}

    def m_texts_save(self, p: dict) -> dict:
        self._load()
        return {"name": self.core.save_text(p.get("name", ""), p.get("text", ""))}

    def m_texts_remove(self, p: dict) -> bool:
        self._load()
        self.core.remove_text(p.get("name", ""))
        return True

    def m_text_stats(self, p: dict) -> dict:
        self._load()
        words, chunks, minutes = self.core.text_stats(
            p.get("text", ""), int(p.get("max_chars", 280)), bool(p.get("skip_headings", True)))
        return {"words": words, "chunks": chunks, "minutes": round(minutes, 2)}

    # ---------- history ----------
    def m_history_list(self, _p: dict) -> list:
        self._load()
        return self.core.list_history()

    def m_history_remove(self, p: dict) -> bool:
        self._load()
        self.core.remove_history(p.get("file", ""))
        return True

    def m_history_text(self, p: dict) -> dict:
        self._load()
        path = self.core.OUT / Path(p.get("file", "")).with_suffix(".txt").name
        if not path.exists():
            raise self.core.StudioError(t("The text of this audio is not saved.", "Bu sesin metni kayıtlı değil."))
        return {"text": path.read_text(encoding="utf-8")}

    def m_cache_clear(self, _p: dict) -> dict:
        self._load()
        if self.busy():
            raise ValueError(t("The cache cannot be cleared while generating.",
                               "Üretim sürerken önbellek temizlenemez."))
        return {"removed": self.core.clear_cache()}

    def m_library_import(self, p: dict) -> dict:
        self._load()
        return self.core.import_library(p.get("path", ""))

    # ---------- generation ----------
    def m_generate_start(self, p: dict) -> dict:
        self._load()
        core = self.core
        if not p.get("work") and not (p.get("text") or "").strip():
            raise core.StudioError(t("There is no text to read aloud.", "Seslendirilecek metin yok."))
        if "auto_merge" not in p:
            p = {**p, "auto_merge": bool(core.load_settings().get("auto_merge"))}

        def run(job: str) -> None:
            try:
                for ev in self.works.run_generation(p, self._stop.is_set):
                    kind = ev[0]
                    if kind == "work":
                        self.ch.send({"event": "generate.work", "job": job, "work": ev[1]})
                    elif kind == "part":
                        self.ch.send({"event": "generate.part", "job": job, "work": ev[1], "part": ev[2]})
                    elif kind == "log":
                        self.ch.send({"event": "generate.log", "job": job, "line": ev[1]})
                    elif kind == "progress":
                        self.ch.send({"event": "generate.progress", "job": job, "done": ev[1], "total": ev[2]})
                    elif kind == "done":
                        self.ch.send({"event": "generate.done", "job": job, **ev[1]})
                    elif kind == "stopped":
                        self.ch.send({"event": "generate.stopped", "job": job, "done": ev[1], "total": ev[2]})
            except core.StudioError as exc:
                self.ch.send({"event": "generate.error", "job": job, "message": str(exc), "kind": "user"})
            except Exception as exc:
                traceback.print_exc(file=sys.stderr)
                self.ch.send({"event": "generate.error", "job": job, "kind": "internal",
                              "message": f"{type(exc).__name__}: {exc}"})

        return {"job": self._start_job("generate", run)}

    # ---------- works (parts) ----------
    def m_works_list(self, _p: dict) -> list:
        self._load()
        return self.works.list_works()

    def m_works_get(self, p: dict) -> dict:
        self._load()
        return self.works.get_work(p.get("id", ""))

    def m_works_create(self, p: dict) -> dict:
        self._load()
        if not (p.get("text") or "").strip():
            raise self.core.StudioError(t("There is no text to read aloud.", "Seslendirilecek metin yok."))
        return self.works.prepare(p)

    def m_works_set_style(self, p: dict) -> dict:
        self._load()
        if self.busy() and self.job_kind == "generate":
            raise self.core.StudioError(t("The emotion of a part cannot be changed while generating. Stop first.",
                                          "Üretim sürerken parçanın duygusu değiştirilemez. Önce durdur."))
        return self.works.set_style(p.get("id", ""), int(p.get("index", -1)), p.get("style", ""))

    def m_works_set_text(self, p: dict) -> dict:
        self._load()
        if self.busy() and self.job_kind == "generate":
            raise self.core.StudioError(t("The text of a part cannot be changed while generating. Stop first.",
                                          "Üretim sürerken parça metni değiştirilemez. Önce durdur."))
        return self.works.set_text(p.get("id", ""), int(p.get("index", -1)), p.get("text", ""))

    def m_works_merge(self, p: dict) -> dict:
        self._load()
        if self.busy() and self.job_kind == "generate":
            raise self.core.StudioError(t("Cannot merge while generating.", "Üretim sürerken birleştirilemez."))
        return self.works.merge(p.get("id", ""))

    def m_works_remove(self, p: dict) -> bool:
        self._load()
        if self.busy() and self.job_kind == "generate":
            raise self.core.StudioError(t("A work cannot be deleted while generating.",
                                          "Üretim sürerken çalışma silinemez."))
        self.works.remove_work(p.get("id", ""))
        return True

    def m_job_stop(self, _p: dict) -> dict:
        was = self.busy()
        if was:
            self._stop.set()
        return {"stopping": was, "job_kind": self.job_kind if was else ""}


def main() -> int:
    return Server().serve()
