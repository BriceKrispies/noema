@echo off
rem Runs scripts/build-all.sh under bash (Git Bash) from the corpus root.
setlocal
cd /d "%~dp0.."
bash scripts/build-all.sh
exit /b %ERRORLEVEL%
