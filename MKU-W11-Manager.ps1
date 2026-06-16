# ==============================================================================
# MKU-W11 MANAGER - Menedzer Kont Lokalnych Windows 11
# Wersja: 2.0 | Interfejs: WPF (Windows Presentation Foundation)
# Autor: krzjur-oss | GitHub: https://github.com/krzjur-oss/MKU-W11
# Licencja: Darmowy do uzytku prywatnego i edukacyjnego (non-commercial)
# ==============================================================================
#
# REGULAMIN I ZASTRZEZENIE ODPOWIEDZIALNOSCI:
#
# 1. Program MKU-W11 Manager jest udostepniany bezplatnie do uzytku prywatnego,
#    domowego oraz w placowkach oswiatowych (szkoly, przedszkola, uczelnie).
# 2. Zabrania sie uzywania programu w celach komercyjnych bez zgody autora.
# 3. KAZDY UZYTKOWNIK KORZYSTA Z PROGRAMU NA WLASNA ODPOWIEDZIALNOSC.
# 4. Autor nie ponosi odpowiedzialnosci za jakiekolwiek szkody, utrate danych,
#    uszkodzenie systemu lub inne negatywne skutki wynikajace z uzycia programu.
# 5. Program modyfikuje ustawienia systemowe Windows (rejestr, konta, GPO).
#    Przed uzyciem zaleca sie wykonanie kopii zapasowej systemu.
# 6. Program nie zbiera, nie przesyla ani nie przechowuje zadnych danych
#    uzytkownika poza lokalnym komputerem.
# 7. Uzywajac programu, uzytkownik akceptuje powyzsze warunki.
#
# WYMAGANIA:
#   - Windows 11 Pro / Education / Pro Education
#   - PowerShell 5.1 lub nowszy (wbudowany w Windows 11)
#   - Uprawnienia Administratora
#
# URUCHOMIENIE:
#   - Kliknij PPM na Uruchom_MKU-W11.bat -> "Uruchom jako administrator"
#   - lub: PPM na MKU-W11-Manager.ps1 -> "Uruchom w programie PowerShell"
# ==============================================================================
#Requires -Version 5.1

# --- USTAWIENIE EXECUTION POLICY (automatycznie, bez potrzeby recznego ustawiania) ---
Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope CurrentUser -Force -ErrorAction SilentlyContinue
Set-ExecutionPolicy -ExecutionPolicy Bypass -Scope Process -Force -ErrorAction SilentlyContinue

# --- WYMUSZENIE KODOWANIA UTF-8 ---
$OutputEncoding = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
chcp 65001 | Out-Null

# --- AUTOMATYCZNE PODNIESIENIE UPRAWNIEN UAC ---
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host "Wymagane uprawnienia Administratora. Uruchamianie z UAC..." -ForegroundColor Yellow
    try {
        Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs -ErrorAction Stop
        exit
    } catch {
        [System.Windows.Forms.MessageBox]::Show("Brak uprawnien Administratora!`nUruchom PowerShell jako Administrator i sprobuj ponownie.", "Blad uprawnien", "OK", "Error")
        exit
    }
}

# --- ZALADOWANIE BIBLIOTEK WPF ---
Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
Add-Type -AssemblyName System.Windows.Forms

# ==============================================================================
# POMOCNICZE FUNKCJE LOGIKI
# ==============================================================================

function ConvertTo-SafeUsername {
    param([string]$Name)
    # Transliteracja polskich znakow - uzywamy kodow Unicode
    $map = @{}
    $map[[char]0x0105]='a'; $map[[char]0x0107]='c'; $map[[char]0x0119]='e'
    $map[[char]0x0142]='l'; $map[[char]0x0144]='n'; $map[[char]0x00F3]='o'
    $map[[char]0x015B]='s'; $map[[char]0x017A]='z'; $map[[char]0x017C]='z'
    $map[[char]0x0104]='a'; $map[[char]0x0106]='c'; $map[[char]0x0118]='e'
    $map[[char]0x0141]='l'; $map[[char]0x0143]='n'; $map[[char]0x00D3]='o'
    $map[[char]0x015A]='s'; $map[[char]0x0179]='z'; $map[[char]0x017B]='z'
    $result = $Name.ToLower()
    foreach ($k in $map.Keys) { $result = $result.Replace($k, $map[$k]) }
    $result = $result -replace '[^a-z0-9._-]', ''
    return $result
}

function New-RandomPassword {
    param(
        [int]$Length = 10,
        [bool]$Upper = $true,
        [bool]$Lower = $true,
        [bool]$Numbers = $true,
        [bool]$Symbols = $false,
        [string]$Prefix = ''
    )
    $up  = 'ABCDEFGHJKLMNPQRSTUVWXYZ'
    $lo  = 'abcdefghijkmnopqrstuvwxyz'
    $nu  = '23456789'
    $sy  = '!@#$%^&*_+-'
    $pool = ''; $mandatory = ''
    if ($Upper)   { $pool += $up;  $mandatory += $up[(Get-Random -Maximum $up.Length)] }
    if ($Lower)   { $pool += $lo;  $mandatory += $lo[(Get-Random -Maximum $lo.Length)] }
    if ($Numbers) { $pool += $nu;  $mandatory += $nu[(Get-Random -Maximum $nu.Length)] }
    if ($Symbols) { $pool += $sy;  $mandatory += $sy[(Get-Random -Maximum $sy.Length)] }
    if (-not $pool) { $pool = $lo + $nu }
    $remaining = $Length - $mandatory.Length
    if ($remaining -lt 0) { $remaining = 0 }
    $chars = (1..$remaining | ForEach-Object { $pool[(Get-Random -Maximum $pool.Length)] }) -join ''
    $shuffled = ($mandatory + $chars).ToCharArray() | Sort-Object {Get-Random}
    return $Prefix + (-join $shuffled)
}

# Globalna lista kont (jako tablica haszy)
$script:Accounts = [System.Collections.Generic.List[hashtable]]::new()

function Get-AccountsAsArray { return @($script:Accounts) }

# ==============================================================================
# GENEROWANIE SKRYPTU POWERSHELL
# ==============================================================================

