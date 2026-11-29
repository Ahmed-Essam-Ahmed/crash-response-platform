@echo off
REM Builds the Android debug APK (checks Gradle/Kotlin/plugins compile) -> build_log.txt
cd /d "%~dp0"
echo ===== flutter build apk --debug > build_log.txt
call flutter build apk --debug >> build_log.txt 2>&1
echo ===== DONE >> build_log.txt
