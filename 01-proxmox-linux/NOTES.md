# Etap 1: Fundament, notatki

Sekcje oznaczone `TODO` są do uzupełnienia albo do sprawdzenia

## Krok 0: instalacja Proxmoxa

- Proxmox VE zainstalowany na HDD 1 TB, host `cata`
- Pierwsza instalacja wymagała wyłączenia trybu graficznego w terminalu, szczegóły w `Problemy i rozwiązania`

## Krok 1: stan początkowy (2026-12-25)

**Sprzęt:** Dell Precision T7500, Xeon X5670 (6 rdzeni / 12 wątków), 48 GB DDR3

**System:** Proxmox VE 9.3.1, kernel 7.0.14-30-pve, repo no-subscription

**Dyski**

| Dysk | Model | Rola | SMART |
|---|---|---|---|
| `sda` 1 TB HDD | Samsung HD103SJ | system, `local`, `local-lvm` | bez błędów |
| `sdb` 500 GB SSD | SD Ultra 3D | storage `ssd`, pusty | bez błędów|

- Licznik godzin HDD jest niewiarygodny: 74 h przy 6240 startach?

**Sieć:** `vmbr0` na `nic0`, stały adres `192.168.1.200/24`, brama `192.168.1.1`, łącze 1 Gb/s

**Maszyny:** VM 100 `KubeLab1` (8 GB RAM, dysk 40 GB)

**Porty widoczne z sieci domowej, stan przed 'hardeningiem'**

| Port | Usługa | Uwagi |
|---|---|---|
| 22/tcp | SSH | logowanie na roota hasłem działa |
| 111/tcp+udp | rpcbind | głównie dla NFS, kandydat do wyłączenia |
| 3128/tcp | spiceproxy | konsola SPICE |
| 8006/tcp | pveproxy | panel WWW |

**Komendy**

```bash
# na serwerze: pełny wynik zapisany do pliku
pveversion; lscpu; free -h; pvesm status; qm list
lsblk -o NAME,SIZE,ROTA,TYPE,FSTYPE,MOUNTPOINT,MODEL
smartctl -H -A /dev/sda
ip -br a; cat /etc/network/interfaces
ss -tulpn

# na głównym PC: pobranie wyniku
scp root@192.168.1.200:/root/inwentarz.txt .
```

## Krok 2: aktualizacja, bateria CMOS i VT-x (2026-12-25)

- Wymieniona bateria CMOS (CR2032), bo serwer jest stary, leży pod osłoną pamięci RAM, gniazdo `BATTERY`.
- Włączone VT-x w BIOS-ie
- Aktualizacja Proxmoxa: `apt update`, `apt full-upgrade`, restart. Kernel 7.0.14-30-pve → 7.0.14-36-pve, pve-manager bez zmian (9.3.1)
- `KubeLab1` startuje i działa, hasło do systemu zresetowane, VM później do przeniesienia na SSD

```bash
grep -c vmx /proc/cpuinfo
ls -l /dev/kvm
dmesg | grep -iE 'kvm|vmx'
```

## Krok 3: pobór prądu i zdalne włączanie (2026-12-26)

- Pobór: ok. 120 W przy lekkiej pracy, 210 W podczas Memtesta
- Koszt: ok. 7 zł/mies. przy 4 h dziennie i 120 W (stawka nocna 0,4873 zł/kWh)
- Wake-on-LAN włączony w BIOS-ie: Remote Wake Up → Enable
- Karta sieciowa gotowa na Wake-on-LAN: `ethtool nic0 | grep -i wake` → `Wake-on: g`
- TODO: Low Power Mode w BIOS-ie ma być wyłączone, potem test włączenia serwera z PC

## Krok 4: SSD na maszyny wirtualne (2026-12-26)

- Storage `ssd` zmieniony ze zwykłego LVM na LVM-thin, pula `data` ok. 434 GB, 5% grupy zostawione wolne
- `KubeLab1` przeniesiony na SSD: węzeł `Ready`, wszystkie pody działają. TRIM włączony (`discard=on` i `fstrim.timer` w maszynie)
- Stara kopia dysku zostaje na HDD jako `unused0`. TODO: usunąć po kilku dniach poprawnej pracy

```bash
pvesm remove ssd
lvcreate --type thin-pool -l 95%FREE --poolmetadatasize 4G -n data ssd
pvesm add lvmthin ssd --vgname ssd --thinpool data --content images,rootdir

qm disk move 100 scsi0 ssd
qm set 100 --scsi0 ssd:vm-100-disk-0,iothread=1,discard=on,ssd=1
```

## Decyzje

- **Bez lokalnego LLM**, bo X5670 nie ma AVX.
- **VT-d bez zmian**, bo nie planuję przekazywania urządzeń do VM.
- **Aktualizacja przez SSH, nie przez panel**, ponieważ restart panelu może przerwać sesję.
- **SMT zostaje włączone mimo L1TF (CVE-2018-3646)**, bo uruchamiam tylko własne VM, a wyłączenie zabrałoby połowę dostępnych wątków.
- **LVM-thin zamiast zwykłego LVM na SSD**, bo daje snapshoty i szybkie klonowanie z szablonu.
- **5% grupy `ssd` wolne**, bo przepełniona pula może uszkodzić maszyny, a zapas pozwala ją powiększyć.
- **Serwer włączany tylko na czas nauki, bez wymiany sprzętu**, bo przy kilku godzinach dziennie oszczędność byłaby minimalna.

