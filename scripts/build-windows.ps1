param(
  [string]$AsepriteRef = "latest",
  [string]$SkiaUrlOverride = "",
  [string]$OutDir = (Join-Path (Get-Location) "dist"),
  [string]$WorkDir = (Join-Path (Get-Location) ".work\windows")
)

$ErrorActionPreference = "Stop"

foreach ($cmd in @("cl.exe", "cmake", "ninja", "git")) {
  if (-not (Get-Command $cmd -ErrorAction SilentlyContinue)) {
    throw "Required tool '$cmd' was not found in PATH. Run from a Visual Studio 2022 x64 Native Tools Command Prompt with CMake, Ninja, and Git installed."
  }
}

if ($AsepriteRef -eq "latest") {
  Write-Host "Resolving latest Aseprite release tag..."
  $headers = @{ "Accept" = "application/vnd.github+json" }
  if (-not [string]::IsNullOrWhiteSpace($env:GITHUB_TOKEN)) {
    $headers["Authorization"] = "Bearer $($env:GITHUB_TOKEN)"
  }
  $release = Invoke-RestMethod -Uri "https://api.github.com/repos/aseprite/aseprite/releases/latest" -Headers $headers
  $AsepriteRef = $release.tag_name
  if ([string]::IsNullOrWhiteSpace($AsepriteRef)) {
    throw "Failed to resolve latest Aseprite release tag from GitHub API."
  }
}

Write-Host "Building Aseprite ref: $AsepriteRef"

if (Test-Path $WorkDir) {
  Remove-Item -Path $WorkDir -Recurse -Force
}
New-Item -ItemType Directory -Path $WorkDir -Force | Out-Null
New-Item -ItemType Directory -Path $OutDir -Force | Out-Null

$WorkDir = (Resolve-Path $WorkDir).Path
$OutDir = (Resolve-Path $OutDir).Path

$srcDir = Join-Path $WorkDir "aseprite-src"
$skiaDir = Join-Path $WorkDir "skia"
$buildDir = Join-Path $WorkDir "build"
$stageRoot = Join-Path $WorkDir "stage"
$stageDir = Join-Path $stageRoot "aseprite"

Write-Host "Cloning aseprite ($AsepriteRef)..."
& git clone --depth 1 --branch $AsepriteRef "https://github.com/aseprite/aseprite.git" $srcDir
if ($LASTEXITCODE -ne 0) {
  if (Test-Path $srcDir) {
    Remove-Item -Path $srcDir -Recurse -Force
  }
  & git clone "https://github.com/aseprite/aseprite.git" $srcDir
  if ($LASTEXITCODE -ne 0) { throw "git clone failed with exit code $LASTEXITCODE" }
  & git -C $srcDir checkout $AsepriteRef
  if ($LASTEXITCODE -ne 0) { throw "git checkout '$AsepriteRef' failed with exit code $LASTEXITCODE" }
}

& git -C $srcDir submodule update --init --recursive
if ($LASTEXITCODE -ne 0) { throw "git submodule update failed with exit code $LASTEXITCODE" }

if (-not [string]::IsNullOrWhiteSpace($SkiaUrlOverride)) {
  $skiaUrl = $SkiaUrlOverride
} else {
  $skiaTagPath = Join-Path $srcDir "laf\misc\skia-tag.txt"
  if (-not (Test-Path $skiaTagPath)) {
    throw "Expected Skia tag file not found at '$skiaTagPath'. Pass -SkiaUrlOverride if needed."
  }
  $skiaTag = (Get-Content -Path $skiaTagPath -Raw).Trim()
  $skiaUrl = "https://github.com/aseprite/skia/releases/download/$skiaTag/Skia-Windows-Release-x64.zip"
}

Write-Host "Downloading Skia from: $skiaUrl"
$skiaZip = Join-Path $WorkDir "skia.zip"
Invoke-WebRequest -Uri $skiaUrl -OutFile $skiaZip -UseBasicParsing
New-Item -ItemType Directory -Path $skiaDir -Force | Out-Null
Expand-Archive -Path $skiaZip -DestinationPath $skiaDir -Force

$skiaLibDir = Join-Path $skiaDir "out\Release-x64"
$skiaLib = Join-Path $skiaLibDir "skia.lib"
if (-not (Test-Path $skiaLib)) {
  throw "Expected Skia library not found at '$skiaLib'."
}

