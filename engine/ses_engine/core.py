"""Ses Stüdyosu çekirdeği: Chatterbox motoru, metin bölme, ses kütüphanesi, geçmiş.

Arayüz içermez. server.py bu modülü JSON satır protokolüyle dışarı açar.
"""
from __future__ import annotations

import gc
import hashlib
import json
import os
import re
import shutil
import sys
import subprocess
import tempfile
import time
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path
from typing import Callable, Iterator

os.environ.setdefault("PYTORCH_ENABLE_MPS_FALLBACK", "1")
os.environ.setdefault("TOKENIZERS_PARALLELISM", "false")

import numpy as np
import soundfile as sf

# torch ve librosa ağırdır (yüklenmeleri saniyeler sürer); yalnızca gereken işlevlerde içe aktarılır
# ki ses listesi, geçmiş ve metin işlemleri motor açılır açılmaz yanıt versin.

# --------------------------------------------------------------------------
# Klasörler
# --------------------------------------------------------------------------
def default_root() -> Path:
    if os.environ.get("SES_KLASOR"):
        return Path(os.environ["SES_KLASOR"]).expanduser()
    if sys.platform == "darwin":
        return Path.home() / "Library" / "Application Support" / "SesStudyosu"
    return Path.home() / ".ses-studyosu"


ROOT = default_root()
VOICES = ROOT / "sesler"      # klonlanmış seslerin referans kayıtları
TEXTS = ROOT / "metinler"     # kayıtlı seslendirme metinleri
OUT = ROOT / "ciktilar"       # üretilen ses dosyaları
CACHE = ROOT / "onbellek"     # parça önbelleği (yarıda kalan işi sürdürmek için)
for _d in (VOICES, TEXTS, OUT, CACHE):
    _d.mkdir(parents=True, exist_ok=True)
VOICE_DB = VOICES / "sesler.json"
HISTORY_DB = OUT / "gecmis.json"
SETTINGS = ROOT / "ayarlar.json"

MIN_REF_SECONDS = 6.0
MAX_REF_SECONDS = 40.0


class StudioError(Exception):
    """Kullanıcıya gösterilecek hata."""


# --------------------------------------------------------------------------
# Cihaz, diller, modeller
# --------------------------------------------------------------------------
def pick_device() -> str:
    import torch
    if torch.cuda.is_available():
        return "cuda"
    mps = getattr(torch.backends, "mps", None)
    if mps is not None and mps.is_available():
        return "mps"
    return "cpu"


_DEVICE: str | None = None


def device() -> str:
    """Kullanılacak işlem birimi: cuda, mps ya da cpu. İlk çağrıda belirlenir."""
    global _DEVICE
    if _DEVICE is None:
        _DEVICE = os.environ.get("SES_CIHAZ") or pick_device()
    return _DEVICE


DEVICE_NAMES = {"cuda": "NVIDIA ekran kartı", "mps": "Apple Silicon (GPU)", "cpu": "İşlemci"}

LANG_TR = {
    "en": "İngilizce", "tr": "Türkçe", "ar": "Arapça", "da": "Danca", "de": "Almanca",
    "el": "Yunanca", "es": "İspanyolca", "fi": "Fince", "fr": "Fransızca", "he": "İbranice",
    "hi": "Hintçe", "it": "İtalyanca", "ja": "Japonca", "ko": "Korece", "ms": "Malayca",
    "nl": "Felemenkçe", "no": "Norveççe", "pl": "Lehçe", "pt": "Portekizce", "ru": "Rusça",
    "sv": "İsveççe", "sw": "Svahili", "zh": "Çince",
}
MODEL_CHOICES = [
    ("otomatik", "Otomatik"),
    ("standart", "İngilizce - Standart"),
    ("turbo", "İngilizce - Turbo (hızlı)"),
    ("cokdilli", "Çok dilli (23 dil)"),
]
MODEL_NAMES = {"standart": "İngilizce Standart", "turbo": "İngilizce Turbo", "cokdilli": "Çok dilli"}


def resolve_model(choice: str, lang: str) -> str:
    if lang != "en":
        return "cokdilli"
    return "standart" if choice == "otomatik" else choice


