@echo off
cd /d "%~dp0"
echo Starting the Pixel_7_Pro emulator...
start "" "%LOCALAPPDATA%\Android\Sdk\emulator\emulator.exe" -avd Pixel_7_Pro
echo Waiting for the emulator to boot...
"%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe" wait-for-device
:boot
"%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe" shell getprop sys.boot_completed 2>nul | find "1" >nul
if errorlevel 1 (
  timeout /t 3 /nobreak >nul
  goto boot
)
echo Emulator ready. Building and installing SafeDrive (first build takes a few minutes)...
call flutter run -d emulator-5554 > run_log.txt 2>&1