Write-Host "Configuring CMake with MSVC + Ninja..."
& cmake -B $buildDir -S $srcDir -G Ninja `
  -DCMAKE_BUILD_TYPE=RelWithDebInfo `
  -DCMAKE_C_COMPILER=cl `
  -DCMAKE_CXX_COMPILER=cl `
  -DLAF_BACKEND=skia `
  -DSKIA_DIR="$skiaDir" `
  -DSKIA_LIBRARY_DIR="$skiaLibDir" `
  -DSKIA_LIBRARY="$skiaLib" `
  -DENABLE_UPDATER=OFF `
  -DENABLE_NEWS=OFF `
  -DENABLE_OPENSSL=OFF `
  -DENABLE_MBEDTLS=OFF `
  -DENABLE_NETTLE=OFF `
  -DENABLE_PCREPOSIX=OFF `
  -DENABLE_PCRE2POSIX=OFF `
  -DENABLE_ACL=OFF `
  -DENABLE_XATTR=OFF `
  -DUSE_TLS=OFF
if ($LASTEXITCODE -ne 0) { throw "CMake configure failed with exit code $LASTEXITCODE" }

Write-Host "Building Aseprite..."
& cmake --build $buildDir --target aseprite --parallel
if ($LASTEXITCODE -ne 0) { throw "CMake build failed with exit code $LASTEXITCODE" }

$builtExe = Join-Path $buildDir "bin\aseprite.exe"
$builtData = Join-Path $buildDir "bin\data"
if (-not (Test-Path $builtExe) -or -not (Test-Path $builtData)) {
  throw "Expected build outputs missing under '$buildDir\bin'."
}

New-Item -ItemType Directory -Path $stageDir -Force | Out-Null
Copy-Item -Path $builtExe -Destination (Join-Path $stageDir "aseprite.exe") -Force
Copy-Item -Path $builtData -Destination (Join-Path $stageDir "data") -Recurse -Force
Copy-Item -Path (Join-Path $srcDir "EULA.txt") -Destination (Join-Path $stageDir "EULA.txt") -Force
Copy-Item -Path (Join-Path $srcDir "docs\LICENSES.md") -Destination (Join-Path $stageDir "LICENSES.md") -Force

$stagedExe = Join-Path $stageDir "aseprite.exe"
$stagedGuiXml = Join-Path $stageDir "data\gui.xml"
if (-not (Test-Path $stagedExe) -or ((Get-Item $stagedExe).Length -le 0)) {
  throw "Staged aseprite.exe is missing or empty."
}
if (-not (Test-Path $stagedGuiXml)) {
  throw "Staged data/gui.xml is missing."
}

Write-Host "Checking DLL dependencies of $stagedExe..."
$dumpbinOut = & dumpbin /dependents $stagedExe
if ($LASTEXITCODE -ne 0) { throw "dumpbin /dependents failed with exit code $LASTEXITCODE" }

$inDeps = $false
$deps = @()
foreach ($line in $dumpbinOut) {
  if ($line -match 'Image has the following dependencies:') {
    $inDeps = $true
    continue
  }
  if ($inDeps) {
    if ($line -match '^\s*Summary\b') { break }
    $trimmed = $line.Trim()
    if ($trimmed -match '^[^\s]+\.dll$') {
      $deps += $trimmed
    }
  }
}
if ($deps.Count -eq 0) {
  throw "dumpbin /dependents returned no DLL dependencies for '$stagedExe'."
}
Write-Host ("Discovered DLL dependencies: " + ($deps -join ", "))
$unexpected = @()
foreach ($dll in $deps) {
  $sysPath = Join-Path "$env:SystemRoot\System32" $dll
  if (-not (Test-Path $sysPath) -and ($dll -notmatch '^(api-ms-win|ext-ms-win)-')) {
    $unexpected += $dll
  }
}
if ($unexpected.Count -gt 0) {
  throw ("Unexpected non-system DLL dependencies found: " + ($unexpected -join ", "))
}

$versionLabel = ($AsepriteRef -replace '^v', '') -replace '[^0-9A-Za-z._-]', '-'
$versionLabel = $versionLabel.Trim('-')
if ([string]::IsNullOrWhiteSpace($versionLabel)) {
  $versionLabel = "custom"
}

$zipName = "aseprite-$versionLabel-windows-x64.zip"
$zipPath = Join-Path $OutDir $zipName
if (Test-Path $zipPath) {
  Remove-Item -Path $zipPath -Force
}

Compress-Archive -Path $stageDir -DestinationPath $zipPath -Force

$hash = (Get-FileHash -Path $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
$sumsPath = Join-Path $OutDir "SHA256SUMS.txt"
Set-Content -Path $sumsPath -Value "$hash  $zipName" -Encoding Ascii

Write-Host "Build complete:"
Write-Host "  $zipPath"
Write-Host "  $sumsPath"
