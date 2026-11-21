@echo off
rem Runs tool\check.bat and saves everything it prints to tool\last_check.log.
cd /d "%~dp0\.."
call tool\check.bat > tool\last_check.log 2>&1
echo EXIT CODE %ERRORLEVEL% >> tool\last_check.log
