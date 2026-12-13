# Builds a Qt kit on Windows with the fixes in patches\<version>: clones Qt
# from code.qt.io, applies the patches and installs the kit.
#   scripts\build-qt.ps1
#   scripts\build-qt.ps1 -Prefix D:\Qt\fixed -WorkDir D:\qt-work -Shared
# Defaults: Qt 6.10.3, static, debug and release, installed into
# C:\Qt\6.10.3-fixes. The Qt sources and build trees go in WorkDir (tens of
# GB). A module whose patches have not changed since it was installed is not
# rebuilt. A kit this script built with another configuration is removed and
# built again. Run from any prompt: it finds Visual Studio's C++ tools itself.
param(
    [string]$Version = "6.10.3",
    [string]$Prefix = "",
    [string]$WorkDir = (Join-Path $env:LOCALAPPDATA "QtFixes"),
    # In build order. qtbase comes first; every other module is configured
    # against the kit it installs.
    [string[]]$Modules = @("qtbase", "qtshadertools", "qtdeclarative", "qtsvg", "qtimageformats", "qttools"),
    # Shared libraries instead of a static kit.
    [switch]$Shared
)

$ErrorActionPreference = "Stop"

if (-not $Prefix) { $Prefix = "C:\Qt\$Version-fixes" }
$config = if ($Shared) { "shared debug-and-release" } else { "static debug-and-release" }
$patchDir = Join-Path (Split-Path -Parent $PSScriptRoot) "patches\$Version"
if (-not (Test-Path $patchDir)) { throw "There are no patches for Qt $Version (no $patchDir)." }
$tag = "v$Version"
# Written into the kit: "patches <fingerprint>", "config <config>", then the
# patch names, so a build can tell a current kit from a stale or unpatched one.
$markerName = "qt-fixes.txt"

# One SHA-256 over every patch's module, name and contents, so any added,
# removed or edited patch changes it.
function Get-PatchFingerprint {
    $lines = Get-ChildItem -Path $patchDir -Recurse -File -Filter *.patch |
        Sort-Object { $_.Directory.Name }, Name |
        ForEach-Object { "$($_.Directory.Name)/$($_.Name) $((Get-FileHash -Algorithm SHA256 $_.FullName).Hash)" }
    $bytes = [Text.Encoding]::UTF8.GetBytes(($lines -join "`n"))
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        return ([BitConverter]::ToString($sha.ComputeHash($bytes)) -replace "-", "").ToLowerInvariant()
    } finally {
        $sha.Dispose()
    }
}

# The compiler's environment, unless this is already a developer prompt.
function Enter-MsvcEnvironment {
    if ($env:VSCMD_VER) { return }
    $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
    if (-not (Test-Path $vswhere)) { throw "Visual Studio was not found (no vswhere.exe)." }
    $install = & $vswhere -latest -products * `
        -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if (-not $install) { throw "No Visual Studio with the C++ tools was found." }
    $vcvars = Join-Path $install "VC\Auxiliary\Build\vcvars64.bat"
    cmd /c "`"$vcvars`" >nul 2>&1 && set" | ForEach-Object {
        if ($_ -match "^([^=]+)=(.*)$") { Set-Item -Path "env:$($Matches[1])" -Value $Matches[2] }
    }
}

function Invoke-Logged([string]$log, [scriptblock]$block) {
    & $block *>> $log
    if ($LASTEXITCODE -ne 0) { throw "Failed (exit $LASTEXITCODE); see $log" }
}

$fingerprint = Get-PatchFingerprint
Enter-MsvcEnvironment

$running = Get-Process -ErrorAction SilentlyContinue |
    Where-Object { $_.Path -and $_.Path.StartsWith($Prefix, [StringComparison]::OrdinalIgnoreCase) }
if ($running) {
    throw "Programs are running from $Prefix ($($running.Name -join ', ')); its libraries cannot be replaced. Close them first."
}

# A kit of another configuration is replaced whole: installing over it would
# leave its libraries behind. Only a kit with this script's marker is ever
# removed.
if ((Test-Path $Prefix) -and (Get-ChildItem -Force $Prefix | Select-Object -First 1)) {
    $marker = Join-Path $Prefix $markerName
    if (-not (Test-Path $marker)) {
        throw "$Prefix is not a kit this script built (no $markerName). Remove it or choose another -Prefix."
    }
    if (@(Get-Content $marker -TotalCount 2)[1] -ne "config $config") {
        Write-Host "Removing the kit in $Prefix, which was built with another configuration"
        Remove-Item -Recurse -Force $Prefix
        foreach ($dir in "build", "done") {
            Remove-Item -Recurse -Force -ErrorAction SilentlyContinue (Join-Path $WorkDir $dir)
        }
    }
}

