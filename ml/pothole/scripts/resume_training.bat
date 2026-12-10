`@echo off
REM Resume pothole model training from the last completed epoch.
REM Double-click this file after a restart or power cut. Keep the charger connected.
cd /d "%~dp0.."
echo === RESUME (manual) %date% %time% === >> C:\ml-data\train.log
"..\.venv\Scripts\python.exe" -u scripts\train.py --data C:/ml-data/pothole_yolo/data.yaml --resume
echo.
echo Training process ended. You can close this window.
pause
