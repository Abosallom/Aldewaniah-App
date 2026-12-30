@echo off
title Aldewaniah server
cd /d "%~dp0.."
:again
node server\server.js
echo The server stopped. Starting again in 5 seconds...
timeout /t 5 /nobreak >nul
goto again
