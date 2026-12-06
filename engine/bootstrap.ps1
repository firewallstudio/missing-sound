# Missing Sound runtime setup (Windows). The counterpart of bootstrap.sh; the app runs it on first launch.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File bootstrap.ps1 <runtime_folder> [engine_folder]
#
# Does not look for a system Python: downloads uv, uv installs its own Python, then the packages.
# With an NVIDIA graphics card it installs the CUDA build of PyTorch (SES_TORCH=cpu turns that off), otherwise the CPU build.
# Reports every step on stdout as one line of JSON (same as bootstrap.sh):
#   {"step":"uv|python|venv|deps|verify","status":"start|done|skip|log|error","message":"..."}
#   {"step":"all","status":"done","message":"<path of python inside the venv>"}
# Exit code: 0 success, 1 error. Safe to run again.
# The messages are English, or Turkish with SES_LANG=tr (the same variable the engine reads).
param(
    [Parameter(Mandatory = $true)][string]$Runtime,
    [string]$Engine = $PSScriptRoot
)
$ErrorActionPreference = "Continue"
$ProgressPreference = "SilentlyContinue"
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$PyVer = if ($env:SES_PYTHON) { $env:SES_PYTHON } else { "3.11" }
$TorchVer = "2.6.0"      # the version chatterbox-tts 0.1.7 pins
$CudaIndex = "https://download.pytorch.org/whl/cu124"
$UiLang = if ($env:SES_LANG -eq "tr") { "tr" } else { "en" }

function T([string]$en, [string]$tr) { if ($UiLang -eq "tr") { $tr } else { $en } }

function Emit([string]$step, [string]$status, [string]$message = "") {
    $clean = ($message -replace '[\x00-\x1f]', ' ')
    $obj = [ordered]@{ step = $step; status = $status; message = $clean }
    [Console]::Out.WriteLine(($obj | ConvertTo-Json -Compress))
}
function Fail([string]$step, [string]$message) { Emit $step "error" $message; exit 1 }
function Tail([string]$path) { if (Test-Path $path) { (Get-Content $path -Tail 3) -join " " } else { "" } }

New-Item -ItemType Directory -Force -Path (Join-Path $Runtime "bin") | Out-Null
if (-not (Test-Path (Join-Path $Runtime "bin"))) { Fail "uv" (T "Could not create the folder: $Runtime" "Klasör oluşturulamadı: $Runtime") }
$Uv = Join-Path $Runtime "bin\uv.exe"
$Venv = Join-Path $Runtime "venv"
$Py = Join-Path $Venv "Scripts\python.exe"
$Stamp = Join-Path $Runtime "installed.txt"
$env:UV_PYTHON_INSTALL_DIR = Join-Path $Runtime "python"
$env:UV_CACHE_DIR = Join-Path $Runtime "uv-cache"
$env:UV_NO_PROGRESS = "1"
$env:PYTHONUTF8 = "1"

# Graphics card: CUDA if nvidia-smi runs
$Torch = "cpu"
if ($env:SES_TORCH) { $Torch = $env:SES_TORCH }
elseif (Get-Command nvidia-smi -ErrorAction SilentlyContinue) {
    & nvidia-smi -L *> $null
    if ($LASTEXITCODE -eq 0) { $Torch = "cuda" }
}

$Hash = (Get-FileHash (Join-Path $Engine "requirements.txt") -Algorithm SHA256).Hash.ToLower()
$Want = "$Hash-py$PyVer-$Torch"

function Verify {
    if (-not (Test-Path $Py)) { return $false }
    & $Py -c "import chatterbox, torch, soundfile, librosa, perth; assert perth.PerthImplicitWatermarker" *> $null
    return ($LASTEXITCODE -eq 0)
}

# Exit if already installed and the requirements are the same
if ((Test-Path $Stamp) -and ((Get-Content $Stamp -Raw).Trim() -eq $Want) -and (Verify)) {
    Emit "all" "skip" (T "The runtime is up to date" "Çalışma ortamı güncel")
    Emit "all" "done" $Py
    exit 0
}

