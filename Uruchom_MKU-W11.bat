@echo off
title MKU-W11 Manager v2.0
setlocal

:: ============================================================
:: MKU-W11 MANAGER - Launcher
:: Autor: krzjur-oss | github.com/krzjur-oss/MKU-W11
:: Licencja: Non-commercial free
:: ============================================================
:: Ten plik laczy funkcje obu poprzednich plikow .bat:
:: 1. Sprawdzenie i podniesienie uprawnien UAC (bez petli)
:: 2. Dodanie wyjatku Windows Defender
:: 3. Odblokowanie pliku PS1 (Zone.Identifier)
:: 4. Uruchomienie programu
:: ============================================================

:: KROK 1: Sprawdz uprawnienia - jesli nie admin, podniesc JEDNORAZOWO i wyjdz
net session >nul 2>&1
if %errorLevel% == 0 goto :MAMY_UPRAWNIENIA

echo [MKU-W11] Wymagane uprawnienia Administratora. Uruchamianie z UAC...
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command ^
    "Start-Process -FilePath '%~f0' -Verb RunAs -Wait"
exit /b 0

:MAMY_UPRAWNIENIA
:: Od tego miejsca mamy uprawnienia Administratora

:: KROK 2: Dodaj wyjatek Windows Defender dla calego folderu
:: (zapobiega blokadzie ScriptContainedMaliciousContent)
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command ^
    "Add-MpPreference -ExclusionPath '%~dp0' -Force -ErrorAction SilentlyContinue" ^
    >nul 2>&1

:: KROK 3: Odblokuj plik PS1 (usuwa znacznik Zone.Identifier z USB/internet)
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command ^
    "Unblock-File -Path '%~dp0MKU-W11-Manager.ps1' -ErrorAction SilentlyContinue" ^
    >nul 2>&1

:: KROK 4: Ustaw ExecutionPolicy dla biezacej sesji
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command ^
    "Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope CurrentUser -Force -ErrorAction SilentlyContinue" ^
    >nul 2>&1

:: KROK 5: Sprawdz czy plik PS1 istnieje
if not exist "%~dp0MKU-W11-Manager.ps1" (
    echo [BLAD] Nie znaleziono pliku: MKU-W11-Manager.ps1
    echo Upewnij sie ze plik .bat i .ps1 sa w tym samym folderze.
    pause
    exit /b 1
)

:: KROK 6: Uruchom program
powershell.exe -NoProfile -ExecutionPolicy Bypass ^
    -File "%~dp0MKU-W11-Manager.ps1"

endlocal
