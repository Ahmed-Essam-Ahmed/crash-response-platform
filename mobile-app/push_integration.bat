@echo off
setlocal
REM One click: checks the app, then pushes everything to the team repo on a
REM NEW branch (never main) and opens the pull-request page.
REM   - 4 website/AI commits (team-repo-updates.patch)
REM   - mobile-app/ = this merged SafeDrive app
cd /d "%~dp0"
set SRC=%~dp0
set REPO_URL=https://github.com/Ahmed-Essam-Ahmed/crash-response-platform.git
set WORK=C:\dev\_publish\crash-response-platform
set BRANCH=integration/safedrive-full
set LOG=%~dp0push_log.txt
echo Push started %date% %time% > "%LOG%"

where git >nul 2>&1 || (echo Git is not installed. & echo RESULT: NO_GIT >> "%LOG%" & pause & exit /b 1)

echo [1/5] flutter pub get + analyze...
echo ===== analyze >> "%LOG%"
call flutter pub get >> "%LOG%" 2>&1
call flutter analyze >> "%LOG%" 2>&1
if errorlevel 1 (echo Analyze found problems - nothing pushed. & echo RESULT: ANALYZE_FAILED >> "%LOG%" & pause & exit /b 1)

echo [2/5] Tests...
echo ===== test >> "%LOG%"
call flutter test >> "%LOG%" 2>&1
if errorlevel 1 (echo Tests FAILED - nothing pushed. & echo RESULT: TESTS_FAILED >> "%LOG%" & pause & exit /b 1)

echo [3/5] Android build check (2-5 min)...
echo ===== build apk >> "%LOG%"
call flutter build apk --debug >> "%LOG%" 2>&1
if errorlevel 1 (echo Android build FAILED - nothing pushed. & echo RESULT: BUILD_FAILED >> "%LOG%" & pause & exit /b 1)

echo [4/5] Preparing the team repo branch %BRANCH%...
echo ===== git >> "%LOG%"
if exist "%WORK%" rmdir /s /q "%WORK%"
git clone "%REPO_URL%" "%WORK%" >> "%LOG%" 2>&1 || (echo Clone failed. & echo RESULT: CLONE_FAILED >> "%LOG%" & pause & exit /b 1)
pushd "%WORK%"
git checkout -b %BRANCH% origin/main >> "%LOG%" 2>&1
for /f "delims=" %%i in ('git config user.name') do set GN=%%i
if "%GN%"=="" git config user.name "Ahmed Khaled Bayoumy"
for /f "delims=" %%i in ('git config user.email') do set GE=%%i
if "%GE%"=="" (set /p GE=Your GitHub email: )
if not "%GE%"=="" git config user.email "%GE%"

git am "%SRC%team-repo-updates.patch" >> "%LOG%" 2>&1 || (git am --abort & popd & echo Website patch did not apply. & echo RESULT: PATCH_FAILED >> "%LOG%" & pause & exit /b 1)

robocopy "%SRC%." "%WORK%\mobile-app" /MIR /NFL /NDL /NJH /NJS ^
  /XD build .dart_tool .idea .vscode .gradle .git .venv __pycache__ ^
  /XF secrets.json twilio.json *_log.txt *.joblib team-repo-updates.patch emulator_start.txt *.iml >> "%LOG%" 2>&1
if errorlevel 8 (popd & echo Copy failed. & echo RESULT: COPY_FAILED >> "%LOG%" & pause & exit /b 1)

git add -A mobile-app >> "%LOG%" 2>&1
git diff --cached --name-only | findstr /i /c:"secrets.json" /c:"twilio.json" /c:".joblib" >nul && (git reset -q & popd & echo STOP: a secret or model file was staged. & echo RESULT: SECRET_BLOCKED >> "%LOG%" & pause & exit /b 1)
git commit -m "mobile-app: merged SafeDrive app (Ahmed + Hazem)" -m "Hazem's Flutter app with Ahmed's detection engine; AI model V1 via POST /predict; crash cases to the hospital platform (POST /cases + status); medical profile; background detection; lock-screen crash alert." >> "%LOG%" 2>&1

echo [5/5] Pushing (a GitHub sign-in window may open)...
git push -u origin %BRANCH% >> "%LOG%" 2>&1
if errorlevel 1 (popd & echo Push failed - see push_log.txt. You may need write access from Ahmed Essam. & echo RESULT: PUSH_FAILED >> "%LOG%" & pause & exit /b 1)
popd

echo RESULT: PUSHED >> "%LOG%"
echo Pushed. Opening the pull-request page - press "Create pull request".
start "" "https://github.com/Ahmed-Essam-Ahmed/crash-response-platform/compare/main...%BRANCH%?expand=1"
pause
