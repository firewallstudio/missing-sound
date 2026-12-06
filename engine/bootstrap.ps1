# Ses Stüdyosu çalışma ortamı kurulumu (Windows). bootstrap.sh'in karşılığıdır; uygulama ilk açılışta çalıştırır.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File bootstrap.ps1 <runtime_klasörü> [engine_klasörü]
#
# Sistemde Python aramaz: uv'yi indirir, uv kendi Python'unu kurar, paketleri yükler.
# NVIDIA ekran kartı varsa PyTorch'un CUDA sürümünü kurar (SES_TORCH=cpu ile kapatılır), yoksa işlemci sürümünü.
# Her adımı stdout'a tek satır JSON olarak bildirir (bootstrap.sh ile aynı):
#   {"step":"uv|python|venv|deps|verify","status":"start|done|skip|log|error","message":"..."}
#   {"step":"all","status":"done","message":"<venv içindeki python yolu>"}
# Çıkış kodu: 0 başarı, 1 hata. Tekrar çalıştırmak güvenlidir.
param(
    [Parameter(Mandatory = $true)][string]$Runtime,
    [string]$Engine = $PSScriptRoot
)
$ErrorActionPreference = "Continue"
$ProgressPreference = "SilentlyContinue"
[Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
$PyVer = if ($env:SES_PYTHON) { $env:SES_PYTHON } else { "3.11" }
$TorchVer = "2.6.0"      # chatterbox-tts 0.1.7'nin sabitlediği sürüm
$CudaIndex = "https://download.pytorch.org/whl/cu124"

function Emit([string]$step, [string]$status, [string]$message = "") {
    $clean = ($message -replace '[\x00-\x1f]', ' ')
    $obj = [ordered]@{ step = $step; status = $status; message = $clean }
    [Console]::Out.WriteLine(($obj | ConvertTo-Json -Compress))
}
function Fail([string]$step, [string]$message) { Emit $step "error" $message; exit 1 }
function Tail([string]$path) { if (Test-Path $path) { (Get-Content $path -Tail 3) -join " " } else { "" } }

New-Item -ItemType Directory -Force -Path (Join-Path $Runtime "bin") | Out-Null
if (-not (Test-Path (Join-Path $Runtime "bin"))) { Fail "uv" "Klasör oluşturulamadı: $Runtime" }
$Uv = Join-Path $Runtime "bin\uv.exe"
$Venv = Join-Path $Runtime "venv"
$Py = Join-Path $Venv "Scripts\python.exe"
$Stamp = Join-Path $Runtime "installed.txt"
$env:UV_PYTHON_INSTALL_DIR = Join-Path $Runtime "python"
$env:UV_CACHE_DIR = Join-Path $Runtime "uv-cache"
$env:UV_NO_PROGRESS = "1"
$env:PYTHONUTF8 = "1"

# Ekran kartı: nvidia-smi çalışıyorsa CUDA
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

# Zaten kuruluysa ve gereksinimler aynıysa çık
if ((Test-Path $Stamp) -and ((Get-Content $Stamp -Raw).Trim() -eq $Want) -and (Verify)) {
    Emit "all" "skip" "Çalışma ortamı güncel"
    Emit "all" "done" $Py
    exit 0
}

# 1) uv
if (Test-Path $Uv) {
    Emit "uv" "skip" "uv hazır"
} else {
    Emit "uv" "start" "Kurulum aracı indiriliyor"
    $triple = if ($env:PROCESSOR_ARCHITECTURE -eq "ARM64") { "aarch64-pc-windows-msvc" } else { "x86_64-pc-windows-msvc" }
    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("ses-uv-" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Force -Path $tmp | Out-Null
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        Invoke-WebRequest -UseBasicParsing -Uri "https://github.com/astral-sh/uv/releases/latest/download/uv-$triple.zip" -OutFile (Join-Path $tmp "uv.zip")
        Expand-Archive -Path (Join-Path $tmp "uv.zip") -DestinationPath $tmp -Force
        $found = Get-ChildItem -Path $tmp -Recurse -Filter "uv.exe" | Select-Object -First 1
        if (-not $found) { throw "uv.exe arşivde yok" }
        Copy-Item $found.FullName $Uv -Force
    } catch {
        Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
        Fail "uv" "uv indirilemedi. İnternet bağlantını kontrol et. ($($_.Exception.Message))"
    }
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    Emit "uv" "done" ((& $Uv --version) 2>$null | Out-String).Trim()
}

# 2) Python
Emit "python" "start" "Python $PyVer indiriliyor"
$log = Join-Path $Runtime "python-install.log"
& $Uv python install $PyVer *> $log
if ($LASTEXITCODE -ne 0) { Fail "python" "Python kurulamadı: $(Tail $log)" }
Emit "python" "done" "Python $PyVer hazır"

# 3) Sanal ortam
Emit "venv" "start" "Sanal ortam oluşturuluyor"
$log = Join-Path $Runtime "venv.log"
& $Uv venv $Venv --python $PyVer --allow-existing *> $log
if ($LASTEXITCODE -ne 0) { Fail "venv" "Sanal ortam oluşturulamadı: $(Tail $log)" }
Emit "venv" "done" "Sanal ortam hazır"

# 4) Paketler
function Install([string[]]$uvArgs) {
    # uv ilerlemeyi stderr'e yazar; cmd üzerinden birleştirilir ki PowerShell hata kaydına çevirmesin
    $quoted = ($uvArgs | ForEach-Object { '"' + $_ + '"' }) -join " "
    & cmd /c "`"$Uv`" pip install --python `"$Py`" $quoted 2>&1" | ForEach-Object {
        $line = "$_".Trim()
        if ($line) { Emit "deps" "log" $line }
    }
    return ($LASTEXITCODE -eq 0)
}
if ($Torch -eq "cuda") {
    Emit "deps" "start" "Paketler indiriliyor (NVIDIA ekran kartı için yaklaşık 3 GB, bağlantı hızına göre 10-20 dakika)"
    if (-not (Install @("torch==$TorchVer", "torchaudio==$TorchVer", "--index-url", $CudaIndex))) {
        Fail "deps" "Ekran kartı için PyTorch kurulamadı"
    }
} else {
    Emit "deps" "start" "Paketler indiriliyor (yaklaşık 600 MB, bağlantı hızına göre birkaç dakika)"
}
if (-not (Install @("-r", (Join-Path $Engine "requirements.txt")))) { Fail "deps" "Paket kurulumu başarısız" }
Emit "deps" "done" "Paketler kuruldu"

# 5) Doğrula
Emit "verify" "start" "Kurulum doğrulanıyor"
if (-not (Verify)) { Fail "verify" "Paketler kuruldu ama ses motoru yüklenemedi" }
Set-Content -Path $Stamp -Value $Want -NoNewline -Encoding ascii
& $Uv cache clean *> $null
Emit "verify" "done" "Ses motoru çalışıyor"
Emit "all" "done" $Py
exit 0
