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
# The messages are English, or Turkish with SES_LANG=tr (the same variable the engine reads).
set -u
UI_LANG="${SES_LANG:-en}"
t() { if [ "$UI_LANG" = "tr" ]; then printf '%s' "$2"; else printf '%s' "$1"; fi; }
if [ -z "${1:-}" ]; then
  echo "$(t "the runtime folder is required" "runtime klasörü gerekli")" >&2
  exit 1
fi
RUNTIME="$1"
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

mkdir -p "$RUNTIME/bin" || fail uv "$(t "Could not create the folder: $RUNTIME" "Klasör oluşturulamadı: $RUNTIME")"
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
  emit all skip "$(t "The runtime is up to date" "Çalışma ortamı güncel")"
  emit all done "$PY"
  exit 0
fi

# 1) uv
if [ -x "$UV" ]; then
  emit uv skip "$(t "uv is ready" "uv hazır")"
else
  emit uv start "$(t "Downloading the setup tool" "Kurulum aracı indiriliyor")"
  case "$(uname -s)-$(uname -m)" in
    Darwin-arm64)  TRIPLE=aarch64-apple-darwin ;;
    Darwin-x86_64) TRIPLE=x86_64-apple-darwin ;;
    Linux-x86_64)  TRIPLE=x86_64-unknown-linux-gnu ;;
    Linux-aarch64) TRIPLE=aarch64-unknown-linux-gnu ;;
    *) fail uv "$(t "Unsupported system: $(uname -s) $(uname -m)" "Desteklenmeyen sistem: $(uname -s) $(uname -m)")" ;;
  esac
  TMP="$(mktemp -d)"
  trap 'rm -rf "$TMP"' EXIT
  curl -fsSL --retry 3 "https://github.com/astral-sh/uv/releases/latest/download/uv-$TRIPLE.tar.gz" -o "$TMP/uv.tar.gz" \
    || fail uv "$(t "Could not download uv. Check your internet connection." "uv indirilemedi. İnternet bağlantını kontrol et.")"
  tar -xzf "$TMP/uv.tar.gz" -C "$TMP" || fail uv "$(t "Could not open the uv archive" "uv arşivi açılamadı")"
  mv "$TMP/uv-$TRIPLE/uv" "$UV" && chmod +x "$UV" || fail uv "$(t "Could not put uv in place" "uv yerleştirilemedi")"
  emit uv done "$("$UV" --version 2>/dev/null)"
fi

# 2) Python
emit python start "$(t "Downloading Python $PYVER" "Python $PYVER indiriliyor")"
"$UV" python install "$PYVER" >"$RUNTIME/python-install.log" 2>&1 \
  || fail python "$(t "Could not install Python:" "Python kurulamadı:") $(tail -n 3 "$RUNTIME/python-install.log" | tr '\n' ' ')"
emit python done "$(t "Python $PYVER is ready" "Python $PYVER hazır")"

# 3) Virtual environment
emit venv start "$(t "Creating the virtual environment" "Sanal ortam oluşturuluyor")"
"$UV" venv "$VENV" --python "$PYVER" --allow-existing >"$RUNTIME/venv.log" 2>&1 \
  || fail venv "$(t "Could not create the virtual environment:" "Sanal ortam oluşturulamadı:") $(tail -n 3 "$RUNTIME/venv.log" | tr '\n' ' ')"
emit venv done "$(t "The virtual environment is ready" "Sanal ortam hazır")"

# 4) Packages
emit deps start "$(t "Downloading packages (about 300 MB, a few minutes depending on your connection)" "Paketler indiriliyor (yaklaşık 300 MB, bağlantı hızına göre birkaç dakika)")"
"$UV" pip install --python "$PY" -r "$ENGINE/requirements.txt" 2>&1 | while IFS= read -r line; do
  [ -n "$line" ] && emit deps log "$line"
done
[ "${PIPESTATUS[0]}" = "0" ] || fail deps "$(t "Package installation failed" "Paket kurulumu başarısız")"
emit deps done "$(t "Packages installed" "Paketler kuruldu")"

# 5) Verify
emit verify start "$(t "Verifying the installation" "Kurulum doğrulanıyor")"
verify || fail verify "$(t "The packages were installed but the voice engine could not be loaded" "Paketler kuruldu ama ses motoru yüklenemedi")"
printf '%s' "$WANT" > "$STAMP"
"$UV" cache clean >/dev/null 2>&1 || true
emit verify done "$(t "The voice engine works" "Ses motoru çalışıyor")"
emit all done "$PY"
