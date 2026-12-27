# Provisions a Windows Vagrant VM with Visual Studio 2022 or 2026, the
# matching Windows 11 SDK, CMake, Conan, Ninja and WiX, then writes the
# toolchain archives to C:\Packages for the shared folder.
#
# Usage: powershell -ExecutionPolicy Bypass -File install_tools.ps1 -Version 2022
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet("2022", "2026")]
    [string]$Version
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
$startedAt = Get-Date

$packageRoot = "C:\Packages"
$workRoot = Join-Path $env:TEMP "msvc-toolchain-setup"
if (Test-Path $workRoot) {
    Remove-Item -LiteralPath $workRoot -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $packageRoot, $workRoot | Out-Null

$tools = @{
    CMake = "4.3.1"
    Conan = "2.27.1"
    Wix = "3141"
    Ninja = "1.13.2"
}

switch ($Version) {
    "2022" {
        $vsInstallerUrl = "https://c2rsetup.officeapps.live.com/c2r/downloadVS.aspx?sku=community&channel=Release&version=VS2022&source=VSLandingPage&cid=2030"
        $vsInstallPath = "C:\Program Files\Microsoft Visual Studio\2022\Community"
        $sdkMinor = "26100"
        $vcArchiveName = "VC2022.zip"
    }
    "2026" {
        $vsInstallerUrl = "https://aka.ms/vs/stable/vs_Community.exe"
        $vsInstallPath = "C:\Tools\VS2026"
        $sdkMinor = "28000"
        $vcArchiveName = "VC2026.zip"
    }
}

function Get-RemoteFile {
    param(
        [Parameter(Mandatory = $true)][string]$Uri,
        [Parameter(Mandatory = $true)][string]$OutFile
    )
    Write-Host "Downloading $Uri"
    & curl.exe --fail --location --retry 5 --retry-all-errors --connect-timeout 30 --output $OutFile $Uri
    if ($LASTEXITCODE -ne 0) {
        throw "Download failed (curl exit code $LASTEXITCODE): $Uri"
    }
}

function Invoke-Installer {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [Parameter(Mandatory = $true)][string]$Arguments
    )
    $process = Start-Process -FilePath $FilePath -ArgumentList $Arguments -Wait -PassThru
    if ($process.ExitCode -notin @(0, 3010)) {
        throw "Installer failed with exit code $($process.ExitCode): $FilePath"
    }
}

function Add-MachinePath {
    param([Parameter(Mandatory = $true)][string]$Directory)
    $current = [Environment]::GetEnvironmentVariable("Path", [EnvironmentVariableTarget]::Machine)
    if ($current -notlike "*$Directory*") {
        [Environment]::SetEnvironmentVariable("Path", "$current;$Directory", [EnvironmentVariableTarget]::Machine)
    }
}

function Compress-Folder {
    param(
        [Parameter(Mandatory = $true)][string[]]$Source,
        [Parameter(Mandatory = $true)][string]$Destination
    )
    Write-Host "Creating $Destination"
    Compress-Archive -Path $Source -DestinationPath $Destination -Force
}

# Visual Studio + Windows SDK
$vsInstaller = Join-Path $workRoot "vs_community.exe"
Get-RemoteFile -Uri $vsInstallerUrl -OutFile $vsInstaller

