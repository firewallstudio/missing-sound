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
    """Yarım kalmış indirmelerin inmiş kısmı (parça durumu .ses.json'da; .ses.part seyrek dosyadır)."""
    import json
    blobs = _repo_dir(repo) / "blobs"
    total = 0
    for part in blobs.glob("*.ses.part") if blobs.is_dir() else []:
        state = part.with_suffix(".json")
        try:
            total += sum(json.loads(state.read_text()).values()) if state.exists() else part.stat().st_size
        except (ValueError, OSError):
            pass
    return total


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


# Hugging Face'in CDN'i bağlantı başına hızı sınırlıyor (ölçüm: tek bağlantı ~0,4 MB/s, 8 bağlantı ~9 MB/s).
# Büyük dosya parçalara bölünüp paralel indirilir; her parçanın ne kadarının indiği yan dosyada tutulur.
CONNECTIONS = 8
PIECE = 32 << 20          # 32 MB
SINGLE_BELOW = 16 << 20   # bundan küçük dosyalar tek bağlantıyla iner


def _pieces(size: int) -> list[tuple[int, int]]:
    return [(a, min(a + PIECE, size)) for a in range(0, size, PIECE)]


def _load_state(state: Path, part: Path, size: int) -> dict[int, int]:
    """Parça başına inen bayt. Yan dosya yoksa ve eski (sıralı) bir .ses.part varsa baştan dolu sayılır."""
    import json
    pieces = _pieces(size)
    if state.exists():
        try:
            done = {int(k): int(v) for k, v in json.loads(state.read_text()).items()}
            return {i: min(done.get(i, 0), b - a) for i, (a, b) in enumerate(pieces)}
        except (ValueError, OSError):
            pass
    have = part.stat().st_size if part.exists() else 0
    return {i: max(0, min(have - a, b - a)) for i, (a, b) in enumerate(pieces)}


def _save_state(state: Path, done: dict[int, int]) -> None:
    import json
    tmp = state.with_suffix(".tmp")
    tmp.write_text(json.dumps(done))
    tmp.replace(state)


def _fetch(repo: str, name: str, on_bytes: Callable[[int], None], should_stop: Callable[[], bool]) -> Path:
    """Bir dosyayı Hugging Face önbellek düzenine indirir; yarıda kalırsa kaldığı yerden sürer.

    huggingface_hub 1.x her denemede yeni, rastgele adlı bir geçici dosya açıp baştan indirir;
    burada kısmi dosyanın adı sabittir (blobs/<etag>.ses.part) ve parçaların durumu
    blobs/<etag>.ses.json'da durur. Bitince sha256 doğrulanır, blobs/<etag> olur ve
    snapshots/<commit>/<ad> bağlantısı kurulur: yükleme hiçbir şey değişmeden önbellekten okur.
    """
    import hashlib
    import os
    import threading
    from concurrent.futures import ThreadPoolExecutor
    from huggingface_hub import get_hf_file_metadata, hf_hub_url

    meta = get_hf_file_metadata(hf_hub_url(repo, name), timeout=30)
    if not meta.etag or not meta.commit_hash or meta.size is None:
        raise RuntimeError(f"{name} için sunucu bilgisi eksik geldi.")
    size = int(meta.size)
    root = _repo_dir(repo)
    blob = root / "blobs" / meta.etag
    part = root / "blobs" / (meta.etag + ".ses.part")
    state = root / "blobs" / (meta.etag + ".ses.json")
    blob.parent.mkdir(parents=True, exist_ok=True)

    if not blob.exists():
        if part.exists() and part.stat().st_size > size:
            part.unlink()
            state.unlink(missing_ok=True)
        done = _load_state(state, part, size)
        pieces = _pieces(size)
        with part.open("ab"):
            pass
        os.truncate(part, size)   # seyrek dosya: parçalar kendi yerine yazılır
        lock = threading.Lock()
        url = [meta.location or hf_hub_url(repo, name)]
        stopped = threading.Event()
        last_save = [time.monotonic()]

        def total_done() -> int:
            return sum(done.values())

        def refresh_url() -> None:
            # imzalı CDN adresinin süresi dolmuş olabilir
            with lock:
                url[0] = get_hf_file_metadata(hf_hub_url(repo, name), timeout=30).location or url[0]

        def get_piece(i: int) -> None:
            import httpx
            a, b = pieces[i]
            attempts = 0
            fd = os.open(part, os.O_WRONLY)
            try:
                with httpx.Client(follow_redirects=True, timeout=30) as client:
                    while done[i] < b - a:
                        if stopped.is_set() or should_stop():
                            stopped.set()
                            return
                        start = a + done[i]
                        try:
                            with client.stream("GET", url[0], headers={"Range": f"bytes={start}-{b - 1}"}) as r:
                                if r.status_code != 206:
                                    if r.status_code in (401, 403):
                                        raise PermissionError(r.status_code)
                                    if size <= SINGLE_BELOW and r.status_code == 200 and start == 0:
                                        pass      # Range'siz tam cevap: küçük dosyada sorun değil
                                    else:
                                        r.raise_for_status()
                                        raise RuntimeError(f"sunucu parça göndermedi ({r.status_code})")
                                for chunk in r.iter_bytes(1 << 20):
                                    if stopped.is_set() or should_stop():
                                        stopped.set()
                                        return
                                    os.pwrite(fd, chunk, a + done[i])
                                    with lock:
                                        done[i] += len(chunk)
                                        n = total_done()
                                        now = time.monotonic()
                                        save = now - last_save[0] > 1
                                        if save:
                                            last_save[0] = now
                                            _save_state(state, done)
                                    on_bytes(n)
                            attempts = 0
                        except Exception as exc:  # ağ kesintisi ya da süresi dolmuş adres: bekle, kaldığı yerden
                            attempts += 1
                            if attempts > 6:
                                raise RuntimeError(f"{name} indirilemedi: {str(exc)[:200]}") from exc
                            time.sleep(min(2 * attempts, 10))
                            try:
                                refresh_url()
                            except Exception:
                                pass
            finally:
                os.close(fd)

        on_bytes(total_done())
        todo = [i for i, (a, b) in enumerate(pieces) if done[i] < b - a]
        workers = 1 if size <= SINGLE_BELOW else CONNECTIONS
        try:
            with ThreadPoolExecutor(max_workers=workers) as pool:
                for f in [pool.submit(get_piece, i) for i in todo]:
                    f.result()
        finally:
            with lock:
                _save_state(state, done)
        if stopped.is_set() or should_stop():
            raise DownloadStopped()
        if total_done() < size:
            raise RuntimeError(f"{name} tam inmedi, tekrar dene.")

        if len(meta.etag) == 64:   # LFS dosyası: etag dosyanın sha256'sıdır
            h = hashlib.sha256()
            with part.open("rb") as f:
                for chunk in iter(lambda: f.read(8 << 20), b""):
                    h.update(chunk)
            if h.hexdigest() != meta.etag:
                part.unlink()
                state.unlink(missing_ok=True)
                raise RuntimeError(f"{name} bozuk indi (sağlama tutmadı). Tekrar indir.")
        os.replace(part, blob)
        state.unlink(missing_ok=True)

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
