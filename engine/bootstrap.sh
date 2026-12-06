#!/bin/bash
# Missing Sound runtime setup. The app runs it itself on first launch; no Terminal needed.
#
#   bootstrap.sh <runtime_folder> [engine_folder]
#
# Does not look for a system Python or Homebrew: downloads uv, uv installs its own Python, then the packages.
# Reports every step on stdout as one line of JSON:
#   {"step":"uv|python|venv|deps|verify","status":"start|done|skip|log|error","message":"..."}
#   {"step":"all","status":"done","message":"<path of python inside the venv>"}
# Exit code: 0 success, 1 error. Safe to run again; downloads nothing if the requirements did not change.
set -u
RUNTIME="${1:?runtime klasörü gerekli}"
ENGINE="${2:-$(cd "$(dirname "$0")" && pwd -P)}"
PYVER="${SES_PYTHON:-3.11}"

emit() {
  local msg="${3:-}"
  msg="${msg//\\/\\\\}"
  msg="${msg//\"/\\\"}"
  msg="$(printf '%s' "$msg" | tr -d '\000-\037')"
  printf '{"step":"%s","status":"%s","message":"%s"}\n' "$1" "$2" "$msg"
}
fail() { emit "$1" error "$2"; exit 1; }

mkdir -p "$RUNTIME/bin" || fail uv "Klasör oluşturulamadı: $RUNTIME"
UV="$RUNTIME/bin/uv"
VENV="$RUNTIME/venv"
PY="$VENV/bin/python"
STAMP="$RUNTIME/installed.txt"
export UV_PYTHON_INSTALL_DIR="$RUNTIME/python"
export UV_CACHE_DIR="$RUNTIME/uv-cache"
export UV_NO_PROGRESS=1

if command -v shasum >/dev/null 2>&1; then HASHER="shasum -a 256"; else HASHER="sha256sum"; fi
WANT="$($HASHER < "$ENGINE/requirements.txt" | cut -d' ' -f1)-py$PYVER"

verify() { "$PY" -c "import chatterbox, torch, soundfile, librosa, perth; assert perth.PerthImplicitWatermarker" >/dev/null 2>&1; }

# Exit if already installed and the requirements are the same
if [ -x "$PY" ] && [ "$(cat "$STAMP" 2>/dev/null)" = "$WANT" ] && verify; then
  emit all skip "Çalışma ortamı güncel"
  emit all done "$PY"
  exit 0
fi

# 1) uv
if [ -x "$UV" ]; then
  emit uv skip "uv hazır"
else
  emit uv start "Kurulum aracı indiriliyor"
  case "$(uname -s)-$(uname -m)" in
    Darwin-arm64)  TRIPLE=aarch64-apple-darwin ;;
    Darwin-x86_64) TRIPLE=x86_64-apple-darwin ;;
    Linux-x86_64)  TRIPLE=x86_64-unknown-linux-gnu ;;
    Linux-aarch64) TRIPLE=aarch64-unknown-linux-gnu ;;
    *) fail uv "Desteklenmeyen sistem: $(uname -s) $(uname -m)" ;;
  esac
  TMP="$(mktemp -d)"
  trap 'rm -rf "$TMP"' EXIT
  curl -fsSL --retry 3 "https://github.com/astral-sh/uv/releases/latest/download/uv-$TRIPLE.tar.gz" -o "$TMP/uv.tar.gz" \
    || fail uv "uv indirilemedi. İnternet bağlantını kontrol et."
  tar -xzf "$TMP/uv.tar.gz" -C "$TMP" || fail uv "uv arşivi açılamadı"
  mv "$TMP/uv-$TRIPLE/uv" "$UV" && chmod +x "$UV" || fail uv "uv yerleştirilemedi"
  emit uv done "$("$UV" --version 2>/dev/null)"
fi

# 2) Python
emit python start "Python $PYVER indiriliyor"
"$UV" python install "$PYVER" >"$RUNTIME/python-install.log" 2>&1 \
  || fail python "Python kurulamadı: $(tail -n 3 "$RUNTIME/python-install.log" | tr '\n' ' ')"
emit python done "Python $PYVER hazır"

# 3) Virtual environment
emit venv start "Sanal ortam oluşturuluyor"
"$UV" venv "$VENV" --python "$PYVER" --allow-existing >"$RUNTIME/venv.log" 2>&1 \
  || fail venv "Sanal ortam oluşturulamadı: $(tail -n 3 "$RUNTIME/venv.log" | tr '\n' ' ')"
emit venv done "Sanal ortam hazır"

# 4) Packages
emit deps start "Paketler indiriliyor (yaklaşık 300 MB, bağlantı hızına göre birkaç dakika)"
"$UV" pip install --python "$PY" -r "$ENGINE/requirements.txt" 2>&1 | while IFS= read -r line; do
  [ -n "$line" ] && emit deps log "$line"
done
[ "${PIPESTATUS[0]}" = "0" ] || fail deps "Paket kurulumu başarısız"
emit deps done "Paketler kuruldu"

# 5) Verify
emit verify start "Kurulum doğrulanıyor"
verify || fail verify "Paketler kuruldu ama ses motoru yüklenemedi"
printf '%s' "$WANT" > "$STAMP"
"$UV" cache clean >/dev/null 2>&1 || true
emit verify done "Ses motoru çalışıyor"
emit all done "$PY"