# --------------------------------------------------------------------------
# Chatterbox motoru (aynı anda tek model bellekte tutulur)
# --------------------------------------------------------------------------
@dataclass
class Params:
    exaggeration: float = 0.5
    cfg: float = 0.5
    temperature: float = 0.8
    seed: int = 0


class Engine:
    def __init__(self) -> None:
        self.kind: str | None = None
        self.model = None
        self.default_conds = None

    def load(self, kind: str):
        if self.kind == kind and self.model is not None:
            return self.model
        from . import models
        ckpt_dir = models.local_dir(kind)
        if ckpt_dir is None:
            raise StudioError(f"{MODEL_NAMES[kind]} modeli henüz indirilmemiş. Önce modeli indir.")
        self.model = None
        self.default_conds = None
        self.kind = None
        import torch
        gc.collect()
        if device() == "cuda":
            torch.cuda.empty_cache()
        if kind == "standart":
            from chatterbox.tts import ChatterboxTTS as Model
        elif kind == "turbo":
            from chatterbox.tts_turbo import ChatterboxTurboTTS as Model
        else:
            from chatterbox.mtl_tts import ChatterboxMultilingualTTS as Model
        # Önbellekteki dosyalardan yükle: üretim sırasında ağa çıkılmaz.
        self.model = Model.from_local(ckpt_dir, device())
        if kind == "turbo":
            # Turbo'nun ses yüksekliği normalizasyonu float64 döndürüp referans kayıtta hata veriyor;
            # çıktıyı float32'ye çeviriyoruz.
            _norm = self.model.norm_loudness
            self.model.norm_loudness = lambda wav, sr, *a, **k: np.asarray(_norm(wav, sr, *a, **k), dtype=np.float32)
        self.kind = kind
        self.default_conds = self.model.conds
        return self.model

    @property
    def sr(self) -> int:
        return int(self.model.sr)

    def set_voice(self, ref_path: Path | None, exaggeration: float) -> None:
        if ref_path is None:
            if self.default_conds is None:
                raise StudioError("Bu modelin hazır sesi yok, bir klon ses seç.")
            self.model.conds = self.default_conds
        else:
            self.model.prepare_conditionals(str(ref_path), exaggeration=exaggeration)

    def synth(self, text: str, lang: str, p: Params) -> np.ndarray:
        import torch
        if p.seed:
            torch.manual_seed(int(p.seed))
        if self.kind == "cokdilli":
            wav = self.model.generate(
                text, language_id=lang, exaggeration=p.exaggeration,
                cfg_weight=p.cfg, temperature=p.temperature,
            )
        elif self.kind == "turbo":
            wav = self.model.generate(text, temperature=p.temperature)
        else:
            wav = self.model.generate(
                text, exaggeration=p.exaggeration, cfg_weight=p.cfg, temperature=p.temperature,
            )
        return wav.squeeze().detach().cpu().numpy().astype(np.float32)


ENGINE = Engine()

# --------------------------------------------------------------------------
# Metni parçalara bölme
# --------------------------------------------------------------------------
# Yalnızca ardından büyük harfle özel isim gelen unvanlar. "no", "etc", "sen" gibi cümle sonunda da
# geçebilen sözcükler bilerek yok: onlardan sonra büyük harf gelirse yeni cümle sayılır.
ABBREV = {
    "mr", "mrs", "ms", "dr", "prof", "st", "vs", "gen", "col", "lt", "sgt", "capt", "gov", "rep", "mt",
    "doç", "yrd", "sn",
}
_BOUNDARY = re.compile(r"([.!?…]+[\"”’')\]]*)(\s+)")
_BRACKET_LINE = re.compile(r"^\[[^\]]*\]$")
_PAUSE_WORDS = ("beat", "pause", "durak", "mola")


