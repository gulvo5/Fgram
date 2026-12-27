@echo off
cd /d "%~dp0"
python fgram_patcher.py
if errorlevel 1 (
  echo.
  echo Failed to start Fgram Patcher. Make sure Python 3.11+ is installed.
  pause
)
