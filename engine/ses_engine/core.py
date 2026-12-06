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
import uuid
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path
from typing import Callable, Iterator

os.environ.setdefault("PYTORCH_ENABLE_MPS_FALLBACK", "1")
os.environ.setdefault("TOKENIZERS_PARALLELISM", "false")


def _limit_gpu_memory() -> None:
    """Apple Silicon'da PyTorch'un ekran kartı havuzuna üst sınır koyar.

    Sınırsızken havuz tek parçada 25 GB'a şişip "MPS backend out of memory" veriyor (gerçek
    kullanım ~3 GB). Sınır varken aynı hızda ~6,5 GB'ta kalıyor (ölçüm, 24 GB'lık Mac).
    Sınır: SES_GPU_GB ya da 8 GB (RAM'in yarısını geçmez). torch içe aktarılmadan önce ayarlanmalı.
    """
    if sys.platform != "darwin" or "PYTORCH_MPS_HIGH_WATERMARK_RATIO" in os.environ:
        return
    try:
        ram = os.sysconf("SC_PHYS_PAGES") * os.sysconf("SC_PAGE_SIZE") / 2**30
        target = float(os.environ.get("SES_GPU_GB") or 0) or min(8.0, ram / 2)
        ratio = max(0.1, min(1.0, target / (ram * 0.74)))   # oran, macOS'in önerdiği GPU belleğine göredir (~RAM'in %74'ü)
    except (ValueError, OSError):
        return
    os.environ["PYTORCH_MPS_HIGH_WATERMARK_RATIO"] = f"{ratio:.2f}"
    os.environ["PYTORCH_MPS_LOW_WATERMARK_RATIO"] = f"{ratio * 0.78:.2f}"


_limit_gpu_memory()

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
    if os.name == "nt" and os.environ.get("APPDATA"):
        return Path(os.environ["APPDATA"]) / "SesStudyosu"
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
# Duygu kaydı eklerken önerilen adlar; kullanıcı kendi adını da yazabilir.
STYLE_SUGGESTIONS = ["Mutlu", "Üzgün", "Kızgın", "Heyecanlı", "Sakin", "Fısıltı"]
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
        self._conds: dict = {}     # (referans imzası, exaggeration) -> hazırlanmış ses koşulları

    def load(self, kind: str):
        if self.kind == kind and self.model is not None:
            return self.model
        from . import models
        ckpt_dir = models.local_dir(kind)
        if ckpt_dir is None:
            raise StudioError(f"{MODEL_NAMES[kind]} modeli henüz indirilmemiş. Önce modeli indir.")
        self.model = None
        self.default_conds = None
        self._conds = {}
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

    def move_to_cpu(self) -> None:
        """Ekran kartı belleği yetmediğinde: modeli işlemcide yeniden yükler (bu süreç boyunca öyle kalır)."""
        global _DEVICE
        kind = self.kind
        self.model = None
        self.default_conds = None
        self._conds = {}
        self.kind = None
        gc.collect()
        _DEVICE = "cpu"
        self.load(kind)

    @property
    def sr(self) -> int:
        return int(self.model.sr)

    def set_voice(self, ref_path: Path | None, exaggeration: float) -> None:
        if ref_path is None:
            if self.default_conds is None:
                raise StudioError("Bu modelin hazır sesi yok, bir klon ses seç.")
            self.model.conds = self.default_conds
        else:
            # Bir işte aynı sesin birkaç duygu kaydı sırayla kullanılır: her kayıt bir kez hazırlanır.
            key = (file_sig(ref_path), float(exaggeration))
            if key not in self._conds:
                if len(self._conds) >= 12:
                    self._conds.clear()
                self.model.prepare_conditionals(str(ref_path), exaggeration=exaggeration)
                self._conds[key] = self.model.conds
            self.model.conds = self._conds[key]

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


def voice_styles(v: dict) -> list[dict]:
    """Bir sesin duygu kayıtları (dosyası duranlar), tam yollarıyla."""
    return [{**s, "path": str(VOICES / s["file"])} for s in v.get("styles", [])
            if s.get("key") and (VOICES / s.get("file", "")).is_file()]


def _voice_view(slug: str, v: dict) -> dict:
    return {**v, "slug": slug, "path": str(VOICES / v["file"]), "styles": voice_styles(v)}


