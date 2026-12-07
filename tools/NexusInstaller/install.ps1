$ErrorActionPreference = "Stop"
Add-Type -AssemblyName PresentationFramework
function Show-Message($text, $icon) { [void][System.Windows.MessageBox]::Show($text, "Nexus Setup", "OK", $icon) }

try {
    $installRoot = if ($env:NEXUS_INSTALL_DIR -and $env:NEXUS_INSTALL_DIR.Trim()) { $env:NEXUS_INSTALL_DIR.Trim() } else { Join-Path $env:LOCALAPPDATA 'Programs\Nexus' }
    $zipPath = Join-Path $PSScriptRoot 'payload.zip'
    if (!(Test-Path $zipPath)) { throw "payload.zip not found" }
    if (Get-Process QGroundControl -ErrorAction SilentlyContinue | Where-Object { $_.Path -and $_.Path.StartsWith($installRoot, 'OrdinalIgnoreCase') }) {
        throw "Nexus is running. Close Nexus and run Setup again."
    }
    if (Test-Path $installRoot) {
        try { Remove-Item -Recurse -Force $installRoot } catch { throw "Could not replace the existing install at $installRoot. Close Nexus and try again." }
    }
    New-Item -ItemType Directory -Force -Path $installRoot | Out-Null
    Expand-Archive -Path $zipPath -DestinationPath $installRoot -Force

    # The app lives in bin\ and finds plugins, qml and lib next to it (qt.conf: Prefix = ..)
    $binDir = Join-Path $installRoot 'bin'
    $exePath = Join-Path $binDir 'QGroundControl.exe'
    if (!(Test-Path $exePath)) { throw "Installed executable not found" }
    if (!(Test-Path (Join-Path $installRoot 'plugins\platforms\qwindows.dll'))) { throw "Qt platform plugin missing from the package" }

    $wsh = New-Object -ComObject WScript.Shell
    foreach ($lnk in @((Join-Path ([Environment]::GetFolderPath('Desktop')) 'Nexus.lnk'),
                       (Join-Path (Join-Path ([Environment]::GetFolderPath('Programs')) 'Wingxtra') 'Nexus.lnk'))) {
        New-Item -ItemType Directory -Force -Path (Split-Path $lnk) | Out-Null
        $s = $wsh.CreateShortcut($lnk)
        $s.TargetPath = $exePath
        $s.WorkingDirectory = $binDir
        $s.IconLocation = "$exePath,0"
        $s.Save()
    }
    Write-Host "Nexus installed to $installRoot"
    if (-not $env:NEXUS_SETUP_QUIET) { Show-Message "Nexus is installed. Start it from the Nexus shortcut on the desktop." "Information" }
    exit 0
} catch {
    Write-Host "Nexus setup failed: $($_.Exception.Message)"
    if (-not $env:NEXUS_SETUP_QUIET) { Show-Message "Nexus setup failed:`n`n$($_.Exception.Message)" "Error" }
    exit 1
}
