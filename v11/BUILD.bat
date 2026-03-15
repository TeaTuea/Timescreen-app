@echo off
cd /d "%~dp0"
title ScreenTime Installer

:: Try system dotnet first
dotnet --version >nul 2>&1
if not errorlevel 1 goto BUILD

:: Try user-local dotnet
if exist "%USERPROFILE%\.dotnet\dotnet.exe" (
    set "PATH=%USERPROFILE%\.dotnet;%PATH%"
    set "DOTNET_ROOT=%USERPROFILE%\.dotnet"
    goto BUILD
)

:: Download and install .NET 8 SDK (no admin needed)
echo Downloading .NET 8 SDK, please wait...
powershell -NoProfile -ExecutionPolicy Bypass -Command "[Net.ServicePointManager]::SecurityProtocol='Tls12'; Invoke-WebRequest -Uri 'https://dot.net/v1/dotnet-install.ps1' -OutFile '%TEMP%\dotnet-install.ps1' -UseBasicParsing"

powershell -NoProfile -ExecutionPolicy Bypass -File "%TEMP%\dotnet-install.ps1" -Channel 8.0 -InstallDir "%USERPROFILE%\.dotnet"

set "PATH=%USERPROFILE%\.dotnet;%PATH%"
set "DOTNET_ROOT=%USERPROFILE%\.dotnet"

dotnet --version >nul 2>&1
if errorlevel 1 (
    echo .NET install failed. Install manually from:
    echo https://dotnet.microsoft.com/download/dotnet/8.0
    pause & exit /b 1
)

:BUILD
echo .NET ready. Building ScreenTime...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0INSTALL.ps1"
pause
