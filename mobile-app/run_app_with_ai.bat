@echo off
REM Emulator + app, connected to:
REM   AI server        http://10.0.2.2:7001  (run_ai_server.bat)
REM   Hospital website http://10.0.2.2:8000  (run_platform.bat)
REM The emulator reaches this PC at 10.0.2.2. Start the servers FIRST.
cd /d "%~dp0"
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
REM Put the emulator's GPS in Cairo (near the demo hospitals): lon lat
"%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe" emu geo fix 31.2357 30.0444 >nul 2>&1
echo Emulator ready. Running SafeDrive (AI :7001, hospital :8000)...
call flutter run -d emulator-5554 ^
  --dart-define=AI_API_URL=http://10.0.2.2:7001 ^
  --dart-define=HOSPITAL_API_URL=http://10.0.2.2:8000 ^
  --dart-define=HOSPITAL_INGEST_KEY=dev-ingest-key-change-me > run_log.txt 2>&1
