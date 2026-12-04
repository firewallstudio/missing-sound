"""Model dosyaları: hangi model hangi dosyaları ister, inmiş mi, ilerlemeli indirme.

Chatterbox'ın kendi from_pretrained çağrısı indirmeyi sessizce yapar. Burada indirmeyi
dosya dosya, ilerleme bildirerek yapıyoruz; yükleme ise yalnızca yerel dosyalardan olur.
"""
from __future__ import annotations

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
        size = sum(p.stat().st_size for _, p in have if p is not None) + _partial_bytes(REPOS[kind])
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


def _repo_dir(repo: str) -> Path:
    from huggingface_hub.constants import HF_HUB_CACHE
    return Path(HF_HUB_CACHE) / ("models--" + repo.replace("/", "--"))


def _partial_bytes(repo: str) -> int:
    """Yarım kalmış indirmelerin (.ses.part) diskteki boyutu."""
    blobs = _repo_dir(repo) / "blobs"
    return sum(f.stat().st_size for f in blobs.glob("*.ses.part")) if blobs.is_dir() else 0


def _clean_stale(repo: str) -> None:
    """huggingface_hub'ın süreç başına açtığı .incomplete dosyaları sürdürülemez; yer kaplamasın."""
    blobs = _repo_dir(repo) / "blobs"
    for f in blobs.glob("*.incomplete") if blobs.is_dir() else []:
        try:
            f.unlink()
        except OSError:
            pass


class _Lock:
    """Aynı modeli iki süreç birden indirmesin (iki pencere, test, eski sürüm)."""

    def __init__(self, path: Path) -> None:
        self.path = path
        self.fd = None

    def __enter__(self):
        import fcntl
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self.fd = open(self.path, "w")
        try:
            fcntl.flock(self.fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            self.fd.close()
            raise RuntimeError("Bu model şu an başka bir işlem tarafından indiriliyor. O bitince ya da kapanınca tekrar dene.")
        return self

    def __exit__(self, *exc) -> None:
        import fcntl
        fcntl.flock(self.fd, fcntl.LOCK_UN)
        self.fd.close()


def _fetch(repo: str, name: str, on_bytes: Callable[[int], None], should_stop: Callable[[], bool]) -> Path:
    """Bir dosyayı Hugging Face önbellek düzenine indirir; yarıda kalırsa HTTP Range ile kaldığı yerden sürer.

    huggingface_hub 1.x her denemede yeni, rastgele adlı bir geçici dosya açıp baştan indirir;
    büyük model dosyalarında durdur/sürdür işe yaramıyordu. Burada kısmi dosyanın adı sabittir
    (blobs/<etag>.ses.part). Bitince sha256 doğrulanır, blobs/<etag> olur ve snapshots/<commit>/<ad>
    bağlantısı kurulur: yükleme hiçbir şey değişmeden önbellekten okur.
    """
    import hashlib
    import os
    from huggingface_hub import get_hf_file_metadata, hf_hub_url
    from huggingface_hub.utils import get_session

    meta = get_hf_file_metadata(hf_hub_url(repo, name), timeout=30)
    if not meta.etag or not meta.commit_hash or meta.size is None:
        raise RuntimeError(f"{name} için sunucu bilgisi eksik geldi.")
    root = _repo_dir(repo)
    blob = root / "blobs" / meta.etag
    part = root / "blobs" / (meta.etag + ".ses.part")
    blob.parent.mkdir(parents=True, exist_ok=True)

    if not blob.exists():
        have = part.stat().st_size if part.exists() else 0
        if have > meta.size:
            part.unlink()
            have = 0
        on_bytes(have)
        attempts = 0
        while have < meta.size:
            if should_stop():
                raise DownloadStopped()
            headers = {"Range": f"bytes={have}-"} if have else {}
            try:
                with get_session().stream("GET", meta.location or hf_hub_url(repo, name), headers=headers,
                                          follow_redirects=True, timeout=30) as r:
                    if r.status_code == 416:      # sunucu kısmi dosyayı kabul etmedi: baştan
                        part.unlink(missing_ok=True)
                        have = 0
                        continue
                    r.raise_for_status()
                    if have and r.status_code != 206:   # Range desteklenmedi: baştan yaz
                        have = 0
                    with part.open("ab" if have else "wb") as f:
                        for chunk in r.iter_bytes(1 << 20):
                            if should_stop():
                                raise DownloadStopped()
                            f.write(chunk)
                            have += len(chunk)
                            on_bytes(have)
                attempts = 0
            except DownloadStopped:
                raise
            except Exception as exc:  # ağ kesintisi: kısa bekleyip kaldığı yerden sürdür
                attempts += 1
                if attempts > 5:
                    raise RuntimeError(f"{name} indirilemedi: {str(exc)[:200]}") from exc
                time.sleep(min(2 * attempts, 10))
                have = part.stat().st_size if part.exists() else 0
                # imzalı adresin süresi dolmuş olabilir: yenisini al
                meta = get_hf_file_metadata(hf_hub_url(repo, name), timeout=30)

        if len(meta.etag) == 64:   # LFS dosyası: etag dosyanın sha256'sıdır
            h = hashlib.sha256()
            with part.open("rb") as f:
                for chunk in iter(lambda: f.read(8 << 20), b""):
                    h.update(chunk)
            if h.hexdigest() != meta.etag:
                part.unlink()
                raise RuntimeError(f"{name} bozuk indi (sağlama tutmadı). Tekrar indir.")
        os.replace(part, blob)

    snap = root / "snapshots" / meta.commit_hash / name
    snap.parent.mkdir(parents=True, exist_ok=True)
    if not snap.exists():
        if snap.is_symlink():
            snap.unlink()
        snap.symlink_to(os.path.relpath(blob, snap.parent))
    ref = root / "refs" / "main"
    ref.parent.mkdir(parents=True, exist_ok=True)
    if not ref.exists() or ref.read_text().strip() != meta.commit_hash:
        ref.write_text(meta.commit_hash)
    return snap


def download(kind: str, on_progress: Callable[[int, int, str], None],
             should_stop: Callable[[], bool] = lambda: False) -> Path:
    """Eksik dosyaları indirir. on_progress(inen_bayt, toplam_bayt, dosya_adı) çağrılır.

    Yarıda kesilirse inen kısım (.ses.part) kalır; tekrar çağrılınca kaldığı bayttan sürer.
    """
    repo, files = REPOS[kind], FILES[kind]
    try:
        sizes = _remote_sizes(repo, files)
    except Exception as exc:
        raise RuntimeError(f"Model bilgisi alınamadı, internet bağlantını kontrol et. ({str(exc)[:200]})") from exc
    total = sum(sizes.values()) or APPROX_BYTES[kind]

    with _Lock(_repo_dir(repo) / ".locks" / "ses-download.lock"):
        _clean_stale(repo)
        done = 0
        last = [0.0]
        for name in files:
            if should_stop():
                raise DownloadStopped()
            cached = _cached(repo, name)
            if cached is not None:
                done += cached.stat().st_size
                on_progress(min(done, total), total, name)
                continue
            base = done

            def on_bytes(n: int, name: str = name, base: int = base) -> None:
                now = time.monotonic()
                if now - last[0] >= 0.25:      # saniyede dört olay yeter
                    last[0] = now
                    on_progress(min(base + n, total), total, name)

            path = _fetch(repo, name, on_bytes, should_stop)
            done += path.stat().st_size
            on_progress(min(done, total), total, name)

    result = local_dir(kind)
    if result is None:
        raise RuntimeError("İndirme bitti ama model dosyaları doğrulanamadı.")
    return result
