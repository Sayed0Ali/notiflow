@echo off
rem Everything CI runs, for Windows. Must pass before a milestone is "done".
cd /d "%~dp0\.."
call flutter pub get || exit /b 1
call dart format --output=none --set-exit-if-changed lib test || exit /b 1
call flutter analyze || exit /b 1
call flutter test || exit /b 1
echo ALL CHECKS PASSED
