<#
.SYNOPSIS
    Builds the RisuAI Android APK (frontend + Rust + Gradle) in one command.

.DESCRIPTION
    This is the portable version of the one-click build used during development.
    It finds the repository root from its own location, so it works in a fresh
    clone, and it needs nothing but the usual toolchain on PATH:

        * Node.js >= 22.13 and pnpm (or corepack)
        * a JDK 17
        * the Android SDK (ANDROID_HOME / ANDROID_SDK_ROOT)
        * the Android NDK r27 (ANDROID_NDK_HOME / NDK_HOME, or $ANDROID_HOME/ndk/r27*)
        * a Rust toolchain with the Android target installed

    Before the first run, generate the (git-ignored) Gradle project:

        pnpm tauri android init
        bash android/init-android.sh

.EXAMPLE
    ./android/build-apk.ps1                 # arm64 release APK
    ./android/build-apk.ps1 -Abi x86_64     # emulator build
    ./android/build-apk.ps1 -SkipFrontend   # the frontend did not change
    ./android/build-apk.ps1 -SkipRust       # only re-package
    ./android/build-apk.ps1 -Devtools       # DIAGNOSTIC build only, never distribute
#>
[CmdletBinding()]
param(
    # Which ABI to build.
    [ValidateSet('arm64', 'x86_64')]
    [string]$Abi = 'arm64',

    # Skip the Vite build (use the existing dist/).
    [switch]$SkipFrontend,

    # Skip the Rust cross-compile (use the existing .so).
    [switch]$SkipRust,

    # Enable the `devtools` Cargo feature: turns on WebView remote debugging.
    # DIAGNOSTIC BUILDS ONLY - see SECURITY.md.
    [switch]$Devtools,

    # Path to the repository root. Defaults to the parent of this script's folder.
    [string]$RepoRoot
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

function Write-Step([string]$Text) { Write-Host "`n==> $Text" -ForegroundColor Cyan }
function Write-Ok([string]$Text)   { Write-Host "    $Text" -ForegroundColor Green }
function Write-Note([string]$Text) { Write-Host "    $Text" -ForegroundColor DarkGray }
function Write-Warn2([string]$Text){ Write-Host "    $Text" -ForegroundColor Yellow }

# --------------------------------------------------------------------------
# 0. Locate the repository
# --------------------------------------------------------------------------
if (-not $RepoRoot) {
    $RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
}
$RepoRoot = (Resolve-Path $RepoRoot).Path
$Gen      = Join-Path $RepoRoot 'src-tauri\gen\android'

Write-Step "Repository: $RepoRoot"

if (-not (Test-Path (Join-Path $RepoRoot 'src-tauri\Cargo.toml'))) {
    throw "error: $RepoRoot does not look like the RisuAI repository (no src-tauri/Cargo.toml)."
}

# --------------------------------------------------------------------------
# 1. Locate the toolchain
# --------------------------------------------------------------------------
function Get-CommandPath([string]$Name) {
    $cmd = Get-Command $Name -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

# Node + pnpm: use whatever is on PATH; fall back to corepack. Only needed
# when the frontend is actually rebuilt.
$nodeCmd = $null
if (-not $SkipFrontend) {
    $nodeCmd = Get-CommandPath 'node'
    if (-not $nodeCmd) {
        throw "error: node was not found on PATH. Install Node.js >= 22.13 (https://nodejs.org)."
    }
    $nodeVersion = (& $nodeCmd --version).TrimStart('v')
    $nodeNumeric = $nodeVersion -replace '[^0-9.].*$', ''
    if ($nodeNumeric -and ([version]$nodeNumeric) -lt ([version]'22.13.0')) {
        Write-Warn2 "warning: node $nodeVersion is older than the required 22.13.0."
    }
}

function Invoke-Pnpm {
    param([Parameter(ValueFromRemainingArguments = $true)][string[]]$Args)
    $pnpmCmd = Get-CommandPath 'pnpm'
    if ($pnpmCmd) {
        & $pnpmCmd @Args
        return
    }
    $corepack = Get-CommandPath 'corepack'
    if ($corepack) {
        & $corepack pnpm @Args
        return
    }
    throw "error: neither pnpm nor corepack was found on PATH. Install pnpm (corepack enable)."
}

# Android SDK
$sdkDir = $env:ANDROID_HOME
if (-not $sdkDir) { $sdkDir = $env:ANDROID_SDK_ROOT }
if (-not $sdkDir) {
    $sdkDir = Join-Path $env:LOCALAPPDATA 'Android\Sdk'
}
if (-not (Test-Path $sdkDir)) {
    throw "error: the Android SDK was not found. Set ANDROID_HOME (or ANDROID_SDK_ROOT)."
}
$sdkDir = (Resolve-Path $sdkDir).Path

# NDK
$ndkDir = $env:ANDROID_NDK_HOME
if (-not $ndkDir) { $ndkDir = $env:NDK_HOME }
if (-not $ndkDir) {
    $ndkRoot = Join-Path $sdkDir 'ndk'
    if (Test-Path $ndkRoot) {
        # Prefer r27 (the version this port was developed against).
        $r27 = Get-ChildItem $ndkRoot -Directory -ErrorAction SilentlyContinue |
               Where-Object { $_.Name -like '27.*' } |
               Sort-Object Name -Descending | Select-Object -First 1
        $any = Get-ChildItem $ndkRoot -Directory -ErrorAction SilentlyContinue |
               Sort-Object Name -Descending | Select-Object -First 1
        $pick = if ($r27) { $r27 } else { $any }
        if ($pick) { $ndkDir = $pick.FullName }
    }
}
if (-not $ndkDir -or -not (Test-Path $ndkDir)) {
    throw "error: the Android NDK was not found. Set ANDROID_NDK_HOME (or NDK_HOME), or install NDK r27 into $sdkDir\ndk."
}
$ndkDir = (Resolve-Path $ndkDir).Path

# JDK
if (-not $env:JAVA_HOME) {
    $javaCmd = Get-CommandPath 'java'
    if ($javaCmd) {
        $env:JAVA_HOME = Split-Path (Split-Path $javaCmd -Parent) -Parent
    }
}
if (-not $env:JAVA_HOME) {
    throw "error: JAVA_HOME is not set and java was not found on PATH. Install a JDK 17."
}

$ndkBin = Join-Path $ndkDir 'toolchains\llvm\prebuilt\windows-x86_64\bin'
if (-not (Test-Path $ndkBin)) {
    $ndkBin = Join-Path $ndkDir 'toolchains\llvm\prebuilt\linux-x86_64\bin'
}
if (-not (Test-Path $ndkBin)) {
    throw "error: the NDK clang wrappers were not found under $ndkDir."
}

Write-Note "sdk       : $sdkDir"
Write-Note "ndk       : $ndkDir"
Write-Note "java home : $($env:JAVA_HOME)"
if ($nodeCmd) { Write-Note "node      : $nodeVersion" }

if (-not (Test-Path $Gen)) {
    throw "error: $Gen does not exist.`nRun 'pnpm tauri android init' and then 'bash android/init-android.sh' first."
}

# --------------------------------------------------------------------------
# 2. Frontend
# --------------------------------------------------------------------------
if (-not $SkipFrontend) {
    Write-Step 'Building the frontend (vite build, no source maps)'
    Push-Location $RepoRoot
    try {
        # `tauribuild` is a plain `vite build`. `build` adds --sourcemap, which
        # would embed ~85 MB of .js.map files into the .so and leak the sources
        # into the APK. Never use `pnpm run build` for an APK.
        Invoke-Pnpm 'run' 'tauribuild'
        if ($LASTEXITCODE -ne 0) { throw 'the frontend build failed' }
    } finally { Pop-Location }
} else {
    Write-Step 'Skipping the frontend'
    Write-Note 'using the existing dist/'
}

# --------------------------------------------------------------------------
# 3. Rust
# --------------------------------------------------------------------------
if ($Abi -eq 'arm64') {
    $triple     = 'aarch64-linux-android'
    $jniDir     = 'arm64-v8a'
    $gradleTask = 'assembleArm64Release'
    $rustTask   = 'rustBuildArm64Release'
} else {
    $triple     = 'x86_64-linux-android'
    $jniDir     = 'x86_64'
    $gradleTask = 'assembleX86_64Release'
    $rustTask   = 'rustBuildX86_64Release'
}

if (-not $SkipRust) {
    Write-Step "Cross-compiling the Rust library ($triple)"
    $api = '24'
    $suffix = if ($env:OS -eq 'Windows_NT') { '.cmd' } else { '' }
    $ccName = $triple.Replace('-', '_')
    Set-Item -Path "env:CC_$ccName"  -Value (Join-Path $ndkBin "$triple$api-clang$suffix")
    Set-Item -Path "env:CXX_$ccName" -Value (Join-Path $ndkBin "$triple$api-clang++$suffix")
    Set-Item -Path "env:AR_$ccName"  -Value (Join-Path $ndkBin 'llvm-ar')
    $up = $triple.ToUpper().Replace('-', '_')
    Set-Item -Path "env:CARGO_TARGET_${up}_LINKER" -Value (Join-Path $ndkBin "$triple$api-clang$suffix")

    # The default build must NOT enable devtools: it turns on WebView remote
    # debugging in release builds, which lets any computer with USB debugging
    # authorised read the app's data. Diagnostic builds only.
    $features = 'tauri/custom-protocol'
    if ($Devtools) {
        $features = "$features,devtools"
        Write-Warn2 'devtools is ENABLED - this is a diagnostic build, do NOT distribute it.'
    }

    Push-Location (Join-Path $RepoRoot 'src-tauri')
    try {
        & cargo build --target $triple --features $features --lib --release
        if ($LASTEXITCODE -ne 0) { throw 'the Rust build failed' }
    } finally { Pop-Location }

    $so = Join-Path $RepoRoot "src-tauri\target\$triple\release\librisuai_lib.so"
    if (-not (Test-Path $so)) { throw "error: $so was not produced." }
    $dest = Join-Path $Gen "app\src\main\jniLibs\$jniDir"
    New-Item -ItemType Directory -Path $dest -Force | Out-Null
    Copy-Item $so (Join-Path $dest 'librisuai_lib.so') -Force
    Write-Ok "staged librisuai_lib.so -> $dest"
    Write-Note ("{0:N1} MB" -f ((Get-Item $so).Length / 1MB))
} else {
    Write-Step 'Skipping the Rust build'
}

# --------------------------------------------------------------------------
# 4. Version sync
# --------------------------------------------------------------------------
# `gen/android/app/tauri.properties` is a one-off snapshot written by
# `tauri android init`. This packaging path bypasses the Tauri CLI, so without
# this step a bumped tauri.conf.json version would not change the APK's
# versionName / versionCode.
$confPath = Join-Path $RepoRoot 'src-tauri\tauri.conf.json'
$confVersion = (Get-Content $confPath -Raw | ConvertFrom-Json).version
$verParts = $confVersion -split '\.'
if ($verParts.Count -lt 3) { throw "error: the version in tauri.conf.json is not x.y.z: $confVersion" }
$verCode = [int64]$verParts[0] * 1000000 + [int64]$verParts[1] * 1000 + [int64]$verParts[2]
if ($verCode -gt 2147483647) { throw "error: the derived versionCode $verCode exceeds the Int32 limit" }

$propsPath = Join-Path $Gen 'app\tauri.properties'
$propsBody = "tauri.android.versionName=$confVersion`ntauri.android.versionCode=$verCode`n"
if (-not (Test-Path $propsPath) -or (Get-Content $propsPath -Raw) -ne $propsBody) {
    Set-Content -Path $propsPath -Value $propsBody -NoNewline -Encoding ascii
    Write-Ok "version synced: $confVersion ($verCode)"
} else {
    Write-Note "version already $confVersion ($verCode)"
}

# --------------------------------------------------------------------------
# 5. Gradle
# --------------------------------------------------------------------------
Write-Step "Gradle ($gradleTask)"
Push-Location $Gen
try {
    $gradlew = if (Test-Path 'gradlew.bat') { '.\gradlew.bat' } else { '.\gradlew' }
    & $gradlew $gradleTask -x $rustTask --console=plain
    if ($LASTEXITCODE -ne 0) { throw 'the Gradle build failed' }
} finally { Pop-Location }

$apk = Get-ChildItem (Join-Path $Gen 'app\build\outputs') -Recurse -Filter '*.apk' -ErrorAction SilentlyContinue |
       Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (-not $apk) { throw 'error: no APK was produced.' }

Write-Ok "APK: $($apk.FullName) ($([math]::Round($apk.Length / 1MB, 2)) MB)"
Write-Note "sha256: $((Get-FileHash $apk.FullName -Algorithm SHA256).Hash)"

if ($Devtools) {
    Write-Warn2 'This APK has WebView remote debugging enabled. Do NOT distribute it.'
}
