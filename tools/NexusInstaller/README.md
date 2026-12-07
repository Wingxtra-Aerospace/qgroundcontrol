# Nexus Windows installer

Builds `Nexus-Setup.exe`, a self-extracting package (Windows IExpress, no extra tools needed) that
installs Nexus for the current user, without admin rights.

```
powershell -ExecutionPolicy Bypass -File tools\NexusInstaller\package.ps1 -Output C:\path\to\Nexus-Setup.exe
```

`-BuildDir` defaults to `build\Desktop_Qt_6_8_3_MSVC2022_64bit-Release`; build the Release
configuration first so its `staging` folder is up to date. `-Output` defaults to
`<BuildDir>\Nexus-Setup.exe`.

## What it packs

The app runs from `staging\bin` and its `qt.conf` has `Prefix = ..`, so Qt looks for its plugins,
QML modules, GStreamer (`lib`), `libexec`, `resources` and `translations` next to `bin`. The package
keeps that layout and leaves out build-only files (`include`, `share`, `.lib`, CMake and pkg-config
files). It refuses to build if `bin\QGroundControl.exe`, `bin\qt.conf` or the Qt platform plugin
`plugins\platforms\qwindows.dll` is missing: without them Nexus fails with "no Qt platform plugin
could be initialized".

## What Setup does (`install.ps1`)

- Installs to `%LOCALAPPDATA%\Programs\Nexus` (override with the `NEXUS_INSTALL_DIR` environment
  variable), replacing the previous install. Stops with a message if Nexus is running from there.
- Creates Desktop and Start menu (Wingxtra) shortcuts to `bin\QGroundControl.exe`.
- Shows "Nexus is installed" or the error at the end. Set `NEXUS_SETUP_QUIET=1` to skip the
  message box (scripted installs).

The package is not code-signed, so Windows SmartScreen may ask for confirmation ("More info" →
"Run anyway").