def split_sentences(text: str) -> list[str]:
    """Cümlelere böler; baş harf (O.J., F. Lee) ve kısaltmalarda bölmez."""
    out, start = [], 0
    for m in _BOUNDARY.finditer(text):
        before = text[start:m.start()]
        last_word = re.split(r"[\s(\"“‘']+", before)[-1] if before else ""
        bare = last_word.rstrip(".").split(".")[-1]
        nxt = text[m.end():m.end() + 1]
        is_period = m.group(1).startswith(".") and not m.group(1).startswith("..")
        if is_period and (len(bare) == 1 and bare.isalpha() or bare.lower() in ABBREV):
            continue
        if nxt and nxt.islower():
            continue
        out.append(text[start:m.end(1)].strip())
        start = m.end()
    tail = text[start:].strip()
    if tail:
        out.append(tail)
    return [s for s in out if s]


def split_long(sentence: str, max_chars: int) -> list[str]:
    """Tek cümle sınırı aşıyorsa virgül/noktalı virgülden, olmazsa kelimeden böler."""
    if len(sentence) <= max_chars:
        return [sentence]
    parts = re.split(r"(?<=[,;:—–])\s+", sentence)
    out, cur = [], ""
    for part in parts:
        if len(part) > max_chars:
            if cur:
                out.append(cur)
                cur = ""
            buf = ""
            for w in part.split():
                if buf and len(buf) + 1 + len(w) > max_chars:
                    out.append(buf)
                    buf = w
                else:
                    buf = f"{buf} {w}".strip()
            cur = buf
        elif cur and len(cur) + 1 + len(part) > max_chars:
            out.append(cur)
            cur = part
        else:
            cur = f"{cur} {part}".strip()
    if cur:
        out.append(cur)
    return out


def pack(sentences: list[str], max_chars: int) -> list[str]:
    chunks, cur = [], ""
    for s in sentences:
        for piece in split_long(s, max_chars):
            if cur and len(cur) + 1 + len(piece) > max_chars:
                chunks.append(cur)
                cur = piece
            else:
                cur = f"{cur} {piece}".strip()
    if cur:
        chunks.append(cur)
    return chunks


def parse_script(text: str, max_chars: int = 280, skip_headings: bool = True) -> list[tuple[str, str]]:
    """Metni (parça, sonraki_duraklama) listesine çevirir.

    Duraklama türleri: "cumle" (aynı paragraf içi), "paragraf" (tek boş satır),
    "uzun" (iki+ boş satır ya da tek başına [beat] satırı), "son".
    """
    lines = text.replace("\r\n", "\n").replace("\r", "\n").split("\n")
    items: list[tuple[str, str]] = []
    para: list[str] = []
    blanks, long_flag = 0, False

    def flush(kind: str) -> None:
        if not para:
            return
        body = re.sub(r"\s+", " ", " ".join(para)).strip()
        chunks = pack(split_sentences(body), max_chars)
        for i, c in enumerate(chunks):
            items.append((c, "cumle" if i < len(chunks) - 1 else kind))
        para.clear()

    for raw in lines:
        line = raw.strip()
        if _BRACKET_LINE.match(line):
            inner = line[1:-1].strip().lower()
            if any(inner.startswith(w) for w in _PAUSE_WORDS):
                long_flag = True
                blanks = max(blanks, 1)
            continue  # yönerge satırı, okunmaz
        if skip_headings and line.startswith("#"):
            blanks = max(blanks, 1)
            continue
        if not line:
            blanks += 1
            continue
        line = re.sub(r"\*\*(.+?)\*\*", r"\1", line)
        if para and blanks > 0:
            flush("uzun" if (blanks >= 2 or long_flag) else "paragraf")
        blanks, long_flag = 0, False
        para.append(line)
    flush("son")
    return items


def text_stats(text: str, max_chars: int = 280, skip_headings: bool = True) -> tuple[int, int, float]:
    """(kelime, parça, tahmini dakika)"""
    items = parse_script(text or "", int(max_chars), skip_headings)
    words = sum(len(c.split()) for c, _ in items)
    return words, len(items), words / 150.0


# --------------------------------------------------------------------------
# Ses yardımcıları
# --------------------------------------------------------------------------
def slugify(name: str) -> str:
    table = str.maketrans("çğıöşüÇĞİÖŞÜ", "cgiosuCGIOSU")
    s = re.sub(r"[^A-Za-z0-9]+", "-", name.translate(table)).strip("-").lower()
    return s or "isimsiz"


