@echo off
chcp 65001 >nul
title CS2 Cokme Teshis ve Duzeltme
set "MOD=tektus"
if not exist "%~dp0teshis.ps1" goto zip
set "BAT_YOL=%~f0"
net session >nul 2>&1
if %errorlevel% equ 0 goto calistir
echo Yonetici izni isteniyor, acilan pencerede EVET deyin...
powershell -NoProfile -Command "try { Start-Process -FilePath $env:BAT_YOL -Verb RunAs -ErrorAction Stop; exit 0 } catch { exit 1 }"
if not errorlevel 1 exit /b
:calistir
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0teshis.ps1" -Mod %MOD%
echo.
pause
exit /b
:zip
echo teshis.ps1 bulunamadi.
echo Once ZIP dosyasina sag tiklayip "Tumunu ayikla" deyin, sonra klasordeki dosyaya cift tiklayin.
pause
