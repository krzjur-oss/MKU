@echo off
chcp 65001 >nul
title MKU-W11 Manager - Uruchamianie...

:: Sprawdz uprawnienia administratora
net session >nul 2>&1
if %errorLevel% neq 0 (
    echo Wymagane uprawnienia Administratora. Uruchamianie z UAC...
    powershell -Command "Start-Process '%~f0' -Verb RunAs"
    exit /b
)

:: Dodaj wyjątek w Windows Defender dla folderu z plikiem
echo [*] Dodawanie wyjatku Windows Defender dla: %~dp0
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Try { Add-MpPreference -ExclusionPath '%~dp0' -ErrorAction Stop; Write-Host '[OK] Wyjątek Defender dodany.' } Catch { Write-Host '[i] Nie udalo sie dodac wyjatku (Defender moze byc wylaczony).' }"

:: Odblokuj plik PS1 (usuwa znacznik Zone.Identifier z pobranego pliku)
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Unblock-File -Path '%~dp0MKU-W11-Manager.ps1' -ErrorAction SilentlyContinue"

:: Uruchom program
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0MKU-W11-Manager.ps1"
