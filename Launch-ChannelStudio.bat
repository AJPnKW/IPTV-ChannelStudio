@echo off
setlocal
cd /d "%~dp0"
if not exist ".venv\Scripts\pythonw.exe" (
  echo [!] Please create and activate the venv, then install requirements.
  echo     Example:
  echo     python -m venv .venv
  echo     .\.venv\Scripts\Activate.ps1
  echo     pip install -r requirements.txt
  pause
  exit /b 1
)
".venv\Scripts\pythonw.exe" ".\src\ChannelStudio.pyw"
endlocal
