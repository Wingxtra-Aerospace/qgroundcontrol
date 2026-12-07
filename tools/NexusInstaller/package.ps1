<#
  Builds Nexus-Setup.exe (a self-extracting IExpress package) from a Release build.

  powershell -ExecutionPolicy Bypass -File tools\NexusInstaller\package.ps1 [-BuildDir <build dir>] [-Output <Nexus-Setup.exe>]

  BuildDir is the CMake build folder whose "staging" folder holds the installed app (default:
  build\Desktop_Qt_6_8_3_MSVC2022_64bit-Release). Output defaults to <BuildDir>\Nexus-Setup.exe.
#>
param(
    [string]$BuildDir = (Join-Path $PSScriptRoot "..\..\build\Desktop_Qt_6_8_3_MSVC2022_64bit-Release"),
    [string]$Output
)
$ErrorActionPreference = "Stop"

$BuildDir = (Resolve-Path $BuildDir).Path
if (-not $Output) { $Output = Join-Path $BuildDir "Nexus-Setup.exe" }
$Output = [System.IO.Path]::GetFullPath($Output)
$staging = Join-Path $BuildDir "staging"
$work = Join-Path $BuildDir "_nexus_installer_work"
$payload = Join-Path $work "payload"

if (!(Test-Path (Join-Path $staging "bin\QGroundControl.exe"))) {
    throw "No app in $staging\bin. Build the Release configuration (with its install/staging step) first."
}

# Fresh work folder: payload, the install scripts from this folder, and the IExpress definition
if (Test-Path $work) { Remove-Item -Recurse -Force $work }
New-Item -ItemType Directory -Path $payload | Out-Null

# The app runs from bin\ with qt.conf "Prefix = ..": plugins, qml, lib (GStreamer), libexec,
# resources and translations must sit next to bin\, exactly as in staging. Build-only files stay out.
foreach ($d in "bin", "lib", "libexec", "plugins", "qml", "resources", "translations") {
    $src = Join-Path $staging $d
    if (Test-Path $src) { Copy-Item -Recurse $src (Join-Path $payload $d) }
}
Remove-Item -Recurse -Force (Join-Path $payload "lib\cmake"), (Join-Path $payload "lib\pkgconfig") -ErrorAction SilentlyContinue
Get-ChildItem (Join-Path $payload "lib") -File -Include *.lib, *.pc, *.cmake -Recurse -ErrorAction SilentlyContinue | Remove-Item -Force

foreach ($f in "bin\QGroundControl.exe", "bin\qt.conf", "plugins\platforms\qwindows.dll") {
    if (!(Test-Path (Join-Path $payload $f))) { throw "Payload is missing $f; Nexus would not start." }
}

Compress-Archive -Path (Join-Path $payload "*") -DestinationPath (Join-Path $work "payload.zip") -CompressionLevel Optimal
Copy-Item (Join-Path $PSScriptRoot "install.ps1"), (Join-Path $PSScriptRoot "install.cmd") $work

$sed = @"
[Version]
Class=IEXPRESS
SEDVersion=3
[Options]
PackagePurpose=InstallApp
ShowInstallProgramWindow=0
HideExtractAnimation=1
UseLongFileName=1
InsideCompressed=1
CAB_FixedSize=0
CAB_ResvCodeSigning=0
RebootMode=N
InstallPrompt=
DisplayLicense=
FinishMessage=
TargetName=$Output
FriendlyName=Nexus Setup
AppLaunched=install.cmd
PostInstallCmd=<None>
AdminQuietInstCmd=install.cmd
UserQuietInstCmd=install.cmd
SourceFiles=SourceFiles
[Strings]
FILE0=payload.zip
FILE1=install.ps1
FILE2=install.cmd
[SourceFiles]
SourceFiles0=$work
[SourceFiles0]
%FILE0%=
%FILE1%=
%FILE2%=
"@
$sedPath = Join-Path $work "nexus_installer.sed"
Set-Content -Path $sedPath -Value $sed -Encoding ASCII

New-Item -ItemType Directory -Force -Path (Split-Path $Output) | Out-Null
Remove-Item -Force $Output -ErrorAction SilentlyContinue
& "$env:WINDIR\System32\iexpress.exe" /N /Q $sedPath | Out-Null

# IExpress returns before makecab is done: wait until the file stops growing
$deadline = (Get-Date).AddMinutes(20)
while ((Get-Date) -lt $deadline) {
    if (Test-Path $Output) {
        $size = (Get-Item $Output).Length
        Start-Sleep 5
        if ((Get-Item $Output).Length -eq $size -and -not (Get-Process iexpress, makecab -ErrorAction SilentlyContinue)) { break }
    } else {
        Start-Sleep 5
    }
}
if (!(Test-Path $Output)) { throw "IExpress did not produce $Output" }
Get-Item $Output | Select-Object FullName, Length, LastWriteTime