## Problemy i rozwiązania

### Brak sprzętowej wirtualizacji - solved

- **Objaw:** `lscpu` nie pokazuje VT-x, brak `/dev/kvm`
- **Diagnoza:** `dmesg` → `x86/cpu: VMX (outside TXT) disabled by BIOS`
- **Przyczyna:** VT-x wyłączone w BIOS-ie
- **Poprawka:** włączenie wirtualizacji w BIOS-ie
- **Weryfikacja:** `grep -c vmx /proc/cpuinfo`: 0 → 24 (dwie linie na każdy z 12 wątków), `/dev/kvm` istnieje

### Instalator Proxmoxa a tryb graficzny - solved

- **Objaw:** ekran się zacinał i instalacja nie szła dalej
- **Przyczyna:** prawdopodobnie sterownik graficzny jądra i stara karta graficzna
- **Poprawka:** opcja jądra `nomodeset`, która wyłącza przełączanie trybu graficznego przez jądro

### Serwer czasem nie startuje, świecą diody 3 i 4 - open

- **Objaw:** serwer czasami nie wstaje, świecą się diody diagnostyczne 3 i 4
- **Obejście:** po restarcie zwykle działa
- **Trop:** według instrukcji serwisowej T7500 stałe światło diod 3 i 4 podczas startu oznacza konfigurację pamięci albo jej awarię
- **Przyczyna:** nieustalona
- **Do sprawdzenia:**
  - [x] czy problem wraca po wymianie baterii CMOS: tak, nadal czasami
  - [x] błędy pamięci w logach z bieżącego startu: brak, sterownik `i7core_edac` załadowany, nie nie wyklucza to problemu, bo diody świecą przed startem systemu.
  - [x] błędy sprzętowe w logach z poprzednich startów (`journalctl | grep -iE 'hardware error|machine check'`): brak
  - [x] system widzi wszystkie kości: 6 × 8 GB, sloty DIMM 1–6, ECC (`dmidecode -t memory`)
  - [x] wyjęcie i ponowne włożenie kości RAM: nie pomogło, diody nadal czasami się świecą
  - [x] pełny test Memtest86+ (noc 25/26.12): zaliczony, 0 błędów
  - [ ] czy serwer się zawiesza, czy diody tylko świecą przez chwilę; start zimny czy restart
  - [x] wersja BIOS-u: A16 (`dmidecode -s bios-version`)
  - [ ] start z połową kości, potem z drugą połową

### Zły zegar po starcie - solved

- **Objaw:** logi jądra z bieżącego startu mają datę 13 kwietnia zamiast 25 grudnia
- **Przyczyna:** prawdopodobnie zegar sprzętowy wyzerowany przy wymianie baterii CMOS
- **Dlaczego ważne:** błędny czas psuje certyfikaty, harmonogram backupów i Kerberosa w AD (etap 2)
- **Sprawdzenie:** `timedatectl`, `hwclock --show`
- **Poprawka:** ustawiony poprawny czas
- **Weryfikacja:** zegar sprzętowy zgodny z systemowym, NTP aktywne, `System clock synchronized: yes`

### SSH do KubeLab1 odrzuca poprawne hasło - solved

- **Objaw:** `Permission denied (publickey,password)`, mimo że to samo hasło działa w konsoli Proxmoxa
- **Przyczyna:** konsola Proxmoxa w przeglądarce pomija Shift, więc hasło zapisało się inaczej, niż było wpisywane
- **Poprawka:** hasło zostaje bez zmian, przez SSH wpisuję je w zapisanej postaci. Docelowo logowanie kluczem SSH

### Brak sudo w KubeLab1 - solved

- **Objaw:** `user is not in the sudoers file`
- **Przyczyna:** Debian nie dodaje użytkownika do grupy `sudo`, jeśli przy instalacji ustawiono hasło roota
- **Poprawka:** `usermod -aG sudo user` jako root, potem ponowne logowanie
- **Weryfikacja:** `sudo k3s kubectl get nodes` działa

## Sieć labu - propozycja, niewdrożona

- `vmbr0` (`192.168.1.0/24`) bez zmian: Proxmox i `KubeLab1`
- nowy `vmbr1` (`10.10.10.0/24`) tylko wewnątrz serwera, internet przez NAT, blokada ruchu do sieci domowej
- Dlaczego: póżniejszy plan własnego DHCP i symulacji ataków nie mogą wpływać na sieć domową
- Router: Orange FunBox 6
- `KubeLab1` ma `192.168.1.32` z DHCP. TODO: ustawić stały adres
- DHCP na routerze rozdaje `192.168.1.10–150`, więc stały adres serwera `192.168.1.200` nie koliduje

## Checklist

- [ ] README etapu wg szablonu, z sekcją „Problemy i rozwiązania”
- [ ] Schemat w `docs/` i link do niego w README
- [ ] Pliki konfiguracyjne i skrypty w repo
- [ ] Skan `gitleaks` bez znalezisk, `.env` w `.gitignore`
- [ ] Zrzuty ekranu efektów, z zamazanymi danymi
- [ ] Główne README repo zaktualizowane
- [ ] Wpis w CV i ewentualnie post na LinkedIn
- [ ] 2–3 zdania na rozmowę: co zbudowałem, jaki problem rozwiązałem
