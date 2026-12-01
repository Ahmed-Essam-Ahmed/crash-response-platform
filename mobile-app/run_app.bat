@echo off
REM Starts the Pixel_6_Pro emulator if it is not running, then builds and
REM runs SafeDrive on it (keys from secrets.json, e.g. the Telegram bot).
cd /d "%~dp0"
set ADB="%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe"
set EMU="%LOCALAPPDATA%\Android\Sdk\emulator\emulator.exe"
set AVD=Pixel_6_Pro

%ADB% start-server >nul 2>&1
%ADB% -s emulator-5554 get-state >nul 2>&1
if errorlevel 1 (
  echo Starting the %AVD% emulator...
  start "SafeDrive emulator" %EMU% -avd %AVD% -port 5554
)
echo Waiting for the emulator to boot...
%ADB% -s emulator-5554 wait-for-device
:boot
%ADB% -s emulator-5554 shell getprop sys.boot_completed 2>nul | find "1" >nul
if errorlevel 1 (
  timeout /t 3 /nobreak >nul
  goto boot
)
REM Location on + GPS in Cairo, so alerts contain a map link.
%ADB% -s emulator-5554 shell cmd location set-location-enabled true >nul 2>&1
%ADB% -s emulator-5554 emu geo fix 31.2357 30.0444 >nul 2>&1

REM --no-enable-impeller: on this PC's emulator GPU, Flutter's Impeller
REM renderer shows only a blank white screen. Real phones are not affected.
echo Building and installing SafeDrive (first time 3-5 minutes)...
if exist secrets.json (
  call flutter run -d emulator-5554 --no-enable-impeller --dart-define-from-file=secrets.json
) else (
  call flutter run -d emulator-5554 --no-enable-impeller
)
pause
