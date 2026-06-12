# MKU-W11 Manager
### Menedzer Kont Lokalnych Windows 11

![Windows 11](https://img.shields.io/badge/Windows%2011-Pro%20%2F%20Education-0078D4?logo=windows)
![PowerShell](https://img.shields.io/badge/PowerShell-5.1%2B-5391FE?logo=powershell)
![Licencja](https://img.shields.io/badge/Licencja-Non--Commercial%20Free-green)
![Wersja](https://img.shields.io/badge/Wersja-2.0-blue)

Zaawansowane narzedzie do zarzadzania kontami lokalnymi, zasadami GPO, aplikacjami i konfiguracja systemu Windows 11 — bez potrzeby instalacji, bez polaczenia z internetem, w jednym pliku `.ps1`.

Stworzone z mysla o szkolnych pracowniach komputerowych, ale przydatne wszedzie tam gdzie zarzadzasz wieloma kontami lokalnymi na Windows 11.

---

## Zawartosc

```
MKU-W11/
├── MKU-W11-Manager.ps1      # Glowny program (WPF GUI)
├── Uruchom_MKU-W11.bat      # Launcher (UAC + Defender bypass)
├── README.md                # Ten plik
├── LICENSE                  # Licencja
└── CHANGELOG.md             # Historia zmian
```

---

## Wymagania

| Wymaganie | Wersja |
|---|---|
| System operacyjny | Windows 11 Pro / Education / Pro Education |
| PowerShell | 5.1 lub nowszy (wbudowany w Windows 11) |
| Uprawnienia | Administrator |
| Polaczenie z internetem | NIE WYMAGANE |
| Instalacja | NIE WYMAGANA |

---

## Uruchomienie

**Metoda 1 (zalecana):**
Kliknij prawym przyciskiem na `Uruchom_MKU-W11.bat` -> **Uruchom jako administrator**

Plik `.bat` automatycznie:
- Sprawdza uprawnienia i pyta o UAC jesli potrzeba
- Dodaje wyjątek w Windows Defender dla folderu
- Odblokuje plik `.ps1` (usuwa Zone.Identifier)
- Uruchamia program

**Metoda 2:**
```powershell
# W PowerShell jako Administrator:
Set-ExecutionPolicy Bypass -Scope Process
& ".\MKU-W11-Manager.ps1"
```

**Metoda 3 (pendrive / USB):**
Skopiuj oba pliki na pendrive. Uruchom `Uruchom_MKU-W11.bat` na docelowym komputerze.

---

## Funkcje

### Zakladka: Dodaj konta
- Dodawanie pojedynczych kont lokalnych
- **Generator masowy** — tworzy serie kont np. `uczen01`-`uczen30`
- **Profile hasel** gotowe dla roznych grup:
  - Klasy 1-3 (male litery + cyfry, 6 znakow)
  - Klasy 4-8 (8 znakow, wymuś zmiane)
  - Nauczyciele (12 znakow, symbole)
  - Własny (pelna kontrola)
- Opcja jednego hasla dla wszystkich kont
- Import z CSV (`login,haslo,imie,grupa,akcja`)

### Zakladka: Zmien hasla
- Lista kont odczytana z systemu z checkboxami
- Zmiana hasla dla wielu kont jednoczesnie
- Wskaznik sily hasla, generator losowych hasel
- Opcje: wymuś zmiane przy logowaniu, zablokuj zmiane

### Zakladka: Usun konta
- Lista kont z systemu — konta chronione oznaczone na **czerwono** z wyjaśnieniem
- Zaznaczanie checkboxami, opcja usuniecia profilu `C:\Users\...`
- Zabezpieczenie przed usunieciem: aktualnie zalogowany uzytkownik, jedyny admin, konta systemowe

### Zakladka: Import CSV
- Wczytanie pliku CSV lub wklejenie tekstu
- Format: `username,password,fullname,group,action`
- Akcje: `add`, `delete`, `change_password`

### Zakladka: Zasady GPO
Ustawienia zasad grupy dla wybranego konta bez Active Directory:

**Blokady systemu:**
- Microsoft Store, Panel sterowania, Task Manager
- CMD i PowerShell, Edytor rejestru
- Zmiana tapety i motywu, menu kontekstowe pulpitu

**Microsoft Edge:**
- SmartScreen, blokada zmiany wyszukiwarki
- Blokada rozszerzen, SafeSearch (Bing)

**Nosniki:**
- Blokada zapisu na USB, ukrycie dysków sieciowych

**Programy (AppLocker/SRP):**
- Lista zainstalowanych programow z checkboxami
- **Czarna lista** — zablokuj wybrane programy
- **Biała lista** — dozwol tylko wybrane, blokuj reszte
- Udostepnianie skrotow programow admina dla innych kont

**UAC (dla nauczycieli):**
- Sposob B: instalowanie bez hasla admina (klikniecie OK)
- Wykrywanie instalatorow, opcja wylaczenia Secure Desktop

### Zakladka: Diagnostyka
- Informacje o komputerze: nazwa, model, CPU, RAM, dysk, IP, numer seryjny
- Lista kont z datami ostatniego logowania
- Status kluczowych uslug systemowych (AppLocker, Defender, WU, Spooler...)
- Eksport raportu do pliku `.txt`

### Zakladka: Konfiguracja
- Zmiana nazwy komputera, strefy czasowej
- Dodawanie drukarek sieciowych
- Wlacz/Wylacz: Windows Defender, automatyczne aktualizacje, hibernacja, Fast Boot
- Eksport listy kont do **CSV** lub **HTML z przyciskiem Drukuj** (dla nauczyciela)
- **Polityka Windows Update:**
  - Tryb: Wszystkie / Tylko zabezpieczenia / Wylaczone
  - Brak restartu w godzinach 7:00-18:00 (Active Hours)
  - Blokada Feature Updates, odroczenie aktualizacji
  - Bez sterownikow przez Windows Update

### Zakladka: Szybkie akcje
Jednym kliknieciem:
- **Przygotuj laptop dla ucznia kl.1-3** — konto + GPO + blokady
- **Przygotuj laptop dla nauczyciela** — konto + UAC Sposob B
- **Reset komputera** — usun wszystkich uczniow, wyczysc GPO
- **Zmien hasla wszystkim uczniom**
- **Zmien nazwe komputera**
- **Wyloguj wszystkich uzytkownikow**

### Zakladka: Aplikacje
- Lista wszystkich zainstalowanych aplikacji AppX (Store)
- Kolorowanie: rozowy = bloatware/reklama, szary = systemowa
- **4 gotowe zestawy:**
  - **Szkolny** — usuwa Xbox, TikTok, Candy Crush, Spotify, Cortana i 30+ innych
  - **Minimalny** — tylko oczywisty bloatware
  - **Tylko gry** — Xbox, Solitaire, Mahjong, Candy Crush
  - **Social media** — TikTok, Facebook, Instagram, Spotify
- 3 zakresy: biezace konto / wszystkie konta / Provisioned (nowe konta tez)
- Zapis skryptu `.ps1` do uzycia na wielu komputerach

### Zakladka: Historia
- Log wszystkich operacji z data i godzina
- Eksport do pliku `.txt`

---

## Format pliku CSV

```csv
username,password,fullname,group,action
uczen01,Haslo123,Uczen Pierwszy,Uzytkownicy,add
uczen02,NoweHaslo,,,change_password
stary_user,,,,delete
```

Dozwolone wartosci `action`: `add`, `delete`, `change_password`

---

## Generowane skrypty

Każda operacja moze byc wykonana natychmiast **lub** zapisana jako samodzielny skrypt `.ps1` do uruchomienia na innych komputerach. Przydatne przy wdrozeniu na wiele stacji jednoczesnie.

---

## Bezpieczenstwo i prywatnosc

- Program dziala **w 100% lokalnie** — brak polaczenia z internetem
- Nie zbiera, nie przesyla ani nie przechowuje zadnych danych
- Zrodlo otwarte — mozesz sprawdzic kazda linijke kodu
- Przy pierwszym uruchomieniu zapisuje plik `%APPDATA%\MKU-W11-Manager\disclaimer_accepted.txt` (tylko data akceptacji regulaminu)

---

## Znane ograniczenia

- Zasady HKCU (per-uzytkownik) wymagaja aby konto zostalo juz raz zalogowane (musi istniec profil)
- AppLocker/SRP wymaga restartu komputera aby reguly weszly w zycie
- Usuwanie niektorych aplikacji systemowych moze byc niemozliwe bez dodatkowych uprawnien
- Blokada stron internetowych dziala tylko w Edge (Chrome/Firefox ignoruja lokalne GPO)
- UAC Sposob B dotyczy wszystkich kont na komputerze (ustawienie HKLM)

---

## Licencja

Patrz plik [LICENSE](LICENSE)

**Skrot:** Darmowy do uzytku prywatnego i edukacyjnego. Zakaz uzytku komercyjnego.

---

## Autor

**krzjur-oss** — administrator IT szkoly, deweloper PWA

GitHub: [github.com/krzjur-oss](https://github.com/krzjur-oss)

---

> Program powstal z potrzeby — konfiguracja 58 laptopow Lenovo ThinkBook 16 G8 dla szkolnej pracowni komputerowej.
