@echo off
REM DEMO build on the emulator, LAN test setup:
REM   AI server        on THIS PC           -> http://10.0.2.2:7001 (run_ai_server.bat)
REM   Hospital website on the other laptop  -> http://%HOSPITAL_IP%:8000
REM                    started with DEMO_MODE=on DEMO_CONTACT_PHONE=<team number>
REM Home screen gets a red "Simulate crash" button.
REM Usage: run_demo_lan.bat [hospital-ip]   (default 192.168.1.30)
cd /d "%~dp0"
set HOSPITAL_IP=%1
if "%HOSPITAL_IP%"=="" set HOSPITAL_IP=192.168.1.30
set SECRETS=
if exist secrets.json set SECRETS=--dart-define-from-file=secrets.json
"%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe" get-state >nul 2>&1
if errorlevel 1 (
  echo Starting the Pixel_7_Pro emulator...
  start "" "%LOCALAPPDATA%\Android\Sdk\emulator\emulator.exe" -avd Pixel_7_Pro
  "%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe" wait-for-device
)
:boot
"%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe" shell getprop sys.boot_completed 2>nul | find "1" >nul
if errorlevel 1 (
  timeout /t 3 /nobreak >nul
  goto boot
)
echo Emulator ready. SafeDrive DEMO (AI 10.0.2.2:7001, hospital %HOSPITAL_IP%:8000)...
call flutter run -d emulator-5554 %SECRETS% ^
  --dart-define=DEMO_MODE=true ^
  --dart-define=AI_API_URL=http://10.0.2.2:7001 ^
  --dart-define=HOSPITAL_API_URL=http://%HOSPITAL_IP%:8000 ^
  --dart-define=HOSPITAL_INGEST_KEY=dev-ingest-key-change-me > run_log.txt 2>&1