def tidy(wav: np.ndarray, sr: int) -> np.ndarray:
    """Baştaki/sondaki sessizliği kırpar, tıklama olmasın diye kısa fade uygular."""
    if wav.size == 0:
        return wav
    import librosa
    _, (a, b) = librosa.effects.trim(wav, top_db=45, frame_length=1024, hop_length=256)
    pad = int(0.03 * sr)
    wav = wav[max(0, a - pad): min(len(wav), b + pad)].copy()
    n = min(int(0.008 * sr), len(wav) // 2)
    if n > 0:
        ramp = np.linspace(0.0, 1.0, n, dtype=np.float32)
        wav[:n] *= ramp
        wav[-n:] *= ramp[::-1]
    return wav


def silence(ms: float, sr: int) -> np.ndarray:
    return np.zeros(int(sr * ms / 1000.0), dtype=np.float32)


def read_audio_any(path: str) -> tuple[np.ndarray, int]:
    """wav/mp3/flac doğrudan; m4a gibi biçimlerde afconvert (macOS) ya da ffmpeg dener."""
    try:
        y, sr = sf.read(path, dtype="float32", always_2d=True)
        return y.mean(axis=1), sr
    except Exception:
        pass
    tmp = Path(tempfile.mkdtemp()) / "ref.wav"
    converters = []
    afconvert = shutil.which("afconvert") or ("/usr/bin/afconvert" if Path("/usr/bin/afconvert").exists() else None)
    if afconvert:
        converters.append([afconvert, "-f", "WAVE", "-d", "LEI16", path, str(tmp)])
    for ff in (shutil.which("ffmpeg"), "/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"):
        if ff and Path(ff).exists():
            converters.append([ff, "-y", "-loglevel", "error", "-i", path, "-ac", "1", str(tmp)])
            break
    for cmd in converters:
        try:
            subprocess.run(cmd, check=True, capture_output=True, timeout=120)
            y, sr = sf.read(str(tmp), dtype="float32", always_2d=True)
            return y.mean(axis=1), sr
        except Exception:
            continue
    try:
        import librosa
        y, sr = librosa.load(path, sr=None, mono=True)
        return y.astype(np.float32), int(sr)
    except Exception as exc:
        raise StudioError(f"Ses dosyası okunamadı ({Path(path).suffix}). WAV ya da MP3 dene.") from exc


def file_sig(path: Path) -> str:
    return hashlib.sha1(path.read_bytes()).hexdigest()[:16]


def fmt_time(seconds: float) -> str:
    seconds = int(max(0, round(seconds)))
    return f"{seconds // 60} dk {seconds % 60:02d} sn" if seconds >= 60 else f"{seconds} sn"


def _read_json(path: Path, default):
    if path.exists():
        try:
            return json.loads(path.read_text(encoding="utf-8"))
        except Exception:
            return default
    return default


def _write_json(path: Path, data) -> None:
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")
    tmp.replace(path)


# --------------------------------------------------------------------------
# Ses kütüphanesi
# --------------------------------------------------------------------------
def load_voices() -> dict:
    db = _read_json(VOICE_DB, {})
    return {k: v for k, v in db.items() if (VOICES / v.get("file", "")).exists()}


def list_voices() -> list[dict]:
    """Ada göre sıralı klon sesler; her biri slug ve tam dosya yolu içerir."""
    out = []
    for slug, v in load_voices().items():
        out.append({**v, "slug": slug, "path": str(VOICES / v["file"])})
    return sorted(out, key=lambda v: v["name"].lower())


def add_voice(name: str, audio_path: str, lang: str, note: str = "") -> dict:
    name = (name or "").strip()
    if not name:
        raise StudioError("Sese bir isim ver.")
    if not audio_path or not Path(audio_path).exists():
        raise StudioError("Referans kayıt dosyasını seç.")
    import librosa
    y, sr = read_audio_any(audio_path)
    y, _ = librosa.effects.trim(y, top_db=40)
    seconds = len(y) / sr
    if seconds < MIN_REF_SECONDS:
        raise StudioError(f"Kayıt çok kısa ({seconds:.1f} sn). En az {MIN_REF_SECONDS:.0f} sn, ideali 15-20 sn.")
    if seconds > MAX_REF_SECONDS:
        y = y[: int(MAX_REF_SECONDS * sr)]
        seconds = MAX_REF_SECONDS
    peak = float(np.max(np.abs(y))) or 1.0
    y = (y / peak * 0.95).astype(np.float32)
    db = load_voices()
    slug = base = slugify(name)
    n = 2
    while slug in db and db[slug]["name"] != name:
        slug = f"{base}-{n}"
        n += 1
    sf.write(str(VOICES / f"{slug}.wav"), y, sr, subtype="PCM_16")
    db[slug] = {
        "name": name, "file": f"{slug}.wav", "lang": lang, "note": (note or "").strip(),
        "seconds": round(seconds, 1), "created": datetime.now().strftime("%Y-%m-%d %H:%M"),
    }
    _write_json(VOICE_DB, db)
    return {**db[slug], "slug": slug, "path": str(VOICES / f"{slug}.wav")}


def remove_voice(slug: str) -> str:
    db = load_voices()
    if slug not in db:
        raise StudioError("Ses bulunamadı.")
    entry = db.pop(slug)
    try:
        (VOICES / entry["file"]).unlink()
    except OSError:
        pass
    _write_json(VOICE_DB, db)
    return entry["name"]


# --------------------------------------------------------------------------
# Kayıtlı metinler
# --------------------------------------------------------------------------
def list_texts() -> list[str]:
    return sorted(p.stem for p in TEXTS.glob("*.txt"))


def load_text(name: str) -> str:
    path = TEXTS / f"{name}.txt"
    if not path.exists():
        raise StudioError("Metin bulunamadı.")
    return path.read_text(encoding="utf-8")


def remove_text(name: str) -> None:
    path = TEXTS / f"{Path(name).name}.txt"
    if not path.exists():
        raise StudioError("Metin bulunamadı.")
    path.unlink()


def save_text(name: str, text: str) -> str:
    name = (name or "").strip()
    if not name:
        raise StudioError("Metni kaydetmek için proje adı yaz.")
    if not (text or "").strip():
        raise StudioError("Metin boş.")
    safe = re.sub(r"[^\w .-]+", "", name, flags=re.UNICODE).strip() or "metin"
    (TEXTS / f"{safe}.txt").write_text(text, encoding="utf-8")
    return safe


# --------------------------------------------------------------------------
# Geçmiş (üretilen sesler)
# --------------------------------------------------------------------------
def list_history() -> list[dict]:
    """ciktilar klasöründeki tüm WAV'lar, yeniden eskiye. Kayıt bilgisi varsa eklenir."""
    meta = {m.get("file"): m for m in _read_json(HISTORY_DB, [])}
    out = []
    for p in sorted(OUT.glob("*.wav"), key=lambda p: p.stat().st_mtime, reverse=True):
        m = dict(meta.get(p.name) or {})
        if not m:
            try:
                secs = float(sf.info(str(p)).duration)
            except Exception:
                secs = 0.0
            m = {
                "file": p.name, "project": re.sub(r"_\d{8}-\d{6}(-\d+)?$", "", p.stem),
                "voice": "", "lang": "", "model": "", "seconds": round(secs, 1), "words": 0,
                "created": datetime.fromtimestamp(p.stat().st_mtime).strftime("%Y-%m-%d %H:%M"),
            }
        m["path"] = str(p)
        txt = p.with_suffix(".txt")
        m["text_path"] = str(txt) if txt.exists() else ""
        out.append(m)
    return out


def _add_history(entry: dict) -> None:
    db = [m for m in _read_json(HISTORY_DB, []) if m.get("file") != entry["file"]]
    db.append(entry)
    _write_json(HISTORY_DB, db)


def remove_history(file_name: str) -> None:
    path = OUT / Path(file_name).name
    for p in (path, path.with_suffix(".txt")):
        try:
            p.unlink()
        except OSError:
            pass
    _write_json(HISTORY_DB, [m for m in _read_json(HISTORY_DB, []) if m.get("file") != path.name])


def import_library(folder: str) -> dict:
    """Eski bir Ses Stüdyosu klasöründeki sesleri, metinleri ve üretilmiş sesleri içe aktarır.

    Var olan kayıtların üzerine yazmaz; aynı adlı dosyalar atlanır.
    """
    src = Path(folder).expanduser()
    if not src.is_dir():
        raise StudioError("Klasör bulunamadı.")
    counts = {"voices": 0, "texts": 0, "outputs": 0}

    old_voices = _read_json(src / "sesler" / "sesler.json", {})
    db = load_voices()
    for slug, v in old_voices.items():
        f = src / "sesler" / v.get("file", "")
        if not f.is_file() or slug in db:
            continue
        shutil.copy2(f, VOICES / f.name)
        db[slug] = v
        counts["voices"] += 1
    if counts["voices"]:
        _write_json(VOICE_DB, db)

    for f in (src / "metinler").glob("*.txt") if (src / "metinler").is_dir() else []:
        if not (TEXTS / f.name).exists():
            shutil.copy2(f, TEXTS / f.name)
            counts["texts"] += 1

    if (src / "ciktilar").is_dir():
        old_meta = {m.get("file"): m for m in _read_json(src / "ciktilar" / "gecmis.json", [])}
        hist = _read_json(HISTORY_DB, [])
        known = {m.get("file") for m in hist}
        for f in (src / "ciktilar").glob("*.wav"):
            if (OUT / f.name).exists():
                continue
            shutil.copy2(f, OUT / f.name)
            txt = f.with_suffix(".txt")
            if txt.exists():
                shutil.copy2(txt, OUT / txt.name)
            if f.name in old_meta and f.name not in known:
                hist.append(old_meta[f.name])
            counts["outputs"] += 1
        if counts["outputs"]:
            _write_json(HISTORY_DB, hist)
    return counts


def clear_cache() -> int:
    n = 0
    for f in CACHE.glob("*.wav"):
        try:
            f.unlink()
            n += 1
        except OSError:
            pass
    return n


# --------------------------------------------------------------------------
# Ayarlar
# --------------------------------------------------------------------------
DEFAULT_SETTINGS = {
    "voice": "", "lang": "en", "model": "otomatik",
    "exaggeration": 0.5, "cfg": 0.5, "temperature": 0.8, "seed": 0, "max_chars": 280,
    "pause_sentence": 220, "pause_para": 550, "pause_long": 1100,
    "skip_headings": True,
}


def load_settings() -> dict:
    return {**DEFAULT_SETTINGS, **_read_json(SETTINGS, {})}


def save_settings(data: dict) -> None:
    try:
        _write_json(SETTINGS, data)
    except OSError:
        pass


# --------------------------------------------------------------------------
# Üretim
# --------------------------------------------------------------------------
def run_generation(job: dict, should_stop: Callable[[], bool] = lambda: False) -> Iterator[tuple]:
    """Üretimi yürütür; ("log", str), ("progress", i, n), ("done", kayıt) ya da ("stopped", i, n) verir.

    job anahtarları: text, project, voice (slug ya da ""), lang, model, exaggeration, cfg,
    temperature, seed, max_chars, pause_sentence, pause_para, pause_long, skip_headings, fresh
    """
    text = job.get("text") or ""
    lang = job.get("lang") or "en"
    items = parse_script(text, int(job.get("max_chars", 280)), bool(job.get("skip_headings", True)))
    if not items:
        raise StudioError("Seslendirilecek metin yok.")

    db = load_voices()
    voice_slug = job.get("voice") or ""
    ref_path, voice_name = None, "Hazır ses"
    if voice_slug:
        if voice_slug not in db:
            raise StudioError("Seçilen ses bulunamadı.")
        ref_path = VOICES / db[voice_slug]["file"]
        voice_name = db[voice_slug]["name"]

    choice = job.get("model") or "otomatik"
    kind = resolve_model(choice, lang)
    if choice in ("standart", "turbo") and lang != "en":
        yield ("log", "Not: İngilizce dışı dil seçildiği için Çok dilli model kullanılıyor.")
    p = Params(float(job.get("exaggeration", 0.5)), float(job.get("cfg", 0.5)),
               float(job.get("temperature", 0.8)), int(job.get("seed") or 0))

    yield ("log", f"Model yükleniyor: {MODEL_NAMES[kind]}.")
    yield ("progress", 0, len(items))
    t0 = time.time()
    try:
        ENGINE.load(kind)
    except StudioError:
        raise
    except Exception as exc:
        raise StudioError(f"Model yüklenemedi: {str(exc)[:300]}") from exc
    sr = ENGINE.sr
    yield ("log", f"Model hazır ({fmt_time(time.time() - t0)}). Ses: {voice_name}. Parça sayısı: {len(items)}.")

    try:
        ENGINE.set_voice(ref_path, p.exaggeration)
    except AssertionError as exc:
        raise StudioError(f"Referans kayıt bu model için uygun değil: {exc}") from exc
    voice_sig = file_sig(ref_path) if ref_path else "hazir"

    pauses = {"cumle": float(job.get("pause_sentence", 220)), "paragraf": float(job.get("pause_para", 550)),
              "uzun": float(job.get("pause_long", 1100)), "son": 300.0}
    fresh = bool(job.get("fresh"))
    pieces: list[np.ndarray] = []
    gen_audio = gen_time = 0.0
    done_fresh = 0

    for i, (chunk, pause_kind) in enumerate(items):
        if should_stop():
            yield ("log", f"Durduruldu. Üretilen {i} parça önbellekte; tekrar başlatınca kaldığı yerden devam eder.")
            yield ("stopped", i, len(items))
            return
        key_src = json.dumps([kind, voice_sig, lang, chunk, p.exaggeration, p.cfg, p.temperature, p.seed],
                             ensure_ascii=False)
        cpath = CACHE / (hashlib.sha1(key_src.encode("utf-8")).hexdigest() + ".wav")
        preview = chunk if len(chunk) <= 64 else chunk[:61] + "..."
        if cpath.exists() and not fresh:
            wav, _ = sf.read(str(cpath), dtype="float32")
            note = "önbellekten"
        else:
            t1 = time.time()
            wav = tidy(ENGINE.synth(chunk, lang, p), sr)
            dt = time.time() - t1
            sf.write(str(cpath), wav, sr, subtype="PCM_16")
            gen_audio += len(wav) / sr
            gen_time += dt
            done_fresh += 1
            note = f"{dt:.0f} sn"
        pieces.append(wav)
        pieces.append(silence(pauses[pause_kind], sr))

        eta = ""
        remaining = len(items) - (i + 1)
        if done_fresh and remaining:
            eta = f" · kalan yaklaşık {fmt_time(gen_time / done_fresh * remaining)}"
        yield ("log", f"[{i + 1}/{len(items)}] {note}{eta} · {preview}")
        yield ("progress", i + 1, len(items))

    full = np.concatenate(pieces) if pieces else np.zeros(1, dtype=np.float32)
    peak = float(np.max(np.abs(full))) or 1.0
    if peak > 0.98:
        full = full / peak * 0.98
    project = (job.get("project") or "").strip() or "Seslendirme"
    stamp = datetime.now().strftime("%Y%m%d-%H%M%S")
    out_path = OUT / f"{slugify(project)}_{stamp}.wav"
    n = 2
    while out_path.exists():          # aynı saniyede biten iki üretim birbirinin üzerine yazmasın
        out_path = OUT / f"{slugify(project)}_{stamp}-{n}.wav"
        n += 1
    sf.write(str(out_path), full, sr, subtype="PCM_16")
    out_path.with_suffix(".txt").write_text(text, encoding="utf-8")

    total = len(full) / sr
    entry = {
        "file": out_path.name, "project": project, "voice": voice_name, "voice_slug": voice_slug,
        "lang": lang, "model": kind, "seconds": round(total, 1),
        "words": sum(len(c.split()) for c, _ in items), "seed": p.seed,
        "created": datetime.now().strftime("%Y-%m-%d %H:%M"),
    }
    _add_history(entry)
    speed = f" Hız: 1 dakikalık ses için yaklaşık {fmt_time(gen_time / gen_audio * 60)}." if gen_audio else ""
    yield ("log", f"Bitti: {out_path.name} · süre {fmt_time(total)}.{speed}")
    yield ("done", {**entry, "path": str(out_path), "text_path": str(out_path.with_suffix('.txt'))})
