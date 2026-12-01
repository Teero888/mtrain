# SPDX-License-Identifier: AGPL-3.0-only
# Copyright (C) 2026 Teero888
# Builds build/mtrain.exe for Windows in a Visual Studio developer shell (vcvarsall/VsDevCmd for the target, or
# ilammy/msvc-dev-cmd in CI), after scripts/windows/get-deps.sh <arch>:
#   scripts/windows/build.ps1 x64|arm64 [more c3c options]
# Compiles the icon resource and links it in. Cross builds (e.g. ARM64 on x64, D359) also name MSVC's cross cl.exe:
# c3c otherwise looks for one hosted on the target architecture.
param(
	[Parameter(Mandatory)][ValidateSet('x64', 'arm64')][string]$Arch,
	[Parameter(ValueFromRemainingArguments)][string[]]$Rest = @()
)
$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..\..')

if (-not $env:VCToolsInstallDir) { throw 'no MSVC environment: run this in a Visual Studio developer shell' }
$target = if ($Arch -eq 'x64') { 'mtrain-windows' } else { 'mtrain-windows-arm64' }

New-Item -ItemType Directory -Force build\windows | Out-Null
rc.exe /nologo /fo build\windows\mtrain.res packaging\windows\mtrain.rc
if ($LASTEXITCODE) { throw "rc.exe failed ($LASTEXITCODE)" }

$opts = @('-z', 'build\windows\mtrain.res')
$hostArch = $env:VSCMD_ARG_HOST_ARCH
if ($hostArch -and $hostArch -ne $Arch) {
	$opts += '--cc', (Join-Path $env:VCToolsInstallDir "bin\Host$hostArch\$Arch\cl.exe")
}
c3c @opts @Rest build $target
if ($LASTEXITCODE) { throw "c3c failed ($LASTEXITCODE)" }
