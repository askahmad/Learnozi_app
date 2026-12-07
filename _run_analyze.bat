@echo off
cd /d "%~dp0"
echo RUNNING > analyze_output.txt
call flutter pub get >> analyze_output.txt 2>&1
call flutter analyze --no-fatal-infos --no-fatal-warnings >> analyze_output.txt 2>&1
echo ANALYZE_DONE >> analyze_output.txt
