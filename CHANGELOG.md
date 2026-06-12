# Changelog — MKU-W11 Manager

Wszystkie istotne zmiany w projekcie sa dokumentowane w tym pliku.

---

## [2.0] — 2026-06

### Dodano
- **Zakladka Aplikacje** — usuwanie preinstalowanych aplikacji AppX
  - Baza ponad 50 znanych aplikacji z kategoriami (gry, social, reklama, OEM, system)
  - 4 gotowe zestawy: Szkolny, Minimalny, Tylko gry, Social media
  - 3 zakresy: biezace konto / wszystkie / Provisioned (nowe konta)
  - Kolorowanie: rozowy = bloatware, szary = systemowa
- **Zakladka Diagnostyka** — informacje o komputerze, kontach i uslugach
- **Zakladka Konfiguracja** — nazwa PC, strefa czasowa, drukarka, Defender
- **Zakladka Szybkie akcje** — 6 kart jednym kliknieciem
- **Zakladka Historia** — log operacji z eksportem
- **Windows Update polityka** — tryb tylko-security, Active Hours 7-18, blokada Feature Updates
- **Zasady GPO** — 15 zasad rejestru dla kont uczniow
- **AppLocker/SRP** — biala i czarna lista programow
- **UAC Sposob B** — instalowanie bez hasla admina dla nauczycieli
- **Zmiana hasel** — lista kont z systemu z checkboxami
- **Usuwanie kont** — lista z systemu, konta chronione na czerwono
- **Eksport HTML** — lista kont z hasłami do druku dla nauczyciela
- **Profil hasla** — presety dla klas 1-3, 4-8, nauczycieli
- Okno powitalne z regulaminem (przy pierwszym uruchomieniu)
- Automatyczne dodawanie wyjatku Windows Defender w pliku .bat
- Odblokowanie pliku PS1 (Unblock-File) w pliku .bat

### Zmieniono
- Plik .bat automatycznie pyta o UAC jesli nie uruchomiono jako Admin
- Naglowek skryptu zawiera teraz pelny regulamin i informacje o licencji
- Wersja: 1.0 -> 2.0

### Naprawiono
- Blad `AccountDisabled` parametru w `New-LocalUser` (nie istnieje w Win11 Education)
- Bledy kodowania polskich znakow (wszystkie zastapione ASCII)
- Problem z uruchamianiem z PPM gdy ExecutionPolicy jest zablokowane przez GPO

---

## [1.0] — 2026-06 (wersja poczatkowa)

### Dodano
- Podstawowy interfejs WPF (Windows Presentation Foundation)
- Dodawanie kont lokalnych (formularz + generator masowy)
- Zmiana hasel (wpisywanie reczne + masowy import)
- Usuwanie kont z opcja usuniecia profilu
- Import z pliku CSV
- Lista zaplanowanych operacji
- Generowanie i wykonywanie skryptow PowerShell
- Automatyczne podniesienie uprawnien UAC
- Ustawienie ExecutionPolicy Bypass na starcie
