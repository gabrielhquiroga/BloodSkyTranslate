# Build tinyasr staticlib (Apache-2.0, main branch, C API v10) and copy it to
# vendor/lib/tinyasr.lib in this repository for static FFI linking.
# Usage: powershell -File .\tools\build_tinyasr.ps1 [-Src C:\dev\tinyasr\lib\tinyasr-main]
param(
    [string]$Src = "C:\dev\tinyasr\lib\tinyasr-main"
)
$ErrorActionPreference = "Stop"

$repo = Split-Path -Parent $PSScriptRoot

if (-not (Test-Path $Src)) {
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Src) | Out-Null
    git clone --depth 1 --filter=blob:none --sparse https://github.com/dkaraush/tinyasr.git $Src
    git -C $Src sparse-checkout set src include
}
Push-Location $Src
cargo build --release --features c-api
Pop-Location

$vendorLib = Join-Path $repo "vendor\lib"
New-Item -ItemType Directory -Force -Path $vendorLib | Out-Null
Copy-Item (Join-Path $Src "target\release\tinyasr.lib") (Join-Path $vendorLib "tinyasr.lib") -Force
Copy-Item (Join-Path $Src "LICENSE") (Join-Path $repo "docs\licenses\tinyasr-LICENSE.txt") -Force -ErrorAction SilentlyContinue
Write-Output ("tinyasr.lib -> " + (Join-Path $vendorLib "tinyasr.lib"))