foreach ($dir in "src", "build", "logs", "done") {
    New-Item -ItemType Directory -Force (Join-Path $WorkDir $dir) | Out-Null
}

foreach ($m in $Modules) {
    $src = Join-Path $WorkDir "src\$m"
    $bld = Join-Path $WorkDir "build\$m"
    $log = Join-Path $WorkDir "logs\$m.log"
    $stamp = Join-Path $WorkDir "done\$m"
    $patches = @(Get-ChildItem -Path (Join-Path $patchDir $m) -Filter *.patch -File -ErrorAction SilentlyContinue |
        Sort-Object Name)
    # A module is current when it was installed into this prefix from these patches.
    $want = "$Prefix $fingerprint $config"
    if ((Test-Path $stamp) -and (Get-Content $stamp -Raw).Trim() -eq $want) {
        Write-Host "$m is up to date"
        continue
    }
    Remove-Item -Force -ErrorAction SilentlyContinue $log
    $start = Get-Date

    if (-not (Test-Path $src)) {
        Write-Host "$m : cloning $tag"
        # LF line endings, as in Qt's repository and in the patches.
        Invoke-Logged $log { git -c core.autocrlf=false clone --quiet --depth 1 --branch $tag `
            "https://code.qt.io/qt/$m.git" $src }
    } elseif ((git -C $src describe --tags 2>$null) -ne $tag) {
        throw "$src holds another Qt version; remove it or choose another -WorkDir."
    }
    # From the pristine tag every time, so an edited patch never lands on top
    # of its older version.
    Invoke-Logged $log { git -C $src reset --quiet --hard }
    Invoke-Logged $log { git -C $src clean --quiet -fd }
    foreach ($p in $patches) {
        Write-Host "$m : applying $($p.Name)"
        Invoke-Logged $log { git -C $src apply --whitespace=nowarn $p.FullName }
    }

    New-Item -ItemType Directory -Force $bld | Out-Null
    Push-Location $bld
    try {
        if (-not (Test-Path "CMakeCache.txt")) {
            Write-Host "$m : configuring"
            if ($m -eq "qtbase") {
                $linkage = if ($Shared) { "-shared" } else { "-static" }
                Invoke-Logged $log { & "$src\configure.bat" -prefix $Prefix $linkage -debug-and-release `
                    -opensource -confirm-license -nomake examples -nomake tests }
            } elseif ($m -eq "qttools") {
                # Only the translation tools (lupdate, lrelease); the rest of
                # qttools takes long to build and needs Clang.
                Invoke-Logged $log { & "$Prefix\bin\qt-configure-module.bat" $src -- `
                    -DFEATURE_assistant=OFF -DFEATURE_designer=OFF -DFEATURE_distancefieldgenerator=OFF `
                    -DFEATURE_pixeltool=OFF -DFEATURE_qdoc=OFF -DFEATURE_clang=OFF -DFEATURE_qtdiag=OFF `
                    -DFEATURE_qtplugininfo=OFF -DFEATURE_qdbus=OFF }
            } else {
                Invoke-Logged $log { & "$Prefix\bin\qt-configure-module.bat" $src }
            }
        }
        Write-Host "$m : building"
        Invoke-Logged $log { cmake --build . --parallel }
        Write-Host "$m : installing"
        Invoke-Logged $log { cmake --install . }
    } finally {
        Pop-Location
    }
    Set-Content -Path $stamp -Value $want -NoNewline
    Write-Host ("$m : done in {0:N0} min" -f ((Get-Date) - $start).TotalMinutes)
}

$lines = @("patches $fingerprint", "config $config") + (Get-ChildItem -Path $patchDir -Recurse -File -Filter *.patch |
    Sort-Object { $_.Directory.Name }, Name | ForEach-Object { "$($_.Directory.Name)/$($_.Name)" })
Set-Content -Path (Join-Path $Prefix $markerName) -Value $lines
Write-Host "Qt $Version ($config) with the fixes is installed in $Prefix"
