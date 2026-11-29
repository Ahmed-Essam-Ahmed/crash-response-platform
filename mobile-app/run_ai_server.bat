@echo off
REM Starts the AI model server (POST /predict) on this PC, port 7001.
REM Uses Omar's model tools\ai_server\random_forest_v1_final.joblib
REM (copied from your Downloads folder the first time if needed).
REM Without the model file the server runs in DEMO mode (rule baseline).
cd /d "%~dp0tools\ai_server"
if not exist random_forest_v1_final.joblib (
  if exist "%USERPROFILE%\Downloads\random_forest_v1_final.joblib" (
    echo Copying Omar's model from Downloads...
    copy /y "%USERPROFILE%\Downloads\random_forest_v1_final.joblib" . >nul
  )
)
if not exist .venv (
  echo Creating Python environment...
  python -m venv .venv
)
call .venv\Scripts\activate.bat
echo Installing requirements (first time takes a minute)...
python -m pip install -q -r requirements.txt
if exist random_forest_v1_final.joblib (
  echo Starting AI server with Omar's model on http://localhost:7001 ...
  python server.py --model random_forest_v1_final.joblib > "%~dp0ai_server_log.txt" 2>&1
) else (
  echo MODEL FILE NOT FOUND - running DEMO mode
  python server.py --demo > "%~dp0ai_server_log.txt" 2>&1
)