def list_voices() -> list[dict]:
    """Ada göre sıralı klon sesler; her biri slug, tam dosya yolu ve duygu kayıtlarını içerir."""
    out = [_voice_view(slug, v) for slug, v in load_voices().items()]
    return sorted(out, key=lambda v: v["name"].lower())


def _read_reference(audio_path: str) -> tuple[np.ndarray, int, float]:
    """Referans kaydı okur: sessizliği kırpar, 40 sn'de keser, sesini eşitler."""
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
    return (y / peak * 0.95).astype(np.float32), sr, seconds


def add_style(slug: str, name: str, audio_path: str) -> dict:
    """Bir sese duygu kaydı ekler ("Mutlu" gibi). Aynı adlı duygu varsa kaydı değişir."""
    db = load_voices()
    if slug not in db:
        raise StudioError("Ses bulunamadı.")
    name = " ".join((name or "").split())
    if not name:
        raise StudioError("Duyguya bir isim ver (örneğin Mutlu).")
    y, sr, seconds = _read_reference(audio_path)
    styles = [s for s in db[slug].get("styles", []) if s.get("key")]
    key = slugify(name)
    old = next((s for s in styles if s["key"] == key), None)
    if old:
        (VOICES / old["file"]).unlink(missing_ok=True)
        styles.remove(old)
    # Ad her kayıtta değişir: önbellek ve oynatıcı eski kaydı kullanmasın
    file = f"{slug}--{key}-{uuid.uuid4().hex[:6]}.wav"
    sf.write(str(VOICES / file), y, sr, subtype="PCM_16")
    styles.append({"key": key, "name": name, "file": file, "seconds": round(seconds, 1),
                   "created": datetime.now().strftime("%Y-%m-%d %H:%M")})
    db[slug]["styles"] = styles
    _write_json(VOICE_DB, db)
    return _voice_view(slug, db[slug])


def remove_style(slug: str, key: str) -> dict:
    db = load_voices()
    if slug not in db:
        raise StudioError("Ses bulunamadı.")
    styles = db[slug].get("styles", [])
    old = next((s for s in styles if s.get("key") == key), None)
    if old is None:
        raise StudioError("Duygu kaydı bulunamadı.")
    (VOICES / old.get("file", "")).unlink(missing_ok=True)
    db[slug]["styles"] = [s for s in styles if s is not old]
    _write_json(VOICE_DB, db)
    return _voice_view(slug, db[slug])


def add_voice(name: str, audio_path: str, lang: str, note: str = "") -> dict:
    name = (name or "").strip()
    if not name:
        raise StudioError("Sese bir isim ver.")
    y, sr, seconds = _read_reference(audio_path)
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
        "styles": db.get(slug, {}).get("styles", []),     # aynı adla yeniden klonlanınca duygular kalır
    }
    _write_json(VOICE_DB, db)
    return _voice_view(slug, db[slug])


def remove_voice(slug: str) -> str:
    db = load_voices()
    if slug not in db:
        raise StudioError("Ses bulunamadı.")
    entry = db.pop(slug)
    for file in [entry["file"]] + [s.get("file", "") for s in entry.get("styles", [])]:
        try:
            (VOICES / file).unlink()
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
        m["title"] = _history_title(m, txt)
        out.append(m)
    return out


def _history_title(m: dict, txt: Path) -> str:
    """Geçmişte görünen isim: proje adı; ad verilmemişse ("Seslendirme") metnin ilk kelimeleri."""
    project = (m.get("project") or "").strip()
    if project and project.lower() != "seslendirme":
        return project
    try:
        words = txt.read_text(encoding="utf-8")[:400].split()[:3] if txt.exists() else []
    except OSError:
        words = []
    title = " ".join(words).strip(" .,;:!?…\"'“”’()[]-#*")
    return title[:40] or project or "Seslendirme"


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
        for s in v.get("styles", []):
            sf_ = src / "sesler" / s.get("file", "")
            if sf_.is_file() and not (VOICES / sf_.name).exists():
                shutil.copy2(sf_, VOICES / sf_.name)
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
    "auto_merge": False,   # parçalar bitince kendiliğinden birleştir (kapalıyken Parçalar'da elle birleştirilir)
}


def load_settings() -> dict:
    return {**DEFAULT_SETTINGS, **_read_json(SETTINGS, {})}


def save_settings(data: dict) -> None:
    try:
        _write_json(SETTINGS, data)
    except OSError:
        pass
