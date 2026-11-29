@echo off
REM Starts the team's hospital platform (C:\dev\crash-response-platform):
REM   backend :8000, analytics :8001, website http://localhost:5173
REM Each Python service gets its own .venv so installs never collide.
set REPO=C:\dev\crash-response-platform
if not exist "%REPO%\hospital-website" (
  echo crash-response-platform not found at %REPO%
  pause
  exit /b 1
)
start "hospital backend :8000" cmd /k "cd /d %REPO%\hospital-website\backend && (if not exist .venv python -m venv .venv) && .venv\Scripts\python -m pip install -q -r requirements.txt && .venv\Scripts\python -m uvicorn app.main:app --host 0.0.0.0 --port 8000"
start "analytics :8001" cmd /k "cd /d %REPO%\data-analytics\service && (if not exist .venv python -m venv .venv) && .venv\Scripts\python -m pip install -q -r requirements.txt && timeout /t 20 /nobreak >nul && .venv\Scripts\python -m uvicorn main:app --port 8001"
start "website :5173" cmd /k "cd /d %REPO%\hospital-website\web && (if not exist node_modules npm install) && npm run dev"
echo Started. Website: http://localhost:5173
echo   Authority: authority@egypt.gov / authority123
echo   Hospital dispatcher: dispatcher@demo.hospital / dispatcher123