# 1) uv
if (Test-Path $Uv) {
    Emit "uv" "skip" (T "uv is ready" "uv hazır")
} else {
    Emit "uv" "start" (T "Downloading the setup tool" "Kurulum aracı indiriliyor")
    $triple = if ($env:PROCESSOR_ARCHITECTURE -eq "ARM64") { "aarch64-pc-windows-msvc" } else { "x86_64-pc-windows-msvc" }
    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("ses-uv-" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Force -Path $tmp | Out-Null
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -UseBasicParsing -Uri "https://github.com/astral-sh/uv/releases/latest/download/uv-$triple.zip" -OutFile (Join-Path $tmp "uv.zip")
        Expand-Archive -Path (Join-Path $tmp "uv.zip") -DestinationPath $tmp -Force
        $found = Get-ChildItem -Path $tmp -Recurse -Filter "uv.exe" | Select-Object -First 1
        if (-not $found) { throw (T "uv.exe is not in the archive" "uv.exe arşivde yok") }
        Copy-Item $found.FullName $Uv -Force
    } catch {
        Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
        Fail "uv" (T "Could not download uv. Check your internet connection. ($($_.Exception.Message))" "uv indirilemedi. İnternet bağlantını kontrol et. ($($_.Exception.Message))")
    }
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    Emit "uv" "done" ((& $Uv --version) 2>$null | Out-String).Trim()
}

# 2) Python
Emit "python" "start" (T "Downloading Python $PyVer" "Python $PyVer indiriliyor")
$log = Join-Path $Runtime "python-install.log"
& $Uv python install $PyVer *> $log
if ($LASTEXITCODE -ne 0) { Fail "python" (T "Could not install Python: $(Tail $log)" "Python kurulamadı: $(Tail $log)") }
Emit "python" "done" (T "Python $PyVer is ready" "Python $PyVer hazır")

# 3) Virtual environment
Emit "venv" "start" (T "Creating the virtual environment" "Sanal ortam oluşturuluyor")
$log = Join-Path $Runtime "venv.log"
& $Uv venv $Venv --python $PyVer --allow-existing *> $log
if ($LASTEXITCODE -ne 0) { Fail "venv" (T "Could not create the virtual environment: $(Tail $log)" "Sanal ortam oluşturulamadı: $(Tail $log)") }
Emit "venv" "done" (T "The virtual environment is ready" "Sanal ortam hazır")

# 4) Packages
function Install([string[]]$uvArgs) {
    # uv writes progress to stderr; merged through cmd so PowerShell does not turn it into error records
    $quoted = ($uvArgs | ForEach-Object { '"' + $_ + '"' }) -join " "
    & cmd /c "`"$Uv`" pip install --python `"$Py`" $quoted 2>&1" | ForEach-Object {
        $line = "$_".Trim()
        if ($line) { Emit "deps" "log" $line }
    }
    return ($LASTEXITCODE -eq 0)
}
if ($Torch -eq "cuda") {
    Emit "deps" "start" (T "Downloading packages (about 3 GB for the NVIDIA graphics card, 10-20 minutes depending on your connection)" "Paketler indiriliyor (NVIDIA ekran kartı için yaklaşık 3 GB, bağlantı hızına göre 10-20 dakika)")
    if (-not (Install @("torch==$TorchVer", "torchaudio==$TorchVer", "--index-url", $CudaIndex))) {
        Fail "deps" (T "Could not install PyTorch for the graphics card" "Ekran kartı için PyTorch kurulamadı")
    }
} else {
    Emit "deps" "start" (T "Downloading packages (about 600 MB, a few minutes depending on your connection)" "Paketler indiriliyor (yaklaşık 600 MB, bağlantı hızına göre birkaç dakika)")
}
if (-not (Install @("-r", (Join-Path $Engine "requirements.txt")))) { Fail "deps" (T "Package installation failed" "Paket kurulumu başarısız") }
Emit "deps" "done" (T "Packages installed" "Paketler kuruldu")

# 5) Verify
Emit "verify" "start" (T "Verifying the installation" "Kurulum doğrulanıyor")
if (-not (Verify)) { Fail "verify" (T "The packages were installed but the voice engine could not be loaded" "Paketler kuruldu ama ses motoru yüklenemedi") }
Set-Content -Path $Stamp -Value $Want -NoNewline -Encoding ascii
& $Uv cache clean *> $null
Emit "verify" "done" (T "The voice engine works" "Ses motoru çalışıyor")
Emit "all" "done" $Py
exit 0
