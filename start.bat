@echo off
setlocal EnableExtensions
cd /d "%~dp0"
set "PYTHONUTF8=1"

if not exist "pyproject.toml" (
    echo [Touitsu] pyproject.toml not found. Run this script from the project root.
    pause
    exit /b 1
)

if exist ".venv\Scripts\python.exe" goto have_venv

echo [Touitsu] Creating virtual environment...
set "VENV_OK="

where py >nul 2>nul
if not errorlevel 1 (
    py -3.11 -m venv .venv 2>nul
    if exist ".venv\Scripts\python.exe" set "VENV_OK=1"
)

if not defined VENV_OK (
    where py >nul 2>nul
    if not errorlevel 1 (
        py -3 -m venv .venv 2>nul
        if exist ".venv\Scripts\python.exe" set "VENV_OK=1"
    )
)

if not defined VENV_OK (
    where python >nul 2>nul
    if not errorlevel 1 (
        python -m venv .venv 2>nul
        if exist ".venv\Scripts\python.exe" set "VENV_OK=1"
    )
)

if not defined VENV_OK (
    echo [Touitsu] No usable Python 3.11+ found, or venv creation failed.
    echo            Please install Python 3.11+ and run this script again.
    pause
    exit /b 1
)

:have_venv
if not exist ".venv\.installed" (
    echo [Touitsu] Installing base dependencies ^(fugashi/UniDic are optional^)...
    ".venv\Scripts\python.exe" -m pip install --upgrade pip
    ".venv\Scripts\python.exe" -m pip install -e .
    if errorlevel 1 (
        echo [Touitsu] Dependency installation failed. Check network/Python and retry.
        pause
        exit /b 1
    )
    > ".venv\.installed" echo installed
    echo [Touitsu] Optional: install fugashi and select UniDic in settings for readings/pitch.
)

echo [Touitsu] Starting service...
".venv\Scripts\python.exe" -m touitsu serve --open
if errorlevel 1 pause
endlocal