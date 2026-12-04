"""Model dosyaları: hangi model hangi dosyaları ister, inmiş mi, ilerlemeli indirme.

Chatterbox'ın kendi from_pretrained çağrısı indirmeyi sessizce yapar. Burada indirmeyi
dosya dosya, ilerleme bildirerek yapıyoruz; yükleme ise yalnızca yerel dosyalardan olur.
"""
from __future__ import annotations

import threading
import time
from pathlib import Path
from typing import Callable

REPOS = {
    "standart": "ResembleAI/chatterbox",
    "cokdilli": "ResembleAI/chatterbox",
    "turbo": "ResembleAI/chatterbox-turbo",
}

# chatterbox-tts 0.1.7'nin her model için okuduğu dosyalar
FILES = {
    "standart": ["ve.safetensors", "t3_cfg.safetensors", "s3gen.safetensors", "tokenizer.json", "conds.pt"],
    "cokdilli": ["ve.pt", "t3_mtl23ls_v2.safetensors", "s3gen.pt",
                 "grapheme_mtl_merged_expanded_v1.json", "conds.pt", "Cangjie5_TC.json"],
    "turbo": ["ve.safetensors", "t3_turbo_v1.safetensors", "s3gen.safetensors", "s3gen_meanflow.safetensors",
              "conds.pt", "vocab.json", "merges.txt", "added_tokens.json", "special_tokens_map.json",
              "tokenizer_config.json"],
}

# Ağ yokken gösterilecek yaklaşık boyutlar (bayt); indirme başlayınca gerçek boyut kullanılır
APPROX_BYTES = {"standart": 3_200_000_000, "cokdilli": 3_200_000_000, "turbo": 4_000_000_000}


class DownloadStopped(Exception):
    pass


def _cached(repo: str, filename: str) -> Path | None:
    from huggingface_hub import try_to_load_from_cache
    hit = try_to_load_from_cache(repo, filename)
    return Path(hit) if isinstance(hit, str) and Path(hit).exists() else None


def local_dir(kind: str) -> Path | None:
    """Modelin tüm dosyaları aynı önbellek klasöründe duruyorsa o klasör, değilse None."""
    paths = [_cached(REPOS[kind], f) for f in FILES[kind]]
    if any(p is None for p in paths):
        return None
    parents = {p.parent for p in paths}
    return parents.pop() if len(parents) == 1 else None


def status() -> list[dict]:
    out = []
    for kind in ("standart", "turbo", "cokdilli"):
        have = [(f, _cached(REPOS[kind], f)) for f in FILES[kind]]
        size = sum(p.stat().st_size for _, p in have if p is not None)
        out.append({
            "kind": kind,
            "downloaded": local_dir(kind) is not None,
            "files_present": sum(1 for _, p in have if p is not None),
            "files_total": len(have),
            "bytes_on_disk": size,
            "approx_bytes": APPROX_BYTES[kind],
        })
    return out


def _remote_sizes(repo: str, files: list[str]) -> dict[str, int]:
    from huggingface_hub import HfApi
    info = HfApi().model_info(repo, files_metadata=True)
    sizes = {s.rfilename: int(s.size or 0) for s in info.siblings}
    return {f: sizes.get(f, 0) for f in files}


def _incomplete_bytes(repo: str) -> int:
    """Şu an inmekte olan dosyanın diske yazılmış kısmı."""
    from huggingface_hub.constants import HF_HUB_CACHE
    blobs = Path(HF_HUB_CACHE) / ("models--" + repo.replace("/", "--")) / "blobs"
    total = 0
    if blobs.is_dir():
        for f in blobs.glob("*.incomplete"):
            try:
                total += f.stat().st_size
            except OSError:
                pass
    return total


def download(kind: str, on_progress: Callable[[int, int, str], None],
             should_stop: Callable[[], bool] = lambda: False) -> Path:
    """Eksik dosyaları indirir. on_progress(inen_bayt, toplam_bayt, dosya_adı) çağrılır.

    Yarıda kesilirse inen kısım önbellekte kalır; tekrar çağrılınca kaldığı yerden sürer.
    """
    from huggingface_hub import hf_hub_download

    repo, files = REPOS[kind], FILES[kind]
    try:
        sizes = _remote_sizes(repo, files)
    except Exception as exc:
        raise RuntimeError(f"Model bilgisi alınamadı, internet bağlantını kontrol et. ({str(exc)[:200]})") from exc
    total = sum(sizes.values()) or APPROX_BYTES[kind]
    done = 0
    reported = [0]
    notify = on_progress

    def on_progress(value: int, total_bytes: int, name: str) -> None:   # ilerleme geri gitmesin
        reported[0] = max(reported[0], min(value, total_bytes))
        notify(reported[0], total_bytes, name)

    for name in files:
        if should_stop():
            raise DownloadStopped()
        cached = _cached(repo, name)
        if cached is not None:
            done += cached.stat().st_size
            on_progress(done, total, name)
            continue

        finished = threading.Event()
        base = done

        def watch() -> None:
            while not finished.wait(0.5):
                on_progress(min(base + _incomplete_bytes(repo), total), total, name)

        watcher = threading.Thread(target=watch, daemon=True)
        watcher.start()
        try:
            last_error: Exception | None = None
            for attempt in range(3):
                try:
                    path = hf_hub_download(repo_id=repo, filename=name)
                    last_error = None
                    break
                except Exception as exc:  # ağ kesintisi: kısa bekleyip sürdür
                    last_error = exc
                    time.sleep(2 + attempt * 3)
            if last_error is not None:
                raise RuntimeError(f"{name} indirilemedi: {str(last_error)[:200]}") from last_error
        finally:
            finished.set()
            watcher.join(timeout=2)
        done += Path(path).stat().st_size
        on_progress(done, total, name)

    result = local_dir(kind)
    if result is None:
        raise RuntimeError("İndirme bitti ama model dosyaları doğrulanamadı.")
    return result
