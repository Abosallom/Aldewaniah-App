@echo off
title Aldewaniah link to the cloud
cd /d "%~dp0.."
:again
node server\pc-link.js
echo The link stopped. Starting again in 15 seconds...
timeout /t 15 /nobreak >nul
goto again
