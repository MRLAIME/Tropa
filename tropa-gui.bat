@echo off
:: Tropa visual interface launcher. The classic terminal menu stays in service.bat.
setlocal

if not exist "%~dp0utils\tropa-gui.ps1" (
    echo [ERROR] utils\tropa-gui.ps1 not found.
    pause
    exit /b 1
)

if not exist "%~dp0bin\" (
    echo Zapret must be extracted from archive first or bin folder not found for some reason
    pause
    exit /b 1
)

if /i "%~1"=="admin" goto :launch

where powershell >nul 2>&1
if errorlevel 1 (
    echo [ERROR] powershell not found in PATH
    pause
    exit /b 1
)

echo Requesting admin rights...
powershell -NoProfile -Command "Start-Process 'cmd.exe' -ArgumentList '/c \"\"%~f0\" admin\"' -Verb RunAs"
exit /b

:launch
if exist "%~dp0utils\tropa-gui-actions.bat" call "%~dp0utils\tropa-gui-actions.bat" load_user_lists
start "" powershell -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "%~dp0utils\tropa-gui.ps1"
exit /b