$vsComponents = @(
    "Microsoft.VisualStudio.Component.VC.CoreBuildTools",
    "Microsoft.VisualStudio.Component.VC.Tools.x86.x64",
    "Microsoft.VisualStudio.Component.VC.Redist.14.Latest",
    "Microsoft.VisualStudio.Component.VC.ATL",
    "Microsoft.VisualStudio.Component.VC.ATLMFC",
    "Microsoft.VisualStudio.Component.Windows11SDK.$sdkMinor"
)
$vsInstallArgs = "--quiet --wait --norestart"
if ($vsInstallPath) {
    $vsInstallArgs += " --installPath `"$vsInstallPath`""
}
foreach ($component in $vsComponents) {
    $vsInstallArgs += " --add $component"
}
Write-Host "Installing Visual Studio $Version Community"
Invoke-Installer -FilePath $vsInstaller -Arguments $vsInstallArgs

if (-not $vsInstallPath -or -not (Test-Path $vsInstallPath)) {
    $vsWhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
    if (-not (Test-Path $vsWhere)) {
        throw "vswhere.exe not found at $vsWhere"
    }
    $vsInstallPath = & $vsWhere -latest -products * -requires "Microsoft.VisualStudio.Component.VC.Tools.x86.x64" -property installationPath
    if (-not $vsInstallPath) {
        throw "Could not locate a Visual Studio installation with the C++ toolchain"
    }
    $vsInstallPath = $vsInstallPath.Trim()
}
Write-Host "Visual Studio installed at: $vsInstallPath"

$vsStage = Join-Path $workRoot "vs"
New-Item -ItemType Directory -Force -Path $vsStage | Out-Null
foreach ($relativePath in @("VC", "Common7\Tools", "MSBuild", "SharedAssemblies")) {
    $candidate = Join-Path $vsInstallPath $relativePath
    if (Test-Path -LiteralPath $candidate) {
        $destination = Join-Path $vsStage $relativePath
        $destinationParent = Split-Path -Parent $destination
        if (-not (Test-Path -LiteralPath $destinationParent)) {
            New-Item -ItemType Directory -Force -Path $destinationParent | Out-Null
        }
        Copy-Item -LiteralPath $candidate -Destination $destination -Recurse -Force
    }
}
if (-not (Test-Path -LiteralPath (Join-Path $vsStage "VC"))) {
    throw "No Visual Studio VC toolchain found under $vsInstallPath"
}
Compress-Folder -Source @((Join-Path $vsStage "*")) -Destination (Join-Path $packageRoot $vcArchiveName)

$sdkPath = "C:\Program Files (x86)\Windows Kits\10"
if (-not (Test-Path $sdkPath)) {
    throw "Windows SDK not found at $sdkPath"
}
Compress-Folder -Source @($sdkPath) -Destination (Join-Path $packageRoot "SDK.zip")

# CMake
$cmakeMsi = Join-Path $workRoot "cmake.msi"
$cmakeUrl = "https://github.com/Kitware/CMake/releases/download/v$($tools.CMake)/cmake-$($tools.CMake)-windows-x86_64.msi"
Get-RemoteFile -Uri $cmakeUrl -OutFile $cmakeMsi
Write-Host "Installing CMake $($tools.CMake)"
Invoke-Installer -FilePath "msiexec.exe" -Arguments "/i `"$cmakeMsi`" /qn /norestart"
Compress-Folder -Source @("C:\Program Files\CMake") -Destination (Join-Path $packageRoot "CMake.zip")

# Conan
$conanInstaller = Join-Path $workRoot "conan-installer.exe"
$conanUrl = "https://github.com/conan-io/conan/releases/download/$($tools.Conan)/conan-$($tools.Conan)-windows-x86_64-installer.exe"
Get-RemoteFile -Uri $conanUrl -OutFile $conanInstaller
$conanInstallPath = "C:\Program Files\Conan"
Write-Host "Installing Conan $($tools.Conan)"
Invoke-Installer -FilePath $conanInstaller -Arguments "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- /DIR=`"$conanInstallPath`""
Compress-Folder -Source @($conanInstallPath) -Destination (Join-Path $packageRoot "Conan.zip")

# WiX
$wixZip = Join-Path $workRoot "wix.zip"
$wixUrl = "https://github.com/wixtoolset/wix3/releases/download/wix$($tools.Wix)rtm/wix314-binaries.zip"
Get-RemoteFile -Uri $wixUrl -OutFile $wixZip
$wixInstallPath = "C:\Program Files\WIX"
Expand-Archive -LiteralPath $wixZip -DestinationPath $wixInstallPath -Force
Add-MachinePath -Directory $wixInstallPath
Copy-Item -LiteralPath $wixZip -Destination (Join-Path $packageRoot "WIX.zip") -Force

# Ninja
$ninjaZip = Join-Path $workRoot "ninja.zip"
$ninjaUrl = "https://github.com/ninja-build/ninja/releases/download/v$($tools.Ninja)/ninja-win.zip"
Get-RemoteFile -Uri $ninjaUrl -OutFile $ninjaZip
$ninjaInstallPath = "C:\Program Files\Ninja"
Expand-Archive -LiteralPath $ninjaZip -DestinationPath $ninjaInstallPath -Force
Add-MachinePath -Directory $ninjaInstallPath
Copy-Item -LiteralPath $ninjaZip -Destination (Join-Path $packageRoot "Ninja.zip") -Force

Remove-Item -LiteralPath $workRoot -Recurse -Force
$elapsed = [Math]::Round(((Get-Date) - $startedAt).TotalMinutes, 1)
Write-Host "Provisioning complete in $elapsed minute(s)."