function New-AccountScript {
    param([System.Collections.Generic.List[hashtable]]$Accounts, [bool]$AutoElevate = $true)

    $adds    = $Accounts | Where-Object { $_.Action -eq 'add' }
    $deletes = $Accounts | Where-Object { $_.Action -eq 'delete' }
    $updates = $Accounts | Where-Object { $_.Action -eq 'change_password' }

    $elevBlock = if ($AutoElevate) {
@'
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host "Skrypt wymaga uprawnien administratora. Uruchamianie UAC..." -ForegroundColor Yellow
    try {
        Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs -ErrorAction Stop
        exit
    } catch {
        Write-Host "BLAD: Brak zgody UAC lub nie udalo sie podniesc uprawnien!" -ForegroundColor Red
        Read-Host "Nacisnij Enter aby zamknac..."
        exit
    }
}
'@
    } else {
@'
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host "BLAD: Ten skrypt WYMAGA uprawnien Administratora!" -ForegroundColor Red
    Read-Host "Nacisnij Enter aby zamknac..."
    exit
}
'@
    }

    $ts = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $totalCount = $Accounts.Count

    $sb = [System.Text.StringBuilder]::new()
    [void]$sb.AppendLine("# ==============================================================================")
    [void]$sb.AppendLine("# SKRYPT AUTOMATYZACJI KONT LOKALNYCH WINDOWS 11 (PRO / EDU)")
    [void]$sb.AppendLine("# Wygenerowano: $ts")
    [void]$sb.AppendLine("# Liczba operacji: $totalCount")
    [void]$sb.AppendLine("# Wymaga uprawnien Administratora.")
    [void]$sb.AppendLine("# ==============================================================================")
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine($elevBlock)
    [void]$sb.AppendLine('$OutputEncoding = [System.Text.Encoding]::UTF8')
    [void]$sb.AppendLine('[Console]::OutputEncoding = [System.Text.Encoding]::UTF8')
    [void]$sb.AppendLine('chcp 65001 | Out-Null')
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine('Write-Host "----------------------------------------------------------------------" -ForegroundColor Cyan')
    [void]$sb.AppendLine('Write-Host "   URUCHOMIONO SKRYPT ZARZADZANIA KONTAMI LOKALNYMI WINDOWS 11" -ForegroundColor Cyan')
    [void]$sb.AppendLine('Write-Host "----------------------------------------------------------------------" -ForegroundColor Cyan')
    [void]$sb.AppendLine("Write-Host `"Laczna liczba operacji: $totalCount`" -ForegroundColor White")
    [void]$sb.AppendLine('Write-Host ""')
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("function Set-UserSecuredPassword {")
    [void]$sb.AppendLine("    param([string]`$Username, [string]`$PlainTextPassword)")
    [void]$sb.AppendLine("    try {")
    [void]$sb.AppendLine("        `$sec = ConvertTo-SecureString `$PlainTextPassword -AsPlainText -Force")
    [void]$sb.AppendLine("        Set-LocalUser -Name `$Username -Password `$sec -ErrorAction Stop")
    [void]$sb.AppendLine("        return `$true")
    [void]$sb.AppendLine("    } catch {")
    [void]$sb.AppendLine('        Write-Host "  [-] Blad zmiany hasla dla $Username`: $_" -ForegroundColor Red')
    [void]$sb.AppendLine("        return `$false")
    [void]$sb.AppendLine("    }")
    [void]$sb.AppendLine("}")
    [void]$sb.AppendLine("")

    # SEKCJA USUWANIE
    if ($deletes -and @($deletes).Count -gt 0) {
        $dc = @($deletes).Count
        [void]$sb.AppendLine("# ==============================================================================")
        [void]$sb.AppendLine("# SEKCJA: USUWANIE KONT UZYTKOWNIKOW ($dc)")
        [void]$sb.AppendLine("# ==============================================================================")
        [void]$sb.AppendLine('Write-Host "[*] USUWANIE KONT..." -ForegroundColor Magenta')
        foreach ($acc in $deletes) {
            $u = $acc.Username
            [void]$sb.AppendLine("")
            [void]$sb.AppendLine("# Usuwanie: $u")
            [void]$sb.AppendLine("if (Get-LocalUser -Name `"$u`" -ErrorAction SilentlyContinue) {")
            [void]$sb.AppendLine("    try {")
            [void]$sb.AppendLine("        Remove-LocalUser -Name `"$u`" -ErrorAction Stop")
            [void]$sb.AppendLine("        Write-Host `"  [+] Pomyslnie usunieto konto: $u`" -ForegroundColor Green")
            if ($acc.DeleteProfile) {
                [void]$sb.AppendLine("        `$profilePath = Join-Path `$env:SystemDrive `"Users\\$u`"")
                [void]$sb.AppendLine("        if (Test-Path `$profilePath) {")
                [void]$sb.AppendLine("            Write-Host `"  [*] Usuwanie profilu: `$profilePath...`" -ForegroundColor Yellow")
                [void]$sb.AppendLine("            try {")
                [void]$sb.AppendLine("                Remove-Item -Path `$profilePath -Recurse -Force -ErrorAction Stop")
                [void]$sb.AppendLine("                Write-Host `"  [+] Usunieto profil: `$profilePath`" -ForegroundColor Green")
                [void]$sb.AppendLine("            } catch {")
                [void]$sb.AppendLine('                Write-Host "  [-] Nie udalo sie usunac profilu (pliki moga byc zablokowane): $_" -ForegroundColor Red')
                [void]$sb.AppendLine("            }")
                [void]$sb.AppendLine("        }")
            }
            [void]$sb.AppendLine("    } catch {")
            [void]$sb.AppendLine("        Write-Host `"  [-] Blad podczas usuwania konta $u`: `$_`" -ForegroundColor Red")
            [void]$sb.AppendLine("    }")
            [void]$sb.AppendLine("} else {")
            [void]$sb.AppendLine("    Write-Host `"  [i] Konto $u nie istnieje - pomijam.`" -ForegroundColor Yellow")
            [void]$sb.AppendLine("}")
        }
        [void]$sb.AppendLine("")
    }

    # SEKCJA DODAWANIE
    if ($adds -and @($adds).Count -gt 0) {
        $ac = @($adds).Count
        [void]$sb.AppendLine("# ==============================================================================")
        [void]$sb.AppendLine("# SEKCJA: TWORZENIE NOWYCH KONT UZYTKOWNIKOW ($ac)")
        [void]$sb.AppendLine("# ==============================================================================")
        [void]$sb.AppendLine('Write-Host "[*] TWORZENIE NOWYCH KONT..." -ForegroundColor Magenta')
        foreach ($acc in $adds) {
            $u    = $acc.Username
            $fn   = if ($acc.FullName)    { $acc.FullName.Replace('"','`"') }    else { '' }
            $desc = if ($acc.Description) { $acc.Description.Replace('"','`"') } else { 'Konto lokalne.' }
            $pwd  = if ($acc.Password)    { $acc.Password } else { 'Haslo123!' }
            $g    = if ($acc.Group)       { $acc.Group }    else { 'Uzytkownicy' }
            $pne  = if (-not $acc.PasswordExpired) { '$true' } else { '$false' }
            $dis  = if (-not $acc.AccountEnabled)  { '$true' } else { '$false' }
            $fpe  = if ($acc.PasswordExpired)      { '$true' } else { '$false' }
            $cnp  = if ($acc.CannotChangePassword) { '$true' } else { '$false' }

            [void]$sb.AppendLine("")
            [void]$sb.AppendLine("# Dodawanie: $u")
            [void]$sb.AppendLine("if (-not (Get-LocalUser -Name `"$u`" -ErrorAction SilentlyContinue)) {")
            [void]$sb.AppendLine("    try {")
            [void]$sb.AppendLine("        `$sec = ConvertTo-SecureString `"$pwd`" -AsPlainText -Force")
            [void]$sb.AppendLine("        `$params = @{")
            [void]$sb.AppendLine("            Name                 = `"$u`"")
            [void]$sb.AppendLine("            Password             = `$sec")
            [void]$sb.AppendLine("            Description          = `"$desc`"")
            [void]$sb.AppendLine("            PasswordNeverExpires = $pne")
            [void]$sb.AppendLine("        }")
            if ($fn) {
                [void]$sb.AppendLine("        `$params.FullName = `"$fn`"")
            }
            [void]$sb.AppendLine("        New-LocalUser @params -ErrorAction Stop")
            [void]$sb.AppendLine("        Write-Host `"  [+] Pomyslnie utworzono konto: $u`" -ForegroundColor Green")
            if ($dis -eq '$true') {
                [void]$sb.AppendLine("        Disable-LocalUser -Name `"$u`" -ErrorAction SilentlyContinue")
                [void]$sb.AppendLine("        Write-Host `"  [i] Konto $u zostalo wylaczone.`" -ForegroundColor Yellow")
            }
            [void]$sb.AppendLine("        `$targetGroup = `"$g`"")
            [void]$sb.AppendLine("        if (-not (Get-LocalGroup -Name `$targetGroup -ErrorAction SilentlyContinue)) {")
            [void]$sb.AppendLine("            Write-Host `"  [i] Grupa '`$targetGroup' nie istnieje. Tworze...`" -ForegroundColor Yellow")
            [void]$sb.AppendLine("            New-LocalGroup -Name `$targetGroup -Description `"Masowo utworzona grupa`" -ErrorAction Stop")
            [void]$sb.AppendLine("        }")
            [void]$sb.AppendLine("        Add-LocalGroupMember -Group `$targetGroup -Member `"$u`" -ErrorAction Stop")
            [void]$sb.AppendLine("        Write-Host `"  [+] Dodano '$u' do grupy '`$targetGroup'`" -ForegroundColor Green")
            [void]$sb.AppendLine("        if ($fpe) {")
            [void]$sb.AppendLine("            `$adsi = [ADSI]`"WinNT://localhost/$u`"")
            [void]$sb.AppendLine("            `$adsi.passwordExpired = 1")
            [void]$sb.AppendLine("            `$adsi.SetInfo()")
            [void]$sb.AppendLine("            Write-Host `"  [+] Wymuszono zmiane hasla przy logowaniu: $u`" -ForegroundColor Cyan")
            [void]$sb.AppendLine("        }")
            [void]$sb.AppendLine("        if ($cnp) {")
            [void]$sb.AppendLine("            `$adsi = [ADSI]`"WinNT://localhost/$u`"")
            [void]$sb.AppendLine("            `$adsi.UserFlags.Value = `$adsi.UserFlags.Value -bor 0x40")
            [void]$sb.AppendLine("            `$adsi.SetInfo()")
            [void]$sb.AppendLine("            Write-Host `"  [+] Zablokowano mozliwosc zmiany hasla: $u`" -ForegroundColor Cyan")
            [void]$sb.AppendLine("        }")
            [void]$sb.AppendLine("    } catch {")
            [void]$sb.AppendLine("        Write-Host `"  [-] Blad podczas tworzenia konta $u`: `$_`" -ForegroundColor Red")
            [void]$sb.AppendLine("    }")
            [void]$sb.AppendLine("} else {")
            [void]$sb.AppendLine("    Write-Host `"  [i] Konto $u juz istnieje - pomijam.`" -ForegroundColor Yellow")
            [void]$sb.AppendLine("}")
        }
        [void]$sb.AppendLine("")
    }

    # SEKCJA ZMIANA HASEL
    if ($updates -and @($updates).Count -gt 0) {
        $uc = @($updates).Count
        [void]$sb.AppendLine("# ==============================================================================")
        [void]$sb.AppendLine("# SEKCJA: ZMIANA HASEL I USTAWIEN KONT ($uc)")
        [void]$sb.AppendLine("# ==============================================================================")
        [void]$sb.AppendLine('Write-Host "[*] ZMIANA HASEL..." -ForegroundColor Magenta')
        foreach ($acc in $updates) {
            $u   = $acc.Username
            $pwd = if ($acc.Password) { $acc.Password } else { 'NoweHaslo123!' }
            $pne = if (-not $acc.PasswordExpired)      { '$true' } else { '$false' }
            $dis = if (-not $acc.AccountEnabled)       { '$true' } else { '$false' }
            $fpe = if ($acc.PasswordExpired)           { '$true' } else { '$false' }
            $cnp = if ($acc.CannotChangePassword)      { '$true' } else { '$false' }

            [void]$sb.AppendLine("")
            [void]$sb.AppendLine("# Aktualizacja: $u")
            [void]$sb.AppendLine("if (Get-LocalUser -Name `"$u`" -ErrorAction SilentlyContinue) {")
            [void]$sb.AppendLine("    `$ok = Set-UserSecuredPassword -Username `"$u`" -PlainTextPassword `"$pwd`"")
            [void]$sb.AppendLine("    if (`$ok) {")
            [void]$sb.AppendLine("        try {")
            [void]$sb.AppendLine("            Set-LocalUser -Name `"$u`" -PasswordNeverExpires $pne -ErrorAction Stop")
            if ($dis -eq '$true') {
                [void]$sb.AppendLine("            Disable-LocalUser -Name `"$u`" -ErrorAction SilentlyContinue")
            } else {
                [void]$sb.AppendLine("            Enable-LocalUser -Name `"$u`" -ErrorAction SilentlyContinue")
            }
            [void]$sb.AppendLine("            Write-Host `"  [+] Zaktualizowano haslo i flagi: $u`" -ForegroundColor Green")
            [void]$sb.AppendLine("            if ($fpe) {")
            [void]$sb.AppendLine("                `$adsi = [ADSI]`"WinNT://localhost/$u`"")
            [void]$sb.AppendLine("                `$adsi.passwordExpired = 1")
            [void]$sb.AppendLine("                `$adsi.SetInfo()")
            [void]$sb.AppendLine("                Write-Host `"  [+] Wymuszono zmiane hasla: $u`" -ForegroundColor Cyan")
            [void]$sb.AppendLine("            }")
            [void]$sb.AppendLine("            if ($cnp) {")
            [void]$sb.AppendLine("                `$adsi = [ADSI]`"WinNT://localhost/$u`"")
            [void]$sb.AppendLine("                `$adsi.UserFlags.Value = `$adsi.UserFlags.Value -bor 0x40")
            [void]$sb.AppendLine("                `$adsi.SetInfo()")
            [void]$sb.AppendLine("                Write-Host `"  [+] Zablokowano mozliwosc zmiany hasla: $u`" -ForegroundColor Cyan")
            [void]$sb.AppendLine("            }")
            [void]$sb.AppendLine("        } catch {")
            [void]$sb.AppendLine("            Write-Host `"  [-] Blad aktualizacji $u`: `$_`" -ForegroundColor Red")
            [void]$sb.AppendLine("        }")
            [void]$sb.AppendLine("    }")
            [void]$sb.AppendLine("} else {")
            [void]$sb.AppendLine("    Write-Host `"  [-] Konto $u nie istnieje!`" -ForegroundColor Red")
            [void]$sb.AppendLine("}")
        }
        [void]$sb.AppendLine("")
    }

    [void]$sb.AppendLine('Write-Host ""')
    [void]$sb.AppendLine('Write-Host "----------------------------------------------------------------------" -ForegroundColor Cyan')
    [void]$sb.AppendLine('Write-Host "   ZAKONCZONE WSZYSTKIE OPERACJE NA KONTACH LOKALNYCH" -ForegroundColor Cyan')
    [void]$sb.AppendLine('Write-Host "----------------------------------------------------------------------" -ForegroundColor Cyan')
    [void]$sb.AppendLine('Write-Host "Sprawdz ewentualne komunikaty o bledach powyzej." -ForegroundColor Green')
    [void]$sb.AppendLine('Write-Host ""')
    [void]$sb.AppendLine('Read-Host "Nacisnij Enter, aby zakonczyc..."')

    return $sb.ToString()
}

# ==============================================================================
# DEFINICJA INTERFEJSU XAML (WPF)
# ==============================================================================

[xml]$xaml = @"
<Window
    xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
    xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
    Title="MKU-W11 Manager - Menedzer Kont Lokalnych Windows 11"
    Height="780" Width="1100" MinHeight="600" MinWidth="900"
    WindowStartupLocation="CenterScreen"
    Background="#1E1E2E">

    <Window.Resources>
        <!-- Styl przyciskow glownych -->
        <Style x:Key="BtnPrimary" TargetType="Button">
            <Setter Property="Background" Value="#7C3AED"/>
            <Setter Property="Foreground" Value="White"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="Padding" Value="14,7"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border Background="{TemplateBinding Background}" CornerRadius="6" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter Property="Background" Value="#6D28D9"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter Property="Background" Value="#5B21B6"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="BtnDanger" TargetType="Button" BasedOn="{StaticResource BtnPrimary}">
            <Setter Property="Background" Value="#DC2626"/>
            <Style.Triggers>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter Property="Background" Value="#B91C1C"/>
                </Trigger>
            </Style.Triggers>
        </Style>

        <Style x:Key="BtnSuccess" TargetType="Button" BasedOn="{StaticResource BtnPrimary}">
            <Setter Property="Background" Value="#059669"/>
            <Style.Triggers>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter Property="Background" Value="#047857"/>
                </Trigger>
            </Style.Triggers>
        </Style>

        <Style x:Key="BtnSecondary" TargetType="Button" BasedOn="{StaticResource BtnPrimary}">
            <Setter Property="Background" Value="#374151"/>
            <Style.Triggers>
                <Trigger Property="IsMouseOver" Value="True">
                    <Setter Property="Background" Value="#4B5563"/>
                </Trigger>
            </Style.Triggers>
        </Style>

        <Style x:Key="LabelStyle" TargetType="TextBlock">
            <Setter Property="Foreground" Value="#A0A0B8"/>
            <Setter Property="FontSize" Value="11"/>
            <Setter Property="Margin" Value="0,0,0,3"/>
        </Style>

        <Style x:Key="InputStyle" TargetType="TextBox">
            <Setter Property="Background" Value="#2D2D44"/>
            <Setter Property="Foreground" Value="#E0E0F0"/>
            <Setter Property="CaretBrush" Value="#E0E0F0"/>
            <Setter Property="BorderBrush" Value="#4B5563"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="8,5"/>
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="Height" Value="30"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
        </Style>

        <Style x:Key="ComboStyle" TargetType="ComboBox">
            <Setter Property="Background" Value="#2D2D44"/>
            <Setter Property="Foreground" Value="#E0E0F0"/>
            <Setter Property="BorderBrush" Value="#4B5563"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="8,5"/>
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="Height" Value="30"/>
        </Style>

        <Style x:Key="CheckStyle" TargetType="CheckBox">
            <Setter Property="Foreground" Value="#C0C0D8"/>
            <Setter Property="FontSize" Value="11"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
        </Style>

        <Style x:Key="TabBtnStyle" TargetType="Button">
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Foreground" Value="#9CA3AF"/>
            <Setter Property="FontSize" Value="12"/>
            <Setter Property="Padding" Value="16,10"/>
            <Setter Property="BorderThickness" Value="0,0,0,2"/>
            <Setter Property="BorderBrush" Value="Transparent"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter Property="Foreground" Value="#E0E0F0"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
    </Window.Resources>

    <Grid>
        <Grid.RowDefinitions>
            <RowDefinition Height="55"/>   <!-- Header -->
            <RowDefinition Height="45"/>   <!-- Tabs -->
            <RowDefinition Height="*"/>    <!-- Content -->
            <RowDefinition Height="36"/>   <!-- Status bar -->
        </Grid.RowDefinitions>

        <!-- HEADER -->
        <Border Grid.Row="0" Background="#12121F">
            <Grid Margin="20,0">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>
                <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                    <TextBlock Text="[M]" FontSize="22" Margin="0,0,10,0" VerticalAlignment="Center"/>
                    <StackPanel VerticalAlignment="Center">
                        <TextBlock Text="MKU-W11 Manager" Foreground="White" FontSize="16" FontWeight="Bold"/>
                        <TextBlock Text="Menedzer Kont Lokalnych Windows 11" Foreground="#6B7280" FontSize="10"/>
                    </StackPanel>
                </StackPanel>
                <StackPanel Grid.Column="1" Orientation="Horizontal" VerticalAlignment="Center" Margin="0,0,0,0">
                    <Border Background="#1F2937" CornerRadius="5" Padding="10,4" Margin="0,0,8,0">
                        <TextBlock x:Name="CounterLabel" Text="Kont: 0" Foreground="#A0A0B8" FontSize="11"/>
                    </Border>
                    <Button x:Name="BtnExecute" Content="WYKONAJ W PS" Style="{StaticResource BtnSuccess}" Margin="0,0,8,0"/>
                    <Button x:Name="BtnSaveScript" Content="Zapisz .ps1" Style="{StaticResource BtnSecondary}"/>
                </StackPanel>
            </Grid>
        </Border>

        <!-- TABS -->
        <Border Grid.Row="1" Background="#12121F" BorderBrush="#2D2D44" BorderThickness="0,0,0,1">
            <StackPanel Orientation="Horizontal" Margin="12,0">
                <Button x:Name="TabDodaj"    Content="+ Dodaj konta"    Style="{StaticResource TabBtnStyle}"/>
                <Button x:Name="TabHasla"    Content="[K]  Zmien hasla"    Style="{StaticResource TabBtnStyle}"/>
                <Button x:Name="TabUsun"     Content="[D]  Usun konta"     Style="{StaticResource TabBtnStyle}"/>
                <Button x:Name="TabImport"   Content="= Import CSV"     Style="{StaticResource TabBtnStyle}"/>
                <Button x:Name="TabGPO"      Content="! Zasady GPO"     Style="{StaticResource TabBtnStyle}"/>
                <Button x:Name="TabDiag"     Content="* Diagnostyka"    Style="{StaticResource TabBtnStyle}"/>
                <Button x:Name="TabConfig"   Content="[C] Konfiguracja"   Style="{StaticResource TabBtnStyle}"/>
                <Button x:Name="TabSzybkie"  Content="[>>] Szybkie" Style="{StaticResource TabBtnStyle}"/>
                <Button x:Name="TabApps"     Content="[A] Aplikacje"      Style="{StaticResource TabBtnStyle}"/>
                <Button x:Name="TabLog"      Content="[H] Historia"       Style="{StaticResource TabBtnStyle}"/>
                <Button x:Name="TabLista"    Content="= Lista kont"     Style="{StaticResource TabBtnStyle}"/>
            </StackPanel>
        </Border>

        <!-- CONTENT AREA -->
        <Grid Grid.Row="2" Margin="16,12,16,8">

            <!-- ========== PANEL: DODAJ KONTA ========== -->
            <Grid x:Name="PanelDodaj">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="320"/>
                    <ColumnDefinition Width="*"/>
                </Grid.ColumnDefinitions>

                <!-- Formularz -->
                <Border Background="#12121F" CornerRadius="8" Padding="16" Margin="0,0,10,0">
                    <ScrollViewer VerticalScrollBarVisibility="Auto">
                        <StackPanel>
                            <TextBlock Text="Dodaj nowe konto" Foreground="White" FontSize="14" FontWeight="SemiBold" Margin="0,0,0,14"/>

                            <TextBlock Text="Nazwa konta (login) *" Style="{StaticResource LabelStyle}"/>
                            <TextBox x:Name="AddUsername" Style="{StaticResource InputStyle}" Margin="0,0,0,10" ToolTip="Tylko litery, cyfry, kropka, myslnik, podkreslenie"/>

                            <TextBlock Text="Imie i nazwisko (opcjonalnie)" Style="{StaticResource LabelStyle}"/>
                            <TextBox x:Name="AddFullname" Style="{StaticResource InputStyle}" Margin="0,0,0,10"/>

                            <TextBlock Text="Opis konta (opcjonalnie)" Style="{StaticResource LabelStyle}"/>
                            <TextBox x:Name="AddDescription" Style="{StaticResource InputStyle}" Margin="0,0,0,10"/>

                            <TextBlock Text="Haslo *" Style="{StaticResource LabelStyle}"/>
                            <Grid Margin="0,0,0,4">
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="Auto"/>
                                </Grid.ColumnDefinitions>
                                <TextBox x:Name="AddPassword" Style="{StaticResource InputStyle}"/>
                                <Button x:Name="BtnGenPwd" Grid.Column="1" Content="[R]" Style="{StaticResource BtnSecondary}"
                                        Width="30" Height="30" Margin="4,0,0,0" ToolTip="Generuj losowe haslo"/>
                            </Grid>
                            <TextBlock x:Name="AddPwdStrength" Text="" FontSize="10" Margin="0,0,0,8"/>

                            <TextBlock Text="Grupa docelowa" Style="{StaticResource LabelStyle}"/>
                            <ComboBox x:Name="AddGroup" Style="{StaticResource ComboStyle}" Margin="0,0,0,12">
                                <ComboBoxItem Content="Uzytkownicy" IsSelected="True"/>
                                <ComboBoxItem Content="Administratorzy"/>
                                <ComboBoxItem Content="Uczniowie"/>
                                <ComboBoxItem Content="Nauczyciele"/>
                            </ComboBox>

                            <TextBlock Text="Grudzien ustawien" Style="{StaticResource LabelStyle}"/>
                            <CheckBox x:Name="AddPwdExpired"    Style="{StaticResource CheckStyle}" Content="Wymus zmiane hasla przy 1. logowaniu" Margin="0,4,0,4"/>
                            <CheckBox x:Name="AddCannotChangePwd" Style="{StaticResource CheckStyle}" Content="Blokuj samodzielna zmiane hasla" Margin="0,0,0,4"/>
                            <CheckBox x:Name="AddAccountEnabled" Style="{StaticResource CheckStyle}" Content="Konto aktywne" IsChecked="True" Margin="0,0,0,12"/>

                            <Button x:Name="BtnAddAccount" Content="[+]  Dodaj do listy" Style="{StaticResource BtnPrimary}" Height="36" Margin="0,4,0,0"/>
                        </StackPanel>
                    </ScrollViewer>
                </Border>

                <!-- Generator masowy -->
                <Border Grid.Column="1" Background="#12121F" CornerRadius="8" Padding="16">
                    <Grid>
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="*"/>
                        </Grid.RowDefinitions>
                        <TextBlock Text="Generator masowy (seryjny)" Foreground="White" FontSize="14" FontWeight="SemiBold" Margin="0,0,0,14"/>

                        <Grid Grid.Row="1">
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition Width="*"/>
                                <ColumnDefinition Width="*"/>
                            </Grid.ColumnDefinitions>
                            <StackPanel Margin="0,0,8,0">
                                <TextBlock Text="Prefiks nazwy konta" Style="{StaticResource LabelStyle}"/>
                                <TextBox x:Name="GenPrefix" Text="uczen" Style="{StaticResource InputStyle}" Margin="0,0,0,10"/>

                                <TextBlock Text="Numer startowy" Style="{StaticResource LabelStyle}"/>
                                <TextBox x:Name="GenStart" Text="1" Style="{StaticResource InputStyle}" Margin="0,0,0,10"/>

                                <TextBlock Text="Liczba kont" Style="{StaticResource LabelStyle}"/>
                                <TextBox x:Name="GenCount" Text="15" Style="{StaticResource InputStyle}" Margin="0,0,0,10"/>

                                <TextBlock Text="Cyfry w numerze (np. 2 -> uczen01)" Style="{StaticResource LabelStyle}"/>
                                <TextBox x:Name="GenDigits" Text="2" Style="{StaticResource InputStyle}" Margin="0,0,0,10"/>

                                <TextBlock Text="Prefiks pelnej nazwy (opcja)" Style="{StaticResource LabelStyle}"/>
                                <TextBox x:Name="GenFullnamePrefix" Text="Uczen pracowni" Style="{StaticResource InputStyle}" Margin="0,0,0,10"/>

                                <TextBlock Text="Grupa" Style="{StaticResource LabelStyle}"/>
                                <ComboBox x:Name="GenGroup" Style="{StaticResource ComboStyle}" Margin="0,0,0,10">
                                    <ComboBoxItem Content="Uzytkownicy" IsSelected="True"/>
                                    <ComboBoxItem Content="Administratorzy"/>
                                    <ComboBoxItem Content="Uczniowie"/>
                                    <ComboBoxItem Content="Nauczyciele"/>
                                </ComboBox>
                            </StackPanel>

                            <StackPanel Grid.Column="1" Margin="8,0,0,0">

                                <!-- PROFIL HASLA -->
                                <TextBlock Text="Profil hasla" Foreground="#9CA3AF" FontSize="11" Margin="0,0,0,6"/>
                                <ComboBox x:Name="GenPwdProfile" Style="{StaticResource ComboStyle}" Margin="0,0,0,10">
                                    <ComboBoxItem Content="Wlasny (ustaw ponizej)" IsSelected="True"/>
                                    <ComboBoxItem Content="Klasy 1-3 (proste, krotkie)"/>
                                    <ComboBoxItem Content="Klasy 4-8 (srednie)"/>
                                    <ComboBoxItem Content="Nauczyciele (silne)"/>
                                </ComboBox>

                                <!-- ZNAKI -->
                                <TextBlock Text="Znaki w hasle" Foreground="#9CA3AF" FontSize="11" Margin="0,0,0,6"/>
                                <CheckBox x:Name="GenPwdUpper"   Style="{StaticResource CheckStyle}" Content="Wielkie litery (A-Z)" IsChecked="True" Margin="0,0,0,4"/>
                                <CheckBox x:Name="GenPwdLower"   Style="{StaticResource CheckStyle}" Content="Male litery (a-z)"    IsChecked="True" Margin="0,0,0,4"/>
                                <CheckBox x:Name="GenPwdNumbers" Style="{StaticResource CheckStyle}" Content="Cyfry (0-9)"           IsChecked="True" Margin="0,0,0,4"/>
                                <CheckBox x:Name="GenPwdSymbols" Style="{StaticResource CheckStyle}" Content="Symbole (!#...)"       Margin="0,0,0,8"/>

                                <!-- DLUGOSC -->
                                <TextBlock Text="Dlugosc hasla" Style="{StaticResource LabelStyle}"/>
                                <TextBox x:Name="GenPwdLen" Text="10" Style="{StaticResource InputStyle}" Margin="0,0,0,8"/>

                                <!-- STALE HASLO -->
                                <CheckBox x:Name="GenUseSamePassword" Style="{StaticResource CheckStyle}"
                                          Content="Takie samo haslo dla wszystkich" Margin="0,0,0,4"/>
                                <Grid Margin="0,0,0,12">
                                    <Grid.ColumnDefinitions>
                                        <ColumnDefinition Width="*"/>
                                        <ColumnDefinition Width="Auto"/>
                                    </Grid.ColumnDefinitions>
                                    <TextBox x:Name="GenSamePassword" Style="{StaticResource InputStyle}"
                                             IsEnabled="False"/>
                                    <Button x:Name="BtnGenSamePwd" Grid.Column="1" Content="[R]"
                                            Style="{StaticResource BtnSecondary}" Width="30" Height="30"
                                            Margin="4,0,0,0" IsEnabled="False"/>
                                </Grid>

                                <!-- OPCJE KONT -->
                                <TextBlock Text="Opcje kont" Foreground="#9CA3AF" FontSize="11" Margin="0,0,0,6"/>
                                <CheckBox x:Name="GenPwdExpired"   Style="{StaticResource CheckStyle}" Content="Wymus zmiane hasla" IsChecked="True" Margin="0,0,0,4"/>
                                <CheckBox x:Name="GenCannotChange" Style="{StaticResource CheckStyle}" Content="Blokuj zmiane hasla" Margin="0,0,0,4"/>
                                <CheckBox x:Name="GenEnabled"      Style="{StaticResource CheckStyle}" Content="Konta aktywne" IsChecked="True" Margin="0,0,0,12"/>

                                <Button x:Name="BtnGenerate" Content="[*]  Generuj konta" Style="{StaticResource BtnPrimary}" Height="36"/>
                                <TextBlock x:Name="GenPreview" Text="" Foreground="#9CA3AF" FontSize="10" Margin="0,8,0,0" TextWrapping="Wrap"/>
                            </StackPanel>
                        </Grid>
                    </Grid>
                </Border>
            </Grid>

            <!-- ========== PANEL: ZMIEN HASLA ========== -->
            <Grid x:Name="PanelHasla" Visibility="Collapsed">
                <Grid.RowDefinitions>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="*"/>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                </Grid.RowDefinitions>

                <!-- Toolbar -->
                <StackPanel Orientation="Horizontal" Margin="0,0,0,10">
                    <TextBlock Text="Zmiana hasel - wybierz konta z listy systemu" Foreground="White" FontSize="14" FontWeight="SemiBold" VerticalAlignment="Center" Margin="0,0,20,0"/>
                    <Button x:Name="BtnRefreshUsersChg" Content="[O] Odswierz liste" Style="{StaticResource BtnSecondary}" Height="30" Padding="12,5"/>
                </StackPanel>

                <!-- Ustawienia nowego hasla -->
                <Border Grid.Row="1" Background="#12121F" CornerRadius="8" Padding="14" Margin="0,0,0,10">
                    <Grid>
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="220"/>
                            <ColumnDefinition Width="Auto"/>
                            <ColumnDefinition Width="*"/>
                        </Grid.ColumnDefinitions>

                        <!-- Haslo -->
                        <StackPanel>
                            <TextBlock Text="Nowe haslo dla zaznaczonych kont" Style="{StaticResource LabelStyle}"/>
                            <Grid>
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="Auto"/>
                                </Grid.ColumnDefinitions>
                                <TextBox x:Name="ChgPassword" Style="{StaticResource InputStyle}"/>
                                <Button x:Name="BtnChgGenPwd" Grid.Column="1" Content="[R]" Style="{StaticResource BtnSecondary}"
                                        Width="30" Height="30" Margin="4,0,0,0" ToolTip="Generuj losowe haslo"/>
                            </Grid>
                            <TextBlock x:Name="ChgPwdStrength" Text="" FontSize="10" Margin="0,3,0,0"/>
                        </StackPanel>

                        <Border Grid.Column="1" Width="1" Background="#2D2D44" Margin="14,0"/>

                        <!-- Flagi -->
                        <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center">
                            <CheckBox x:Name="ChgPwdExpired"   Style="{StaticResource CheckStyle}" Content="Wymus zmiane przy logowaniu" Margin="0,0,16,0"/>
                            <CheckBox x:Name="ChgCannotChange" Style="{StaticResource CheckStyle}" Content="Blokuj zmiane hasla"         Margin="0,0,16,0"/>
                            <CheckBox x:Name="ChgEnabled"      Style="{StaticResource CheckStyle}" Content="Konto aktywne" IsChecked="True"/>
                        </StackPanel>
                    </Grid>
                </Border>

                <!-- Lista kont -->
                <DataGrid x:Name="ChgUserGrid" Grid.Row="2"
                          AutoGenerateColumns="False"
                          CanUserAddRows="False"
                          CanUserDeleteRows="False"
                          SelectionMode="Extended"
                          Background="#12121F"
                          Foreground="#E0E0F0"
                          RowBackground="#1A1A2E"
                          AlternatingRowBackground="#1E1E36"
                          BorderBrush="#2D2D44"
                          BorderThickness="1"
                          GridLinesVisibility="Horizontal"
                          HorizontalGridLinesBrush="#2D2D44"
                          HeadersVisibility="Column"
                          FontSize="12">
                    <DataGrid.ColumnHeaderStyle>
                        <Style TargetType="DataGridColumnHeader">
                            <Setter Property="Background" Value="#12121F"/>
                            <Setter Property="Foreground" Value="#9CA3AF"/>
                            <Setter Property="FontWeight" Value="SemiBold"/>
                            <Setter Property="FontSize" Value="11"/>
                            <Setter Property="Padding" Value="8,6"/>
                            <Setter Property="BorderBrush" Value="#2D2D44"/>
                            <Setter Property="BorderThickness" Value="0,0,0,1"/>
                        </Style>
                    </DataGrid.ColumnHeaderStyle>
                    <DataGrid.Columns>
                        <DataGridCheckBoxColumn Header="Zaznacz" Binding="{Binding Selected, UpdateSourceTrigger=PropertyChanged}" Width="60"/>
                        <DataGridTextColumn Header="Nazwa konta"   Binding="{Binding Username}"   Width="150"/>
                        <DataGridTextColumn Header="Pelna nazwa"   Binding="{Binding FullName}"   Width="160"/>
                        <DataGridTextColumn Header="Grupy"         Binding="{Binding Groups}"     Width="160"/>
                        <DataGridTextColumn Header="Ostatnie log." Binding="{Binding LastLogon}"  Width="120"/>
                        <DataGridTextColumn Header="Status konta"  Binding="{Binding StatusInfo}" Width="*"/>
                    </DataGrid.Columns>
                </DataGrid>

                <!-- Bottom bar -->
                <StackPanel Grid.Row="3" Orientation="Horizontal" Margin="0,8,0,0">
                    <Button x:Name="BtnAddChangeSelected" Content="[K] Dodaj zmiane hasla dla zaznaczonych" Style="{StaticResource BtnPrimary}" Height="32" Padding="14,5" Margin="0,0,12,0"/>
                    <TextBlock x:Name="ChgGridStatus" Text="Kliknij [Odswierz liste] aby zaladowac konta z systemu." Foreground="#6B7280" FontSize="11" VerticalAlignment="Center"/>
                </StackPanel>

                <!-- Sekcja: jedno haslo recznie (opcjonalnie) -->
                <Border Grid.Row="4" Background="#1A1A2E" CornerRadius="6" Padding="12" Margin="0,8,0,0">
                    <StackPanel>
                        <TextBlock Text="Indywidualne haslo dla jednego konta (opcjonalnie - wpisz login recznie):" Foreground="#6B7280" FontSize="10" Margin="0,0,0,6"/>
                        <StackPanel Orientation="Horizontal">
                            <TextBox x:Name="ChgUsername" Style="{StaticResource InputStyle}" Width="160" Margin="0,0,8,0"/>
                            <TextBox x:Name="ChgSinglePwd" Style="{StaticResource InputStyle}" Width="160" Margin="0,0,8,0"/>
                            <Button x:Name="BtnAddChange" Content="[K] Dodaj" Style="{StaticResource BtnSecondary}" Height="30" Padding="10,5"/>
                        </StackPanel>
                    </StackPanel>
                </Border>
            </Grid>

            <!-- ========== PANEL: USUN KONTA ========== -->
            <Grid x:Name="PanelUsun" Visibility="Collapsed">
                <Grid.RowDefinitions>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="*"/>
                    <RowDefinition Height="Auto"/>
                </Grid.RowDefinitions>

                <!-- Toolbar -->
                <StackPanel Orientation="Horizontal" Margin="0,0,0,10">
                    <TextBlock Text="Usuwanie kont - wybierz konta z listy systemu" Foreground="White" FontSize="14" FontWeight="SemiBold" VerticalAlignment="Center" Margin="0,0,20,0"/>
                    <Button x:Name="BtnRefreshUsers" Content="[O] Odswierz liste" Style="{StaticResource BtnSecondary}" Height="30" Padding="12,5" Margin="0,0,8,0"/>
                    <CheckBox x:Name="DelProfileGlobal" Style="{StaticResource CheckStyle}" Content="Usun rowniez folder profilu (C:\Users\...)" IsChecked="True" VerticalAlignment="Center"/>
                </StackPanel>

                <!-- Legenda -->
                <StackPanel Grid.Row="1" Orientation="Horizontal" Margin="0,0,0,8">
                    <Border Background="#1A2E1A" CornerRadius="3" Padding="8,3" Margin="0,0,8,0">
                        <TextBlock Text="Mozna usunac - zaznacz checkboxem" Foreground="#4ADE80" FontSize="10"/>
                    </Border>
                    <Border Background="#2E1A1A" CornerRadius="3" Padding="8,3">
                        <TextBlock Text="Chronione - nie mozna usunac (patrz powod)" Foreground="#F87171" FontSize="10"/>
                    </Border>
                </StackPanel>

                <!-- Lista kont -->
                <DataGrid x:Name="DelUserGrid" Grid.Row="2"
                          AutoGenerateColumns="False"
                          CanUserAddRows="False"
                          CanUserDeleteRows="False"
                          SelectionMode="Extended"
                          Background="#12121F"
                          Foreground="#E0E0F0"
                          RowBackground="#1A1A2E"
                          AlternatingRowBackground="#1E1E36"
                          BorderBrush="#2D2D44"
                          BorderThickness="1"
                          GridLinesVisibility="Horizontal"
                          HorizontalGridLinesBrush="#2D2D44"
                          HeadersVisibility="Column"
                          FontSize="12">
                    <DataGrid.ColumnHeaderStyle>
                        <Style TargetType="DataGridColumnHeader">
                            <Setter Property="Background" Value="#12121F"/>
                            <Setter Property="Foreground" Value="#9CA3AF"/>
                            <Setter Property="FontWeight" Value="SemiBold"/>
                            <Setter Property="FontSize" Value="11"/>
                            <Setter Property="Padding" Value="8,6"/>
                            <Setter Property="BorderBrush" Value="#2D2D44"/>
                            <Setter Property="BorderThickness" Value="0,0,0,1"/>
                        </Style>
                    </DataGrid.ColumnHeaderStyle>

                    <DataGrid.Columns>
                        <DataGridCheckBoxColumn Header="Zaznacz" Binding="{Binding Selected, UpdateSourceTrigger=PropertyChanged}" Width="60" IsReadOnly="False"/>
                        <DataGridTextColumn Header="Nazwa konta"   Binding="{Binding Username}"    Width="150"/>
                        <DataGridTextColumn Header="Pelna nazwa"   Binding="{Binding FullName}"    Width="160"/>
                        <DataGridTextColumn Header="Grupy"         Binding="{Binding Groups}"      Width="160"/>
                        <DataGridTextColumn Header="Ostatnie log." Binding="{Binding LastLogon}"   Width="120"/>
                        <DataGridTextColumn Header="Status / Powod ochrony" Binding="{Binding StatusInfo}" Width="*"/>
                    </DataGrid.Columns>
                </DataGrid>

                <!-- Bottom bar -->
                <StackPanel Grid.Row="3" Orientation="Horizontal" Margin="0,8,0,0">
                    <Button x:Name="BtnAddDeleteSelected" Content="[D] Dodaj zaznaczone do kolejki usuniecia" Style="{StaticResource BtnDanger}" Height="32" Padding="14,5" Margin="0,0,12,0"/>
                    <TextBlock x:Name="DelGridStatus" Text="Kliknij [Odswierz liste] aby zaladowac konta z systemu." Foreground="#6B7280" FontSize="11" VerticalAlignment="Center"/>
                </StackPanel>
            </Grid>

            <!-- ========== PANEL: IMPORT CSV ========== -->
            <Border x:Name="PanelImport" Visibility="Collapsed" Background="#12121F" CornerRadius="8" Padding="20">
                <Grid MaxWidth="700" HorizontalAlignment="Left">
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                    </Grid.RowDefinitions>

                    <TextBlock Text="Import z pliku CSV" Foreground="White" FontSize="14" FontWeight="SemiBold" Margin="0,0,0,12"/>

                    <Border Grid.Row="1" Background="#1F1F35" CornerRadius="6" Padding="14" Margin="0,0,0,14">
                        <StackPanel>
                            <TextBlock Foreground="#A0A0B8" FontSize="11" Margin="0,0,0,6">
                                <Run Text="Format CSV: "/>
                                <Run Text="username,password,fullname,group,action" Foreground="#7C3AED" FontFamily="Consolas"/>
                            </TextBlock>
                            <TextBlock Text="Kolumna 'action' moze miec wartosci: add, delete, change_password" Foreground="#6B7280" FontSize="10" Margin="0,0,0,4"/>
                            <TextBlock Text="Przyklad:" Foreground="#9CA3AF" FontSize="10" Margin="0,4,0,2"/>
                            <TextBlock FontFamily="Consolas" FontSize="10" Foreground="#7C3AED" Margin="0,0,0,2">uczen01,Haslo123,Uczen 1,Uczniowie,add</TextBlock>
                            <TextBlock FontFamily="Consolas" FontSize="10" Foreground="#7C3AED" Margin="0,0,0,2">uczen02,NoweHaslo,,,change_password</TextBlock>
                            <TextBlock FontFamily="Consolas" FontSize="10" Foreground="#7C3AED">stary_user,,,, delete</TextBlock>
                        </StackPanel>
                    </Border>

                    <StackPanel Grid.Row="2" Orientation="Horizontal" Margin="0,0,0,12">
                        <Button x:Name="BtnBrowseCSV" Content="[F]  Wybierz plik CSV" Style="{StaticResource BtnPrimary}" Height="36" Margin="0,0,10,0"/>
                        <TextBlock x:Name="CsvFilePath" Text="Nie wybrano pliku" Foreground="#6B7280" FontSize="11" VerticalAlignment="Center"/>
                    </StackPanel>

                    <StackPanel Grid.Row="3">
                        <TextBlock Text="lub wklej tresc CSV bezposrednio:" Foreground="#9CA3AF" FontSize="11" Margin="0,0,0,6"/>
                        <TextBox x:Name="CsvPasteText" Style="{StaticResource InputStyle}" Height="120"
                                 AcceptsReturn="True" TextWrapping="NoWrap" VerticalScrollBarVisibility="Auto"
                                 HorizontalScrollBarVisibility="Auto" VerticalContentAlignment="Top" Padding="8"
                                 FontFamily="Consolas" FontSize="11"/>
                        <Button x:Name="BtnImportCSV" Content="[I]  Importuj konta z CSV" Style="{StaticResource BtnSuccess}" Height="36" HorizontalAlignment="Left" Margin="0,10,0,0" Padding="20,7"/>
                    </StackPanel>
                </Grid>
            </Border>

            <!-- ========== PANEL: LISTA KONT ========== -->
            <!-- ========== PANEL: ZASADY GPO ========== -->
            <Grid x:Name="PanelGPO" Visibility="Collapsed">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="300"/>
                    <ColumnDefinition Width="*"/>
                </Grid.ColumnDefinitions>

                <!-- Lewa kolumna: wybor konta + przyciski -->
                <Border Background="#12121F" CornerRadius="8" Padding="16" Margin="0,0,10,0">
                    <Grid>
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="*"/>
                            <RowDefinition Height="Auto"/>
                        </Grid.RowDefinitions>

                        <TextBlock Text="Wybierz konto" Foreground="White" FontSize="13" FontWeight="SemiBold" Margin="0,0,0,10"/>

                        <StackPanel Grid.Row="1" Margin="0,0,0,10">
                            <Button x:Name="BtnGPORefresh" Content="[O] Odswierz liste kont" Style="{StaticResource BtnSecondary}" Height="30" Margin="0,0,0,8"/>
                            <TextBlock Text="Kliknij konto aby zaladowac jego aktualne zasady:" Style="{StaticResource LabelStyle}"/>
                        </StackPanel>

                        <ListBox x:Name="GPOUserList" Grid.Row="2"
                                 Background="#0D0D1A" Foreground="#E0E0F0"
                                 BorderBrush="#2D2D44" BorderThickness="1"
                                 FontSize="12" Padding="4">
                            <ListBox.ItemTemplate>
                                <DataTemplate>
                                    <StackPanel Margin="4,3">
                                        <TextBlock Text="{Binding Username}" FontWeight="SemiBold"/>
                                        <TextBlock Text="{Binding StatusInfo}" Foreground="#6B7280" FontSize="10"/>
                                    </StackPanel>
                                </DataTemplate>
                            </ListBox.ItemTemplate>
                        </ListBox>

                        <StackPanel Grid.Row="3" Margin="0,10,0,0">
                            <Button x:Name="BtnGPOApply"      Content="[>] ZASTOSUJ na tym PC"    Style="{StaticResource BtnSuccess}"   Height="34" Margin="0,0,0,6"/>
                            <Button x:Name="BtnGPOSaveScript" Content="[S] Zapisz skrypt .ps1"    Style="{StaticResource BtnSecondary}" Height="30"/>
                        </StackPanel>
                    </Grid>
                </Border>

                <!-- Prawa kolumna: checkboxy zasad -->
                <Border Grid.Column="1" Background="#12121F" CornerRadius="8" Padding="16">
                    <ScrollViewer VerticalScrollBarVisibility="Auto">
                        <StackPanel>
                            <TextBlock x:Name="GPOCurrentUser" Text="Wybierz konto z listy po lewej"
                                       Foreground="#7C3AED" FontSize="13" FontWeight="SemiBold" Margin="0,0,0,14"/>

                            <!-- Sekcja: Sklep i aplikacje -->
                            <Border Background="#1A1A2E" CornerRadius="6" Padding="12" Margin="0,0,0,10">
                                <StackPanel>
                                    <TextBlock Text="Sklep i aplikacje" Foreground="#9CA3AF" FontSize="11" FontWeight="SemiBold" Margin="0,0,0,8"/>
                                    <CheckBox x:Name="GPO_BlockStore"      Style="{StaticResource CheckStyle}" Content="Zablokuj Microsoft Store"                    Margin="0,0,0,5"/>
                                    <CheckBox x:Name="GPO_BlockInstall"    Style="{StaticResource CheckStyle}" Content="Zablokuj instalowanie programow przez MSI"    Margin="0,0,0,5"/>
                                    <CheckBox x:Name="GPO_BlockWinUpdate"  Style="{StaticResource CheckStyle}" Content="Zablokuj reczne uruchamianie Windows Update"  Margin="0,0,0,0"/>
                                </StackPanel>
                            </Border>

                            <!-- Sekcja: System -->
                            <Border Background="#1A1A2E" CornerRadius="6" Padding="12" Margin="0,0,0,10">
                                <StackPanel>
                                    <TextBlock Text="Dostep do systemu" Foreground="#9CA3AF" FontSize="11" FontWeight="SemiBold" Margin="0,0,0,8"/>
                                    <CheckBox x:Name="GPO_BlockControlPanel" Style="{StaticResource CheckStyle}" Content="Zablokuj Panel sterowania i Ustawienia"   Margin="0,0,0,5"/>
                                    <CheckBox x:Name="GPO_BlockTaskManager"  Style="{StaticResource CheckStyle}" Content="Zablokuj Task Manager"                    Margin="0,0,0,5"/>
                                    <CheckBox x:Name="GPO_BlockCMD"          Style="{StaticResource CheckStyle}" Content="Zablokuj CMD i PowerShell"                Margin="0,0,0,5"/>
                                    <CheckBox x:Name="GPO_BlockRegedit"      Style="{StaticResource CheckStyle}" Content="Zablokuj Edytor rejestru (regedit)"       Margin="0,0,0,0"/>
                                </StackPanel>
                            </Border>

                            <!-- Sekcja: Przegladarka -->
                            <Border Background="#1A1A2E" CornerRadius="6" Padding="12" Margin="0,0,0,10">
                                <StackPanel>
                                    <TextBlock Text="Microsoft Edge" Foreground="#9CA3AF" FontSize="11" FontWeight="SemiBold" Margin="0,0,0,8"/>
                                    <CheckBox x:Name="GPO_EdgeSmartScreen"   Style="{StaticResource CheckStyle}" Content="Wymus SmartScreen (blokuj niebezpieczne strony)"  Margin="0,0,0,5"/>
                                    <CheckBox x:Name="GPO_EdgeLockSearch"    Style="{StaticResource CheckStyle}" Content="Zablokuj zmiane domyslnej wyszukiwarki"           Margin="0,0,0,5"/>
                                    <CheckBox x:Name="GPO_EdgeNoExtensions"  Style="{StaticResource CheckStyle}" Content="Zablokuj instalowanie rozszerzen"                 Margin="0,0,0,5"/>
                                    <CheckBox x:Name="GPO_EdgeSafeSearch"    Style="{StaticResource CheckStyle}" Content="Wymus SafeSearch (Bing - filtruj wyniki)"         Margin="0,0,0,0"/>
                                </StackPanel>
                            </Border>

                            <!-- Sekcja: Nosniki i pliki -->
                            <Border Background="#1A1A2E" CornerRadius="6" Padding="12" Margin="0,0,0,10">
                                <StackPanel>
                                    <TextBlock Text="Nosniki i pliki" Foreground="#9CA3AF" FontSize="11" FontWeight="SemiBold" Margin="0,0,0,8"/>
                                    <CheckBox x:Name="GPO_BlockUSB"          Style="{StaticResource CheckStyle}" Content="Zablokuj zapis na pendrive USB"              Margin="0,0,0,5"/>
                                    <CheckBox x:Name="GPO_HideNetDrives"     Style="{StaticResource CheckStyle}" Content="Ukryj dyski sieciowe w Eksploratorze"        Margin="0,0,0,0"/>
                                </StackPanel>
                            </Border>

                            <!-- Sekcja: Pulpit -->
                            <Border Background="#1A1A2E" CornerRadius="6" Padding="12" Margin="0,0,0,4">
                                <StackPanel>
                                    <TextBlock Text="Pulpit i interfejs" Foreground="#9CA3AF" FontSize="11" FontWeight="SemiBold" Margin="0,0,0,8"/>
                                    <CheckBox x:Name="GPO_NoDesktopChange"   Style="{StaticResource CheckStyle}" Content="Zablokuj zmiane tapety i motywu"             Margin="0,0,0,5"/>
                                    <CheckBox x:Name="GPO_NoRightClickDesktop" Style="{StaticResource CheckStyle}" Content="Zablokuj menu kontekstowe na pulpicie"     Margin="0,0,0,0"/>
                                </StackPanel>
                            </Border>

                            <!-- Sekcja: Programy -->
                            <Border Background="#1A1A2E" CornerRadius="6" Padding="12" Margin="0,0,0,10">
                                <StackPanel>
                                    <TextBlock Text="Programy - widocznosc i blokady" Foreground="#9CA3AF" FontSize="11" FontWeight="SemiBold" Margin="0,0,0,8"/>

                                    <!-- Udostepnij programy admina -->
                                    <TextBlock Text="Udostepnij skroty programow dla tego konta:" Style="{StaticResource LabelStyle}" Margin="0,0,0,4"/>
                                    <StackPanel Orientation="Horizontal" Margin="0,0,0,10">
                                        <Button x:Name="BtnLoadInstalledApps" Content="[O] Zaladuj zainstalowane programy" Style="{StaticResource BtnSecondary}" Height="28" Padding="10,4" Margin="0,0,8,0"/>
                                        <Button x:Name="BtnShareSelected"     Content="[+] Udostepnij zaznaczone"         Style="{StaticResource BtnSuccess}"   Height="28" Padding="10,4"/>
                                    </StackPanel>

                                    <!-- Lista programow -->
                                    <Border Background="#12121F" CornerRadius="4" Height="130" Margin="0,0,0,10">
                                        <DataGrid x:Name="AppListGrid"
                                                  AutoGenerateColumns="False" CanUserAddRows="False" CanUserDeleteRows="False"
                                                  Background="#12121F" Foreground="#E0E0F0" RowBackground="#12121F"
                                                  AlternatingRowBackground="#1A1A2E" BorderThickness="0"
                                                  GridLinesVisibility="Horizontal" HorizontalGridLinesBrush="#2D2D44"
                                                  HeadersVisibility="Column" FontSize="11" SelectionMode="Extended">
                                            <DataGrid.ColumnHeaderStyle>
                                                <Style TargetType="DataGridColumnHeader">
                                                    <Setter Property="Background" Value="#0D0D1A"/>
                                                    <Setter Property="Foreground" Value="#9CA3AF"/>
                                                    <Setter Property="Padding" Value="6,4"/>
                                                    <Setter Property="BorderBrush" Value="#2D2D44"/>
                                                    <Setter Property="BorderThickness" Value="0,0,0,1"/>
                                                </Style>
                                            </DataGrid.ColumnHeaderStyle>
                                            <DataGrid.Columns>
                                                <DataGridCheckBoxColumn Header="Wybierz" Binding="{Binding Selected, UpdateSourceTrigger=PropertyChanged}" Width="55"/>
                                                <DataGridTextColumn Header="Nazwa programu"  Binding="{Binding Name}"      Width="*"/>
                                                <DataGridTextColumn Header="Wydawca"         Binding="{Binding Publisher}" Width="140"/>
                                                <DataGridTextColumn Header="Sciezka .exe"    Binding="{Binding ExePath}"   Width="200"/>
                                                <DataGridTextColumn Header="Status"          Binding="{Binding Status}"    Width="100"/>
                                            </DataGrid.Columns>
                                        </DataGrid>
                                    </Border>

                                    <!-- Tryb blokowania -->
                                    <TextBlock Text="Blokowanie uruchamiania programow (AppLocker / SRP):" Style="{StaticResource LabelStyle}" Margin="0,0,0,6"/>
                                    <StackPanel Orientation="Horizontal" Margin="0,0,0,6">
                                        <RadioButton x:Name="AppModeBlacklist" GroupName="AppMode" Content="Czarna lista (blokuj zaznaczone)" IsChecked="True"
                                                     Foreground="#C0C0D8" FontSize="11" Margin="0,0,16,0" VerticalContentAlignment="Center"/>
                                        <RadioButton x:Name="AppModeWhitelist" GroupName="AppMode" Content="Biala lista (tylko zaznaczone dozwolone)"
                                                     Foreground="#C0C0D8" FontSize="11" VerticalContentAlignment="Center"/>
                                    </StackPanel>
                                    <StackPanel Orientation="Horizontal">
                                        <Button x:Name="BtnApplyAppRules"  Content="[>] Zastosuj reguly AppLocker" Style="{StaticResource BtnDanger}"    Height="28" Padding="10,4" Margin="0,0,8,0"/>
                                        <Button x:Name="BtnSaveAppScript"  Content="[S] Zapisz skrypt .ps1"        Style="{StaticResource BtnSecondary}" Height="28" Padding="10,4" Margin="0,0,8,0"/>
                                        <Button x:Name="BtnClearAppRules"  Content="[X] Usun wszystkie reguly"     Style="{StaticResource BtnSecondary}" Height="28" Padding="10,4"/>
                                    </StackPanel>
                                    <TextBlock x:Name="AppStatusLabel" Text="" Foreground="#6B7280" FontSize="10" Margin="0,5,0,0" TextWrapping="Wrap"/>
                                </StackPanel>
                            </Border>

                            <!-- Sekcja: UAC i uprawnienia -->
                            <Border Background="#1A1A2E" CornerRadius="6" Padding="12" Margin="0,0,0,10">
                                <StackPanel>
                                    <TextBlock Text="UAC i uprawnienia instalowania" Foreground="#9CA3AF" FontSize="11" FontWeight="SemiBold" Margin="0,0,0,8"/>
                                    <TextBlock TextWrapping="Wrap" Foreground="#6B7280" FontSize="10" Margin="0,0,0,8">
                                        <Run Text="Sposob B: "/>
                                        <Run Text="uzytkownik moze zatwierdzac podwyzszenie uprawnien klikajac OK (bez wpisywania hasla admina). Nie dostaje pelnych uprawnien admina." Foreground="#9CA3AF"/>
                                    </TextBlock>
                                    <CheckBox x:Name="UAC_AllowElevate"     Style="{StaticResource CheckStyle}" Content="Zezwol na instalowanie bez hasla admina (kliknij OK)"         Margin="0,0,0,5"/>
                                    <CheckBox x:Name="UAC_InstallerDetect"  Style="{StaticResource CheckStyle}" Content="Wykrywaj instalatory i automatycznie pytaj o zgode"           Margin="0,0,0,5"/>
                                    <CheckBox x:Name="UAC_NoSecureDesktop"  Style="{StaticResource CheckStyle}" Content="Wylacz Secure Desktop (brak przyciemnienia ekranu przy UAC)"  Margin="0,0,0,10"/>
                                    <StackPanel Orientation="Horizontal">
                                        <Button x:Name="BtnApplyUAC"     Content="[>] Zastosuj ustawienia UAC" Style="{StaticResource BtnPrimary}"   Height="28" Padding="10,4" Margin="0,0,8,0"/>
                                        <Button x:Name="BtnSaveUACScript" Content="[S] Zapisz skrypt .ps1"     Style="{StaticResource BtnSecondary}" Height="28" Padding="10,4"/>
                                    </StackPanel>
                                    <TextBlock x:Name="UACStatusLabel" Text="" Foreground="#6B7280" FontSize="10" Margin="0,5,0,0" TextWrapping="Wrap"/>
                                </StackPanel>
                            </Border>

                            <TextBlock x:Name="GPOStatusLabel" Text="" Foreground="#6B7280" FontSize="10" Margin="0,6,0,0" TextWrapping="Wrap"/>
                        </StackPanel>
                    </ScrollViewer>
                </Border>
            </Grid>

            <!-- ========== PANEL: DIAGNOSTYKA ========== -->
            <Grid x:Name="PanelDiag" Visibility="Collapsed">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="*"/>
                </Grid.ColumnDefinitions>
                <Grid.RowDefinitions>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="*"/>
                </Grid.RowDefinitions>

                <StackPanel Orientation="Horizontal" Grid.ColumnSpan="2" Margin="0,0,0,10">
                    <TextBlock Text="Diagnostyka systemu" Foreground="White" FontSize="14" FontWeight="SemiBold" VerticalAlignment="Center" Margin="0,0,16,0"/>
                    <Button x:Name="BtnDiagRefresh" Content="[O] Odswierz" Style="{StaticResource BtnSecondary}" Height="30" Padding="12,5" Margin="0,0,8,0"/>
                    <Button x:Name="BtnDiagExport"  Content="[S] Eksportuj raport" Style="{StaticResource BtnSecondary}" Height="30" Padding="12,5"/>
                </StackPanel>

                <!-- Lewa: info o PC -->
                <Border Grid.Row="1" Grid.Column="0" Background="#12121F" CornerRadius="8" Padding="16" Margin="0,0,8,0">
                    <ScrollViewer VerticalScrollBarVisibility="Auto">
                        <StackPanel>
                            <TextBlock Text="Informacje o komputerze" Foreground="#9CA3AF" FontSize="11" FontWeight="SemiBold" Margin="0,0,0,10"/>
                            <TextBox x:Name="DiagInfoText" Background="Transparent" Foreground="#E0E0F0"
                                     BorderThickness="0" IsReadOnly="True" TextWrapping="Wrap"
                                     FontFamily="Consolas" FontSize="11" AcceptsReturn="True"/>
                        </StackPanel>
                    </ScrollViewer>
                </Border>

                <!-- Prawa: konta + status uslug -->
                <Border Grid.Row="1" Grid.Column="1" Background="#12121F" CornerRadius="8" Padding="16" Margin="8,0,0,0">
                    <Grid>
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="*"/>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="120"/>
                        </Grid.RowDefinitions>
                        <TextBlock Text="Konta lokalne - ostatnie logowanie" Foreground="#9CA3AF" FontSize="11" FontWeight="SemiBold" Margin="0,0,0,8"/>
                        <DataGrid x:Name="DiagUsersGrid" Grid.Row="1"
                                  AutoGenerateColumns="False" CanUserAddRows="False" IsReadOnly="True"
                                  Background="#12121F" Foreground="#E0E0F0" RowBackground="#1A1A2E"
                                  AlternatingRowBackground="#1E1E36" BorderBrush="#2D2D44" BorderThickness="1"
                                  GridLinesVisibility="Horizontal" HorizontalGridLinesBrush="#2D2D44"
                                  HeadersVisibility="Column" FontSize="11">
                            <DataGrid.ColumnHeaderStyle>
                                <Style TargetType="DataGridColumnHeader">
                                    <Setter Property="Background" Value="#0D0D1A"/>
                                    <Setter Property="Foreground" Value="#9CA3AF"/>
                                    <Setter Property="Padding" Value="6,4"/>
                                    <Setter Property="BorderBrush" Value="#2D2D44"/>
                                    <Setter Property="BorderThickness" Value="0,0,0,1"/>
                                </Style>
                            </DataGrid.ColumnHeaderStyle>
                            <DataGrid.Columns>
                                <DataGridTextColumn Header="Konto"        Binding="{Binding Username}"   Width="120"/>
                                <DataGridTextColumn Header="Ostatnie log." Binding="{Binding LastLogon}"  Width="130"/>
                                <DataGridTextColumn Header="Status"        Binding="{Binding Status}"     Width="*"/>
                            </DataGrid.Columns>
                        </DataGrid>
                        <TextBlock Grid.Row="2" Text="Status uslug systemowych" Foreground="#9CA3AF" FontSize="11" FontWeight="SemiBold" Margin="0,10,0,6"/>
                        <TextBox x:Name="DiagServicesText" Grid.Row="3"
                                 Background="#0D0D1A" Foreground="#E0E0F0" BorderBrush="#2D2D44" BorderThickness="1"
                                 IsReadOnly="True" TextWrapping="Wrap" FontFamily="Consolas" FontSize="10"
                                 AcceptsReturn="True" VerticalScrollBarVisibility="Auto" Padding="8"/>
                    </Grid>
                </Border>
            </Grid>

            <!-- ========== PANEL: KONFIGURACJA ========== -->
            <Grid x:Name="PanelConfig" Visibility="Collapsed">
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="*"/>
                </Grid.ColumnDefinitions>

                <!-- Lewa: nazwa komputera, strefa czasowa -->
                <Border Background="#12121F" CornerRadius="8" Padding="16" Margin="0,0,8,0">
                    <StackPanel>
                        <TextBlock Text="Konfiguracja komputera" Foreground="White" FontSize="13" FontWeight="SemiBold" Margin="0,0,0,14"/>

                        <TextBlock Text="Nazwa komputera" Style="{StaticResource LabelStyle}"/>
                        <Grid Margin="0,0,0,10">
                            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                            <TextBox x:Name="CfgComputerName" Style="{StaticResource InputStyle}"/>
                            <Button x:Name="BtnSetComputerName" Grid.Column="1" Content="Ustaw" Style="{StaticResource BtnPrimary}" Height="30" Width="60" Margin="6,0,0,0"/>
                        </Grid>

                        <TextBlock Text="Strefa czasowa" Style="{StaticResource LabelStyle}"/>
                        <Grid Margin="0,0,0,10">
                            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                            <ComboBox x:Name="CfgTimeZone" Style="{StaticResource ComboStyle}">
                                <ComboBoxItem Content="Central European Standard Time" IsSelected="True"/>
                                <ComboBoxItem Content="UTC"/>
                                <ComboBoxItem Content="W. Europe Standard Time"/>
                            </ComboBox>
                            <Button x:Name="BtnSetTimeZone" Grid.Column="1" Content="Ustaw" Style="{StaticResource BtnPrimary}" Height="30" Width="60" Margin="6,0,0,0"/>
                        </Grid>

                        <TextBlock Text="Drukarka sieciowa (UNC lub IP)" Style="{StaticResource LabelStyle}"/>
                        <Grid Margin="0,0,0,10">
                            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
                            <TextBox x:Name="CfgPrinterPath" Style="{StaticResource InputStyle}"/>
                            <Button x:Name="BtnAddPrinter" Grid.Column="1" Content="Dodaj" Style="{StaticResource BtnPrimary}" Height="30" Width="60" Margin="6,0,0,0"/>
                        </Grid>

                        <TextBlock Text="Ustawienia systemu" Foreground="#9CA3AF" FontSize="11" FontWeight="SemiBold" Margin="0,10,0,8"/>
                        <CheckBox x:Name="CfgDefenderOn"    Style="{StaticResource CheckStyle}" Content="Windows Defender wlaczony"         IsChecked="True" Margin="0,0,0,5"/>
                        <CheckBox x:Name="CfgAutoUpdate"    Style="{StaticResource CheckStyle}" Content="Automatyczne aktualizacje Windows"  IsChecked="True" Margin="0,0,0,5"/>
                        <CheckBox x:Name="CfgHibernate"     Style="{StaticResource CheckStyle}" Content="Hibernacja wlaczona"               Margin="0,0,0,5"/>
                        <CheckBox x:Name="CfgFastBoot"      Style="{StaticResource CheckStyle}" Content="Szybkie uruchamianie (Fast Boot)"   Margin="0,0,0,14"/>

                        <Button x:Name="BtnApplyConfig" Content="[>] Zastosuj konfiguracje" Style="{StaticResource BtnSuccess}" Height="36"/>
                        <TextBlock x:Name="CfgStatusLabel" Text="" Foreground="#6B7280" FontSize="10" Margin="0,6,0,0" TextWrapping="Wrap"/>

                        <!-- Sekcja Windows Update -->
                        <TextBlock Text="Windows Update - polityka aktualizacji" Foreground="#9CA3AF" FontSize="11" FontWeight="SemiBold" Margin="0,16,0,8"/>
                        <Border Background="#1A1A2E" CornerRadius="6" Padding="12">
                            <StackPanel>
                                <TextBlock Text="Tryb aktualizacji:" Style="{StaticResource LabelStyle}" Margin="0,0,0,6"/>
                                <RadioButton x:Name="WU_ModeAll"      GroupName="WUMode" Content="Wszystkie aktualizacje (domyslnie Windows)"       IsChecked="True" Foreground="#C0C0D8" FontSize="11" Margin="0,0,0,4" VerticalContentAlignment="Center"/>
                                <RadioButton x:Name="WU_ModeSecurity" GroupName="WUMode" Content="Tylko aktualizacje zabezpieczen (zalecane szkoly)" Foreground="#4ADE80" FontSize="11" Margin="0,0,0,4" VerticalContentAlignment="Center"/>
                                <RadioButton x:Name="WU_ModeOff"      GroupName="WUMode" Content="Wylacz automatyczne aktualizacje (niezalecane)"    Foreground="#FCA5A5" FontSize="11" Margin="0,0,0,10" VerticalContentAlignment="Center"/>

                                <TextBlock Text="Opcje dodatkowe:" Style="{StaticResource LabelStyle}" Margin="0,0,0,6"/>
                                <CheckBox x:Name="WU_NoRestart"    Style="{StaticResource CheckStyle}" Content="Nie restartuj automatycznie podczas lekcji (Active Hours 7:00-18:00)" IsChecked="True" Margin="0,0,0,4"/>
                                <CheckBox x:Name="WU_NoDrivers"    Style="{StaticResource CheckStyle}" Content="Nie pobieraj sterownikow przez Windows Update"                        Margin="0,0,0,4"/>
                                <CheckBox x:Name="WU_NoUpgrade"    Style="{StaticResource CheckStyle}" Content="Zablokuj uaktualnienie do nowej wersji Windows (Feature Updates)"    IsChecked="True" Margin="0,0,0,10"/>

                                <TextBlock Text="Odroczenie aktualizacji:" Style="{StaticResource LabelStyle}" Margin="0,0,0,6"/>
                                <StackPanel Orientation="Horizontal" Margin="0,0,0,10">
                                    <TextBlock Text="Aktualizacje jakosci (security) o:" Foreground="#9CA3AF" FontSize="11" VerticalAlignment="Center" Margin="0,0,8,0"/>
                                    <ComboBox x:Name="WU_DeferQuality" Style="{StaticResource ComboStyle}" Width="80" Height="26">
                                        <ComboBoxItem Content="0 dni" IsSelected="True"/>
                                        <ComboBoxItem Content="7 dni"/>
                                        <ComboBoxItem Content="14 dni"/>
                                        <ComboBoxItem Content="30 dni"/>
                                    </ComboBox>
                                </StackPanel>
                                <StackPanel Orientation="Horizontal" Margin="0,0,0,14">
                                    <TextBlock Text="Aktualizacje funkcji (upgrade) o:" Foreground="#9CA3AF" FontSize="11" VerticalAlignment="Center" Margin="0,0,8,0"/>
                                    <ComboBox x:Name="WU_DeferFeature" Style="{StaticResource ComboStyle}" Width="80" Height="26">
                                        <ComboBoxItem Content="0 dni"/>
                                        <ComboBoxItem Content="30 dni"/>
                                        <ComboBoxItem Content="90 dni"/>
                                        <ComboBoxItem Content="180 dni" IsSelected="True"/>
                                        <ComboBoxItem Content="365 dni"/>
                                    </ComboBox>
                                </StackPanel>

                                <StackPanel Orientation="Horizontal">
                                    <Button x:Name="BtnApplyWU"     Content="[>] Zastosuj politike WU"  Style="{StaticResource BtnSuccess}"   Height="30" Padding="12,5" Margin="0,0,8,0"/>
                                    <Button x:Name="BtnSaveWUScript" Content="[S] Zapisz skrypt .ps1"   Style="{StaticResource BtnSecondary}" Height="30" Padding="12,5" Margin="0,0,8,0"/>
                                    <Button x:Name="BtnReadWU"       Content="[O] Odczytaj aktualny stan" Style="{StaticResource BtnSecondary}" Height="30" Padding="12,5"/>
                                </StackPanel>
                                <TextBlock x:Name="WUStatusLabel" Text="" Foreground="#6B7280" FontSize="10" Margin="0,6,0,0" TextWrapping="Wrap"/>
                            </StackPanel>
                        </Border>
                    </StackPanel>
                </Border>

                <!-- Prawa: eksport listy kont do druku -->
                <Border Grid.Column="1" Background="#12121F" CornerRadius="8" Padding="16" Margin="8,0,0,0">
                    <StackPanel>
                        <TextBlock Text="Eksport listy kont dla nauczyciela" Foreground="White" FontSize="13" FontWeight="SemiBold" Margin="0,0,0,10"/>
                        <TextBlock TextWrapping="Wrap" Foreground="#6B7280" FontSize="11" Margin="0,0,0,12">
                            Wygeneruj liste kont z haslami gotowa do druku dla nauczyciela (CSV lub HTML).
                        </TextBlock>
                        <TextBlock Text="Zrodlo danych" Style="{StaticResource LabelStyle}"/>
                        <ComboBox x:Name="ExportSource" Style="{StaticResource ComboStyle}" Margin="0,0,0,10">
                            <ComboBoxItem Content="Z kolejki (lista kont w programie)" IsSelected="True"/>
                            <ComboBoxItem Content="Z systemu (wszystkie lokalne konta)"/>
                        </ComboBox>
                        <TextBlock Text="Format eksportu" Style="{StaticResource LabelStyle}"/>
                        <StackPanel Orientation="Horizontal" Margin="0,0,0,12">
                            <RadioButton x:Name="ExportCSV"  GroupName="ExportFmt" Content="CSV"  IsChecked="True" Foreground="#C0C0D8" FontSize="11" Margin="0,0,16,0" VerticalContentAlignment="Center"/>
                            <RadioButton x:Name="ExportHTML" GroupName="ExportFmt" Content="HTML (do druku)" Foreground="#C0C0D8" FontSize="11" VerticalContentAlignment="Center"/>
                        </StackPanel>
                        <CheckBox x:Name="ExportIncludePwd" Style="{StaticResource CheckStyle}" Content="Dolacz hasla w eksporcie" IsChecked="True" Margin="0,0,0,14"/>
                        <Button x:Name="BtnExportAccounts" Content="[S] Eksportuj liste kont" Style="{StaticResource BtnPrimary}" Height="36"/>
                        <TextBlock x:Name="ExportStatusLabel" Text="" Foreground="#6B7280" FontSize="10" Margin="0,6,0,0" TextWrapping="Wrap"/>
                    </StackPanel>
                </Border>
            </Grid>

            <!-- ========== PANEL: SZYBKIE AKCJE ========== -->
            <ScrollViewer x:Name="PanelSzybkie" Visibility="Collapsed" VerticalScrollBarVisibility="Auto">
                <StackPanel>
                    <TextBlock Text="Szybkie akcje - jednym kliknieciem" Foreground="White" FontSize="14" FontWeight="SemiBold" Margin="0,0,0,14"/>
                    <Grid>
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="*"/>
                        </Grid.ColumnDefinitions>
                        <Grid.RowDefinitions>
                            <RowDefinition Height="Auto"/>
                            <RowDefinition Height="Auto"/>
                        </Grid.RowDefinitions>

                        <!-- Karta 1 -->
                        <Border Grid.Column="0" Grid.Row="0" Background="#12121F" CornerRadius="8" Padding="16" Margin="0,0,8,8">
                            <StackPanel>
                                <TextBlock Text="[+] Przygotuj laptop dla ucznia kl.1-3" Foreground="#7C3AED" FontSize="12" FontWeight="SemiBold" Margin="0,0,0,8"/>
                                <TextBlock TextWrapping="Wrap" Foreground="#6B7280" FontSize="11" Margin="0,0,0,10">
                                    Tworzy konto, ustawia profil GPO (blokady), krotkie haslo, konto nie moze go zmienic.
                                </TextBlock>
                                <TextBlock Text="Nazwa konta (login)" Style="{StaticResource LabelStyle}"/>
                                <TextBox x:Name="Quick1Username" Style="{StaticResource InputStyle}" Margin="0,0,0,6"/>
                                <TextBlock Text="Haslo (proste)" Style="{StaticResource LabelStyle}"/>
                                <TextBox x:Name="Quick1Password" Style="{StaticResource InputStyle}" Margin="0,0,0,10"/>
                                <Button x:Name="BtnQuick1" Content="WYKONAJ TERAZ" Style="{StaticResource BtnPrimary}" Height="34"/>
                            </StackPanel>
                        </Border>

                        <!-- Karta 2 -->
                        <Border Grid.Column="1" Grid.Row="0" Background="#12121F" CornerRadius="8" Padding="16" Margin="4,0,4,8">
                            <StackPanel>
                                <TextBlock Text="[+] Przygotuj laptop dla nauczyciela" Foreground="#059669" FontSize="12" FontWeight="SemiBold" Margin="0,0,0,8"/>
                                <TextBlock TextWrapping="Wrap" Foreground="#6B7280" FontSize="11" Margin="0,0,0,10">
                                    Tworzy konto nauczyciela z UAC Sposob B (instalowanie bez hasla), silne haslo.
                                </TextBlock>
                                <TextBlock Text="Nazwa konta" Style="{StaticResource LabelStyle}"/>
                                <TextBox x:Name="Quick2Username" Style="{StaticResource InputStyle}" Margin="0,0,0,6"/>
                                <TextBlock Text="Haslo" Style="{StaticResource LabelStyle}"/>
                                <TextBox x:Name="Quick2Password" Style="{StaticResource InputStyle}" Margin="0,0,0,10"/>
                                <Button x:Name="BtnQuick2" Content="WYKONAJ TERAZ" Style="{StaticResource BtnSuccess}" Height="34"/>
                            </StackPanel>
                        </Border>

                        <!-- Karta 3 -->
                        <Border Grid.Column="2" Grid.Row="0" Background="#12121F" CornerRadius="8" Padding="16" Margin="8,0,0,8">
                            <StackPanel>
                                <TextBlock Text="[R] Reset komputera do stanu szkolnego" Foreground="#DC2626" FontSize="12" FontWeight="SemiBold" Margin="0,0,0,8"/>
                                <TextBlock TextWrapping="Wrap" Foreground="#6B7280" FontSize="11" Margin="0,0,0,10">
                                    Usuwa wszystkie konta uczniow (z profilami), usuwa reguly AppLocker, przywraca domyslne GPO.
                                </TextBlock>
                                <CheckBox x:Name="QuickResetKeepTeacher" Style="{StaticResource CheckStyle}" Content="Zachowaj konta nauczycieli" IsChecked="True" Margin="0,0,0,6"/>
                                <CheckBox x:Name="QuickResetKeepAdmin" Style="{StaticResource CheckStyle}" Content="Zachowaj konto Administrator" IsChecked="True" Margin="0,0,0,10"/>
                                <Button x:Name="BtnQuickReset" Content="RESETUJ KOMPUTER" Style="{StaticResource BtnDanger}" Height="34"/>
                            </StackPanel>
                        </Border>

                        <!-- Karta 4 -->
                        <Border Grid.Column="0" Grid.Row="1" Background="#12121F" CornerRadius="8" Padding="16" Margin="0,0,8,0">
                            <StackPanel>
                                <TextBlock Text="[K] Zmien hasla wszystkim uczniom" Foreground="#D97706" FontSize="12" FontWeight="SemiBold" Margin="0,0,0,8"/>
                                <TextBlock TextWrapping="Wrap" Foreground="#6B7280" FontSize="11" Margin="0,0,0,10">
                                    Zmienia haslo wszystkim kontom ktore nie sa administratorami.
                                </TextBlock>
                                <TextBlock Text="Nowe haslo dla wszystkich" Style="{StaticResource LabelStyle}"/>
                                <TextBox x:Name="QuickNewPwd" Style="{StaticResource InputStyle}" Margin="0,0,0,10"/>
                                <Button x:Name="BtnQuickChangePwd" Content="ZMIEN HASLA" Style="{StaticResource BtnPrimary}" Height="34"/>
                            </StackPanel>
                        </Border>

                        <!-- Karta 5 -->
                        <Border Grid.Column="1" Grid.Row="1" Background="#12121F" CornerRadius="8" Padding="16" Margin="4,0,4,0">
                            <StackPanel>
                                <TextBlock Text="[N] Zmien nazwe komputera" Foreground="#6B7280" FontSize="12" FontWeight="SemiBold" Margin="0,0,0,8"/>
                                <TextBlock TextWrapping="Wrap" Foreground="#6B7280" FontSize="11" Margin="0,0,0,10">
                                    Szybka zmiana nazwy komputera. Wymaga restartu.
                                </TextBlock>
                                <TextBlock Text="Nowa nazwa (max 15 znakow, tylko litery/cyfry/-)" Style="{StaticResource LabelStyle}"/>
                                <TextBox x:Name="QuickCompName" Style="{StaticResource InputStyle}" Margin="0,0,0,10"/>
                                <Button x:Name="BtnQuickRename" Content="ZMIEN NAZWE" Style="{StaticResource BtnSecondary}" Height="34"/>
                            </StackPanel>
                        </Border>

                        <!-- Karta 6 -->
                        <Border Grid.Column="2" Grid.Row="1" Background="#12121F" CornerRadius="8" Padding="16" Margin="8,0,0,0">
                            <StackPanel>
                                <TextBlock Text="[D] Wyloguj wszystkich uzytkownikow" Foreground="#6B7280" FontSize="12" FontWeight="SemiBold" Margin="0,0,0,8"/>
                                <TextBlock TextWrapping="Wrap" Foreground="#6B7280" FontSize="11" Margin="0,0,0,10">
                                    Konczy wszystkie aktywne sesje uzytkownikow (nie Administratora).
                                </TextBlock>
                                <CheckBox x:Name="QuickLogoutForce" Style="{StaticResource CheckStyle}" Content="Wymuszone (bez zapisywania)" IsChecked="True" Margin="0,0,0,10"/>
                                <Button x:Name="BtnQuickLogout" Content="WYLOGUJ WSZYSTKICH" Style="{StaticResource BtnDanger}" Height="34"/>
                            </StackPanel>
                        </Border>
                    </Grid>
                    <TextBlock x:Name="QuickStatusLabel" Text="" Foreground="#6B7280" FontSize="11" Margin="0,10,0,0" TextWrapping="Wrap"/>
                </StackPanel>
            </ScrollViewer>

            <!-- ========== PANEL: APLIKACJE ========== -->
            <Grid x:Name="PanelApps" Visibility="Collapsed">
                <Grid.RowDefinitions>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="*"/>
                </Grid.RowDefinitions>

                <!-- Wewnetrzne zakladki: AppX / Win32 -->
                <StackPanel Grid.Row="0" Orientation="Horizontal" Margin="0,0,0,8">
                    <Button x:Name="AppTabAppX" Content="[A] Aplikacje Store (AppX)" Style="{StaticResource BtnPrimary}" Height="28" Padding="12,5" Margin="0,0,6,0"/>
                    <Button x:Name="AppTabWin32" Content="[W] Programy Win32 (.exe)" Style="{StaticResource BtnSecondary}" Height="28" Padding="12,5"/>
                    <TextBlock x:Name="AppTabInfo" Text="" Foreground="#6B7280" FontSize="10" VerticalAlignment="Center" Margin="12,0,0,0"/>
                </StackPanel>

                <!-- Panel AppX -->
                <Grid x:Name="PanelAppX" Grid.Row="1">
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="*"/>
                        <RowDefinition Height="Auto"/>
                    </Grid.RowDefinitions>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="260"/>
                        <ColumnDefinition Width="*"/>
                    </Grid.ColumnDefinitions>

                    <!-- Naglowek AppX -->
                    <StackPanel Grid.Row="0" Grid.ColumnSpan="2" Orientation="Horizontal" Margin="0,0,0,8">
                        <Button x:Name="BtnAppsLoad" Content="[O] Zaladuj liste AppX" Style="{StaticResource BtnSecondary}" Height="28" Padding="12,5" Margin="0,0,6,0"/>
                        <Button x:Name="BtnAppsRemove" Content="[D] Usun zaznaczone" Style="{StaticResource BtnDanger}" Height="28" Padding="12,5" Margin="0,0,6,0"/>
                        <Button x:Name="BtnAppsSaveScript" Content="[S] Zapisz skrypt" Style="{StaticResource BtnSecondary}" Height="28" Padding="12,5"/>
                    </StackPanel>

                    <!-- Lewa: opcje + zestawy AppX -->
                    <Border Grid.Row="1" Grid.RowSpan="3" Grid.Column="0" Background="#12121F" CornerRadius="8" Padding="14" Margin="0,0,10,0">
                        <ScrollViewer VerticalScrollBarVisibility="Auto">
                            <StackPanel>
                                <TextBlock Text="Zakres usuniecia" Foreground="#9CA3AF" FontSize="11" FontWeight="SemiBold" Margin="0,0,0,8"/>
                                <RadioButton x:Name="AppsScope1" GroupName="AppsScope" Content="Tylko biezace konto" IsChecked="True" Foreground="#C0C0D8" FontSize="11" Margin="0,0,0,4" VerticalContentAlignment="Center"/>
                                <RadioButton x:Name="AppsScope2" GroupName="AppsScope" Content="Wszystkie istniejace konta" Foreground="#C0C0D8" FontSize="11" Margin="0,0,0,4" VerticalContentAlignment="Center"/>
                                <RadioButton x:Name="AppsScope3" GroupName="AppsScope" Content="Wszystkie + zablokuj dla nowych" Foreground="#C0C0D8" FontSize="11" Margin="0,0,0,14" VerticalContentAlignment="Center"/>

                                <TextBlock Text="Gotowe zestawy" Foreground="#9CA3AF" FontSize="11" FontWeight="SemiBold" Margin="0,0,0,8"/>
                                <Button x:Name="BtnPresetSchool"  Content="[S] Zestaw Szkolny"        Style="{StaticResource BtnPrimary}"   Height="28" Margin="0,0,0,4"/>
                                <Button x:Name="BtnPresetMinimal" Content="[M] Zestaw Minimalny"      Style="{StaticResource BtnSecondary}" Height="28" Margin="0,0,0,4"/>
                                <Button x:Name="BtnPresetGames"   Content="[G] Tylko gry"             Style="{StaticResource BtnSecondary}" Height="28" Margin="0,0,0,4"/>
                                <Button x:Name="BtnPresetSocial"  Content="[~] Social media"          Style="{StaticResource BtnSecondary}" Height="28" Margin="0,0,0,4"/>
                                <Button x:Name="BtnPresetClear"   Content="[X] Odznacz wszystko"      Style="{StaticResource BtnSecondary}" Height="28" Margin="0,8,0,0"/>
                                <TextBlock x:Name="AppsStatusLabel" Text="Kliknij [Zaladuj liste AppX]." Foreground="#6B7280" FontSize="10" Margin="0,12,0,0" TextWrapping="Wrap"/>
                            </StackPanel>
                        </ScrollViewer>
                    </Border>

                    <!-- Prawa: lista AppX -->
                    <Border Grid.Row="1" Grid.RowSpan="2" Grid.Column="1" Background="#12121F" CornerRadius="8" Padding="8">
                        <DataGrid x:Name="AppsGrid"
                                  AutoGenerateColumns="False" CanUserAddRows="False" CanUserDeleteRows="False"
                                  Background="#12121F" Foreground="#E0E0F0" RowBackground="#1A1A2E"
                                  AlternatingRowBackground="#1E1E36" BorderThickness="0"
                                  GridLinesVisibility="Horizontal" HorizontalGridLinesBrush="#2D2D44"
                                  HeadersVisibility="Column" FontSize="11" SelectionMode="Extended">
                            <DataGrid.ColumnHeaderStyle>
                                <Style TargetType="DataGridColumnHeader">
                                    <Setter Property="Background" Value="#0D0D1A"/>
                                    <Setter Property="Foreground" Value="#9CA3AF"/>
                                    <Setter Property="FontSize" Value="11"/>
                                    <Setter Property="Padding" Value="6,5"/>
                                    <Setter Property="BorderBrush" Value="#2D2D44"/>
                                    <Setter Property="BorderThickness" Value="0,0,0,1"/>
                                </Style>
                            </DataGrid.ColumnHeaderStyle>
                            <DataGrid.Columns>
                                <DataGridCheckBoxColumn Header="Usun" Binding="{Binding Selected, UpdateSourceTrigger=PropertyChanged}" Width="50"/>
                                <DataGridTextColumn Header="Nazwa"       Binding="{Binding DisplayName}" Width="200"/>
                                <DataGridTextColumn Header="Kategoria"   Binding="{Binding Category}"    Width="90"/>
                                <DataGridTextColumn Header="Pakiet"      Binding="{Binding PackageName}" Width="*"/>
                                <DataGridTextColumn Header="Zakres"      Binding="{Binding Scope}"       Width="80"/>
                            </DataGrid.Columns>
                        </DataGrid>
                    </Border>

                    <!-- Dolny pasek AppX -->
                    <StackPanel Grid.Row="3" Grid.Column="1" Orientation="Horizontal" Margin="0,6,0,0">
                        <TextBlock x:Name="AppsCountLabel" Text="" Foreground="#6B7280" FontSize="11" VerticalAlignment="Center"/>
                    </StackPanel>
                </Grid>

                <!-- Panel Win32 -->
                <Grid x:Name="PanelWin32" Grid.Row="1" Visibility="Collapsed">
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="*"/>
                        <RowDefinition Height="Auto"/>
                    </Grid.RowDefinitions>

                    <!-- Naglowek Win32 -->
                    <StackPanel Grid.Row="0" Orientation="Horizontal" Margin="0,0,0,8">
                        <Button x:Name="BtnWin32Load"   Content="[O] Zaladuj programy Win32"  Style="{StaticResource BtnSecondary}" Height="28" Padding="12,5" Margin="0,0,6,0"/>
                        <Button x:Name="BtnWin32Remove" Content="[D] Odinstaluj zaznaczone"   Style="{StaticResource BtnDanger}"    Height="28" Padding="12,5" Margin="0,0,6,0"/>
                        <Button x:Name="BtnWin32Script" Content="[S] Zapisz skrypt"           Style="{StaticResource BtnSecondary}" Height="28" Padding="12,5"/>
                    </StackPanel>

                    <!-- Lista Win32 -->
                    <Border Grid.Row="1" Background="#12121F" CornerRadius="8" Padding="8">
                        <DataGrid x:Name="Win32Grid"
                                  AutoGenerateColumns="False" CanUserAddRows="False" CanUserDeleteRows="False"
                                  Background="#12121F" Foreground="#E0E0F0" RowBackground="#1A1A2E"
                                  AlternatingRowBackground="#1E1E36" BorderThickness="0"
                                  GridLinesVisibility="Horizontal" HorizontalGridLinesBrush="#2D2D44"
                                  HeadersVisibility="Column" FontSize="11" SelectionMode="Extended">
                            <DataGrid.ColumnHeaderStyle>
                                <Style TargetType="DataGridColumnHeader">
                                    <Setter Property="Background" Value="#0D0D1A"/>
                                    <Setter Property="Foreground" Value="#9CA3AF"/>
                                    <Setter Property="FontSize" Value="11"/>
                                    <Setter Property="Padding" Value="6,5"/>
                                    <Setter Property="BorderBrush" Value="#2D2D44"/>
                                    <Setter Property="BorderThickness" Value="0,0,0,1"/>
                                </Style>
                            </DataGrid.ColumnHeaderStyle>
                            <DataGrid.Columns>
                                <DataGridCheckBoxColumn Header="Usun" Binding="{Binding Selected, UpdateSourceTrigger=PropertyChanged}" Width="50"/>
                                <DataGridTextColumn Header="Nazwa programu"  Binding="{Binding Name}"        Width="220"/>
                                <DataGridTextColumn Header="Wydawca"         Binding="{Binding Publisher}"   Width="150"/>
                                <DataGridTextColumn Header="Wersja"          Binding="{Binding Version}"     Width="90"/>
                                <DataGridTextColumn Header="Typ usuniecia"   Binding="{Binding UninstType}"  Width="110"/>
                                <DataGridTextColumn Header="Status"          Binding="{Binding Status}"      Width="*"/>
                            </DataGrid.Columns>
                        </DataGrid>
                    </Border>

                    <!-- Dolny pasek Win32 -->
                    <StackPanel Grid.Row="2" Orientation="Horizontal" Margin="0,6,0,0">
                        <TextBlock x:Name="Win32StatusLabel" Text="Kliknij [Zaladuj programy Win32] aby pobrac liste zainstalowanych programow." Foreground="#6B7280" FontSize="11" VerticalAlignment="Center" TextWrapping="Wrap"/>
                    </StackPanel>
                </Grid>
            </Grid>

            <!-- ========== PANEL: HISTORIA ========== -->
            <Grid x:Name="PanelLog" Visibility="Collapsed">
                <Grid.RowDefinitions>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="*"/>
                    <RowDefinition Height="Auto"/>
                </Grid.RowDefinitions>
                <StackPanel Orientation="Horizontal" Margin="0,0,0,10">
                    <TextBlock Text="Historia operacji" Foreground="White" FontSize="14" FontWeight="SemiBold" VerticalAlignment="Center" Margin="0,0,16,0"/>
                    <Button x:Name="BtnLogClear"  Content="[X] Wyczysc" Style="{StaticResource BtnDanger}"    Height="30" Padding="12,5" Margin="0,0,8,0"/>
                    <Button x:Name="BtnLogExport" Content="[S] Eksportuj" Style="{StaticResource BtnSecondary}" Height="30" Padding="12,5"/>
                </StackPanel>
                <TextBox x:Name="LogTextBox" Grid.Row="1"
                         Background="#0D0D1A" Foreground="#A0A0B8"
                         BorderBrush="#2D2D44" BorderThickness="1"
                         IsReadOnly="True" AcceptsReturn="True"
                         TextWrapping="NoWrap" HorizontalScrollBarVisibility="Auto"
                         VerticalScrollBarVisibility="Auto"
                         FontFamily="Consolas" FontSize="11" Padding="10"/>
                <TextBlock x:Name="LogCountLabel" Grid.Row="2" Text="" Foreground="#374151" FontSize="10" Margin="0,4,0,0"/>
            </Grid>


            <Grid x:Name="PanelLista" Visibility="Collapsed">
                <Grid.RowDefinitions>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="*"/>
                    <RowDefinition Height="Auto"/>
                </Grid.RowDefinitions>

                <StackPanel Orientation="Horizontal" Margin="0,0,0,10">
                    <TextBlock Text="Lista zaplanowanych operacji" Foreground="White" FontSize="14" FontWeight="SemiBold" VerticalAlignment="Center" Margin="0,0,16,0"/>
                    <Button x:Name="BtnClearAll" Content="[D] Wyczysc wszystko" Style="{StaticResource BtnDanger}" Height="30" Padding="12,5"/>
                </StackPanel>

                <DataGrid x:Name="AccountGrid" Grid.Row="1"
                          AutoGenerateColumns="False"
                          CanUserAddRows="False"
                          CanUserDeleteRows="False"
                          SelectionMode="Extended"
                          Background="#12121F"
                          Foreground="#E0E0F0"
                          RowBackground="#1A1A2E"
                          AlternatingRowBackground="#1E1E36"
                          BorderBrush="#2D2D44"
                          BorderThickness="1"
                          GridLinesVisibility="Horizontal"
                          HorizontalGridLinesBrush="#2D2D44"
                          HeadersVisibility="Column"
                          FontSize="12">
                    <DataGrid.ColumnHeaderStyle>
                        <Style TargetType="DataGridColumnHeader">
                            <Setter Property="Background" Value="#12121F"/>
                            <Setter Property="Foreground" Value="#9CA3AF"/>
                            <Setter Property="FontWeight" Value="SemiBold"/>
                            <Setter Property="FontSize" Value="11"/>
                            <Setter Property="Padding" Value="8,6"/>
                            <Setter Property="BorderBrush" Value="#2D2D44"/>
                            <Setter Property="BorderThickness" Value="0,0,0,1"/>
                        </Style>
                    </DataGrid.ColumnHeaderStyle>
                    <DataGrid.Columns>
                        <DataGridTextColumn Header="Akcja"       Binding="{Binding ActionDisplay}" Width="110"/>
                        <DataGridTextColumn Header="Konto"       Binding="{Binding Username}"      Width="140"/>
                        <DataGridTextColumn Header="Pelna nazwa" Binding="{Binding FullName}"      Width="160"/>
                        <DataGridTextColumn Header="Haslo"       Binding="{Binding Password}"      Width="130"/>
                        <DataGridTextColumn Header="Grupa"       Binding="{Binding Group}"         Width="120"/>
                        <DataGridTextColumn Header="Opcje"       Binding="{Binding OptionsDisplay}" Width="*"/>
                    </DataGrid.Columns>
                </DataGrid>

                <StackPanel Grid.Row="2" Orientation="Horizontal" Margin="0,8,0,0">
                    <Button x:Name="BtnRemoveSelected" Content="[X] Usun zaznaczone" Style="{StaticResource BtnDanger}" Height="30" Padding="12,5" Margin="0,0,8,0"/>
                    <TextBlock x:Name="GridCountLabel" Text="" Foreground="#6B7280" FontSize="11" VerticalAlignment="Center"/>
                </StackPanel>
            </Grid>

        </Grid>

        <!-- STATUS BAR -->
        <Border Grid.Row="3" Background="#0D0D1A" Padding="16,0">
            <Grid>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>
                <TextBlock x:Name="StatusLabel" Text="Gotowy. Dodaj konta lub importuj CSV, nastepnie kliknij WYKONAJ W PS."
                           Foreground="#6B7280" FontSize="11" VerticalAlignment="Center"/>
                <TextBlock Grid.Column="1" Text="MKU-W11 Manager v1.0  |  Win11 Pro/Education"
                           Foreground="#374151" FontSize="10" VerticalAlignment="Center"/>
            </Grid>
        </Border>
    </Grid>
</Window>
"@

# ==============================================================================
# INICJALIZACJA OKNA
# ==============================================================================

try {
    $reader = [System.Xml.XmlNodeReader]::new($xaml)
    $window = [System.Windows.Markup.XamlReader]::Load($reader)
    if (-not $window) { throw "XamlReader zwrocil null - blad XAML" }
} catch {
    $errMsg = "BLAD LADOWANIA XAML:`n$_`n`nSkrypt wymaga ponownej instalacji."
    Write-Host $errMsg -ForegroundColor Red
    Add-Type -AssemblyName System.Windows.Forms
    [System.Windows.Forms.MessageBox]::Show($errMsg, "MKU-W11 - Blad krytyczny", "OK", "Error")
    exit 1
}

# Wymus realizacje calego drzewa wizualnego (niezbedne dla FindName w Collapsed panelach)
$window.UpdateLayout()

# Referencje do kontrolek
$script:CounterLabel = $window.FindName("CounterLabel")
$script:StatusLabel = $window.FindName("StatusLabel")
$script:AccountGrid = $window.FindName("AccountGrid")
$script:GridCountLabel = $window.FindName("GridCountLabel")

# Panele
$script:PanelDodaj = $window.FindName("PanelDodaj")
$script:PanelHasla = $window.FindName("PanelHasla")
$script:PanelUsun = $window.FindName("PanelUsun")
$script:PanelImport = $window.FindName("PanelImport")
$script:PanelGPO = $window.FindName("PanelGPO")
$script:PanelDiag = $window.FindName("PanelDiag")
$script:PanelConfig = $window.FindName("PanelConfig")
$script:PanelSzybkie = $window.FindName("PanelSzybkie")
$script:PanelLog = $window.FindName("PanelLog")
$script:PanelApps = $window.FindName("PanelApps")
$script:PanelLista = $window.FindName("PanelLista")

# Przyciski tab
$script:TabDodaj = $window.FindName("TabDodaj")
$script:TabHasla = $window.FindName("TabHasla")
$script:TabUsun = $window.FindName("TabUsun")
$script:TabImport = $window.FindName("TabImport")
$script:TabGPO = $window.FindName("TabGPO")
$script:TabDiag = $window.FindName("TabDiag")
$script:TabConfig = $window.FindName("TabConfig")
$script:TabSzybkie = $window.FindName("TabSzybkie")
$script:TabLog = $window.FindName("TabLog")
$script:TabApps = $window.FindName("TabApps")

# Apps panel controls - lazy init w Loaded event (FindName wymaga widocznego drzewa)
$script:AppsControlsLoaded  = $false
$script:Win32ControlsLoaded = $false
function Init-AppsControls {
    if ($script:AppsControlsLoaded) { return }
    $script:BtnAppsLoad       = $script:window.FindName("BtnAppsLoad")
    $script:BtnAppsRemove     = $script:window.FindName("BtnAppsRemove")
    $script:BtnAppsSaveScript = $script:window.FindName("BtnAppsSaveScript")
    $script:AppsGrid          = $script:window.FindName("AppsGrid")
    $script:AppsStatusLabel   = $script:window.FindName("AppsStatusLabel")
    $script:AppsCountLabel    = $script:window.FindName("AppsCountLabel")
    $script:AppsScope1        = $script:window.FindName("AppsScope1")
    $script:AppsScope2        = $script:window.FindName("AppsScope2")
    $script:AppsScope3        = $script:window.FindName("AppsScope3")
    $script:BtnPresetSchool   = $script:window.FindName("BtnPresetSchool")
    $script:BtnPresetMinimal  = $script:window.FindName("BtnPresetMinimal")
    $script:BtnPresetGames    = $script:window.FindName("BtnPresetGames")
    $script:BtnPresetSocial   = $script:window.FindName("BtnPresetSocial")
    $script:BtnPresetClear    = $script:window.FindName("BtnPresetClear")
    $script:AppModeBlacklist  = $script:window.FindName("AppModeBlacklist")
    $script:AppModeWhitelist  = $script:window.FindName("AppModeWhitelist")

    # Przepnij zmienne globalne
    Set-Variable -Name BtnAppsLoad       -Value $script:BtnAppsLoad       -Scope Script
    Set-Variable -Name BtnAppsRemove     -Value $script:BtnAppsRemove     -Scope Script
    Set-Variable -Name BtnAppsSaveScript -Value $script:BtnAppsSaveScript -Scope Script
    Set-Variable -Name AppsGrid          -Value $script:AppsGrid          -Scope Script
    Set-Variable -Name AppsStatusLabel   -Value $script:AppsStatusLabel   -Scope Script
    Set-Variable -Name AppsCountLabel    -Value $script:AppsCountLabel    -Scope Script
    Set-Variable -Name AppsScope1        -Value $script:AppsScope1        -Scope Script
    Set-Variable -Name AppsScope2        -Value $script:AppsScope2        -Scope Script
    Set-Variable -Name AppsScope3        -Value $script:AppsScope3        -Scope Script
    Set-Variable -Name BtnPresetSchool   -Value $script:BtnPresetSchool   -Scope Script
    Set-Variable -Name BtnPresetMinimal  -Value $script:BtnPresetMinimal  -Scope Script
    Set-Variable -Name BtnPresetGames    -Value $script:BtnPresetGames    -Scope Script
    Set-Variable -Name BtnPresetSocial   -Value $script:BtnPresetSocial   -Scope Script
    Set-Variable -Name BtnPresetClear    -Value $script:BtnPresetClear    -Scope Script
    Set-Variable -Name AppModeBlacklist  -Value $script:AppModeBlacklist  -Scope Script
    Set-Variable -Name AppModeWhitelist  -Value $script:AppModeWhitelist  -Scope Script

    # Rejestruj handlery dopiero gdy kontrolki sa zaladowane
    $script:BtnAppsLoad.Add_Click({ Load-InstalledApps })

    $script:AppsScope1.Add_Checked({ if ($script:AppsGrid.ItemsSource) { Load-InstalledApps } })
    $script:AppsScope2.Add_Checked({ if ($script:AppsGrid.ItemsSource) { Load-InstalledApps } })
    $script:AppsScope3.Add_Checked({ if ($script:AppsGrid.ItemsSource) { Load-InstalledApps } })

    $script:BtnPresetSchool.Add_Click({  Apply-Preset 'School'  })
    $script:BtnPresetMinimal.Add_Click({ Apply-Preset 'Minimal' })
    $script:BtnPresetGames.Add_Click({   Apply-Preset 'Games'   })
    $script:BtnPresetSocial.Add_Click({  Apply-Preset 'Social'  })

    $script:BtnPresetClear.Add_Click({
        $items = $script:AppsGrid.ItemsSource
        if (-not $items) { return }
        foreach ($item in $items) { $item.Selected = $false }
        $script:AppsGrid.Items.Refresh()
        Update-AppsCount
    })

    $script:BtnAppsRemove.Add_Click({
        $items = $script:AppsGrid.ItemsSource
        if (-not $items) { $script:AppsStatusLabel.Text = "Najpierw zaladuj liste!"; return }
        $selected = @($items | Where-Object { $_.Selected })
        if ($selected.Count -eq 0) { $script:AppsStatusLabel.Text = "Zaznacz aplikacje!"; return }
        $scope = Get-AppScope
        $scopeLabel = switch ($scope) {
            'current'     { 'biezace konto' }
            'all'         { 'wszystkie konta' }
            'provisioned' { 'wszystkie + nowe konta (Provisioned)' }
        }
        $sysApps = @($selected | Where-Object { $_.IsSystem })
        $warn = if ($sysApps.Count -gt 0) { "`n`nUWAGA: $($sysApps.Count) to aplikacje systemowe!" } else { '' }
        $msg = "Usunac $($selected.Count) aplikacji?`nZakres: $scopeLabel$warn`n`nNie mozna cofnac!"
        if ([System.Windows.MessageBox]::Show($msg,"Potwierdzenie","YesNo","Warning") -ne 'Yes') { return }
        $scriptContent = New-RemoveAppsScript -Apps $selected -Scope $scope
        $tmp = [System.IO.Path]::GetTempFileName() -replace '\.tmp$','.ps1'
        [System.IO.File]::WriteAllText($tmp, $scriptContent, [System.Text.Encoding]::UTF8)
        try {
            $proc = Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$tmp`"" -Wait -PassThru
            $ok = ($proc.ExitCode -eq 0)
            $script:AppsStatusLabel.Foreground = if ($ok) { "#059669" } else { "#D97706" }
            $script:AppsStatusLabel.Text = if ($ok) { "Usunieto $($selected.Count) aplikacji." } else { "Blad (kod: $($proc.ExitCode))" }
            Add-Log "Usunieto $($selected.Count) aplikacji AppX" $(if($ok){"INFO"}else{"WARN"})
            Load-InstalledApps
        } catch {
            $script:AppsStatusLabel.Text = "Blad: $_"
            $script:AppsStatusLabel.Foreground = "#DC2626"
        } finally { Remove-Item $tmp -Force -ErrorAction SilentlyContinue }
    })

    $script:BtnAppsSaveScript.Add_Click({
        $items = $script:AppsGrid.ItemsSource
        if (-not $items) { $script:AppsStatusLabel.Text = "Najpierw zaladuj liste!"; return }
        $selected = @($items | Where-Object { $_.Selected })
        if ($selected.Count -eq 0) { $script:AppsStatusLabel.Text = "Zaznacz aplikacje!"; return }
        $scope = Get-AppScope
        $dlg = [Microsoft.Win32.SaveFileDialog]::new()
        $dlg.Filter   = "Skrypt PowerShell (*.ps1)|*.ps1"
        $dlg.FileName = "UsunAplikacje_$(Get-Date -Format 'yyyyMMdd').ps1"
        if ($dlg.ShowDialog()) {
            [System.IO.File]::WriteAllText($dlg.FileName, (New-RemoveAppsScript -Apps $selected -Scope $scope), [System.Text.Encoding]::UTF8)
            $script:AppsStatusLabel.Text = "Zapisano: $($dlg.FileName)"
            $script:AppsStatusLabel.Foreground = "#059669"
            Add-Log "Zapisano skrypt usuwania aplikacji: $($dlg.FileName)"
        }
    })

    # Win32 kontrolki
    $script:PanelAppX        = $window.FindName("PanelAppX")
    $script:PanelWin32       = $window.FindName("PanelWin32")
    $script:AppTabAppX       = $window.FindName("AppTabAppX")
    $script:AppTabWin32      = $window.FindName("AppTabWin32")
    $script:AppTabInfo       = $window.FindName("AppTabInfo")
    $script:BtnWin32Load     = $window.FindName("BtnWin32Load")
    $script:BtnWin32Remove   = $window.FindName("BtnWin32Remove")
    $script:BtnWin32Script   = $window.FindName("BtnWin32Script")
    $script:Win32Grid        = $window.FindName("Win32Grid")
    $script:Win32StatusLabel = $window.FindName("Win32StatusLabel")

    # Przelaczanie miedzy AppX i Win32
    $script:AppTabAppX.Add_Click({
        $script:PanelAppX.Visibility  = 'Visible'
        $script:PanelWin32.Visibility = 'Collapsed'
        $script:AppTabAppX.Style  = $window.FindResource('BtnPrimary')
        $script:AppTabWin32.Style = $window.FindResource('BtnSecondary')
    })
    $script:AppTabWin32.Add_Click({
        $script:PanelAppX.Visibility  = 'Collapsed'
        $script:PanelWin32.Visibility = 'Visible'
        $script:AppTabAppX.Style  = $window.FindResource('BtnSecondary')
        $script:AppTabWin32.Style = $window.FindResource('BtnPrimary')
        if (-not $script:Win32ControlsLoaded) { Load-Win32Programs }
    })

    # Win32 Load
    $script:BtnWin32Load.Add_Click({ Load-Win32Programs })

    # Win32 Remove
    $script:BtnWin32Remove.Add_Click({
        $items = $script:Win32Grid.ItemsSource
        if (-not $items) { $script:Win32StatusLabel.Text = "Najpierw zaladuj liste!"; return }
        $selected = @($items | Where-Object { $_.Selected })
        if ($selected.Count -eq 0) { $script:Win32StatusLabel.Text = "Zaznacz programy!"; return }

        $msg = "Odinstalowac $($selected.Count) programow Win32?`n`n"
        $msg += ($selected | ForEach-Object { "  - $($_.Name)" }) -join "`n"
        $msg += "`n`nTej operacji nie mozna cofnac!"
        if ([System.Windows.MessageBox]::Show($msg,"Potwierdzenie","YesNo","Warning") -ne 'Yes') { return }

        $scriptContent = New-Win32UninstallScript -Programs $selected
        $tmp = [System.IO.Path]::GetTempFileName() -replace '\.tmp$','.ps1'
        [System.IO.File]::WriteAllText($tmp, $scriptContent, [System.Text.Encoding]::UTF8)
        try {
            $proc = Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$tmp`"" -Wait -PassThru
            $ok = ($proc.ExitCode -eq 0)
            $script:Win32StatusLabel.Text = if ($ok) { "Odinstalowano $($selected.Count) programow." } else { "Zakonczone (kod: $($proc.ExitCode))" }
            Add-Log "Odinstalowano $($selected.Count) programow Win32"
            Load-Win32Programs
        } catch {
            $script:Win32StatusLabel.Text = "Blad: $_"
        } finally { Remove-Item $tmp -Force -ErrorAction SilentlyContinue }
    })

    # Win32 Save Script
    $script:BtnWin32Script.Add_Click({
        $items = $script:Win32Grid.ItemsSource
        if (-not $items) { $script:Win32StatusLabel.Text = "Najpierw zaladuj liste!"; return }
        $selected = @($items | Where-Object { $_.Selected })
        if ($selected.Count -eq 0) { $script:Win32StatusLabel.Text = "Zaznacz programy!"; return }
        $dlg = [Microsoft.Win32.SaveFileDialog]::new()
        $dlg.Filter   = "Skrypt PowerShell (*.ps1)|*.ps1"
        $dlg.FileName = "OdinstalujWin32_$(Get-Date -Format 'yyyyMMdd').ps1"
        if ($dlg.ShowDialog()) {
            [System.IO.File]::WriteAllText($dlg.FileName, (New-Win32UninstallScript -Programs $selected), [System.Text.Encoding]::UTF8)
            $script:Win32StatusLabel.Text = "Zapisano: $($dlg.FileName)"
            Add-Log "Zapisano skrypt deinstalacji Win32: $($dlg.FileName)"
        }
    })

    $script:AppsControlsLoaded = $true
}
# Inicjalizacja nastapi przy pierwszym wejsciu na zakladke Apps
$BtnAppsLoad = $null; $BtnAppsRemove = $null; $BtnAppsSaveScript = $null
$AppsGrid = $null; $AppsStatusLabel = $null; $AppsCountLabel = $null
$AppsScope1 = $null; $AppsScope2 = $null; $AppsScope3 = $null
$BtnPresetSchool = $null; $BtnPresetMinimal = $null
$BtnPresetGames = $null; $BtnPresetSocial = $null; $BtnPresetClear = $null
$script:TabLista = $window.FindName("TabLista")

# Diagnostyka
$script:BtnDiagRefresh = $window.FindName("BtnDiagRefresh")
$script:BtnDiagExport = $window.FindName("BtnDiagExport")
$script:DiagInfoText = $window.FindName("DiagInfoText")
$script:DiagUsersGrid = $window.FindName("DiagUsersGrid")
$script:DiagServicesText = $window.FindName("DiagServicesText")

# Konfiguracja
$script:CfgComputerName = $window.FindName("CfgComputerName")
$script:BtnSetComputerName = $window.FindName("BtnSetComputerName")
$script:CfgTimeZone = $window.FindName("CfgTimeZone")
$script:BtnSetTimeZone = $window.FindName("BtnSetTimeZone")
$script:CfgPrinterPath = $window.FindName("CfgPrinterPath")
$script:BtnAddPrinter = $window.FindName("BtnAddPrinter")
$script:CfgDefenderOn = $window.FindName("CfgDefenderOn")
$script:CfgHibernate = $window.FindName("CfgHibernate")
$script:CfgFastBoot = $window.FindName("CfgFastBoot")
$script:BtnApplyConfig = $window.FindName("BtnApplyConfig")
$script:CfgAutoUpdate = $window.FindName("CfgAutoUpdate")
$script:CfgStatusLabel = $window.FindName("CfgStatusLabel")

# Windows Update controls
$script:WU_ModeAll = $window.FindName("WU_ModeAll")
$script:WU_ModeSecurity = $window.FindName("WU_ModeSecurity")
$script:WU_ModeOff = $window.FindName("WU_ModeOff")
$script:WU_NoRestart = $window.FindName("WU_NoRestart")
$script:WU_NoDrivers = $window.FindName("WU_NoDrivers")
$script:WU_NoUpgrade = $window.FindName("WU_NoUpgrade")
$script:WU_DeferQuality = $window.FindName("WU_DeferQuality")
$script:WU_DeferFeature = $window.FindName("WU_DeferFeature")
$script:BtnApplyWU = $window.FindName("BtnApplyWU")
$script:BtnSaveWUScript = $window.FindName("BtnSaveWUScript")
$script:BtnReadWU = $window.FindName("BtnReadWU")
$script:WUStatusLabel = $window.FindName("WUStatusLabel")
$script:ExportSource = $window.FindName("ExportSource")
$script:ExportCSV = $window.FindName("ExportCSV")
$script:ExportHTML = $window.FindName("ExportHTML")
$script:ExportIncludePwd = $window.FindName("ExportIncludePwd")
$script:BtnExportAccounts = $window.FindName("BtnExportAccounts")
$script:ExportStatusLabel = $window.FindName("ExportStatusLabel")

# Szybkie akcje
$script:Quick1Username = $window.FindName("Quick1Username")
$script:Quick1Password = $window.FindName("Quick1Password")
$script:BtnQuick1 = $window.FindName("BtnQuick1")
$script:Quick2Username = $window.FindName("Quick2Username")
$script:Quick2Password = $window.FindName("Quick2Password")
$script:BtnQuick2 = $window.FindName("BtnQuick2")
$script:QuickResetKeepTeacher = $window.FindName("QuickResetKeepTeacher")
$script:QuickResetKeepAdmin = $window.FindName("QuickResetKeepAdmin")
$script:BtnQuickReset = $window.FindName("BtnQuickReset")
$script:QuickNewPwd = $window.FindName("QuickNewPwd")
$script:BtnQuickChangePwd = $window.FindName("BtnQuickChangePwd")
$script:QuickCompName = $window.FindName("QuickCompName")
$script:BtnQuickRename = $window.FindName("BtnQuickRename")
$script:QuickLogoutForce = $window.FindName("QuickLogoutForce")
$script:BtnQuickLogout = $window.FindName("BtnQuickLogout")
$script:QuickStatusLabel = $window.FindName("QuickStatusLabel")

# Historia
$script:LogTextBox = $window.FindName("LogTextBox")
$script:LogCountLabel = $window.FindName("LogCountLabel")
$script:BtnLogClear = $window.FindName("BtnLogClear")
$script:BtnLogExport = $window.FindName("BtnLogExport")

# GPO controls
$script:GPOUserList = $window.FindName("GPOUserList")
$script:GPOCurrentUser = $window.FindName("GPOCurrentUser")
$script:GPOStatusLabel = $window.FindName("GPOStatusLabel")
$script:BtnGPORefresh = $window.FindName("BtnGPORefresh")
$script:BtnGPOApply = $window.FindName("BtnGPOApply")
$script:BtnGPOSaveScript = $window.FindName("BtnGPOSaveScript")
$script:GPO_BlockStore = $window.FindName("GPO_BlockStore")
$script:GPO_BlockInstall = $window.FindName("GPO_BlockInstall")
$script:GPO_BlockWinUpdate = $window.FindName("GPO_BlockWinUpdate")
$script:GPO_BlockControlPanel = $window.FindName("GPO_BlockControlPanel")
$script:GPO_BlockTaskManager = $window.FindName("GPO_BlockTaskManager")
$script:GPO_BlockCMD = $window.FindName("GPO_BlockCMD")
$script:GPO_BlockRegedit = $window.FindName("GPO_BlockRegedit")
$script:GPO_EdgeSmartScreen = $window.FindName("GPO_EdgeSmartScreen")
$script:GPO_EdgeLockSearch = $window.FindName("GPO_EdgeLockSearch")
$script:GPO_EdgeNoExtensions = $window.FindName("GPO_EdgeNoExtensions")
$script:GPO_EdgeSafeSearch = $window.FindName("GPO_EdgeSafeSearch")
$script:GPO_BlockUSB = $window.FindName("GPO_BlockUSB")
$script:GPO_HideNetDrives = $window.FindName("GPO_HideNetDrives")
$script:GPO_NoDesktopChange = $window.FindName("GPO_NoDesktopChange")
$script:GPO_NoRightClickDesktop = $window.FindName("GPO_NoRightClickDesktop")

# UAC controls
$script:UAC_AllowElevate = $window.FindName("UAC_AllowElevate")
$script:UAC_InstallerDetect = $window.FindName("UAC_InstallerDetect")
$script:UAC_NoSecureDesktop = $window.FindName("UAC_NoSecureDesktop")
$script:BtnApplyUAC = $window.FindName("BtnApplyUAC")
$script:BtnSaveUACScript = $window.FindName("BtnSaveUACScript")
$script:UACStatusLabel = $window.FindName("UACStatusLabel")

# Programs / AppLocker controls
$script:AppListGrid = $window.FindName("AppListGrid")
$script:AppStatusLabel = $window.FindName("AppStatusLabel")
# AppModeBlacklist initialized in Init-AppsControls
$script:AppModeWhitelist = $window.FindName("AppModeWhitelist")
$script:BtnLoadInstalledApps = $window.FindName("BtnLoadInstalledApps")
$script:BtnShareSelected = $window.FindName("BtnShareSelected")
$script:BtnApplyAppRules = $window.FindName("BtnApplyAppRules")
$script:BtnSaveAppScript = $window.FindName("BtnSaveAppScript")
$script:BtnClearAppRules = $window.FindName("BtnClearAppRules")

# Formularz Dodaj
$script:AddUsername = $window.FindName("AddUsername")
$script:AddFullname = $window.FindName("AddFullname")
$script:AddDescription = $window.FindName("AddDescription")
$script:AddPassword = $window.FindName("AddPassword")
$script:AddPwdStrength = $window.FindName("AddPwdStrength")
$script:AddGroup = $window.FindName("AddGroup")
$script:AddPwdExpired = $window.FindName("AddPwdExpired")
$script:AddCannotChangePwd = $window.FindName("AddCannotChangePwd")
$script:AddAccountEnabled = $window.FindName("AddAccountEnabled")
$script:BtnAddAccount = $window.FindName("BtnAddAccount")
$script:BtnGenPwd = $window.FindName("BtnGenPwd")

# Generator masowy
$script:GenPrefix = $window.FindName("GenPrefix")
$script:GenStart = $window.FindName("GenStart")
$script:GenCount = $window.FindName("GenCount")
$script:GenDigits = $window.FindName("GenDigits")
$script:GenFullnamePrefix = $window.FindName("GenFullnamePrefix")
$script:GenGroup = $window.FindName("GenGroup")
$script:GenPwdProfile = $window.FindName("GenPwdProfile")
$script:GenPwdUpper = $window.FindName("GenPwdUpper")
$script:GenPwdLower = $window.FindName("GenPwdLower")
$script:GenPwdNumbers = $window.FindName("GenPwdNumbers")
$script:GenPwdSymbols = $window.FindName("GenPwdSymbols")
$script:GenPwdLen = $window.FindName("GenPwdLen")
$script:GenUseSamePassword = $window.FindName("GenUseSamePassword")
$script:GenSamePassword = $window.FindName("GenSamePassword")
$script:BtnGenSamePwd = $window.FindName("BtnGenSamePwd")
$script:GenPwdExpired = $window.FindName("GenPwdExpired")
$script:GenCannotChange = $window.FindName("GenCannotChange")
$script:GenEnabled = $window.FindName("GenEnabled")
$script:BtnGenerate = $window.FindName("BtnGenerate")
$script:GenPreview = $window.FindName("GenPreview")

# Zmiana hasel
$script:ChgPassword = $window.FindName("ChgPassword")
$script:ChgPwdStrength = $window.FindName("ChgPwdStrength")
$script:ChgPwdExpired = $window.FindName("ChgPwdExpired")
$script:ChgCannotChange = $window.FindName("ChgCannotChange")
$script:ChgEnabled = $window.FindName("ChgEnabled")
$script:BtnChgGenPwd = $window.FindName("BtnChgGenPwd")
$script:ChgUserGrid = $window.FindName("ChgUserGrid")
$script:BtnRefreshUsersChg = $window.FindName("BtnRefreshUsersChg")
$script:BtnAddChangeSelected = $window.FindName("BtnAddChangeSelected")
$script:ChgGridStatus = $window.FindName("ChgGridStatus")
$script:ChgUsername = $window.FindName("ChgUsername")
$script:ChgSinglePwd = $window.FindName("ChgSinglePwd")
$script:BtnAddChange = $window.FindName("BtnAddChange")

# Usuwanie
$script:DelUserGrid = $window.FindName("DelUserGrid")
$script:DelProfileGlobal = $window.FindName("DelProfileGlobal")
$script:BtnRefreshUsers = $window.FindName("BtnRefreshUsers")
$script:BtnAddDeleteSelected = $window.FindName("BtnAddDeleteSelected")
$script:DelGridStatus = $window.FindName("DelGridStatus")

# Import CSV
$script:BtnBrowseCSV = $window.FindName("BtnBrowseCSV")
$script:CsvFilePath = $window.FindName("CsvFilePath")
$script:CsvPasteText = $window.FindName("CsvPasteText")
$script:BtnImportCSV = $window.FindName("BtnImportCSV")

# Inne
$script:BtnClearAll = $window.FindName("BtnClearAll")
$script:BtnRemoveSelected = $window.FindName("BtnRemoveSelected")
$script:BtnExecute = $window.FindName("BtnExecute")
$script:BtnSaveScript = $window.FindName("BtnSaveScript")

# ==============================================================================
# POMOCNICZE FUNKCJE UI
# ==============================================================================

function Set-Status([string]$msg, [string]$color = "#6B7280") {
    $script:StatusLabel.Text = $msg
    $script:StatusLabel.Foreground = $color
}

function Update-Counter {
    $n = $script:Accounts.Count
    $script:CounterLabel.Text = "Kont: $n"
    $script:GridCountLabel.Text = "Lacznie operacji: $n"
}

function Refresh-Grid {
    $items = [System.Collections.ObjectModel.ObservableCollection[PSCustomObject]]::new()
    foreach ($acc in $script:Accounts) {
        $actionLabel = switch ($acc.Action) {
            'add'            { '[+] Dodaj' }
            'delete'         { '[D] Usun' }
            'change_password'{ '[K] Zmien haslo' }
        }
        $opts = @()
        if ($acc.PasswordExpired)      { $opts += 'Wymus zmiane hasla' }
        if ($acc.CannotChangePassword) { $opts += 'Blokuj zmiane' }
        if (-not $acc.AccountEnabled)  { $opts += 'Konto wylaczone' }
        if ($acc.DeleteProfile)        { $opts += 'Usun profil' }

        $items.Add([PSCustomObject]@{
            ActionDisplay   = $actionLabel
            Username        = $acc.Username
            FullName        = $acc.FullName
            Password        = $acc.Password
            Group           = $acc.Group
            OptionsDisplay  = ($opts -join ', ')
        }) | Out-Null
    }
    $script:AccountGrid.ItemsSource = $items
    Update-Counter
}

function Switch-Tab([string]$active) {
    $script:PanelDodaj.Visibility  = 'Collapsed'
    $script:PanelHasla.Visibility  = 'Collapsed'
    $script:PanelUsun.Visibility   = 'Collapsed'
    $script:PanelImport.Visibility = 'Collapsed'
    $script:PanelGPO.Visibility     = 'Collapsed'
    $script:PanelDiag.Visibility    = 'Collapsed'
    $script:PanelConfig.Visibility  = 'Collapsed'
    $script:PanelSzybkie.Visibility = 'Collapsed'
    $script:PanelLog.Visibility     = 'Collapsed'
    $script:PanelApps.Visibility    = 'Collapsed'
    $script:PanelLista.Visibility   = 'Collapsed'

    $activeColor   = [System.Windows.Media.BrushConverter]::new().ConvertFrom("#E0E0F0")
    $inactiveColor = [System.Windows.Media.BrushConverter]::new().ConvertFrom("#6B7280")
    $activeBorder  = [System.Windows.Media.BrushConverter]::new().ConvertFrom("#7C3AED")
    $inactiveBorder= [System.Windows.Media.BrushConverter]::new().ConvertFrom("Transparent")

    foreach ($btn in @($script:TabDodaj, $script:TabHasla, $script:TabUsun, $script:TabImport, $script:TabGPO, $script:TabDiag, $script:TabConfig, $script:TabSzybkie, $script:TabLog, $script:TabApps, $script:TabLista)) {
        $btn.Foreground   = $inactiveColor
        $btn.BorderBrush  = $inactiveBorder
    }

    switch ($active) {
        'dodaj'  { $script:PanelDodaj.Visibility  = 'Visible'; $script:TabDodaj.Foreground  = $activeColor; $script:TabDodaj.BorderBrush  = $activeBorder }
        'hasla'  { $script:PanelHasla.Visibility  = 'Visible'; $script:TabHasla.Foreground  = $activeColor; $script:TabHasla.BorderBrush  = $activeBorder }
        'usun'   { $script:PanelUsun.Visibility   = 'Visible'; $script:TabUsun.Foreground   = $activeColor; $script:TabUsun.BorderBrush   = $activeBorder }
        'import' { $script:PanelImport.Visibility = 'Visible'; $script:TabImport.Foreground = $activeColor; $script:TabImport.BorderBrush = $activeBorder }
        'gpo'    { $script:PanelGPO.Visibility    = 'Visible'; $script:TabGPO.Foreground    = $activeColor; $script:TabGPO.BorderBrush    = $activeBorder }
        'diag'    { $script:PanelDiag.Visibility    = 'Visible'; $script:TabDiag.Foreground    = $activeColor; $script:TabDiag.BorderBrush    = $activeBorder; Load-DiagInfo }
        'config'  { $script:PanelConfig.Visibility  = 'Visible'; $script:TabConfig.Foreground  = $activeColor; $script:TabConfig.BorderBrush  = $activeBorder; Load-ConfigState }
        'szybkie' { $script:PanelSzybkie.Visibility = 'Visible'; $script:TabSzybkie.Foreground = $activeColor; $script:TabSzybkie.BorderBrush = $activeBorder }
        'log'     { $script:PanelLog.Visibility     = 'Visible'; $script:TabLog.Foreground     = $activeColor; $script:TabLog.BorderBrush     = $activeBorder }
        'apps'    { $script:PanelApps.Visibility    = 'Visible'; $script:TabApps.Foreground    = $activeColor; $script:TabApps.BorderBrush    = $activeBorder; Init-AppsControls }
        'lista'   { $script:PanelLista.Visibility   = 'Visible'; $script:TabLista.Foreground   = $activeColor; $script:TabLista.BorderBrush   = $activeBorder; Refresh-Grid }
    }
}

function Get-PwdStrengthText([string]$pwd) {
    if ($pwd.Length -eq 0) { return @('', '#6B7280') }
    $score = 0
    if ($pwd.Length -ge 8)  { $score++ }
    if ($pwd.Length -ge 12) { $score++ }
    if ($pwd -cmatch '[A-Z]') { $score++ }
    if ($pwd -cmatch '[a-z]') { $score++ }
    if ($pwd -match '\d')     { $score++ }
    if ($pwd -match '[^a-zA-Z0-9]') { $score++ }
    if ($score -le 2) { return @("Slabe haslo", "#DC2626") }
    if ($score -le 4) { return @("Srednie haslo", "#D97706") }
    return @("Silne haslo OK", "#059669")
}

function Import-CsvText([string]$text) {
    $imported = 0
    $lines = $text -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' -and -not $_.StartsWith('#') }
    foreach ($line in $lines) {
        $parts = $line -split ','
        if ($parts.Count -lt 1) { continue }
        $uname  = $parts[0].Trim()
        $pwd    = if ($parts.Count -gt 1) { $parts[1].Trim() } else { '' }
        $fn     = if ($parts.Count -gt 2) { $parts[2].Trim() } else { '' }
        $grp    = if ($parts.Count -gt 3 -and $parts[3].Trim() -ne '') { $parts[3].Trim() } else { 'Uzytkownicy' }
        $act    = if ($parts.Count -gt 4) { $parts[4].Trim().ToLower() } else { 'add' }
        if (-not $uname) { continue }
        if ($act -notin @('add','delete','change_password')) { $act = 'add' }
        $script:Accounts.Add(@{
            Username            = $uname
            FullName            = $fn
            Description         = ''
            Password            = $pwd
            Action              = $act
            Group               = $grp
            PasswordExpired     = $false
            CannotChangePassword= $false
            AccountEnabled      = $true
            DeleteProfile       = $false
        }) | Out-Null
        $imported++
    }
    return $imported
}

# ==============================================================================
# OBSLUGA ZDARZEN
# ==============================================================================

# --- Przelaczanie zakladek ---
$TabDodaj.Add_Click({  Switch-Tab 'dodaj'  })
$TabHasla.Add_Click({  Switch-Tab 'hasla'  })
$TabUsun.Add_Click({   Switch-Tab 'usun'   })
$TabImport.Add_Click({ Switch-Tab 'import' })
$TabGPO.Add_Click({    Switch-Tab 'gpo'    })
# (TabDiag/Config/Szybkie/Log clicks defined in new logic section)
$TabLista.Add_Click({  Switch-Tab 'lista'  })

# --- Sila hasla ---
$AddPassword.Add_TextChanged({
    $res = Get-PwdStrengthText $AddPassword.Text
    $AddPwdStrength.Text = $res[0]
    $AddPwdStrength.Foreground = $res[1]
})

# --- Generuj haslo (formularz dodaj) ---
$BtnGenPwd.Add_Click({
    $AddPassword.Text = New-RandomPassword -Length 10 -Upper $true -Lower $true -Numbers $true -Symbols $false
})

# --- Generuj haslo (zmiana hasla) ---
$BtnChgGenPwd.Add_Click({
    $ChgPassword.Text = New-RandomPassword -Length 10 -Upper $true -Lower $true -Numbers $true -Symbols $false
})

# --- Podglad generatora masowego ---
$updatePreview = {
    $pfx = if ($GenPrefix.Text) { $GenPrefix.Text } else { 'uczen' }
    $dig = 2; try { $dig = [int]$GenDigits.Text } catch {}
    $num = 1; try { $num = [int]$GenStart.Text } catch {}
    $fmt = "{0:D$dig}" -f $num
    $useSame = [bool]$GenUseSamePassword.IsChecked
    $pwdInfo = if ($useSame -and $GenSamePassword.Text) { "haslo: $($GenSamePassword.Text)" } else { "losowe haslo" }
    $GenPreview.Text = "Przyklad: $pfx$fmt, $pfx$('{0:D{1}}' -f ($num+1), $dig), ... | $pwdInfo"
}
$GenPrefix.Add_TextChanged($updatePreview)
$GenStart.Add_TextChanged($updatePreview)
$GenDigits.Add_TextChanged($updatePreview)

# --- PROFIL HASLA - przelaczanie ustawien ---
$GenPwdProfile.Add_SelectionChanged({
    $idx = $GenPwdProfile.SelectedIndex
    switch ($idx) {
        1 {  # Klasy 1-3: proste, krotkie
            $GenPwdUpper.IsChecked   = $false
            $GenPwdLower.IsChecked   = $true
            $GenPwdNumbers.IsChecked = $true
            $GenPwdSymbols.IsChecked = $false
            $GenPwdLen.Text          = '6'
            $GenPwdExpired.IsChecked = $false
            $GenCannotChange.IsChecked = $true
            Set-Status "Profil: Klasy 1-3 - male litery + cyfry, 6 znakow, haslo nie wygasa, uczen nie zmieni" "#7C3AED"
        }
        2 {  # Klasy 4-8: srednie
            $GenPwdUpper.IsChecked   = $true
            $GenPwdLower.IsChecked   = $true
            $GenPwdNumbers.IsChecked = $true
            $GenPwdSymbols.IsChecked = $false
            $GenPwdLen.Text          = '8'
            $GenPwdExpired.IsChecked = $true
            $GenCannotChange.IsChecked = $false
            Set-Status "Profil: Klasy 4-8 - duze+male litery + cyfry, 8 znakow" "#7C3AED"
        }
        3 {  # Nauczyciele: silne
            $GenPwdUpper.IsChecked   = $true
            $GenPwdLower.IsChecked   = $true
            $GenPwdNumbers.IsChecked = $true
            $GenPwdSymbols.IsChecked = $true
            $GenPwdLen.Text          = '12'
            $GenPwdExpired.IsChecked = $true
            $GenCannotChange.IsChecked = $false
            Set-Status "Profil: Nauczyciele - silne haslo 12 znakow z symbolami" "#7C3AED"
        }
        default {
            Set-Status "Profil: Wlasny - ustaw parametry recznie" "#6B7280"
        }
    }
    & $updatePreview
})

# --- STALE HASLO - wlacz/wylacz pole ---
$GenUseSamePassword.Add_Checked({
    $GenSamePassword.IsEnabled = $true
    $BtnGenSamePwd.IsEnabled   = $true
    $GenPwdUpper.IsEnabled     = $false
    $GenPwdLower.IsEnabled     = $false
    $GenPwdNumbers.IsEnabled   = $false
    $GenPwdSymbols.IsEnabled   = $false
    $GenPwdLen.IsEnabled       = $false
    & $updatePreview
})
$GenUseSamePassword.Add_Unchecked({
    $GenSamePassword.IsEnabled = $false
    $BtnGenSamePwd.IsEnabled   = $false
    $GenPwdUpper.IsEnabled     = $true
    $GenPwdLower.IsEnabled     = $true
    $GenPwdNumbers.IsEnabled   = $true
    $GenPwdSymbols.IsEnabled   = $true
    $GenPwdLen.IsEnabled       = $true
    & $updatePreview
})
$GenSamePassword.Add_TextChanged({ & $updatePreview })

# --- GENERUJ LOSOWE STALE HASLO ---
$BtnGenSamePwd.Add_Click({
    $GenSamePassword.Text = New-RandomPassword -Length ([int]$GenPwdLen.Text) `
        -Upper   ([bool]$GenPwdUpper.IsChecked) `
        -Lower   ([bool]$GenPwdLower.IsChecked) `
        -Numbers ([bool]$GenPwdNumbers.IsChecked) `
        -Symbols ([bool]$GenPwdSymbols.IsChecked)
})

# --- DODAJ POJEDYNCZE KONTO ---
$BtnAddAccount.Add_Click({
    $uname = $AddUsername.Text.Trim()
    if (-not $uname) {
        Set-Status "Podaj nazwe konta!" "#DC2626"
        return
    }
    $script:Accounts.Add(@{
        Username             = (ConvertTo-SafeUsername $uname)
        FullName             = $AddFullname.Text.Trim()
        Description          = $AddDescription.Text.Trim()
        Password             = $AddPassword.Text.Trim()
        Action               = 'add'
        Group                = $AddGroup.Text
        PasswordExpired      = $AddPwdExpired.IsChecked
        CannotChangePassword = $AddCannotChangePwd.IsChecked
        AccountEnabled       = $AddAccountEnabled.IsChecked
        DeleteProfile        = $false
    }) | Out-Null
    Set-Status "Dodano konto: $(ConvertTo-SafeUsername $uname)" "#059669"
    Update-Counter
    $AddUsername.Text = ''
    $AddPassword.Text = ''
    $AddFullname.Text = ''
    $AddDescription.Text = ''
})

# --- GENERATOR MASOWY ---
$BtnGenerate.Add_Click({
    $pfx   = $GenPrefix.Text.Trim()
    $fnpfx = $GenFullnamePrefix.Text.Trim()
    $grp   = $GenGroup.Text
    $start = 1;  try { $start = [int]$GenStart.Text } catch {}
    $count = 15; try { $count = [int]$GenCount.Text } catch {}
    $dig   = 2;  try { $dig   = [int]$GenDigits.Text } catch {}
    $plen  = 10; try { $plen  = [int]$GenPwdLen.Text } catch {}
    $useSame  = [bool]$GenUseSamePassword.IsChecked
    $samePwd  = $GenSamePassword.Text.Trim()

    if (-not $pfx) { Set-Status "Podaj prefiks nazwy konta!" "#DC2626"; return }
    if ($count -le 0 -or $count -gt 500) { Set-Status "Liczba kont musi byc od 1 do 500!" "#DC2626"; return }
    if ($useSame -and -not $samePwd) { Set-Status "Wpisz stale haslo lub odznacz opcje!" "#DC2626"; return }

    for ($i = $start; $i -lt ($start + $count); $i++) {
        $numStr = "{0:D$dig}" -f $i
        $uname  = ConvertTo-SafeUsername ($pfx + $numStr)
        $fn     = if ($fnpfx) { "$fnpfx $numStr" } else { '' }

        # Haslo: stale dla wszystkich LUB losowe dla kazdego
        $pwd = if ($useSame) {
            $samePwd
        } else {
            New-RandomPassword -Length $plen `
                -Upper   ([bool]$GenPwdUpper.IsChecked) `
                -Lower   ([bool]$GenPwdLower.IsChecked) `
                -Numbers ([bool]$GenPwdNumbers.IsChecked) `
                -Symbols ([bool]$GenPwdSymbols.IsChecked)
        }

        $script:Accounts.Add(@{
            Username             = $uname
            FullName             = $fn
            Description          = 'Konto lokalne utworzone masowo.'
            Password             = $pwd
            Action               = 'add'
            Group                = $grp
            PasswordExpired      = [bool]$GenPwdExpired.IsChecked
            CannotChangePassword = [bool]$GenCannotChange.IsChecked
            AccountEnabled       = [bool]$GenEnabled.IsChecked
            DeleteProfile        = $false
        }) | Out-Null
    }
    $pwdDesc = if ($useSame) { "haslo: $samePwd" } else { "losowe hasla" }
    Set-Status "Wygenerowano $count kont ($pfx$("{0:D$dig}" -f $start)-$pfx$("{0:D$dig}" -f ($start+$count-1))) | $pwdDesc" "#059669"
    Update-Counter
    Switch-Tab 'lista'
})

# --- SILA HASLA (pole wspolne) ---
$script:ChgPassword.Add_TextChanged({
    $res = Get-PwdStrengthText $script:ChgPassword.Text
    $script:ChgPwdStrength.Text = $res[0]
    $script:ChgPwdStrength.Foreground = $res[1]
})

# --- GENERUJ HASLO (zmiana hasel) ---
$script:BtnChgGenPwd.Add_Click({
    $script:ChgPassword.Text = New-RandomPassword -Length 10 -Upper $true -Lower $true -Numbers $true -Symbols $false
})

# --- ZALADUJ KONTA DO PANELU ZMIANY HASEL ---
function Load-SystemUsersForChange {
    $script:ChgGridStatus.Text = "Ladowanie kont z systemu..."
    $script:ChgGridStatus.Foreground = "#D97706"

    $items = [System.Collections.ObjectModel.ObservableCollection[PSCustomObject]]::new()
    try {
        $users = Get-LocalUser -ErrorAction Stop | Sort-Object Name
        foreach ($u in $users) {
            $groups = @()
            try {
                $allGroups = Get-LocalGroup -ErrorAction SilentlyContinue
                foreach ($g in $allGroups) {
                    $members = Get-LocalGroupMember -Group $g.Name -ErrorAction SilentlyContinue
                    if ($members | Where-Object { $_.Name -like "*\$($u.Name)" -or $_.Name -eq $u.Name }) {
                        $groups += $g.Name
                    }
                }
            } catch {}
            $lastLogon = if ($u.LastLogon) { $u.LastLogon.ToString("yyyy-MM-dd HH:mm") } else { "Nigdy" }
            $status = if ($u.Enabled) { "Aktywne" } else { "Wylaczone" }
            if ($u.Name -eq $env:USERNAME) { $status += " | Aktualnie zalogowany" }

            $items.Add([PSCustomObject]@{
                Selected   = $false
                Username   = $u.Name
                FullName   = $u.FullName
                Groups     = ($groups -join ', ')
                LastLogon  = $lastLogon
                StatusInfo = $status
            }) | Out-Null
        }
        $ChgUserGrid.ItemsSource = $items
        $ChgGridStatus.Text = "Zaladowano $($items.Count) kont. Zaznacz konta i podaj nowe haslo powyzej."
        $ChgGridStatus.Foreground = "#6B7280"
    } catch {
        $ChgGridStatus.Text = "Blad odczytu kont: $_"
        $ChgGridStatus.Foreground = "#DC2626"
    }
}

$BtnRefreshUsersChg.Add_Click({ Load-SystemUsersForChange })

# --- DODAJ ZMIANE HASLA DLA ZAZNACZONYCH ---
$BtnAddChangeSelected.Add_Click({
    $pwd = $ChgPassword.Text.Trim()
    if (-not $pwd) { Set-Status "Podaj nowe haslo w polu powyzej!" "#DC2626"; return }

    $items = $ChgUserGrid.ItemsSource
    if (-not $items) { Set-Status "Najpierw kliknij [Odswierz liste]!" "#D97706"; return }

    $selected = @($items | Where-Object { $_.Selected -eq $true })
    if ($selected.Count -eq 0) { Set-Status "Nie zaznaczono zadnych kont." "#D97706"; return }

    $added = 0
    foreach ($item in $selected) {
        $exists = $script:Accounts | Where-Object { $_.Username -eq $item.Username -and $_.Action -eq 'change_password' }
        if ($exists) { continue }
        $script:Accounts.Add(@{
            Username             = $item.Username
            FullName             = $item.FullName
            Description          = ''
            Password             = $pwd
            Action               = 'change_password'
            Group                = ''
            PasswordExpired      = [bool]$ChgPwdExpired.IsChecked
            CannotChangePassword = [bool]$ChgCannotChange.IsChecked
            AccountEnabled       = [bool]$ChgEnabled.IsChecked
            DeleteProfile        = $false
        }) | Out-Null
        $added++
    }
    Set-Status "Dodano zmiane hasla dla $added kont (haslo: $pwd)" "#059669"
    Update-Counter
    Switch-Tab 'lista'
})

# --- POJEDYNCZA ZMIANA HASLA (recznie) ---
$BtnAddChange.Add_Click({
    $uname = $ChgUsername.Text.Trim()
    $pwd   = $ChgSinglePwd.Text.Trim()
    if (-not $uname) { Set-Status "Podaj nazwe konta!" "#DC2626"; return }
    if (-not $pwd)   { Set-Status "Podaj nowe haslo!" "#DC2626"; return }
    $script:Accounts.Add(@{
        Username             = $uname
        FullName             = ''
        Description          = ''
        Password             = $pwd
        Action               = 'change_password'
        Group                = ''
        PasswordExpired      = [bool]$ChgPwdExpired.IsChecked
        CannotChangePassword = [bool]$script:ChgCannotChange.IsChecked
        AccountEnabled       = [bool]$script:ChgEnabled.IsChecked
        DeleteProfile        = $false
    }) | Out-Null
    Set-Status "Dodano zmiane hasla dla: $uname" "#059669"
    Update-Counter
    $script:ChgUsername.Text = ''
    $script:ChgSinglePwd.Text = ''
})

# --- ODCZYT KONT Z SYSTEMU ---
# Konta ktorych NIE MOZNA usunac (chronione)
$script:ProtectedAccounts = @(
    'Administrator', 'admin', 'DefaultAccount', 'Guest', 'WDAGUtilityAccount',
    $env:USERNAME  # aktualnie zalogowany uzytkownik
)

function Get-ProtectedReason([string]$username, $userObj) {
    if ($username -eq $env:USERNAME) {
        return "Aktualnie zalogowany uzytkownik - nie mozna usunac"
    }
    if ($username -in @('Administrator','admin')) {
        return "Wbudowane konto administratora - chronione przez system"
    }
    if ($username -in @('DefaultAccount','WDAGUtilityAccount')) {
        return "Konto systemowe Windows - wymagane przez OS"
    }
    if ($username -eq 'Guest') {
        return "Wbudowane konto goscia - chronione przez system"
    }
    # Sprawdz czy konto jest w grupie Administratorzy i jest jedynym adminem
    try {
        $admins = @(Get-LocalGroupMember -Group "Administrators" -ErrorAction SilentlyContinue |
                    Where-Object { $_.ObjectClass -eq 'User' })
        if (-not $admins) {
            $admins = @(Get-LocalGroupMember -Group "Administratorzy" -ErrorAction SilentlyContinue |
                        Where-Object { $_.ObjectClass -eq 'User' })
        }
        if ($admins.Count -eq 1 -and ($admins[0].Name -like "*\$username" -or $admins[0].Name -eq $username)) {
            return "Jedyny administrator w systemie - usuniecie zablokuje dostep"
        }
    } catch {}
    return $null  # mozna usunac
}

function Load-SystemUsers {
    $script:DelGridStatus.Text = "Ladowanie kont z systemu..."
    $script:DelGridStatus.Foreground = "#D97706"

    $items = [System.Collections.ObjectModel.ObservableCollection[PSCustomObject]]::new()

    try {
        $users = Get-LocalUser -ErrorAction Stop | Sort-Object Name

        foreach ($u in $users) {
            # Pobierz grupy
            $groups = @()
            try {
                $allGroups = Get-LocalGroup -ErrorAction SilentlyContinue
                foreach ($g in $allGroups) {
                    $members = Get-LocalGroupMember -Group $g.Name -ErrorAction SilentlyContinue
                    if ($members | Where-Object { $_.Name -like "*\$($u.Name)" -or $_.Name -eq $u.Name }) {
                        $groups += $g.Name
                    }
                }
            } catch {}

            # Ostatnie logowanie
            $lastLogon = if ($u.LastLogon) { $u.LastLogon.ToString("yyyy-MM-dd HH:mm") } else { "Nigdy" }

            # Sprawdz czy chronione
            $protectedReason = Get-ProtectedReason $u.Name $u
            $canDelete = ($null -eq $protectedReason)

            $statusInfo = if ($canDelete) {
                $st = if ($u.Enabled) { "Aktywne" } else { "Wylaczone" }
                if ($u.PasswordExpires) { $st += " | Haslo wygasa: " + $u.PasswordExpires.ToString("yyyy-MM-dd") }
                $st
            } else {
                "CHRONIONE: $protectedReason"
            }

            $items.Add([PSCustomObject]@{
                Selected   = $false
                Username   = $u.Name
                FullName   = $u.FullName
                Groups     = ($groups -join ', ')
                LastLogon  = $lastLogon
                StatusInfo = $statusInfo
                CanDelete  = $canDelete
            }) | Out-Null
        }

        $DelUserGrid.ItemsSource = $items
        $total   = $items.Count
        $canDel  = ($items | Where-Object { $_.CanDelete }).Count
        $blocked = $total - $canDel
        $DelGridStatus.Text = "Zaladowano $total kont: $canDel mozna usunac, $blocked chronionych."
        $DelGridStatus.Foreground = "#6B7280"

    } catch {
        $DelGridStatus.Text = "Blad odczytu kont: $_"
        $DelGridStatus.Foreground = "#DC2626"
    }
}

$BtnRefreshUsers.Add_Click({ Load-SystemUsers })

# --- DODAJ ZAZNACZONE DO KOLEJKI ---
$BtnAddDeleteSelected.Add_Click({
    $items = $DelUserGrid.ItemsSource
    if (-not $items) {
        Set-Status "Najpierw kliknij [Odswierz liste]!" "#D97706"
        return
    }
    $selected = @($items | Where-Object { $_.Selected -eq $true -and $_.CanDelete -eq $true })
    if ($selected.Count -eq 0) {
        Set-Status "Nie zaznaczono zadnych kont do usuniecia (lub zaznaczone sa chronione)." "#D97706"
        return
    }
    $delProfile = [bool]$DelProfileGlobal.IsChecked
    $added = 0
    foreach ($item in $selected) {
        # Sprawdz czy juz w kolejce
        $exists = $script:Accounts | Where-Object { $_.Username -eq $item.Username -and $_.Action -eq 'delete' }
        if ($exists) { continue }
        $script:Accounts.Add(@{
            Username             = $item.Username
            FullName             = $item.FullName
            Description          = ''
            Password             = ''
            Action               = 'delete'
            Group                = ''
            PasswordExpired      = $false
            CannotChangePassword = $false
            AccountEnabled       = $true
            DeleteProfile        = $delProfile
        }) | Out-Null
        $added++
    }
    Set-Status "Dodano $added kont do kolejki usuniecia." "#059669"
    Update-Counter
    Switch-Tab 'lista'
})

# --- PRZEGLADAJ PLIK CSV ---
$BtnBrowseCSV.Add_Click({
    $dialog = [Microsoft.Win32.OpenFileDialog]::new()
    $dialog.Filter = "Pliki CSV (*.csv;*.txt)|*.csv;*.txt|Wszystkie pliki|*.*"
    $dialog.Title = "Wybierz plik CSV z kontami"
    if ($dialog.ShowDialog()) {
        $CsvFilePath.Text = $dialog.FileName
        $CsvPasteText.Text = [System.IO.File]::ReadAllText($dialog.FileName, [System.Text.Encoding]::UTF8)
    }
})

# --- IMPORTUJ CSV ---
$BtnImportCSV.Add_Click({
    $text = $CsvPasteText.Text.Trim()
    if (-not $text) { Set-Status "Brak danych CSV do importu!" "#DC2626"; return }
    $n = Import-CsvText $text
    Set-Status "Zaimportowano $n kont z CSV." "#059669"
    Update-Counter
    $CsvPasteText.Text = ''
    Switch-Tab 'lista'
})

# --- WYCZYSC LISTE ---
$BtnClearAll.Add_Click({
    $res = [System.Windows.MessageBox]::Show("Czy na pewno chcesz usunac wszystkie $($script:Accounts.Count) operacje?",
        "Potwierdz", "YesNo", "Warning")
    if ($res -eq 'Yes') {
        $script:Accounts.Clear()
        Refresh-Grid
        Set-Status "Lista wyczyszczona." "#6B7280"
    }
})

# --- USUN ZAZNACZONE ---
$BtnRemoveSelected.Add_Click({
    $selected = $AccountGrid.SelectedItems
    if (-not $selected -or $selected.Count -eq 0) {
        Set-Status "Zaznacz wiersze do usuniecia." "#D97706"
        return
    }
    # Usun po indeksach (od tylu)
    $indices = @()
    foreach ($item in $selected) {
        $idx = $AccountGrid.Items.IndexOf($item)
        if ($idx -ge 0) { $indices += $idx }
    }
    foreach ($idx in ($indices | Sort-Object -Descending)) {
        if ($idx -lt $script:Accounts.Count) {
            $script:Accounts.RemoveAt($idx)
        }
    }
    Refresh-Grid
    Set-Status "Usunieto zaznaczone pozycje." "#059669"
})

# --- ZAPISZ SKRYPT .PS1 ---
$BtnSaveScript.Add_Click({
    if ($script:Accounts.Count -eq 0) {
        Set-Status "Brak kont na liscie - dodaj konta przed zapisem." "#D97706"
        return
    }
    $dialog = [Microsoft.Win32.SaveFileDialog]::new()
    $dialog.Filter   = "Skrypt PowerShell (*.ps1)|*.ps1"
    $dialog.FileName = "Konta_Lokalne_$(Get-Date -Format 'yyyyMMdd_HHmm').ps1"
    $dialog.Title    = "Zapisz skrypt PowerShell"
    if ($dialog.ShowDialog()) {
        $script = New-AccountScript -Accounts $script:Accounts -AutoElevate $true
        [System.IO.File]::WriteAllText($dialog.FileName, $script, [System.Text.Encoding]::UTF8)
        Set-Status "Skrypt zapisany: $($dialog.FileName)" "#059669"
        [System.Windows.MessageBox]::Show(
            "Skrypt zapisano pomyslnie!`n`n$($dialog.FileName)`n`nMozesz teraz uruchomic go na docelowych komputerach.",
            "Zapisano", "OK", "Information")
    }
})

# --- WYKONAJ BEZPOSREDNIO W PS ---
$BtnExecute.Add_Click({
    if ($script:Accounts.Count -eq 0) {
        Set-Status "Brak kont na liscie!" "#DC2626"
        [System.Windows.MessageBox]::Show("Dodaj konta lub zaimportuj CSV przed wykonaniem.", "Brak kont", "OK", "Warning")
        return
    }

    $adds    = @($script:Accounts | Where-Object { $_.Action -eq 'add' }).Count
    $dels    = @($script:Accounts | Where-Object { $_.Action -eq 'delete' }).Count
    $changes = @($script:Accounts | Where-Object { $_.Action -eq 'change_password' }).Count

    $summary = "Czy wykonac nastepujace operacje na TYM komputerze?`n`n"
    if ($adds    -gt 0) { $summary += "  [+] Dodaj konta:       $adds`n" }
    if ($dels    -gt 0) { $summary += "  [D] Usun konta:       $dels`n" }
    if ($changes -gt 0) { $summary += "  [K] Zmien hasla:      $changes`n" }
    $summary += "`nLacznie: $($script:Accounts.Count) operacji.`n`n[!] Operacja wykona sie od razu w PowerShell!"

    $res = [System.Windows.MessageBox]::Show($summary, "Potwierdz wykonanie", "YesNo", "Warning")
    if ($res -ne 'Yes') { return }

    Set-Status "Wykonywanie operacji..." "#D97706"

    # Generuj tymczasowy skrypt i wykonaj
    $tempScript = [System.IO.Path]::GetTempFileName() -replace '\.tmp$', '.ps1'
    $scriptContent = New-AccountScript -Accounts $script:Accounts -AutoElevate $false
    [System.IO.File]::WriteAllText($tempScript, $scriptContent, [System.Text.Encoding]::UTF8)

    try {
        # Uruchom w nowym oknie PowerShell - widoczne, z kolorami, bez zamykania po koncu
        $psArgs = "-NoProfile -ExecutionPolicy Bypass -File `"$tempScript`""
        $proc = Start-Process powershell -ArgumentList $psArgs -Wait -PassThru
        if ($proc.ExitCode -eq 0) {
            Set-Status "Operacje zakonczone pomyslnie. (ExitCode: 0)" "#059669"
        } else {
            Set-Status "Zakonczono z kodem: $($proc.ExitCode) - sprawdz konsole PS." "#D97706"
        }
    } catch {
        Set-Status "Blad uruchamiania skryptu: $_" "#DC2626"
    } finally {
        Remove-Item $tempScript -Force -ErrorAction SilentlyContinue
    }
})

# ==============================================================================
# GPO - ZASADY GRUPY (rejestr per-uzytkownik + HKLM)
# ==============================================================================

$script:GPOPolicies = @{
    BlockStore          = @{ Hive='HKLM'; Key='SOFTWARE\Policies\Microsoft\WindowsStore';                          Val='RemoveWindowsStore';            On=1;   Off=0;  Type='DWord'  }
    BlockInstall        = @{ Hive='HKLM'; Key='SOFTWARE\Policies\Microsoft\Windows\Installer';                     Val='DisableMSI';                    On=1;   Off=0;  Type='DWord'  }
    BlockWinUpdate      = @{ Hive='HKLM'; Key='SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU';              Val='NoAutoUpdate';                  On=1;   Off=0;  Type='DWord'  }
    BlockControlPanel   = @{ Hive='HKCU'; Key='SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer';       Val='NoControlPanel';                On=1;   Off=0;  Type='DWord'  }
    BlockTaskManager    = @{ Hive='HKCU'; Key='SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System';         Val='DisableTaskMgr';                On=1;   Off=0;  Type='DWord'  }
    BlockCMD            = @{ Hive='HKCU'; Key='SOFTWARE\Policies\Microsoft\Windows\System';                        Val='DisableCMD';                    On=2;   Off=0;  Type='DWord'  }
    BlockRegedit        = @{ Hive='HKCU'; Key='SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System';         Val='DisableRegistryTools';          On=1;   Off=0;  Type='DWord'  }
    EdgeSmartScreen     = @{ Hive='HKLM'; Key='SOFTWARE\Policies\Microsoft\MicrosoftEdge\PhishingFilter';          Val='EnabledV9';                     On=1;   Off=0;  Type='DWord'  }
    EdgeLockSearch      = @{ Hive='HKLM'; Key='SOFTWARE\Policies\Microsoft\Edge';                                  Val='DefaultSearchProviderEnabled';  On=1;   Off=0;  Type='DWord'  }
    EdgeNoExtensions    = @{ Hive='HKLM'; Key='SOFTWARE\Policies\Microsoft\Edge\ExtensionInstallBlocklist';        Val='1';                             On='*'; Off=''; Type='String' }
    EdgeSafeSearch      = @{ Hive='HKLM'; Key='SOFTWARE\Policies\Microsoft\Edge';                                  Val='ForceBingSafeSearch';           On=1;   Off=0;  Type='DWord'  }
    BlockUSB            = @{ Hive='HKLM'; Key='SYSTEM\CurrentControlSet\Services\USBSTOR';                         Val='Start';                         On=4;   Off=3;  Type='DWord'  }
    HideNetDrives       = @{ Hive='HKCU'; Key='SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer';       Val='NoNetConnectDisconnect';        On=1;   Off=0;  Type='DWord'  }
    NoDesktopChange     = @{ Hive='HKCU'; Key='SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\ActiveDesktop';  Val='NoChangingWallPaper';           On=1;   Off=0;  Type='DWord'  }
    NoRightClickDesktop = @{ Hive='HKCU'; Key='SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer';       Val='NoViewContextMenu';             On=1;   Off=0;  Type='DWord'  }
}

function Get-GPOCheckboxMap {
    return @{
        BlockStore           = $script:GPO_BlockStore
        BlockInstall         = $script:GPO_BlockInstall
        BlockWinUpdate       = $script:GPO_BlockWinUpdate
        BlockControlPanel    = $script:GPO_BlockControlPanel
        BlockTaskManager     = $script:GPO_BlockTaskManager
        BlockCMD             = $script:GPO_BlockCMD
        BlockRegedit         = $script:GPO_BlockRegedit
        EdgeSmartScreen      = $script:GPO_EdgeSmartScreen
        EdgeLockSearch       = $script:GPO_EdgeLockSearch
        EdgeNoExtensions     = $script:GPO_EdgeNoExtensions
        EdgeSafeSearch       = $script:GPO_EdgeSafeSearch
        BlockUSB             = $script:GPO_BlockUSB
        HideNetDrives        = $script:GPO_HideNetDrives
        NoDesktopChange      = $script:GPO_NoDesktopChange
        NoRightClickDesktop  = $script:GPO_NoRightClickDesktop
    }
}

function Load-GPOUserList {
    $script:GPOStatusLabel.Text = "Ladowanie kont..."
    $script:GPOStatusLabel.Foreground = "#D97706"
    $items = [System.Collections.ObjectModel.ObservableCollection[PSCustomObject]]::new()
    try {
        $users = Get-LocalUser -ErrorAction Stop |
                 Where-Object { $_.Name -notin @('DefaultAccount','WDAGUtilityAccount','Guest') } |
                 Sort-Object Name
        foreach ($u in $users) {
            $st = if ($u.Enabled) { "Aktywne" } else { "Wylaczone" }
            if ($u.Name -eq $env:USERNAME) { $st += " (aktualnie zalogowany)" }
            $items.Add([PSCustomObject]@{ Username=$u.Name; StatusInfo=$st }) | Out-Null
        }
        $script:GPOUserList.ItemsSource = $items
        $script:GPOStatusLabel.Text = "Zaladowano $($items.Count) kont. Kliknij konto aby zaladowac zasady."
        $script:GPOStatusLabel.Foreground = "#6B7280"
    } catch {
        $script:GPOStatusLabel.Text = "Blad odczytu kont: $_"
        $script:GPOStatusLabel.Foreground = "#DC2626"
    }
}

function Load-GPOForUser([string]$Username) {
    $script:GPOCurrentUser.Text = "Zasady dla konta: $Username"
    $script:GPOStatusLabel.Text = "Odczytywanie stanu rejestru dla $Username..."
    $script:GPOStatusLabel.Foreground = "#D97706"
    $sid = $null
    try { $sid = (New-Object System.Security.Principal.NTAccount($Username)).Translate([System.Security.Principal.SecurityIdentifier]).Value } catch {}
    $map = Get-GPOCheckboxMap
    foreach ($policyKey in $script:GPOPolicies.Keys) {
        $p  = $script:GPOPolicies[$policyKey]
        $cb = $map[$policyKey]
        if (-not $cb) { continue }
        try {
            $regPath = if ($p.Hive -eq 'HKCU' -and $sid) { "Registry::HKU\$sid\$($p.Key)" } else { "Registry::$($p.Hive)\$($p.Key)" }
            $val = Get-ItemPropertyValue -Path $regPath -Name $p.Val -ErrorAction Stop
            $cb.IsChecked = ($val -ne $null -and "$val" -eq "$($p.On)")
        } catch { $cb.IsChecked = $false }
    }
    $script:GPOStatusLabel.Text = "Zaladowano zasady dla: $Username  |  Zmien checkboxy i kliknij [ZASTOSUJ]."
    $script:GPOStatusLabel.Foreground = "#059669"
}

function New-GPOScript([string]$Username, [hashtable]$Settings) {
    $sid = $null
    try { $sid = (New-Object System.Security.Principal.NTAccount($Username)).Translate([System.Security.Principal.SecurityIdentifier]).Value } catch {}
    $sb = [System.Text.StringBuilder]::new()
    [void]$sb.AppendLine("# GPO - Zasady lokalne dla uzytkownika: $Username")
    [void]$sb.AppendLine("# Wygenerowano: $(Get-Date -Format 'yyyy-MM-dd HH:mm')")
    [void]$sb.AppendLine('$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)')
    [void]$sb.AppendLine('if (-not $isAdmin) { Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs; exit }')
    [void]$sb.AppendLine("")
    if ($sid) {
        [void]$sb.AppendLine("reg load `"HKU\$sid`" `"C:\Users\$Username\NTUSER.DAT`" 2>nul")
        [void]$sb.AppendLine("")
    }
    foreach ($policyKey in $script:GPOPolicies.Keys) {
        $p      = $script:GPOPolicies[$policyKey]
        $enable = $Settings[$policyKey]
        $hive   = if ($p.Hive -eq 'HKCU' -and $sid) { "HKU\$sid" } else { $p.Hive }
        $path   = "Registry::$hive\$($p.Key)"
        [void]$sb.AppendLine("# [$policyKey] $(if($enable){'WLACZONE'}else{'WYLACZONE'})")
        [void]$sb.AppendLine("New-Item -Path `"$path`" -Force -ErrorAction SilentlyContinue | Out-Null")
        if ($enable) {
            if ("$($p.On)" -eq '') {
                [void]$sb.AppendLine("Remove-ItemProperty -Path `"$path`" -Name `"$($p.Val)`" -ErrorAction SilentlyContinue")
            } else {
                [void]$sb.AppendLine("Set-ItemProperty -Path `"$path`" -Name `"$($p.Val)`" -Value $($p.On) -Type $($p.Type) -Force -ErrorAction SilentlyContinue")
            }
        } else {
            if ($null -ne $p.Off -and "$($p.Off)" -ne '') {
                [void]$sb.AppendLine("Set-ItemProperty -Path `"$path`" -Name `"$($p.Val)`" -Value $($p.Off) -Type $($p.Type) -Force -ErrorAction SilentlyContinue")
            } else {
                [void]$sb.AppendLine("Remove-ItemProperty -Path `"$path`" -Name `"$($p.Val)`" -ErrorAction SilentlyContinue")
            }
        }
        [void]$sb.AppendLine("")
    }
    if ($sid) {
        [void]$sb.AppendLine("[System.GC]::Collect()")
        [void]$sb.AppendLine("Start-Sleep -Milliseconds 500")
        [void]$sb.AppendLine("reg unload `"HKU\$sid`" 2>nul")
        [void]$sb.AppendLine("")
    }
    [void]$sb.AppendLine("Write-Host `"[+] Zasady GPO zastosowane dla: $Username`" -ForegroundColor Green")
    [void]$sb.AppendLine('Read-Host "Nacisnij Enter aby zakonczyc..."')
    return $sb.ToString()
}

$BtnGPORefresh.Add_Click({ Load-GPOUserList })

$GPOUserList.Add_SelectionChanged({
    $sel = $GPOUserList.SelectedItem
    if ($sel) { Load-GPOForUser $sel.Username }
})

$BtnGPOApply.Add_Click({
    $sel = $GPOUserList.SelectedItem
    if (-not $sel) { $GPOStatusLabel.Text = "Wybierz konto z listy!"; $GPOStatusLabel.Foreground = "#DC2626"; return }
    $map = Get-GPOCheckboxMap
    $settings = @{}
    foreach ($k in $map.Keys) { $settings[$k] = [bool]$map[$k].IsChecked }
    $on  = ($settings.Values | Where-Object { $_ }).Count
    $off = ($settings.Values | Where-Object { -not $_ }).Count
    $msg = "Zastosowac zasady dla: '$($sel.Username)'?`n`nWlaczone: $on  |  Wylaczone: $off`n`nWymaga uprawnien Administratora."
    if ([System.Windows.MessageBox]::Show($msg,"Potwierdzenie GPO","YesNo","Warning") -ne 'Yes') { return }
    $tmp = [System.IO.Path]::GetTempFileName() -replace '\.tmp$','.ps1'
    [System.IO.File]::WriteAllText($tmp, (New-GPOScript -Username $sel.Username -Settings $settings), [System.Text.Encoding]::UTF8)
    try {
        $proc = Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$tmp`"" -Wait -PassThru
        $GPOStatusLabel.Foreground = if ($proc.ExitCode -eq 0) { "#059669" } else { "#D97706" }
        $GPOStatusLabel.Text = if ($proc.ExitCode -eq 0) { "Zasady zastosowane dla: $($sel.Username)" } else { "Zakonczone z kodem $($proc.ExitCode)" }
        Set-Status "GPO zastosowane dla: $($sel.Username)" "#059669"
    } catch {
        $GPOStatusLabel.Text = "Blad: $_"; $GPOStatusLabel.Foreground = "#DC2626"
    } finally {
        Remove-Item $tmp -Force -ErrorAction SilentlyContinue
    }
})

$BtnGPOSaveScript.Add_Click({
    $sel = $GPOUserList.SelectedItem
    if (-not $sel) { $GPOStatusLabel.Text = "Wybierz konto z listy!"; return }
    $map = Get-GPOCheckboxMap
    $settings = @{}
    foreach ($k in $map.Keys) { $settings[$k] = [bool]$map[$k].IsChecked }
    $dlg = [Microsoft.Win32.SaveFileDialog]::new()
    $dlg.Filter   = "Skrypt PowerShell (*.ps1)|*.ps1"
    $dlg.FileName = "GPO_$($sel.Username)_$(Get-Date -Format 'yyyyMMdd').ps1"
    if ($dlg.ShowDialog()) {
        [System.IO.File]::WriteAllText($dlg.FileName, (New-GPOScript -Username $sel.Username -Settings $settings), [System.Text.Encoding]::UTF8)
        $script:GPOStatusLabel.Text = "Zapisano: $($dlg.FileName)"
        $script:GPOStatusLabel.Foreground = "#059669"
    }
})

# ==============================================================================
# PROGRAMY - APPLOCKER / UDOSTEPNIANIE SKROTOW
# ==============================================================================

function Get-InstalledApps {
    $apps = [System.Collections.Generic.List[PSCustomObject]]::new()

    # 1. Programy z rejestru (x64 + x86)
    $regPaths = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )
    foreach ($path in $regPaths) {
        try {
            Get-ItemProperty $path -ErrorAction SilentlyContinue |
            Where-Object { $_.DisplayName -and $_.DisplayName.Trim() -ne '' } |
            ForEach-Object {
                $exe = ''
                if ($_.InstallLocation) {
                    $candidates = Get-ChildItem -Path $_.InstallLocation -Filter '*.exe' -ErrorAction SilentlyContinue |
                                  Where-Object { $_.Name -notmatch 'uninstall|setup|update|helper|crash' } |
                                  Sort-Object Length -Descending | Select-Object -First 1
                    if ($candidates) { $exe = $candidates.FullName }
                }
                if (-not $exe -and $_.DisplayIcon) {
                    $icon = ($_.DisplayIcon -split ',')[0].Trim('"')
                    if ($icon -match '\.exe$' -and (Test-Path $icon)) { $exe = $icon }
                }
                if ($_.DisplayName -and $exe) {
                    $apps.Add([PSCustomObject]@{
                        Selected  = $false
                        Name      = $_.DisplayName.Trim()
                        Publisher = if ($_.Publisher) { $_.Publisher.Trim() } else { '' }
                        ExePath   = $exe
                        Status    = 'Dostepny'
                        Source    = 'Registry'
                    }) | Out-Null
                }
            }
        } catch {}
    }

    # 2. Skroty z menu Start (All Users)
    $startMenuPaths = @(
        "$env:ProgramData\Microsoft\Windows\Start Menu\Programs",
        "$env:APPDATA\Microsoft\Windows\Start Menu\Programs"
    )
    foreach ($smPath in $startMenuPaths) {
        if (-not (Test-Path $smPath)) { continue }
        Get-ChildItem -Path $smPath -Filter '*.lnk' -Recurse -ErrorAction SilentlyContinue | ForEach-Object {
            try {
                $sh  = New-Object -ComObject WScript.Shell
                $lnk = $sh.CreateShortcut($_.FullName)
                $target = $lnk.TargetPath
                if ($target -match '\.exe$' -and (Test-Path $target) -and
                    $target -notmatch 'uninstall|setup|update') {
                    $name = [System.IO.Path]::GetFileNameWithoutExtension($_.Name)
                    if (-not ($apps | Where-Object { $_.ExePath -eq $target })) {
                        $apps.Add([PSCustomObject]@{
                            Selected  = $false
                            Name      = $name
                            Publisher = ''
                            ExePath   = $target
                            Status    = 'Skrot'
                            Source    = 'StartMenu'
                        }) | Out-Null
                    }
                }
            } catch {}
        }
    }

    # Odfiltruj duplikaty po ExePath, posortuj
    $unique = $apps | Sort-Object Name | Group-Object ExePath | ForEach-Object { $_.Group[0] }
    return @($unique)
}

function Get-AppShareStatus([string]$ExePath, [string]$Username) {
    # Sprawdz czy skrot istnieje juz w wspolnym menu Start
    $appName = [System.IO.Path]::GetFileNameWithoutExtension($ExePath)
    $sharedPath = "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\$appName.lnk"
    return (Test-Path $sharedPath)
}

function New-AppRulesScript([string]$Username, [array]$Apps, [bool]$IsWhitelist) {
    $sid = $null
    try { $sid = (New-Object System.Security.Principal.NTAccount($Username)).Translate([System.Security.Principal.SecurityIdentifier]).Value } catch {}

    $mode = if ($IsWhitelist) { "BIALA LISTA (tylko zaznaczone dozwolone)" } else { "CZARNA LISTA (zaznaczone zablokowane)" }
    $sb = [System.Text.StringBuilder]::new()
    [void]$sb.AppendLine("# AppLocker / SRP - reguly dla: $Username")
    [void]$sb.AppendLine("# Tryb: $mode")
    [void]$sb.AppendLine("# Wygenerowano: $(Get-Date -Format 'yyyy-MM-dd HH:mm')")
    [void]$sb.AppendLine('$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)')
    [void]$sb.AppendLine('if (-not $isAdmin) { Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs; exit }')
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("# Uruchom usluge Application Identity (wymagana przez AppLocker)")
    [void]$sb.AppendLine('Set-Service -Name "AppIDSvc" -StartupType Automatic -ErrorAction SilentlyContinue')
    [void]$sb.AppendLine('Start-Service -Name "AppIDSvc" -ErrorAction SilentlyContinue')
    [void]$sb.AppendLine("")

    if ($IsWhitelist) {
        # Biala lista - blokuj wszystko, zezwol tylko zaznaczonym + systemowe
        [void]$sb.AppendLine("# BIALA LISTA - zezwol tylko na wybrane programy + Windows/System32")
        [void]$sb.AppendLine('$sid = "' + $sid + '"')
        [void]$sb.AppendLine('$rules = New-Object System.Collections.ArrayList')
        [void]$sb.AppendLine("")
        [void]$sb.AppendLine("# Zawsze zezwol na programy systemowe Windows")
        [void]$sb.AppendLine('$rules.Add(@{ Path="%WINDIR%\*"; Action="Allow"; Desc="Windows system" }) | Out-Null')
        [void]$sb.AppendLine('$rules.Add(@{ Path="%SYSTEM32%\*"; Action="Allow"; Desc="System32" }) | Out-Null')
        [void]$sb.AppendLine('$rules.Add(@{ Path="%PROGRAMFILES%\Windows Defender\*"; Action="Allow"; Desc="Defender" }) | Out-Null')
        [void]$sb.AppendLine("")
        foreach ($app in $Apps) {
            $safePath = $app.ExePath -replace "'", "''"
            [void]$sb.AppendLine('$rules.Add(@{ Path="' + $safePath + '"; Action="Allow"; Desc="' + $app.Name + '" }) | Out-Null')
        }
    } else {
        # Czarna lista - blokuj tylko zaznaczone
        [void]$sb.AppendLine("# CZARNA LISTA - zablokuj wybrane programy")
        [void]$sb.AppendLine('$sid = "' + $sid + '"')
        [void]$sb.AppendLine('$rules = New-Object System.Collections.ArrayList')
        foreach ($app in $Apps) {
            $safePath = $app.ExePath -replace "'", "''"
            [void]$sb.AppendLine('$rules.Add(@{ Path="' + $safePath + '"; Action="Deny"; Desc="' + $app.Name + '" }) | Out-Null')
        }
    }

    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("# Zastosuj reguly przez rejestr SRP (dziala bez AppLocker Enterprise)")
    [void]$sb.AppendLine('$srpBase = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Safer\CodeIdentifiers"')
    [void]$sb.AppendLine('New-Item -Path $srpBase -Force -ErrorAction SilentlyContinue | Out-Null')
    if ($IsWhitelist) {
        [void]$sb.AppendLine('Set-ItemProperty -Path $srpBase -Name "DefaultLevel" -Value 0 -Type DWord -Force')
        [void]$sb.AppendLine('Set-ItemProperty -Path $srpBase -Name "PolicyScope"  -Value 0 -Type DWord -Force')
    } else {
        [void]$sb.AppendLine('Set-ItemProperty -Path $srpBase -Name "DefaultLevel" -Value 262144 -Type DWord -Force')
    }
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine('$i = 1')
    [void]$sb.AppendLine('foreach ($rule in $rules) {')
    [void]$sb.AppendLine('    $level = if ($rule.Action -eq "Allow") { "262144" } else { "0" }')
    [void]$sb.AppendLine('    $ruleKey = "$srpBase\$level\Paths\{$(New-Guid)}"')
    [void]$sb.AppendLine('    New-Item -Path $ruleKey -Force -ErrorAction SilentlyContinue | Out-Null')
    [void]$sb.AppendLine('    Set-ItemProperty -Path $ruleKey -Name "ItemData"    -Value $rule.Path -Type ExpandString -Force')
    [void]$sb.AppendLine('    Set-ItemProperty -Path $ruleKey -Name "SaferFlags"  -Value 0          -Type DWord        -Force')
    [void]$sb.AppendLine('    Set-ItemProperty -Path $ruleKey -Name "Description" -Value $rule.Desc -Type String       -Force')
    [void]$sb.AppendLine('    Write-Host "  [+] Dodano regule ($($rule.Action)): $($rule.Desc)" -ForegroundColor Cyan')
    [void]$sb.AppendLine('    $i++')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine('Write-Host "[+] Zastosowano $($rules.Count) regul dla: ' + $Username + '" -ForegroundColor Green')
    [void]$sb.AppendLine('Write-Host "[i] Wymagane ponowne uruchomienie komputera aby reguly weszly w zycie." -ForegroundColor Yellow')
    [void]$sb.AppendLine('Read-Host "Nacisnij Enter aby zakonczyc..."')
    return $sb.ToString()
}

function New-ClearAppRulesScript([string]$Username) {
    $sb = [System.Text.StringBuilder]::new()
    [void]$sb.AppendLine("# Usun wszystkie reguly SRP/AppLocker")
    [void]$sb.AppendLine('$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)')
    [void]$sb.AppendLine('if (-not $isAdmin) { Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs; exit }')
    [void]$sb.AppendLine('$srpBase = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Safer\CodeIdentifiers"')
    [void]$sb.AppendLine('if (Test-Path $srpBase) {')
    [void]$sb.AppendLine('    Remove-Item -Path $srpBase -Recurse -Force -ErrorAction SilentlyContinue')
    [void]$sb.AppendLine('    Write-Host "[+] Usunieto wszystkie reguly SRP." -ForegroundColor Green')
    [void]$sb.AppendLine('} else {')
    [void]$sb.AppendLine('    Write-Host "[i] Brak regul do usuniecia." -ForegroundColor Yellow')
    [void]$sb.AppendLine('}')
    [void]$sb.AppendLine('Read-Host "Nacisnij Enter..."')
    return $sb.ToString()
}

# --- ZALADUJ ZAINSTALOWANE PROGRAMY ---
$BtnLoadInstalledApps.Add_Click({
    $AppStatusLabel.Text = "Ladowanie zainstalowanych programow..."
    $AppStatusLabel.Foreground = "#D97706"
    try {
        $apps = Get-InstalledApps
        $col  = [System.Collections.ObjectModel.ObservableCollection[PSCustomObject]]::new()
        foreach ($a in $apps) { $col.Add($a) | Out-Null }
        $AppListGrid.ItemsSource = $col
        $AppStatusLabel.Text = "Zaladowano $($col.Count) programow. Zaznacz i wybierz tryb."
        $AppStatusLabel.Foreground = "#6B7280"
    } catch {
        $AppStatusLabel.Text = "Blad: $_"
        $AppStatusLabel.Foreground = "#DC2626"
    }
})

# --- UDOSTEPNIJ SKROTY ZAZNACZONYCH PROGRAMOW ---
$BtnShareSelected.Add_Click({
    $sel = $GPOUserList.SelectedItem
    if (-not $sel) { $AppStatusLabel.Text = "Wybierz konto z listy GPO!"; $AppStatusLabel.Foreground="#DC2626"; return }
    $items = $AppListGrid.ItemsSource
    if (-not $items) { $AppStatusLabel.Text = "Najpierw zaladuj liste programow!"; return }
    $selected = @($items | Where-Object { $_.Selected })
    if ($selected.Count -eq 0) { $AppStatusLabel.Text = "Zaznacz programy do udostepnienia!"; return }

    $shared = 0; $errors = 0
    $sharedDir = "$env:ProgramData\Microsoft\Windows\Start Menu\Programs"
    foreach ($app in $selected) {
        try {
            $lnkPath = Join-Path $sharedDir "$($app.Name).lnk"
            $sh  = New-Object -ComObject WScript.Shell
            $lnk = $sh.CreateShortcut($lnkPath)
            $lnk.TargetPath   = $app.ExePath
            $lnk.WorkingDirectory = [System.IO.Path]::GetDirectoryName($app.ExePath)
            $lnk.Save()
            $shared++
        } catch { $errors++ }
    }
    $AppStatusLabel.Text = "Udostepniono $shared programow w menu Start (dla wszystkich kont)."
    if ($errors -gt 0) { $AppStatusLabel.Text += " Bledy: $errors" }
    $AppStatusLabel.Foreground = "#059669"
    Set-Status "Udostepniono $shared programow w menu Start" "#059669"
})

# --- ZASTOSUJ REGULY APPLOCKER/SRP ---
$BtnApplyAppRules.Add_Click({
    $sel = $GPOUserList.SelectedItem
    if (-not $sel) { $AppStatusLabel.Text = "Wybierz konto z listy GPO!"; $AppStatusLabel.Foreground="#DC2626"; return }
    $items = $AppListGrid.ItemsSource
    if (-not $items) { $AppStatusLabel.Text = "Najpierw zaladuj liste programow!"; return }
    $selected = @($items | Where-Object { $_.Selected })
    if ($selected.Count -eq 0) { $AppStatusLabel.Text = "Zaznacz programy!"; return }

    $isWhitelist = [bool]$AppModeWhitelist.IsChecked
    $mode = if ($isWhitelist) { "BIALA LISTA" } else { "CZARNA LISTA" }
    $msg  = "Zastosowac reguly AppLocker dla: '$($sel.Username)'?`n`nTryb: $mode`nProgramow: $($selected.Count)`n`nWymaga restartu komputera!"
    if ([System.Windows.MessageBox]::Show($msg,"Potwierdzenie AppLocker","YesNo","Warning") -ne 'Yes') { return }

    $script = New-AppRulesScript -Username $sel.Username -Apps $selected -IsWhitelist $isWhitelist
    $tmp = [System.IO.Path]::GetTempFileName() -replace '\.tmp$','.ps1'
    [System.IO.File]::WriteAllText($tmp, $script, [System.Text.Encoding]::UTF8)
    try {
        $proc = Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$tmp`"" -Wait -PassThru
        $AppStatusLabel.Foreground = if ($proc.ExitCode -eq 0) { "#059669" } else { "#D97706" }
        $AppStatusLabel.Text = if ($proc.ExitCode -eq 0) { "Reguly zastosowane. Wymagany restart." } else { "Zakonczone z kodem $($proc.ExitCode)" }
    } catch {
        $AppStatusLabel.Text = "Blad: $_"; $AppStatusLabel.Foreground = "#DC2626"
    } finally { Remove-Item $tmp -Force -ErrorAction SilentlyContinue }
})

# --- ZAPISZ SKRYPT REGUL ---
$BtnSaveAppScript.Add_Click({
    $sel = $GPOUserList.SelectedItem
    if (-not $sel) { $AppStatusLabel.Text = "Wybierz konto!"; return }
    $items = $AppListGrid.ItemsSource
    if (-not $items) { $AppStatusLabel.Text = "Zaladuj liste programow!"; return }
    $selected = @($items | Where-Object { $_.Selected })
    if ($selected.Count -eq 0) { $AppStatusLabel.Text = "Zaznacz programy!"; return }
    $isWhitelist = [bool]$AppModeWhitelist.IsChecked
    $dlg = [Microsoft.Win32.SaveFileDialog]::new()
    $dlg.Filter   = "Skrypt PowerShell (*.ps1)|*.ps1"
    $dlg.FileName = "AppRules_$($sel.Username)_$(Get-Date -Format 'yyyyMMdd').ps1"
    if ($dlg.ShowDialog()) {
        $script = New-AppRulesScript -Username $sel.Username -Apps $selected -IsWhitelist $isWhitelist
        [System.IO.File]::WriteAllText($dlg.FileName, $script, [System.Text.Encoding]::UTF8)
        $AppStatusLabel.Text = "Zapisano: $($dlg.FileName)"
        $AppStatusLabel.Foreground = "#059669"
    }
})

# --- USUN WSZYSTKIE REGULY ---
$BtnClearAppRules.Add_Click({
    $msg = "Usunac wszystkie reguly SRP/AppLocker z tego komputera?`nWszystkie programy beda znow dostepne dla wszystkich."
    if ([System.Windows.MessageBox]::Show($msg,"Usun reguly","YesNo","Warning") -ne 'Yes') { return }
    $script = New-ClearAppRulesScript -Username ""
    $tmp = [System.IO.Path]::GetTempFileName() -replace '\.tmp$','.ps1'
    [System.IO.File]::WriteAllText($tmp, $script, [System.Text.Encoding]::UTF8)
    try {
        Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$tmp`"" -Wait
        $script:AppStatusLabel.Text = "Reguly usuniete. Wymagany restart."
        $script:AppStatusLabel.Foreground = "#059669"
    } catch {
        $script:AppStatusLabel.Text = "Blad: $_"
    } finally { Remove-Item $tmp -Force -ErrorAction SilentlyContinue }
})

# ==============================================================================
# UAC - UPRAWNIENIA INSTALOWANIA BEZ HASLA ADMINA
# ==============================================================================

function Get-UACCurrentState {
    # Odczytaj aktualne ustawienia UAC z rejestru
    $uacBase = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System"
    $state = @{
        AllowElevate    = $false
        InstallerDetect = $false
        NoSecureDesktop = $false
    }
    try {
        $consent = Get-ItemPropertyValue -Path $uacBase -Name "ConsentPromptBehaviorUser" -ErrorAction Stop
        $state.AllowElevate = ($consent -eq 1 -or $consent -eq 3)
    } catch {}
    try {
        $detect = Get-ItemPropertyValue -Path $uacBase -Name "EnableInstallerDetection" -ErrorAction Stop
        $state.InstallerDetect = ($detect -eq 1)
    } catch {}
    try {
        $secure = Get-ItemPropertyValue -Path $uacBase -Name "PromptOnSecureDesktop" -ErrorAction Stop
        $state.NoSecureDesktop = ($secure -eq 0)
    } catch {}
    return $state
}

function New-UACScript([bool]$AllowElevate, [bool]$InstallerDetect, [bool]$NoSecureDesktop) {
    $sb = [System.Text.StringBuilder]::new()
    [void]$sb.AppendLine("# UAC - Ustawienia uprawnien instalowania")
    [void]$sb.AppendLine("# Wygenerowano: $(Get-Date -Format 'yyyy-MM-dd HH:mm')")
    [void]$sb.AppendLine('$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)')
    [void]$sb.AppendLine('if (-not $isAdmin) { Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs; exit }')
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine('$uacBase = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System"')
    [void]$sb.AppendLine('New-Item -Path $uacBase -Force -ErrorAction SilentlyContinue | Out-Null')
    [void]$sb.AppendLine("")

    # ConsentPromptBehaviorUser
    # 0 = automatycznie podwyzszaj (bez pytania - niebezpieczne)
    # 1 = pytaj o zgode (kliknij OK, bez hasla)  <-- Sposob B
    # 3 = pytaj o haslo (domyslne dla zwyklych uzytkownikow)
    if ($AllowElevate) {
        [void]$sb.AppendLine("# Zezwol na podwyzszanie uprawnien bez hasla (kliknij OK)")
        [void]$sb.AppendLine('Set-ItemProperty -Path $uacBase -Name "ConsentPromptBehaviorUser" -Value 1 -Type DWord -Force')
        [void]$sb.AppendLine('Write-Host "  [+] UAC: uzytkownik moze zatwierdzac podwyzszenie uprawnien (bez hasla)" -ForegroundColor Green')
    } else {
        [void]$sb.AppendLine("# Przywroc domyslne - wymagaj hasla admina")
        [void]$sb.AppendLine('Set-ItemProperty -Path $uacBase -Name "ConsentPromptBehaviorUser" -Value 3 -Type DWord -Force')
        [void]$sb.AppendLine('Write-Host "  [i] UAC: przywrocono wymog hasla admina" -ForegroundColor Yellow')
    }
    [void]$sb.AppendLine("")

    # EnableInstallerDetection
    if ($InstallerDetect) {
        [void]$sb.AppendLine("# Wykrywaj instalatory i automatycznie pytaj o zgode")
        [void]$sb.AppendLine('Set-ItemProperty -Path $uacBase -Name "EnableInstallerDetection" -Value 1 -Type DWord -Force')
        [void]$sb.AppendLine('Write-Host "  [+] UAC: wykrywanie instaloatorow wlaczone" -ForegroundColor Green')
    } else {
        [void]$sb.AppendLine('Set-ItemProperty -Path $uacBase -Name "EnableInstallerDetection" -Value 0 -Type DWord -Force')
        [void]$sb.AppendLine('Write-Host "  [i] UAC: wykrywanie instalatorow wylaczone" -ForegroundColor Yellow')
    }
    [void]$sb.AppendLine("")

    # PromptOnSecureDesktop
    if ($NoSecureDesktop) {
        [void]$sb.AppendLine("# Wylacz Secure Desktop (brak przyciemnienia ekranu przy UAC)")
        [void]$sb.AppendLine('Set-ItemProperty -Path $uacBase -Name "PromptOnSecureDesktop" -Value 0 -Type DWord -Force')
        [void]$sb.AppendLine('Write-Host "  [+] UAC: Secure Desktop wylaczony" -ForegroundColor Green')
    } else {
        [void]$sb.AppendLine('Set-ItemProperty -Path $uacBase -Name "PromptOnSecureDesktop" -Value 1 -Type DWord -Force')
        [void]$sb.AppendLine('Write-Host "  [i] UAC: Secure Desktop wlaczony (domyslnie)" -ForegroundColor Yellow')
    }
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine('Write-Host "[+] Ustawienia UAC zastosowane." -ForegroundColor Green')
    [void]$sb.AppendLine('Write-Host "[i] Zmiany wejda w zycie po wylogowaniu/restarcie." -ForegroundColor Yellow')
    [void]$sb.AppendLine('Read-Host "Nacisnij Enter aby zakonczyc..."')
    return $sb.ToString()
}

# Zaladuj aktualny stan UAC gdy wchodzi sie na zakladke GPO
function Load-UACState {
    $state = Get-UACCurrentState
    $UAC_AllowElevate.IsChecked    = $state.AllowElevate
    $UAC_InstallerDetect.IsChecked = $state.InstallerDetect
    $UAC_NoSecureDesktop.IsChecked = $state.NoSecureDesktop
    $UACStatusLabel.Text = "Zaladowano aktualne ustawienia UAC z rejestru."
    $UACStatusLabel.Foreground = "#6B7280"
}

# Podpnij do zdarzenia wejscia na zakladke GPO
$TabGPO.Add_Click({ Load-UACState })

$BtnApplyUAC.Add_Click({
    $allow   = [bool]$UAC_AllowElevate.IsChecked
    $detect  = [bool]$UAC_InstallerDetect.IsChecked
    $nosec   = [bool]$UAC_NoSecureDesktop.IsChecked

    $summary = if ($allow) { "Instalowanie bez hasla: TAK (kliknij OK)`n" } else { "Instalowanie bez hasla: NIE (wymagane haslo)`n" }
    $summary += if ($detect) { "Wykrywanie instalatorow: TAK`n" } else { "Wykrywanie instalatorow: NIE`n" }
    $summary += if ($nosec)  { "Secure Desktop: WYLACZONY`n" } else { "Secure Desktop: wlaczony (domyslnie)`n" }
    $summary += "`nDotyczy WSZYSTKICH kont na tym komputerze (ustawienie HKLM)."

    $res = [System.Windows.MessageBox]::Show(
        "Zastosowac ustawienia UAC?`n`n$summary",
        "Potwierdzenie UAC", "YesNo", "Warning")
    if ($res -ne 'Yes') { return }

    $tmp = [System.IO.Path]::GetTempFileName() -replace '\.tmp$','.ps1'
    [System.IO.File]::WriteAllText($tmp, (New-UACScript -AllowElevate $allow -InstallerDetect $detect -NoSecureDesktop $nosec), [System.Text.Encoding]::UTF8)
    try {
        $proc = Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$tmp`"" -Wait -PassThru
        $UACStatusLabel.Foreground = if ($proc.ExitCode -eq 0) { "#059669" } else { "#D97706" }
        $UACStatusLabel.Text = if ($proc.ExitCode -eq 0) { "Ustawienia UAC zastosowane. Wyloguj sie aby weszly w zycie." } else { "Zakonczone z kodem $($proc.ExitCode)" }
        Set-Status "Ustawienia UAC zaktualizowane." "#059669"
    } catch {
        $UACStatusLabel.Text = "Blad: $_"
        $UACStatusLabel.Foreground = "#DC2626"
    } finally { Remove-Item $tmp -Force -ErrorAction SilentlyContinue }
})

$BtnSaveUACScript.Add_Click({
    $allow  = [bool]$UAC_AllowElevate.IsChecked
    $detect = [bool]$script:UAC_InstallerDetect.IsChecked
    $nosec  = [bool]$script:UAC_NoSecureDesktop.IsChecked
    $dlg = [Microsoft.Win32.SaveFileDialog]::new()
    $dlg.Filter   = "Skrypt PowerShell (*.ps1)|*.ps1"
    $dlg.FileName = "UAC_$(Get-Date -Format 'yyyyMMdd').ps1"
    if ($dlg.ShowDialog()) {
        [System.IO.File]::WriteAllText($dlg.FileName, (New-UACScript -AllowElevate $allow -InstallerDetect $detect -NoSecureDesktop $nosec), [System.Text.Encoding]::UTF8)
        $UACStatusLabel.Text = "Zapisano: $($dlg.FileName)"
        $UACStatusLabel.Foreground = "#059669"
    }
})

# ==============================================================================
# HISTORIA OPERACJI - globalny log
# ==============================================================================
$script:LogEntries = [System.Collections.Generic.List[string]]::new()

function Add-Log([string]$msg, [string]$level = "INFO") {
    $ts    = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $entry = "[$ts] [$level] $msg"
    $script:LogEntries.Add($entry) | Out-Null
    if ($LogTextBox) {
        $LogTextBox.Dispatcher.Invoke([action]{
            $LogTextBox.AppendText($entry + "`n")
            $LogTextBox.ScrollToEnd()
            $LogCountLabel.Text = "Wpisow: $($script:LogEntries.Count)"
        })
    }
}

$BtnLogClear.Add_Click({
    $script:LogEntries.Clear()
    $script:LogTextBox.Clear()
    $script:LogCountLabel.Text = "Wpisow: 0"
})

$script:BtnLogExport.Add_Click({
    $dlg = [Microsoft.Win32.SaveFileDialog]::new()
    $dlg.Filter   = "Plik tekstowy (*.txt)|*.txt"
    $dlg.FileName = "MKU-W11-Historia_$(Get-Date -Format 'yyyyMMdd_HHmm').txt"
    if ($dlg.ShowDialog()) {
        [System.IO.File]::WriteAllLines($dlg.FileName, $script:LogEntries, [System.Text.Encoding]::UTF8)
        Set-Status "Historia zapisana: $($dlg.FileName)" "#059669"
    }
})

$TabLog.Add_Click({ Switch-Tab 'log' })
$TabDiag.Add_Click({ Switch-Tab 'diag' })
$script:TabConfig.Add_Click({ Switch-Tab 'config' })
$script:TabSzybkie.Add_Click({ Switch-Tab 'szybkie' })

# ==============================================================================
# DIAGNOSTYKA
# ==============================================================================
function Load-DiagInfo {
    $script:DiagInfoText.Text = "Ladowanie..."
    try {
        $os   = Get-CimInstance Win32_OperatingSystem -ErrorAction Stop
        $cs   = Get-CimInstance Win32_ComputerSystem  -ErrorAction Stop
        $disk = Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='C:'" -ErrorAction Stop
        $cpu  = Get-CimInstance Win32_Processor -ErrorAction Stop | Select-Object -First 1
        $bios = Get-CimInstance Win32_BIOS -ErrorAction Stop
        $net  = Get-CimInstance Win32_NetworkAdapterConfiguration -Filter "IPEnabled=True" -ErrorAction Stop | Select-Object -First 1

        $uptime   = (Get-Date) - $os.LastBootUpTime
        $ramGB    = [math]::Round($cs.TotalPhysicalMemory/1GB, 2)
        $freeGB   = [math]::Round($os.FreePhysicalMemory/1MB, 2)
        $diskGB   = [math]::Round($disk.Size/1GB, 0)
        $freeDisk = [math]::Round($disk.FreeSpace/1GB, 1)

        $sb = [System.Text.StringBuilder]::new()
        [void]$sb.AppendLine("=== KOMPUTER ===")
        [void]$sb.AppendLine("Nazwa:       $($cs.Name)")
        [void]$sb.AppendLine("Model:       $($cs.Model)")
        [void]$sb.AppendLine("Producent:   $($cs.Manufacturer)")
        [void]$sb.AppendLine("")
        [void]$sb.AppendLine("=== SYSTEM ===")
        [void]$sb.AppendLine("Windows:     $($os.Caption)")
        [void]$sb.AppendLine("Wersja:      $($os.Version) Build $($os.BuildNumber)")
        [void]$sb.AppendLine("Architektura:$($os.OSArchitecture)")
        [void]$sb.AppendLine("Uptime:      $($uptime.Days)d $($uptime.Hours)h $($uptime.Minutes)m")
        [void]$sb.AppendLine("")
        [void]$sb.AppendLine("=== SPRZET ===")
        [void]$sb.AppendLine("CPU:         $($cpu.Name)")
        [void]$sb.AppendLine("RAM:         $ramGB GB (wolne: $freeGB GB)")
        [void]$sb.AppendLine("Dysk C:      $diskGB GB (wolne: $freeDisk GB)")
        [void]$sb.AppendLine("")
        [void]$sb.AppendLine("=== SIEC ===")
        if ($net) {
            [void]$sb.AppendLine("Karta:       $($net.Description)")
            [void]$sb.AppendLine("IP:          $(($net.IPAddress | Select-Object -First 1))")
            [void]$sb.AppendLine("Brama:       $(($net.DefaultIPGateway | Select-Object -First 1))")
        }
        [void]$sb.AppendLine("")
        [void]$sb.AppendLine("=== BIOS ===")
        [void]$sb.AppendLine("Nr seryjny:  $($bios.SerialNumber)")
        [void]$sb.AppendLine("BIOS:        $($bios.SMBIOSBIOSVersion)")

        $script:DiagInfoText.Text = $sb.ToString()
        Add-Log "Diagnostyka odswiezona dla: $($cs.Name)"
    } catch {
        $script:DiagInfoText.Text = "Blad odczytu: $_"
    }

    # Konta
    try {
        $users = Get-LocalUser | Sort-Object Name
        $col   = [System.Collections.ObjectModel.ObservableCollection[PSCustomObject]]::new()
        foreach ($u in $users) {
            $ll  = if ($u.LastLogon) { $u.LastLogon.ToString("yyyy-MM-dd HH:mm") } else { "Nigdy" }
            $st  = if ($u.Enabled) { "Aktywne" } else { "Wylaczone" }
            if ($u.Name -eq $env:USERNAME) { $st += " *" }
            $col.Add([PSCustomObject]@{ Username=$u.Name; LastLogon=$ll; Status=$st }) | Out-Null
        }
        $DiagUsersGrid.ItemsSource = $col
    } catch {}

    # Uslugi
    $services = @(
        @{ Name='AppIDSvc';   Desc='AppLocker (Application Identity)' }
        @{ Name='WinDefend';  Desc='Windows Defender' }
        @{ Name='wuauserv';   Desc='Windows Update' }
        @{ Name='BITS';       Desc='BITS (transfer w tle)' }
        @{ Name='LanmanWorkstation'; Desc='Klient sieci (SMB)' }
        @{ Name='Spooler';    Desc='Bufor wydruku' }
    )
    $sb2 = [System.Text.StringBuilder]::new()
    foreach ($svc in $services) {
        try {
            $s = Get-Service -Name $svc.Name -ErrorAction Stop
            $status = if ($s.Status -eq 'Running') { "[OK]  " } else { "[---] " }
            [void]$sb2.AppendLine("$status $($svc.Desc) ($($s.Status))")
        } catch {
            [void]$sb2.AppendLine("[N/A] $($svc.Desc) (brak)")
        }
    }
    $script:DiagServicesText.Text = $sb2.ToString()
}

$script:BtnDiagRefresh.Add_Click({ Load-DiagInfo })
$script:BtnDiagExport.Add_Click({
    $dlg = [Microsoft.Win32.SaveFileDialog]::new()
    $dlg.Filter   = "Plik tekstowy (*.txt)|*.txt"
    $dlg.FileName = "Diagnostyka_$($env:COMPUTERNAME)_$(Get-Date -Format 'yyyyMMdd').txt"
    if ($dlg.ShowDialog()) {
        $content = $script:DiagInfoText.Text + "`n`n=== USLUGI ===`n" + $script:DiagServicesText.Text
        [System.IO.File]::WriteAllText($dlg.FileName, $content, [System.Text.Encoding]::UTF8)
        Set-Status "Raport zapisany: $($dlg.FileName)" "#059669"
    }
})

# ==============================================================================
# KONFIGURACJA
# ==============================================================================
function Load-ConfigState {
    $CfgComputerName.Text = $env:COMPUTERNAME
    try {
        $tz = Get-TimeZone
        $CfgTimeZone.Text = $tz.Id
    } catch {}
    try {
        $def = Get-Service -Name WinDefend -ErrorAction Stop
        $CfgDefenderOn.IsChecked = ($def.Status -eq 'Running')
    } catch {}
    try {
        $au = Get-ItemPropertyValue "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU" "NoAutoUpdate" -ErrorAction Stop
        $CfgAutoUpdate.IsChecked = ($au -eq 0)
    } catch { $CfgAutoUpdate.IsChecked = $true }
    try {
        $hib = & powercfg /query SCHEME_CURRENT SUB_SLEEP HIBERNATEIDLE 2>$null
        $CfgHibernate.IsChecked = ($hib -match 'Current AC Power Setting Index: 0x[1-9]')
    } catch {}
    # Wczytaj stan WU
    try { Read-WUState } catch {}
}

$BtnSetComputerName.Add_Click({
    $name = $CfgComputerName.Text.Trim()
    if (-not $name -or $name.Length -gt 15) { $CfgStatusLabel.Text = "Nazwa 1-15 znakow!"; return }
    $res = [System.Windows.MessageBox]::Show("Zmienic nazwe komputera na '$name'? Wymagany restart.","Potwierdzenie","YesNo","Warning")
    if ($res -ne 'Yes') { return }
    try {
        Rename-Computer -NewName $name -Force -ErrorAction Stop
        $CfgStatusLabel.Text = "Nazwa zmieniona na '$name'. Wymagany restart."
        $CfgStatusLabel.Foreground = "#059669"
        Add-Log "Zmieniono nazwe komputera na: $name" "INFO"
    } catch {
        $CfgStatusLabel.Text = "Blad: $_"
        $CfgStatusLabel.Foreground = "#DC2626"
    }
})

$BtnSetTimeZone.Add_Click({
    $tz = $CfgTimeZone.Text.Trim()
    try {
        Set-TimeZone -Id $tz -ErrorAction Stop
        $CfgStatusLabel.Text = "Strefa czasowa ustawiona: $tz"
        $CfgStatusLabel.Foreground = "#059669"
        Add-Log "Ustawiono strefe czasowa: $tz"
    } catch {
        $CfgStatusLabel.Text = "Blad: $_"
        $CfgStatusLabel.Foreground = "#DC2626"
    }
})

$BtnAddPrinter.Add_Click({
    $path = $CfgPrinterPath.Text.Trim()
    if (-not $path) { $CfgStatusLabel.Text = "Podaj sciezke drukarki!"; return }
    try {
        Add-Printer -ConnectionName $path -ErrorAction Stop
        $CfgStatusLabel.Text = "Dodano drukarke: $path"
        $CfgStatusLabel.Foreground = "#059669"
        Add-Log "Dodano drukarke: $path"
    } catch {
        $CfgStatusLabel.Text = "Blad dodawania drukarki: $_"
        $CfgStatusLabel.Foreground = "#DC2626"
    }
})

$BtnApplyConfig.Add_Click({
    $errors = 0
    # Defender
    try {
        if ([bool]$CfgDefenderOn.IsChecked) { Start-Service WinDefend -ErrorAction Stop }
        else { Stop-Service WinDefend -Force -ErrorAction Stop }
        Add-Log "Windows Defender: $(if($CfgDefenderOn.IsChecked){'wlaczony'}else{'wylaczony'})"
    } catch { $errors++ }
    # Auto Update
    try {
        $val = if ([bool]$CfgAutoUpdate.IsChecked) { 0 } else { 1 }
        $key = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU"
        New-Item -Path $key -Force -ErrorAction SilentlyContinue | Out-Null
        Set-ItemProperty -Path $key -Name "NoAutoUpdate" -Value $val -Type DWord -Force
        Add-Log "Automatyczne aktualizacje: $(if($CfgAutoUpdate.IsChecked){'wlaczone'}else{'wylaczone'})"
    } catch { $errors++ }
    # Hibernacja
    try {
        if ([bool]$CfgHibernate.IsChecked) { & powercfg /hibernate on } else { & powercfg /hibernate off }
        Add-Log "Hibernacja: $(if($CfgHibernate.IsChecked){'wlaczona'}else{'wylaczona'})"
    } catch { $errors++ }
    # Fast Boot
    try {
        $fbVal = if ([bool]$CfgFastBoot.IsChecked) { 1 } else { 0 }
        Set-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power" -Name "HiberbootEnabled" -Value $fbVal -Type DWord -Force
        Add-Log "Szybkie uruchamianie: $(if($CfgFastBoot.IsChecked){'wlaczone'}else{'wylaczone'})"
    } catch { $errors++ }

    $CfgStatusLabel.Text = if ($errors -eq 0) { "Konfiguracja zastosowana." } else { "Zastosowano z $errors bledami." }
    $CfgStatusLabel.Foreground = if ($errors -eq 0) { "#059669" } else { "#D97706" }
})

# Eksport listy kont
$BtnExportAccounts.Add_Click({
    $fromSystem = ($ExportSource.SelectedIndex -eq 1)
    $withPwd    = [bool]$ExportIncludePwd.IsChecked
    $isHTML     = [bool]$ExportHTML.IsChecked

    $rows = @()
    if ($fromSystem) {
        $users = Get-LocalUser | Sort-Object Name
        foreach ($u in $users) {
            $rows += [PSCustomObject]@{
                Login    = $u.Name
                PelnaRazwa = $u.FullName
                Haslo    = if ($withPwd) { "(nieznane - konto systemowe)" } else { "***" }
                Grupy    = ""
                Status   = if ($u.Enabled) { "Aktywne" } else { "Wylaczone" }
            }
        }
    } else {
        foreach ($acc in $script:Accounts) {
            $rows += [PSCustomObject]@{
                Login      = $acc.Username
                PelnaRazwa = $acc.FullName
                Haslo      = if ($withPwd) { $acc.Password } else { "***" }
                Grupy      = $acc.Group
                Status     = $acc.Action
            }
        }
    }
    if ($rows.Count -eq 0) { $ExportStatusLabel.Text = "Brak danych do eksportu!"; return }

    $dlg = [Microsoft.Win32.SaveFileDialog]::new()
    if ($isHTML) {
        $dlg.Filter   = "HTML (*.html)|*.html"
        $dlg.FileName = "Konta_$(Get-Date -Format 'yyyyMMdd').html"
    } else {
        $dlg.Filter   = "CSV (*.csv)|*.csv"
        $dlg.FileName = "Konta_$(Get-Date -Format 'yyyyMMdd').csv"
    }
    if (-not $dlg.ShowDialog()) { return }

    if ($isHTML) {
        $ts  = Get-Date -Format "yyyy-MM-dd HH:mm"
        $sb  = [System.Text.StringBuilder]::new()
        [void]$sb.AppendLine("<!DOCTYPE html><html><head><meta charset='utf-8'>")
        [void]$sb.AppendLine("<title>Lista kont - $($env:COMPUTERNAME)</title>")
        [void]$sb.AppendLine("<style>body{font-family:Arial;margin:20px}h1{color:#333}table{border-collapse:collapse;width:100%}th{background:#333;color:white;padding:8px}td{border:1px solid #ddd;padding:7px}tr:nth-child(even){background:#f5f5f5}@media print{button{display:none}}</style>")
        [void]$sb.AppendLine("</head><body>")
        [void]$sb.AppendLine("<h1>Lista kont uzytkownikow</h1>")
        [void]$sb.AppendLine("<p>Komputer: <b>$($env:COMPUTERNAME)</b> | Wygenerowano: $ts | Kont: $($rows.Count)</p>")
        [void]$sb.AppendLine("<button onclick='window.print()'>Drukuj</button><br><br>")
        [void]$sb.AppendLine("<table><tr><th>#</th><th>Login</th><th>Pelna nazwa</th>$(if($withPwd){'<th>Haslo</th>'})<th>Grupy</th><th>Status</th></tr>")
        $i = 1
        foreach ($r in $rows) {
            [void]$sb.AppendLine("<tr><td>$i</td><td><b>$($r.Login)</b></td><td>$($r.PelnaRazwa)</td>$(if($withPwd){"<td><code>$($r.Haslo)</code></td>"})<td>$($r.Grupy)</td><td>$($r.Status)</td></tr>")
            $i++
        }
        [void]$sb.AppendLine("</table></body></html>")
        [System.IO.File]::WriteAllText($dlg.FileName, $sb.ToString(), [System.Text.Encoding]::UTF8)
    } else {
        $rows | Export-Csv -Path $dlg.FileName -NoTypeInformation -Encoding UTF8
    }
    $script:ExportStatusLabel.Text = "Eksportowano $($rows.Count) kont: $($dlg.FileName)"
    $script:ExportStatusLabel.Foreground = "#059669"
    Add-Log "Eksportowano $($rows.Count) kont do: $($dlg.FileName)"
})

# ==============================================================================
# SZYBKIE AKCJE
# ==============================================================================
function Run-QuickScript([string]$scriptContent, [string]$desc) {
    $tmp = [System.IO.Path]::GetTempFileName() -replace '\.tmp$','.ps1'
    [System.IO.File]::WriteAllText($tmp, $scriptContent, [System.Text.Encoding]::UTF8)
    try {
        $proc = Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$tmp`"" -Wait -PassThru
        $ok = ($proc.ExitCode -eq 0)
        $QuickStatusLabel.Text = if ($ok) { "[OK] $desc" } else { "[BLAD] $desc (kod: $($proc.ExitCode))" }
        $QuickStatusLabel.Foreground = if ($ok) { "#059669" } else { "#DC2626" }
        Add-Log "$desc" $(if($ok){"INFO"}else{"ERROR"})
        return $ok
    } catch {
        $QuickStatusLabel.Text = "Blad: $_"
        $QuickStatusLabel.Foreground = "#DC2626"
        return $false
    } finally { Remove-Item $tmp -Force -ErrorAction SilentlyContinue }
}

# Karta 1: Uczen kl.1-3
$BtnQuick1.Add_Click({
    $uname = (ConvertTo-SafeUsername $Quick1Username.Text.Trim())
    $pwd   = $Quick1Password.Text.Trim()
    if (-not $uname -or -not $pwd) { $QuickStatusLabel.Text = "Podaj login i haslo!"; return }
    $s = @"
`$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not `$isAdmin) { Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File ``"`$PSCommandPath``"" -Verb RunAs; exit }
`$sec = ConvertTo-SecureString "$pwd" -AsPlainText -Force
if (-not (Get-LocalUser -Name "$uname" -ErrorAction SilentlyContinue)) {
    New-LocalUser -Name "$uname" -Password `$sec -PasswordNeverExpires `$true -Description "Uczen kl.1-3" -ErrorAction Stop
    Add-LocalGroupMember -Group "Uzytkownicy" -Member "$uname" -ErrorAction SilentlyContinue
    Add-LocalGroupMember -Group "Users" -Member "$uname" -ErrorAction SilentlyContinue
    `$adsi = [ADSI]"WinNT://localhost/$uname"
    `$adsi.UserFlags.Value = `$adsi.UserFlags.Value -bor 0x40
    `$adsi.SetInfo()
    Write-Host "[+] Utworzono konto: $uname" -ForegroundColor Green
} else { Write-Host "[i] Konto juz istnieje: $uname" -ForegroundColor Yellow }
`$base = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies"
`$sid = (New-Object System.Security.Principal.NTAccount("$uname")).Translate([System.Security.Principal.SecurityIdentifier]).Value
reg load "HKU\`$sid" "C:\Users\$uname\NTUSER.DAT" 2>nul
New-Item "Registry::HKU\`$sid\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" -Force | Out-Null
Set-ItemProperty "Registry::HKU\`$sid\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\Explorer" -Name "NoControlPanel" -Value 1 -Type DWord -Force
New-Item "Registry::HKU\`$sid\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" -Force | Out-Null
Set-ItemProperty "Registry::HKU\`$sid\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System" -Name "DisableTaskMgr" -Value 1 -Type DWord -Force
[gc]::Collect(); Start-Sleep -ms 500; reg unload "HKU\`$sid" 2>nul
Set-ItemProperty "HKLM:\SOFTWARE\Policies\Microsoft\WindowsStore" -Name "RemoveWindowsStore" -Value 1 -Type DWord -Force -ErrorAction SilentlyContinue
Write-Host "[+] Profil GPO kl.1-3 zastosowany dla: $uname" -ForegroundColor Green
Read-Host "Nacisnij Enter..."
"@
    Run-QuickScript $s "Przygotowano konto ucznia kl.1-3: $uname"
})

# Karta 2: Nauczyciel
$BtnQuick2.Add_Click({
    $uname = (ConvertTo-SafeUsername $Quick2Username.Text.Trim())
    $pwd   = $Quick2Password.Text.Trim()
    if (-not $uname -or -not $pwd) { $QuickStatusLabel.Text = "Podaj login i haslo!"; return }
    $s = @"
`$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not `$isAdmin) { Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File ``"`$PSCommandPath``"" -Verb RunAs; exit }
`$sec = ConvertTo-SecureString "$pwd" -AsPlainText -Force
if (-not (Get-LocalUser -Name "$uname" -ErrorAction SilentlyContinue)) {
    New-LocalUser -Name "$uname" -Password `$sec -PasswordNeverExpires `$false -Description "Nauczyciel" -ErrorAction Stop
    Add-LocalGroupMember -Group "Uzytkownicy" -Member "$uname" -ErrorAction SilentlyContinue
    Add-LocalGroupMember -Group "Users" -Member "$uname" -ErrorAction SilentlyContinue
    Write-Host "[+] Utworzono konto: $uname" -ForegroundColor Green
} else { Write-Host "[i] Konto juz istnieje: $uname" -ForegroundColor Yellow }
`$uacBase = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System"
New-Item -Path `$uacBase -Force | Out-Null
Set-ItemProperty `$uacBase -Name "ConsentPromptBehaviorUser" -Value 1 -Type DWord -Force
Set-ItemProperty `$uacBase -Name "EnableInstallerDetection"  -Value 1 -Type DWord -Force
Write-Host "[+] UAC Sposob B aktywowany (instalowanie bez hasla admina)" -ForegroundColor Green
Read-Host "Nacisnij Enter..."
"@
    Run-QuickScript $s "Przygotowano konto nauczyciela: $uname"
})

# Karta 3: Reset
$BtnQuickReset.Add_Click({
    $keepTeacher = [bool]$QuickResetKeepTeacher.IsChecked
    $keepAdmin   = [bool]$QuickResetKeepAdmin.IsChecked
    $msg = "UWAGA! Usunac wszystkie konta uczniow i zresetowac GPO?`n`nZachowaj konta nauczycieli: $keepTeacher`nZachowaj Administratora: $keepAdmin`n`nTej operacji nie mozna cofnac!"
    if ([System.Windows.MessageBox]::Show($msg,"RESET KOMPUTERA","YesNo","Warning") -ne 'Yes') { return }
    $protected = @('WDAGUtilityAccount','DefaultAccount','Guest',$env:USERNAME)
    if ($keepAdmin) { $protected += 'Administrator','admin' }
    $s = @"
`$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not `$isAdmin) { Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File ``"`$PSCommandPath``"" -Verb RunAs; exit }
`$protected = @('$(($protected -join "','"))')
`$teacherGroups = @('Nauczyciele','Teachers')
`$users = Get-LocalUser | Where-Object { `$_.Name -notin `$protected }
foreach (`$u in `$users) {
    `$isTeacher = `$false
    if ($($keepTeacher.ToString().ToLower())) {
        foreach (`$g in `$teacherGroups) {
            `$members = Get-LocalGroupMember -Group `$g -ErrorAction SilentlyContinue
            if (`$members | Where-Object { `$_.Name -like "*\`$(`$u.Name)" }) { `$isTeacher = `$true; break }
        }
    }
    if (`$isTeacher) { Write-Host "[i] Zachowano nauczyciela: `$(`$u.Name)" -ForegroundColor Cyan; continue }
    try {
        Remove-LocalUser -Name `$u.Name -ErrorAction Stop
        `$profilePath = "C:\Users\`$(`$u.Name)"
        if (Test-Path `$profilePath) { Remove-Item `$profilePath -Recurse -Force -ErrorAction SilentlyContinue }
        Write-Host "[+] Usunieto: `$(`$u.Name)" -ForegroundColor Green
    } catch { Write-Host "[-] Blad: `$(`$u.Name): `$_" -ForegroundColor Red }
}
Remove-Item -Path "HKLM:\SOFTWARE\Policies\Microsoft\Windows\Safer" -Recurse -Force -ErrorAction SilentlyContinue
Write-Host "[+] Reguly AppLocker/SRP usuniete." -ForegroundColor Green
Write-Host "[+] Reset zakonczony." -ForegroundColor Green
Read-Host "Nacisnij Enter..."
"@
    Run-QuickScript $s "Reset komputera do stanu szkolnego"
})

# Karta 4: Zmien hasla wszystkim
$BtnQuickChangePwd.Add_Click({
    $pwd = $QuickNewPwd.Text.Trim()
    if (-not $pwd) { $QuickStatusLabel.Text = "Podaj nowe haslo!"; return }
    $admins = @()
    try { $admins = @(Get-LocalGroupMember -Group "Administrators" -ErrorAction SilentlyContinue | ForEach-Object { $_.Name.Split('\')[-1] }) } catch {}
    try { $admins += @(Get-LocalGroupMember -Group "Administratorzy" -ErrorAction SilentlyContinue | ForEach-Object { $_.Name.Split('\')[-1] }) } catch {}
    $s = @"
`$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not `$isAdmin) { Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File ``"`$PSCommandPath``"" -Verb RunAs; exit }
`$admins = @('$(($admins | Sort-Object -Unique) -join "','")')
`$sec = ConvertTo-SecureString "$pwd" -AsPlainText -Force
`$changed = 0
Get-LocalUser | Where-Object { `$_.Name -notin `$admins -and `$_.Name -notin @('WDAGUtilityAccount','DefaultAccount','Guest') } | ForEach-Object {
    try { Set-LocalUser -Name `$_.Name -Password `$sec; `$changed++; Write-Host "[+] `$(`$_.Name)" -ForegroundColor Green }
    catch { Write-Host "[-] `$(`$_.Name): `$_" -ForegroundColor Red }
}
Write-Host "[+] Zmieniono hasla: `$changed kont" -ForegroundColor Cyan
Read-Host "Nacisnij Enter..."
"@
    Run-QuickScript $s "Zmieniono hasla wszystkim ucznion (haslo: $pwd)"
})

# Karta 5: Zmien nazwe
$BtnQuickRename.Add_Click({
    $name = $QuickCompName.Text.Trim()
    if (-not $name) { $QuickStatusLabel.Text = "Podaj nowa nazwe!"; return }
    try {
        Rename-Computer -NewName $name -Force -ErrorAction Stop
        $QuickStatusLabel.Text = "[OK] Nazwa zmieniona na '$name'. Wymagany restart."
        $QuickStatusLabel.Foreground = "#059669"
        Add-Log "Zmieniono nazwe komputera na: $name"
    } catch {
        $QuickStatusLabel.Text = "Blad: $_"
        $QuickStatusLabel.Foreground = "#DC2626"
    }
})

# Karta 6: Wyloguj wszystkich
$BtnQuickLogout.Add_Click({
    $force = [bool]$QuickLogoutForce.IsChecked
    $msg = "Wylogowac wszystkich uzytkownikow (oprocz biezacej sesji)?"
    if ([System.Windows.MessageBox]::Show($msg,"Wyloguj","YesNo","Warning") -ne 'Yes') { return }
    try {
        $sessions = & query session 2>$null | Select-Object -Skip 1
        $count = 0
        foreach ($line in $sessions) {
            if ($line -match '^\s*(\S+)\s+(\S+)\s+(\d+)\s+Active') {
                $sessionId = $Matches[3]
                $userName  = $Matches[1]
                if ($userName -eq $env:USERNAME) { continue }
                $flag = if ($force) { "/f" } else { "" }
                & logoff $sessionId $flag 2>$null
                $count++
            }
        }
        $QuickStatusLabel.Text = "[OK] Wylogowano $count sesji."
        $QuickStatusLabel.Foreground = "#059669"
        Add-Log "Wylogowano $count sesji uzytkownikow"
    } catch {
        $QuickStatusLabel.Text = "Blad: $_"
        $QuickStatusLabel.Foreground = "#DC2626"
    }
})

# ==============================================================================
# APLIKACJE - USUWANIE PREINSTALOWANYCH APPX
# ==============================================================================

$TabApps.Add_Click({ Switch-Tab 'apps' })

# Baza znanych aplikacji z kategoriami i flaga bloat
$script:KnownApps = @{
    # Gry
    'Microsoft.XboxApp'                       = @{ Name='Xbox';                   Cat='Gry';         Bloat=$true  }
    'Microsoft.XboxGameOverlay'               = @{ Name='Xbox Game Bar';          Cat='Gry';         Bloat=$true  }
    'Microsoft.XboxGamingOverlay'             = @{ Name='Xbox Gaming Overlay';    Cat='Gry';         Bloat=$true  }
    'Microsoft.XboxIdentityProvider'          = @{ Name='Xbox Identity Provider'; Cat='Gry';         Bloat=$true  }
    'Microsoft.XboxSpeechToTextOverlay'       = @{ Name='Xbox Speech Overlay';    Cat='Gry';         Bloat=$true  }
    'Microsoft.Xbox.TCUI'                     = @{ Name='Xbox TCUI';              Cat='Gry';         Bloat=$true  }
    'Microsoft.XboxGameCallableUI'            = @{ Name='Xbox Callable UI (CHRONIONA)'; Cat='System'; Bloat=$false }
    'Microsoft.MicrosoftSolitaireCollection'  = @{ Name='Solitaire Collection';   Cat='Gry';         Bloat=$true  }
    'king.com.CandyCrushSaga'                 = @{ Name='Candy Crush Saga';       Cat='Gry';         Bloat=$true  }
    'king.com.CandyCrushFriends'              = @{ Name='Candy Crush Friends';    Cat='Gry';         Bloat=$true  }
    'king.com.BubbleWitch3Saga'               = @{ Name='Bubble Witch 3';         Cat='Gry';         Bloat=$true  }
    'Microsoft.MahjongConsumerPreview'        = @{ Name='Mahjong';                Cat='Gry';         Bloat=$true  }
    'Microsoft.MinecraftUWP'                  = @{ Name='Minecraft';              Cat='Gry';         Bloat=$false }
    # Social media / rozrywka
    'ByteDance.TikTok'                        = @{ Name='TikTok';                 Cat='Social';      Bloat=$true  }
    'TikTok.TikTok'                           = @{ Name='TikTok';                 Cat='Social';      Bloat=$true  }
    'Facebook.Facebook'                       = @{ Name='Facebook';               Cat='Social';      Bloat=$true  }
    'Facebook.InstagramBeta'                  = @{ Name='Instagram';              Cat='Social';      Bloat=$true  }
    'Twitter.Twitter'                         = @{ Name='Twitter/X';              Cat='Social';      Bloat=$true  }
    'Spotify.Spotify'                         = @{ Name='Spotify';                Cat='Rozrywka';    Bloat=$true  }
    'Netflix.Netflix'                         = @{ Name='Netflix';                Cat='Rozrywka';    Bloat=$false }
    'AmazonVideo.PrimeVideo'                  = @{ Name='Prime Video';            Cat='Rozrywka';    Bloat=$false }
    'Disney.37853D22215C2'                    = @{ Name='Disney+';                Cat='Rozrywka';    Bloat=$false }
    # Wiadomosci / pogoda
    'Microsoft.BingWeather'                   = @{ Name='MSN Weather';            Cat='Wiadomosci';  Bloat=$true  }
    'Microsoft.BingNews'                      = @{ Name='MSN News';               Cat='Wiadomosci';  Bloat=$true  }
    'Microsoft.BingFinance'                   = @{ Name='MSN Finance';            Cat='Wiadomosci';  Bloat=$true  }
    'Microsoft.BingSports'                    = @{ Name='MSN Sports';             Cat='Wiadomosci';  Bloat=$true  }
    # Reklamy / bloatware
    'Microsoft.GetHelp'                       = @{ Name='Get Help';               Cat='Reklama';     Bloat=$true  }
    'Microsoft.Getstarted'                    = @{ Name='Tips (Porady)';           Cat='Reklama';     Bloat=$true  }
    'Microsoft.WindowsFeedbackHub'            = @{ Name='Feedback Hub';           Cat='Reklama';     Bloat=$true  }
    'Microsoft.MicrosoftOfficeHub'            = @{ Name='Office Hub (reklama)';   Cat='Reklama';     Bloat=$true  }
    'Microsoft.SkypeApp'                      = @{ Name='Skype';                  Cat='Reklama';     Bloat=$true  }
    'Microsoft.549981C3F5F10'                 = @{ Name='Cortana';                Cat='Reklama';     Bloat=$true  }
    'Microsoft.WindowsMaps'                   = @{ Name='Mapy Windows';           Cat='Reklama';     Bloat=$true  }
    'Microsoft.ZuneMusic'                     = @{ Name='Groove Music';           Cat='Reklama';     Bloat=$true  }
    'Microsoft.ZuneVideo'                     = @{ Name='Films & TV';             Cat='Reklama';     Bloat=$true  }
    'Microsoft.MixedReality.Portal'           = @{ Name='Mixed Reality Portal';   Cat='Reklama';     Bloat=$true  }
    'Microsoft.Print3D'                       = @{ Name='Print 3D';               Cat='Reklama';     Bloat=$true  }
    'Microsoft.3DBuilder'                     = @{ Name='3D Builder';             Cat='Reklama';     Bloat=$true  }
    'Microsoft.Microsoft3DViewer'             = @{ Name='3D Viewer';              Cat='Reklama';     Bloat=$true  }
    'Microsoft.People'                        = @{ Name='Kontakty (People)';      Cat='Reklama';     Bloat=$true  }
    'microsoft.windowscommunicationsapps'     = @{ Name='Poczta i Kalendarz';     Cat='Reklama';     Bloat=$true  }
    'Microsoft.Todos'                         = @{ Name='Microsoft To Do';        Cat='Produktywnosc'; Bloat=$false }
    'Microsoft.PowerAutomateDesktop'          = @{ Name='Power Automate';         Cat='Produktywnosc'; Bloat=$false }
    # Producenci (OEM bloatware)
    'LenovoInc.LenovoSmartCommunication'      = @{ Name='Lenovo Smart Comm.';     Cat='OEM';         Bloat=$true  }
    'LenovoInc.LenovoUtility'                 = @{ Name='Lenovo Utility';         Cat='OEM';         Bloat=$false }
    'LENOVO.LenovoServiceBridge'              = @{ Name='Lenovo Service Bridge';  Cat='OEM';         Bloat=$false }
    'HpInc.HPAudioCenter'                     = @{ Name='HP Audio Center';        Cat='OEM';         Bloat=$false }
    'DellInc.DellCommandUpdate'               = @{ Name='Dell Command Update';    Cat='OEM';         Bloat=$false }
    # Aplikacje systemowe (ostroznie)
    'Microsoft.WindowsStore'                  = @{ Name='Microsoft Store';        Cat='System';      Bloat=$false }
    'Microsoft.WindowsCalculator'             = @{ Name='Kalkulator';             Cat='System';      Bloat=$false }
    'Microsoft.WindowsCamera'                 = @{ Name='Aparat';                 Cat='System';      Bloat=$false }
    'Microsoft.ScreenSketch'                  = @{ Name='Snipping Tool';          Cat='System';      Bloat=$false }
    'Microsoft.WindowsSoundRecorder'          = @{ Name='Dyktafon';               Cat='System';      Bloat=$false }
    'Microsoft.Paint'                         = @{ Name='Paint';                  Cat='System';      Bloat=$false }
    'Microsoft.MSPaint'                       = @{ Name='Paint (stary)';          Cat='System';      Bloat=$false }
    'Microsoft.WindowsNotepad'                = @{ Name='Notatnik';               Cat='System';      Bloat=$false }
    'Microsoft.MicrosoftEdge.Stable'          = @{ Name='Microsoft Edge';         Cat='System';      Bloat=$false }
    'Microsoft.DesktopAppInstaller'           = @{ Name='App Installer (winget)'; Cat='System';      Bloat=$false }
    'Microsoft.Teams'                         = @{ Name='Microsoft Teams';        Cat='Komunikacja';  Bloat=$false }
    'MicrosoftTeams'                          = @{ Name='Microsoft Teams (2)';    Cat='Komunikacja';  Bloat=$false }
    'Microsoft.OutlookForWindows'             = @{ Name='Outlook (nowy)';         Cat='Komunikacja';  Bloat=$false }
    'Microsoft.OneDriveSync'                  = @{ Name='OneDrive';               Cat='Chmura';       Bloat=$false }
    'Microsoft.Windows.Photos'                = @{ Name='Zdjecia';                Cat='System';       Bloat=$false }
    'Microsoft.YourPhone'                     = @{ Name='Twoj Telefon';           Cat='Reklama';      Bloat=$true  }
    'Microsoft.WindowsAlarms'                 = @{ Name='Zegar i Alarmy';         Cat='System';       Bloat=$false }
}

# Zestawy predefiniowane
$script:AppPresets = @{
    School  = @('Microsoft.XboxApp','Microsoft.XboxGameOverlay','Microsoft.XboxGamingOverlay',
                 'Microsoft.XboxIdentityProvider','Microsoft.XboxSpeechToTextOverlay','Microsoft.Xbox.TCUI',
                 'Microsoft.MicrosoftSolitaireCollection','king.com.CandyCrushSaga','king.com.CandyCrushFriends',
                 'king.com.BubbleWitch3Saga','Microsoft.MahjongConsumerPreview',
                 'ByteDance.TikTok','TikTok.TikTok','Facebook.Facebook','Facebook.InstagramBeta',
                 'Twitter.Twitter','Spotify.Spotify',
                 'Microsoft.BingWeather','Microsoft.BingNews','Microsoft.BingFinance','Microsoft.BingSports',
                 'Microsoft.GetHelp','Microsoft.Getstarted','Microsoft.WindowsFeedbackHub',
                 'Microsoft.MicrosoftOfficeHub','Microsoft.SkypeApp','Microsoft.549981C3F5F10',
                 'Microsoft.ZuneMusic','Microsoft.ZuneVideo','Microsoft.MixedReality.Portal',
                 'Microsoft.Print3D','Microsoft.3DBuilder','Microsoft.Microsoft3DViewer',
                 'Microsoft.YourPhone','LenovoInc.LenovoSmartCommunication',
                 'microsoft.windowscommunicationsapps')
    Minimal = @('Microsoft.XboxApp','Microsoft.XboxGameOverlay','Microsoft.XboxGamingOverlay',
                 'Microsoft.Xbox.TCUI','Microsoft.MicrosoftSolitaireCollection',
                 'king.com.CandyCrushSaga','king.com.CandyCrushFriends','king.com.BubbleWitch3Saga',
                 'Microsoft.GetHelp','Microsoft.WindowsFeedbackHub','Microsoft.MicrosoftOfficeHub',
                 'Microsoft.549981C3F5F10','Microsoft.MixedReality.Portal','Microsoft.Print3D',
                 'Microsoft.YourPhone','LenovoInc.LenovoSmartCommunication',
                 'ByteDance.TikTok','TikTok.TikTok')
    Games   = @('Microsoft.XboxApp','Microsoft.XboxGameOverlay','Microsoft.XboxGamingOverlay',
                 'Microsoft.XboxIdentityProvider','Microsoft.XboxSpeechToTextOverlay','Microsoft.Xbox.TCUI',
                 'Microsoft.MicrosoftSolitaireCollection','king.com.CandyCrushSaga',
                 'king.com.CandyCrushFriends','king.com.BubbleWitch3Saga','Microsoft.MahjongConsumerPreview',
                 'Microsoft.MinecraftUWP')
    Social  = @('ByteDance.TikTok','TikTok.TikTok','Facebook.Facebook','Facebook.InstagramBeta',
                 'Twitter.Twitter','Spotify.Spotify','Microsoft.BingWeather','Microsoft.BingNews',
                 'Microsoft.MicrosoftOfficeHub','Microsoft.GetHelp','Microsoft.Getstarted',
                 'Microsoft.WindowsFeedbackHub','Microsoft.YourPhone','Microsoft.SkypeApp')
}

function Get-AppScope {
    if ([bool]$script:AppsScope1.IsChecked) { return 'current' }
    if ([bool]$script:AppsScope2.IsChecked) { return 'all' }
    return 'provisioned'
}

function Update-AppsCount {
    $items = $script:AppsGrid.ItemsSource
    if (-not $items) { return }
    $total    = @($items).Count
    $selected = @($items | Where-Object { $_.Selected }).Count
    $script:AppsCountLabel.Text = "Aplikacji: $total | Zaznaczonych do usuniecia: $selected"
}

function Load-InstalledApps {
    $script:AppsStatusLabel.Text = "Ladowanie listy aplikacji AppX..."
    $script:AppsStatusLabel.Foreground = "#D97706"
    try {
        $scope = Get-AppScope
        $pkgs  = if ($scope -eq 'current') {
            Get-AppxPackage -ErrorAction Stop
        } elseif ($scope -eq 'provisioned') {
            Get-AppxProvisionedPackage -Online -ErrorAction Stop | ForEach-Object {
                [PSCustomObject]@{ Name=$_.PackageName; PackageFamilyName=''; Publisher='' }
            }
        } else {
            Get-AppxPackage -AllUsers -ErrorAction Stop
        }

        $col = [System.Collections.ObjectModel.ObservableCollection[PSCustomObject]]::new()
        foreach ($pkg in ($pkgs | Sort-Object Name)) {
            $baseName = ($pkg.Name -split '_')[0]
            $known    = $script:KnownApps[$baseName]
            $dispName = if ($known) { $known.Name } else { $baseName }
            $cat      = if ($known) { $known.Cat  } else { 'Inne' }
            $isBloat  = if ($known) { $known.Bloat } else { $false }
            # Aplikacje systemowe chronione (nie mozna usunac)
            $hardProtected = @('Microsoft.XboxGameCallableUI','Microsoft.Windows.ShellExperienceHost',
                'Microsoft.Windows.StartMenuExperienceHost','Microsoft.AAD.BrokerPlugin')
            $isSystem = ($cat -eq 'System') -or ($baseName -in $hardProtected)
            $scopeLabel = if ($scope -eq 'provisioned') { 'Provisioned' } else { 'Zainstalowana' }

            $col.Add([PSCustomObject]@{
                Selected    = $false
                DisplayName = $dispName
                Category    = $cat
                PackageName = $pkg.Name
                BaseName    = $baseName
                Scope       = $scopeLabel
                IsBloat     = $isBloat
                IsSystem    = $isSystem
            }) | Out-Null
        }
        $script:AppsGrid.ItemsSource = $col
        $script:AppsStatusLabel.Text = "Zaladowano $($col.Count) aplikacji. Zaznacz i kliknij [Usun zaznaczone]."
        $script:AppsStatusLabel.Foreground = "#059669"
        Update-AppsCount
    } catch {
        $script:AppsStatusLabel.Text = "Blad: $_"
        $script:AppsStatusLabel.Foreground = "#DC2626"
    }
}

function Apply-Preset([string]$PresetName) {
    $items = $script:AppsGrid.ItemsSource
    if (-not $items) { $script:AppsStatusLabel.Text = "Najpierw zaladuj liste aplikacji!"; return }
    $preset = $script:AppPresets[$PresetName]
    $count  = 0
    foreach ($item in $items) {
        if ($item.BaseName -in $preset) {
            $item.Selected = $true
            $count++
        }
    }
    $script:AppsGrid.Items.Refresh()
    $script:AppsStatusLabel.Text = "Zaznaczono $count aplikacji z zestawu '$PresetName'."
    $script:AppsStatusLabel.Foreground = "#7C3AED"
    Update-AppsCount
}

function New-RemoveAppsScript([array]$Apps, [string]$Scope) {
    # Aplikacje chronione przez system Windows - nie mozna ich usunac
    $protectedApps = @(
        'Microsoft.XboxGameCallableUI',
        'Microsoft.Windows.ShellExperienceHost',
        'Microsoft.Windows.StartMenuExperienceHost',
        'Microsoft.AAD.BrokerPlugin',
        'Microsoft.Windows.CloudExperienceHost',
        'Microsoft.Windows.ContentDeliveryManager'
    )
    $filtered = @($Apps | Where-Object { $_.BaseName -notin $protectedApps })
    $skipped  = $Apps.Count - $filtered.Count
    if ($skipped -gt 0) {
        Write-Host "  [i] Pominieto $skipped chronionych aplikacji systemowych." -ForegroundColor Yellow
    }
    $Apps = $filtered
    if ($Apps.Count -eq 0) { Write-Host "[i] Brak aplikacji do usuniecia po filtrowaniu." -ForegroundColor Yellow; return }

    $sb = [System.Text.StringBuilder]::new()
    [void]$sb.AppendLine("# Skrypt usuwania aplikacji AppX")
    [void]$sb.AppendLine("# Zakres: $Scope | Aplikacji: $($Apps.Count)")
    [void]$sb.AppendLine("# Wygenerowano: $(Get-Date -Format 'yyyy-MM-dd HH:mm')")
    [void]$sb.AppendLine('$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)')
    [void]$sb.AppendLine('if (-not $isAdmin) { Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs; exit }')
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine('$removed = 0; $errors = 0')
    [void]$sb.AppendLine("")

    foreach ($app in $Apps) {
        $name = $app.PackageName
        $disp = $app.DisplayName
        [void]$sb.AppendLine("# $disp")
        if ($Scope -eq 'provisioned') {
            [void]$sb.AppendLine("try {")
            [void]$sb.AppendLine("    Get-AppxProvisionedPackage -Online | Where-Object { `$_.PackageName -like `"$($app.BaseName)*`" } | Remove-AppxProvisionedPackage -Online -ErrorAction Stop | Out-Null")
            [void]$sb.AppendLine("    Get-AppxPackage -AllUsers -Name `"$($app.BaseName)*`" -ErrorAction SilentlyContinue | Remove-AppxPackage -AllUsers -ErrorAction SilentlyContinue")
            [void]$sb.AppendLine("    Write-Host `"  [+] Usunieto (Provisioned): $disp`" -ForegroundColor Green; `$removed++")
            [void]$sb.AppendLine("} catch { Write-Host `"  [-] Blad: $disp - `$_`" -ForegroundColor Red; `$errors++ }")
        } elseif ($Scope -eq 'all') {
            [void]$sb.AppendLine("try {")
            [void]$sb.AppendLine("    Get-AppxPackage -AllUsers -Name `"$($app.BaseName)*`" -ErrorAction Stop | Remove-AppxPackage -AllUsers -ErrorAction Stop")
            [void]$sb.AppendLine("    Write-Host `"  [+] Usunieto (wszyscy): $disp`" -ForegroundColor Green; `$removed++")
            [void]$sb.AppendLine("} catch { Write-Host `"  [-] Blad: $disp - `$_`" -ForegroundColor Red; `$errors++ }")
        } else {
            [void]$sb.AppendLine("try {")
            [void]$sb.AppendLine("    Get-AppxPackage -Name `"$($app.BaseName)*`" -ErrorAction Stop | Remove-AppxPackage -ErrorAction Stop")
            [void]$sb.AppendLine("    Write-Host `"  [+] Usunieto: $disp`" -ForegroundColor Green; `$removed++")
            [void]$sb.AppendLine("} catch { Write-Host `"  [-] Blad: $disp - `$_`" -ForegroundColor Red; `$errors++ }")
        }
        [void]$sb.AppendLine("")
    }
    [void]$sb.AppendLine('Write-Host ""')
    [void]$sb.AppendLine('Write-Host "--------------------------------------" -ForegroundColor Cyan')
    [void]$sb.AppendLine("Write-Host `"Usunieto: `$removed aplikacji`" -ForegroundColor Green")
    [void]$sb.AppendLine('$errColor = if($errors -gt 0){"Red"}else{"Green"}')
    [void]$sb.AppendLine('Write-Host ("Bledy:    " + $errors) -ForegroundColor $errColor')
    [void]$sb.AppendLine('Write-Host "--------------------------------------" -ForegroundColor Cyan')
    [void]$sb.AppendLine('Read-Host "Nacisnij Enter aby zakonczyc..."')
    return $sb.ToString()
}

# Handlery Apps sa rejestrowane w Init-AppsControls przy pierwszym wejsciu na zakladke

# ==============================================================================
# WINDOWS UPDATE - POLITYKA AKTUALIZACJI
# ==============================================================================

function Get-WUDeferDays([object]$combo) {
    $txt = $combo.Text -replace '[^0-9]',''
    if ($txt -eq '') { return 0 }
    return [int]$txt
}

function Read-WUState {
    # Odczytaj aktualny stan polityki WU z rejestru
    $wuBase = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate"
    $auBase = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU"

    try {
        # Tryb aktualizacji
        $auOpts = Get-ItemPropertyValue $auBase "AUOptions" -ErrorAction Stop
        # 2=Powiadom, 3=AutoPobierz, 4=AutoInstaluj, 5=Lokalny admin
        if ($auOpts -eq 1) {
            $script:WU_ModeOff.IsChecked = $true
        } else {
            # Sprawdz czy tylko security
            try {
                $excl = Get-ItemPropertyValue $wuBase "ExcludeWUDriversInQualityUpdate" -ErrorAction Stop
                $wuCat = Get-ItemPropertyValue "$wuBase\AU" "AllowMUUpdateService" -ErrorAction SilentlyContinue
            } catch {}
            $script:WU_ModeAll.IsChecked = $true
        }
    } catch {}

    # NoAutoRebootWithLoggedOnUsers
    try {
        $noReb = Get-ItemPropertyValue $auBase "NoAutoRebootWithLoggedOnUsers" -ErrorAction Stop
        $script:WU_NoRestart.IsChecked = ($noReb -eq 1)
    } catch { $script:WU_NoRestart.IsChecked = $false }

    # Sterowniki
    try {
        $noDrv = Get-ItemPropertyValue $wuBase "ExcludeWUDriversInQualityUpdate" -ErrorAction Stop
        $WU_NoDrivers.IsChecked = ($noDrv -eq 1)
    } catch { $script:WU_NoDrivers.IsChecked = $false }

    # Feature Updates - TargetReleaseVersion
    try {
        $noUpg = Get-ItemPropertyValue $wuBase "DisableWUfBConnector" -ErrorAction Stop
        $script:WU_NoUpgrade.IsChecked = ($noUpg -eq 1)
    } catch { $script:WU_NoUpgrade.IsChecked = $false }

    # Defer Quality
    try {
        $dq = Get-ItemPropertyValue "$wuBase\AU" "DeferQualityUpdates" -ErrorAction Stop
        $dqDays = Get-ItemPropertyValue "$wuBase\AU" "DeferQualityUpdatesPeriodInDays" -ErrorAction Stop
        if ($dqDays -ge 30) { $script:WU_DeferQuality.SelectedIndex = 3 }
        elseif ($dqDays -ge 14) { $script:WU_DeferQuality.SelectedIndex = 2 }
        elseif ($dqDays -ge 7)  { $script:WU_DeferQuality.SelectedIndex = 1 }
        else { $script:WU_DeferQuality.SelectedIndex = 0 }
    } catch { $script:WU_DeferQuality.SelectedIndex = 0 }

    $script:WUStatusLabel.Text = "Odczytano aktualny stan polityki Windows Update."
    $script:WUStatusLabel.Foreground = "#059669"
}

function New-WUScript([string]$Mode, [bool]$NoRestart, [bool]$NoDrivers, [bool]$NoUpgrade, [int]$DeferQuality, [int]$DeferFeature) {
    $sb = [System.Text.StringBuilder]::new()
    [void]$sb.AppendLine("# Windows Update - Polityka aktualizacji")
    [void]$sb.AppendLine("# Tryb: $Mode | Wygenerowano: $(Get-Date -Format 'yyyy-MM-dd HH:mm')")
    [void]$sb.AppendLine('$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)')
    [void]$sb.AppendLine('if (-not $isAdmin) { Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs; exit }')
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine('$wuBase = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate"')
    [void]$sb.AppendLine('$auBase = "HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU"')
    [void]$sb.AppendLine('New-Item -Path $wuBase -Force -ErrorAction SilentlyContinue | Out-Null')
    [void]$sb.AppendLine('New-Item -Path $auBase -Force -ErrorAction SilentlyContinue | Out-Null')
    [void]$sb.AppendLine("")

    switch ($Mode) {
        'security' {
            [void]$sb.AppendLine("# TRYB: Tylko aktualizacje zabezpieczen")
            [void]$sb.AppendLine("# Wlacz automatyczne pobieranie i instalowanie")
            [void]$sb.AppendLine('Set-ItemProperty $auBase -Name "AUOptions"                    -Value 4    -Type DWord -Force')
            [void]$sb.AppendLine('Set-ItemProperty $auBase -Name "AutoInstallMinorUpdates"       -Value 1    -Type DWord -Force')
            [void]$sb.AppendLine('Set-ItemProperty $auBase -Name "NoAutoUpdate"                  -Value 0    -Type DWord -Force')
            [void]$sb.AppendLine("")
            [void]$sb.AppendLine("# Tylko aktualizacje zabezpieczen - wyklucz Optional i Preview")
            [void]$sb.AppendLine('Set-ItemProperty $wuBase -Name "ExcludeWUDriversInQualityUpdate" -Value 1 -Type DWord -Force')
            [void]$sb.AppendLine('Set-ItemProperty $wuBase -Name "DisableWindowsUpdateAccess"      -Value 0 -Type DWord -Force')
            [void]$sb.AppendLine("")
            [void]$sb.AppendLine("# Odroczenie Feature Updates o 365 dni (tylko security patches na biezaco)")
            [void]$sb.AppendLine('Set-ItemProperty $wuBase -Name "DeferFeatureUpdates"             -Value 1   -Type DWord -Force')
            [void]$sb.AppendLine('Set-ItemProperty $wuBase -Name "DeferFeatureUpdatesPeriodInDays" -Value 365 -Type DWord -Force')
            [void]$sb.AppendLine('Set-ItemProperty $wuBase -Name "DeferQualityUpdates"             -Value 1   -Type DWord -Force')
            [void]$sb.AppendLine("Set-ItemProperty `$wuBase -Name `"DeferQualityUpdatesPeriodInDays`" -Value $DeferQuality -Type DWord -Force")
            [void]$sb.AppendLine('Write-Host "[+] Tryb: Tylko aktualizacje zabezpieczen" -ForegroundColor Green')
        }
        'off' {
            [void]$sb.AppendLine("# TRYB: Wylacz automatyczne aktualizacje")
            [void]$sb.AppendLine('Set-ItemProperty $auBase -Name "AUOptions"    -Value 1 -Type DWord -Force')
            [void]$sb.AppendLine('Set-ItemProperty $auBase -Name "NoAutoUpdate" -Value 1 -Type DWord -Force')
            [void]$sb.AppendLine('Write-Host "[!] Automatyczne aktualizacje WYLACZONE" -ForegroundColor Yellow')
        }
        default {
            [void]$sb.AppendLine("# TRYB: Wszystkie aktualizacje (domyslny)")
            [void]$sb.AppendLine('Set-ItemProperty $auBase -Name "AUOptions"    -Value 4 -Type DWord -Force')
            [void]$sb.AppendLine('Set-ItemProperty $auBase -Name "NoAutoUpdate" -Value 0 -Type DWord -Force')
            [void]$sb.AppendLine('Remove-ItemProperty $wuBase -Name "ExcludeWUDriversInQualityUpdate" -ErrorAction SilentlyContinue')
            [void]$sb.AppendLine("Set-ItemProperty `$wuBase -Name `"DeferFeatureUpdatesPeriodInDays`" -Value $DeferFeature -Type DWord -Force")
            [void]$sb.AppendLine("Set-ItemProperty `$wuBase -Name `"DeferQualityUpdatesPeriodInDays`" -Value $DeferQuality -Type DWord -Force")
            [void]$sb.AppendLine('Write-Host "[+] Tryb: Wszystkie aktualizacje" -ForegroundColor Green')
        }
    }

    [void]$sb.AppendLine("")
    if ($NoRestart) {
        [void]$sb.AppendLine("# Nie restartuj automatycznie gdy uzytkownik jest zalogowany")
        [void]$sb.AppendLine('Set-ItemProperty $auBase -Name "NoAutoRebootWithLoggedOnUsers" -Value 1 -Type DWord -Force')
        [void]$sb.AppendLine("# Active Hours 7:00 - 18:00 (brak restartu w godzinach szkolnych)")
        [void]$sb.AppendLine('Set-ItemProperty $wuBase -Name "SetActiveHours"     -Value 1  -Type DWord -Force')
        [void]$sb.AppendLine('Set-ItemProperty $wuBase -Name "ActiveHoursStart"   -Value 7  -Type DWord -Force')
        [void]$sb.AppendLine('Set-ItemProperty $wuBase -Name "ActiveHoursEnd"     -Value 18 -Type DWord -Force')
        [void]$sb.AppendLine('Write-Host "[+] Brak automatycznego restartu 7:00-18:00" -ForegroundColor Green')
    } else {
        [void]$sb.AppendLine('Set-ItemProperty $auBase -Name "NoAutoRebootWithLoggedOnUsers" -Value 0 -Type DWord -Force')
        [void]$sb.AppendLine('Remove-ItemProperty $wuBase -Name "SetActiveHours" -ErrorAction SilentlyContinue')
    }

    [void]$sb.AppendLine("")
    if ($NoDrivers) {
        [void]$sb.AppendLine("# Nie pobieraj sterownikow przez Windows Update")
        [void]$sb.AppendLine('Set-ItemProperty $wuBase -Name "ExcludeWUDriversInQualityUpdate" -Value 1 -Type DWord -Force')
        [void]$sb.AppendLine('Write-Host "[+] Pobieranie sterownikow przez WU: WYLACZONE" -ForegroundColor Green')
    }

    [void]$sb.AppendLine("")
    if ($NoUpgrade) {
        [void]$sb.AppendLine("# Zablokuj uaktualnienie do nowej wersji Windows (Feature Updates)")
        [void]$sb.AppendLine('Set-ItemProperty $wuBase -Name "DisableWUfBConnector"            -Value 1   -Type DWord -Force')
        [void]$sb.AppendLine('Set-ItemProperty $wuBase -Name "DeferFeatureUpdates"             -Value 1   -Type DWord -Force')
        [void]$sb.AppendLine("Set-ItemProperty `$wuBase -Name `"DeferFeatureUpdatesPeriodInDays`" -Value 365 -Type DWord -Force")
        [void]$sb.AppendLine('Write-Host "[+] Uaktualnienia Windows (Feature Updates): ZABLOKOWANE (365 dni)" -ForegroundColor Green')
    }

    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("# Wymus odswiezenie polityki")
    [void]$sb.AppendLine('gpupdate /force 2>$null | Out-Null')
    [void]$sb.AppendLine('Write-Host ""')
    [void]$sb.AppendLine('Write-Host "[+] Polityka Windows Update zastosowana." -ForegroundColor Cyan')
    [void]$sb.AppendLine('Write-Host "[i] Zmiany wejda w zycie przy nastepnym sprawdzeniu aktualizacji." -ForegroundColor Yellow')
    [void]$sb.AppendLine('Read-Host "Nacisnij Enter aby zakonczyc..."')
    return $sb.ToString()
}

$BtnReadWU.Add_Click({ Read-WUState })

$BtnApplyWU.Add_Click({
    $mode = if ([bool]$WU_ModeSecurity.IsChecked) { 'security' }
            elseif ([bool]$WU_ModeOff.IsChecked)  { 'off' }
            else                                   { 'all' }

    $dq = Get-WUDeferDays $WU_DeferQuality
    $df = Get-WUDeferDays $WU_DeferFeature

    $modeLabel = switch ($mode) {
        'security' { 'Tylko aktualizacje zabezpieczen' }
        'off'      { 'WYLACZONE' }
        default    { 'Wszystkie aktualizacje' }
    }

    $summary  = "Tryb: $modeLabel`n"
    $summary += "Brak restartu 7-18: $(if([bool]$WU_NoRestart.IsChecked){'TAK'}else{'NIE'})`n"
    $summary += "Bez sterownikow WU:  $(if([bool]$WU_NoDrivers.IsChecked){'TAK'}else{'NIE'})`n"
    $summary += "Blokada Feature Upd: $(if([bool]$WU_NoUpgrade.IsChecked){'TAK (365 dni)'}else{'NIE'})`n"
    $summary += "Odroczenie security: $dq dni"

    $res = [System.Windows.MessageBox]::Show(
        "Zastosowac politike Windows Update?`n`n$summary",
        "Potwierdzenie WU", "YesNo", "Information")
    if ($res -ne 'Yes') { return }

    $script = New-WUScript -Mode $mode -NoRestart ([bool]$WU_NoRestart.IsChecked) `
                           -NoDrivers ([bool]$WU_NoDrivers.IsChecked) `
                           -NoUpgrade ([bool]$WU_NoUpgrade.IsChecked) `
                           -DeferQuality $dq -DeferFeature $df

    $tmp = [System.IO.Path]::GetTempFileName() -replace '\.tmp$','.ps1'
    [System.IO.File]::WriteAllText($tmp, $script, [System.Text.Encoding]::UTF8)
    try {
        $proc = Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$tmp`"" -Wait -PassThru
        $ok   = ($proc.ExitCode -eq 0)
        $WUStatusLabel.Foreground = if ($ok) { "#059669" } else { "#D97706" }
        $WUStatusLabel.Text = if ($ok) { "Polityka WU zastosowana: $modeLabel" } else { "Kod: $($proc.ExitCode)" }
        Set-Status "Windows Update: $modeLabel" "#059669"
        Add-Log "Polityka Windows Update: $modeLabel | Security defer: $dq dni"
    } catch {
        $WUStatusLabel.Text = "Blad: $_"; $WUStatusLabel.Foreground = "#DC2626"
    } finally { Remove-Item $tmp -Force -ErrorAction SilentlyContinue }
})

$BtnSaveWUScript.Add_Click({
    $mode = if ([bool]$WU_ModeSecurity.IsChecked) { 'security' }
            elseif ([bool]$WU_ModeOff.IsChecked)  { 'off' }
            else                                   { 'all' }
    $dq = Get-WUDeferDays $WU_DeferQuality
    $df = Get-WUDeferDays $WU_DeferFeature
    $dlg = [Microsoft.Win32.SaveFileDialog]::new()
    $dlg.Filter   = "Skrypt PowerShell (*.ps1)|*.ps1"
    $dlg.FileName = "WindowsUpdate_$mode`_$(Get-Date -Format 'yyyyMMdd').ps1"
    if ($dlg.ShowDialog()) {
        $script = New-WUScript -Mode $mode -NoRestart ([bool]$WU_NoRestart.IsChecked) `
                               -NoDrivers ([bool]$WU_NoDrivers.IsChecked) `
                               -NoUpgrade ([bool]$WU_NoUpgrade.IsChecked) `
                               -DeferQuality $dq -DeferFeature $df
        [System.IO.File]::WriteAllText($dlg.FileName, $script, [System.Text.Encoding]::UTF8)
        $WUStatusLabel.Text = "Zapisano: $($dlg.FileName)"
        $WUStatusLabel.Foreground = "#059669"
        Add-Log "Zapisano skrypt polityki WU: $($dlg.FileName)"
    }
})

# ==============================================================================
# WIN32 - ODINSTALOWYWANIE PROGRAMOW .EXE/.MSI
# ==============================================================================

# Znane programy bloatware Win32 (Lenovo, HP, Dell, McAfee itp.)
$script:KnownWin32Bloat = @(
    'McAfee','Norton','Avast','AVG',
    'Lenovo Vantage','Lenovo Service Bridge','Lenovo Now',
    'Lenovo Smart','Lenovo System',
    'HP Support','HP Wolf','HP Sure','HPAudio',
    'Dell SupportAssist','Dell Update','Dell Digital',
    'Candy Crush','Spotify','Booking.com',
    'Dolby','Waves Audio','Realtek Audio Console',
    'ExpressVPN','Dropbox','OneDrive'
)

function Load-Win32Programs {
    $script:Win32StatusLabel.Text = "Ladowanie zainstalowanych programow Win32..."
    $script:Win32StatusLabel.Foreground = "#D97706"

    $regPaths = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
    )

    $col = [System.Collections.ObjectModel.ObservableCollection[PSCustomObject]]::new()
    $seen = @{}

    foreach ($path in $regPaths) {
        try {
            $items = Get-ItemProperty $path -ErrorAction SilentlyContinue |
                     Where-Object {
                         $_.DisplayName -and
                         $_.DisplayName.Trim() -ne '' -and
                         -not $_.SystemComponent -and
                         ($_.UninstallString -or $_.QuietUninstallString)
                     }

            foreach ($item in ($items | Sort-Object DisplayName)) {
                $name = $item.DisplayName.Trim()
                if ($seen[$name]) { continue }
                $seen[$name] = $true

                # Ustal typ deinstalacji
                $quietStr = $item.QuietUninstallString
                $uninstStr = $item.UninstallString

                $uninstType = 'Standardowy'
                if ($quietStr)                           { $uninstType = 'Cichy (/quiet)' }
                elseif ($uninstStr -match 'msiexec')     { $uninstType = 'MSI (/quiet)' }
                elseif ($uninstStr -match '\.exe')       { $uninstType = 'EXE' }

                # Sprawdz czy to znany bloatware
                $isBloat = $false
                foreach ($b in $script:KnownWin32Bloat) {
                    if ($name -like "*$b*") { $isBloat = $true; break }
                }

                $col.Add([PSCustomObject]@{
                    Selected    = $false
                    Name        = $name
                    Publisher   = if ($item.Publisher) { $item.Publisher.Trim() } else { '' }
                    Version     = if ($item.DisplayVersion) { $item.DisplayVersion } else { '' }
                    UninstType  = $uninstType
                    UninstallString = $uninstStr
                    QuietUninstallString = $quietStr
                    ProductCode = $item.PSChildName
                    Status      = if ($isBloat) { 'Bloatware' } else { 'Zainstalowany' }
                    IsBloat     = $isBloat
                }) | Out-Null
            }
        } catch {}
    }

    $script:Win32Grid.ItemsSource = $col
    $script:Win32ControlsLoaded = $true
    $bloatCount = @($col | Where-Object { $_.IsBloat }).Count
    $script:Win32StatusLabel.Text = "Zaladowano $($col.Count) programow ($bloatCount to znany bloatware). Zaznacz i kliknij [Odinstaluj]."
    $script:Win32StatusLabel.Foreground = "#059669"
}

function New-Win32UninstallScript([array]$Programs) {
    $sb = [System.Text.StringBuilder]::new()
    [void]$sb.AppendLine("# Skrypt deinstalacji programow Win32")
    [void]$sb.AppendLine("# Wygenerowano: $(Get-Date -Format 'yyyy-MM-dd HH:mm') | Programow: $($Programs.Count)")
    [void]$sb.AppendLine('$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)')
    [void]$sb.AppendLine('if (-not $isAdmin) { Start-Process powershell -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`"" -Verb RunAs; exit }')
    [void]$sb.AppendLine('$removed = 0; $errors = 0')
    [void]$sb.AppendLine("")

    foreach ($prog in $Programs) {
        $name = $prog.Name -replace "'","''"
        [void]$sb.AppendLine("# $name")

        if ($prog.QuietUninstallString) {
            # Uzyjemy cichego deinstalatorq
            $cmd = $prog.QuietUninstallString
            [void]$sb.AppendLine("try {")
            [void]$sb.AppendLine("    Write-Host `"[*] Odinstalowywanie: $name...`" -ForegroundColor Yellow")
            [void]$sb.AppendLine("    Start-Process -FilePath `"cmd`" -ArgumentList `"/c $cmd`" -Wait -ErrorAction Stop")
            [void]$sb.AppendLine("    Write-Host `"  [+] Odinstalowano: $name`" -ForegroundColor Green; `$removed++")
            [void]$sb.AppendLine("} catch { Write-Host `"  [-] Blad: $name - `$_`" -ForegroundColor Red; `$errors++ }")
        } elseif ($prog.UninstallString -match 'msiexec') {
            # MSI - uzyj /x z quiet
            $productCode = ''
            if ($prog.UninstallString -match '\{[0-9A-F\-]+\}') {
                $productCode = $Matches[0]
            } elseif ($prog.ProductCode -match '^\{') {
                $productCode = $prog.ProductCode
            }
            if ($productCode) {
                [void]$sb.AppendLine("try {")
                [void]$sb.AppendLine("    Write-Host `"[*] Odinstalowywanie (MSI): $name...`" -ForegroundColor Yellow")
                [void]$sb.AppendLine("    `$proc = Start-Process msiexec -ArgumentList `"/x $productCode /quiet /norestart`" -Wait -PassThru -ErrorAction Stop")
                [void]$sb.AppendLine("    if (`$proc.ExitCode -eq 0 -or `$proc.ExitCode -eq 1605) {")
                [void]$sb.AppendLine("        Write-Host `"  [+] Odinstalowano: $name`" -ForegroundColor Green; `$removed++")
                [void]$sb.AppendLine("    } else {")
                [void]$sb.AppendLine("        Write-Host `"  [-] Blad MSI (kod `$(`$proc.ExitCode)): $name`" -ForegroundColor Red; `$errors++")
                [void]$sb.AppendLine("    }")
                [void]$sb.AppendLine("} catch { Write-Host `"  [-] Blad: $name - `$_`" -ForegroundColor Red; `$errors++ }")
            } else {
                [void]$sb.AppendLine("Write-Host `"  [?] Brak kodu produktu MSI dla: $name - pomijam`" -ForegroundColor Yellow")
            }
        } elseif ($prog.UninstallString) {
            # EXE - probuj z /quiet /silent
            $uninstStr = $prog.UninstallString -replace '"',''
            [void]$sb.AppendLine("try {")
            [void]$sb.AppendLine("    Write-Host `"[*] Odinstalowywanie (EXE): $name...`" -ForegroundColor Yellow")
            # Probuj rozne flagi ciszy
            [void]$sb.AppendLine("    `$args1 = '/quiet /norestart /S /silent'")
            [void]$sb.AppendLine("    Start-Process -FilePath `"$uninstStr`" -ArgumentList `$args1 -Wait -ErrorAction Stop")
            [void]$sb.AppendLine("    Write-Host `"  [+] Odinstalowano (probowano cicho): $name`" -ForegroundColor Green; `$removed++")
            [void]$sb.AppendLine("} catch { Write-Host `"  [-] Blad lub brak cichej deinstalacji: $name`" -ForegroundColor Yellow; `$errors++ }")
        }
        [void]$sb.AppendLine("")
    }

    [void]$sb.AppendLine('Write-Host ""')
    [void]$sb.AppendLine('Write-Host "--------------------------------------" -ForegroundColor Cyan')
    [void]$sb.AppendLine('Write-Host "Odinstalowano: $removed programow" -ForegroundColor Green')
    [void]$sb.AppendLine('Write-Host "Bledy/pominiete: $errors" -ForegroundColor $(if($errors -gt 0){"Yellow"}else{"Green"})')
    [void]$sb.AppendLine('Write-Host "--------------------------------------" -ForegroundColor Cyan')
    [void]$sb.AppendLine('Read-Host "Nacisnij Enter aby zakonczyc..."')
    return $sb.ToString()
}

# ==============================================================================
# START
# ==============================================================================

Switch-Tab 'dodaj'
# ==============================================================================
# OKNO POWITALNE Z REGULAMINEM (pokazuje sie przy pierwszym uruchomieniu)
# ==============================================================================
$disclaimerShown = $false
$disclaimerFile  = "$env:APPDATA\MKU-W11-Manager\disclaimer_accepted.txt"
if (-not (Test-Path $disclaimerFile)) {
    $msg = @"
MKU-W11 MANAGER v2.0
Menedzer Kont Lokalnych Windows 11
Autor: krzjur-oss | github.com/krzjur-oss/MKU-W11

LICENCJA:
Program jest darmowy do uzytku prywatnego, domowego
i w placowkach oswiatowych (non-commercial).
Zabrania sie uzywania w celach komercyjnych.

REGULAMIN - PROSZE PRZECZYTAC:

1. KAZDY UZYTKOWNIK KORZYSTA Z PROGRAMU NA WLASNA
   ODPOWIEDZIALNOSC.

2. Autor NIE ponosi odpowiedzialnosci za szkody, utrate
   danych, uszkodzenie systemu ani inne negatywne skutki
   wynikajace z uzycia programu.

3. Program modyfikuje ustawienia systemowe Windows
   (konta uzytkownikow, rejestr, GPO, AppLocker).
   Przed uzyciem zaleca sie KOPIE ZAPASOWA systemu.

4. Program nie zbiera, nie przesyla ani nie przechowuje
   zadnych danych poza lokalnym komputerem.

5. Uzywajac programu akceptujesz powyzsze warunki.

Kliknij TAK aby zaakceptowac i uruchomic program.
Kliknij NIE aby anulowac.
"@
    $result = [System.Windows.MessageBox]::Show(
        $msg,
        "MKU-W11 Manager - Regulamin i licencja",
        [System.Windows.MessageBoxButton]::YesNo,
        [System.Windows.MessageBoxImage]::Information
    )
    if ($result -ne 'Yes') {
        [System.Windows.MessageBox]::Show("Program zostal zamkniety.", "Anulowano", "OK", "Information")
        exit
    }
    # Zapisz ze zaakceptowano
    New-Item -Path (Split-Path $disclaimerFile) -ItemType Directory -Force -ErrorAction SilentlyContinue | Out-Null
    Set-Content -Path $disclaimerFile -Value "Accepted: $(Get-Date -Format 'yyyy-MM-dd HH:mm')" -ErrorAction SilentlyContinue
}

$window.ShowDialog() | Out-Null
