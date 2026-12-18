@echo off
rem Starts TokenMeter with no console window.
start "" powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0TokenMeter.ps1"
