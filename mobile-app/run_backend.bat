@echo off
REM Hospital website backend only (port 8000), in its own .venv.
cd /d C:\dev\crash-response-platform\hospital-website\backend
if not exist .venv python -m venv .venv
echo Installing backend requirements...
.venv\Scripts\python -m pip install -q -r requirements.txt
echo Starting hospital backend on http://localhost:8000 ...
.venv\Scripts\python -m uvicorn app.main:app --host 0.0.0.0 --port 8000
