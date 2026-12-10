@echo off
REM Start the JanaConnect pothole detection API on port 8000.
REM Phone over USB: run  adb reverse tcp:8000 tcp:8000  (the app then uses http://127.0.0.1:8000)
REM Phone over Wi-Fi: same network as this PC; allow python through Windows Firewall when asked.
cd /d "%~dp0"
"..\.venv\Scripts\python.exe" -m uvicorn api.server:app --host 0.0.0.0 --port 8000
pause
