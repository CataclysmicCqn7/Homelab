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

- Pobór: ok. 111 - 120 W przy lekkiej pracy, 210 W podczas Memtesta
- Koszt: ok. 7 zł/mies. przy 4 h dziennie i 115 W (stawka nocna 0,4873 zł/kWh)
- Wake-on-LAN włączony w BIOS-ie: Remote Wake Up → Enable
- Karta sieciowa gotowa na Wake-on-LAN: `ethtool nic0 | grep -i wake` → `Wake-on: g`

## Krok 4: SSD na maszyny wirtualne (2026-12-26)

- Storage `ssd` zmieniony ze zwykłego LVM na LVM-thin, pula `data` ok. 440 GB, 5% grupy zostawione wolne
- `KubeLab1` przeniesiony na SSD; węzeł `Ready`, wszystkie pody działaja
- Stara kopia dysku zostaje na HDD jako `unused0`. TODO: usunąć po kilku dniach poprawnej pracy

```bash
pvesm remove ssd
lvcreate --type thin-pool -l 95%FREE --poolmetadatasize 4G -n data ssd
pvesm add lvmthin ssd --vgname ssd --thinpool data --content images,rootdir

qm disk move 100 scsi0 ssd
qm set 100 --scsi0 ssd:vm-100-disk-0,iothread=1,discard=on,ssd=1
```

## Krok 5: sieć labu (2026-12-26)

- `vmbr0` (`192.168.1.0/24`) bez zmian: Proxmox i `KubeLab1`
- Nowy `vmbr1` (`10.10.10.0/24`), tylko wewnątrz serwera, Proxmox ma w nim `10.10.10.1`. Konfiguracja: [vmbr1.conf]
- Maszyny w labie mają nadany internet przez NAT, a nowe połączenia z labu do sieci domowej i do samego Proxmoxa są blokowane
- Plan adresów: `.1` Proxmox, `.10` kontroler domeny, `.20` Docker, `.30` Wazuh, `.100–.199` DHCP
- Maszyny w labie potrzebują zewnętrznego DNS (np. `1.1.1.1`), ping do `10.10.10.1` celowo nie działa
- Router: Orange FunBox 6, DHCP rozdaje `192.168.1.10–150`, więc stały adres serwera `192.168.1.200` nie koliduje
- Ostrzeżenie `bridge-fd: value of out range "0"` można zignorować, `vmbr0` ma tę samą wartość od instalacji
- TODO: `KubeLab1` ma `192.168.1.32` z DHCP, ustawić stały adres

```bash
cp -a /etc/network/interfaces /root/interfaces.bak
cat /root/vmbr1.conf >> /etc/network/interfaces   # tylko raz
ifreload -a -s   # sprawdzenie składni
ifreload -a

# weryfikacja
ip -br a
sysctl net.ipv4.ip_forward
iptables -S | grep vmbr1
iptables -t nat -S | grep 10.10.10
```

## Krok 6: szablon Ubuntu z cloud-init (2026-12-26)

- Szablon 9000 `ubuntu-2604-template` na SSD, tworzony skryptem: [create-template.sh](create-template.sh)
- Oficjalny obraz Ubuntu Server 26.04 LTS, suma SHA256 sprawdzana w skrypcie
- 2 rdzenie, 2 GB RAM, 20 GB dysku, sieć `vmbr1`, DNS `1.1.1.1`
- Użytkownik `mikolaj`, logowanie tylko kluczem SSH (ed25519 z hasłem), na serwerze leży wyłącznie klucz publiczny

```bash
scp create-template.sh root@192.168.1.200:/root/   # na głównym PC
bash /root/create-template.sh                      # na Proxmoxie
```

## Krok 7: pierwsza maszyna i test izolacji (2026-12-26)

- Klon szablonu: VM 110 `test1`, adres `10.10.10.50`
- Połączenie z PC przez Proxmoxa: `ssh -J root@192.168.1.200 mikolaj@10.10.10.50`

| Test z `test1` | Wynik |
|---|---|
| ping `1.1.1.1` | działa |
| DNS (`getent hosts archive.ubuntu.com`) | działa |
| ping i HTTP do FunBoxa `192.168.1.1` | zablokowane |
| panel Proxmoxa `192.168.1.200:8006` | zablokowany |
| panel Proxmoxa `10.10.10.1:8006` | zablokowany |

```bash
qm clone 9000 110 --name test1
qm set 110 --ipconfig0 ip=10.10.10.50/24,gw=10.10.10.1
qm start 110
```

## Krok 8: hardening maszyn w labie (2026-12-26)

Skrypt: [bootstrap.sh](bootstrap.sh)

| Ustawienie na `test1` | Przed | Po |
|---|---|---|
| logowanie roota przez SSH | tylko kluczem | wyłączone |
| logowanie hasłem | wyłączone (obraz Ubuntu) | wyłączone |
| X11 forwarding | włączony | wyłączony |
| port 22 | otwarty dla wszystkich | tylko z `10.10.10.1` (Proxmox) |
| `ufw` | wyłączony | aktywny, ruch przychodzący domyslnie blokowany |

- Sprawdzenie: `sudo sshd -T`, `sudo ufw status verbose`
- Automatyczne poprawki bezpieczeństwa: `unattended-upgrades`
- `qemu-guest-agent` działa: `qm agent 110 ping`

## Krok 9: hardening Proxmoxa (w trakcie)

- Zrobione: konto `mikolaj` z kluczem SSH i `sudo`, przejście do labu działa: `ssh -J mikolaj@192.168.1.200 mikolaj@10.10.10.50`
- Porty widoczne z sieci domowej „przed”: 22, 111, 3128, 8006
- TODO: po starcie serwera sprawdzić, czy `vmbr1` i reguły wróciły: `ip -br a`, `iptables -S | grep vmbr1`
- TODO: wyłączyć roota i hasła w SSH
- TODO: wyłączyć `rpcbind` (port 111)
- TODO: `fail2ban` dla SSH i panelu
- TODO: 2FA do panelu

## Zostało w etapie 1

 * dokończyć krok 9
 * stały adres dla `KubeLab1`
 * zdalny dostęp przez Tailscale
 * backupy z testem odtworzenia, najważniejsze także poza serwerem
 * README, schemat w `docs/`, skan `gitleaks`

## Decyzje

- **Bez lokalnego LLM**, bo X5670 nie ma AVX
- **VT-d bez zmian**, bo nie planuję przekazywania urządzeń do VM
- **Aktualizacja przez SSH, nie przez panel**, ponieważ restart panelu może przerwać sesję
- **SMT zostaje włączone mimo L1TF (CVE-2018-3646)**, uruchamiam tylko własne VM'y, a wyłączenie zabrałoby połowę wątków
- **LVM-thin zamiast zwykłego LVM na SSD** daje snapshoty i szybkie klonowanie z szablonu
- **5% grupy `ssd` wolne** - przepełniona pula może uszkodzić maszyny
- **Osobna sieć na lab**, bo własny DHCP i symulacje ataków nie mogą wpływać na sieć główną
- **Bridge zamiast VLAN-u**
- **NAT na Proxmoxie**
- **IPv6 wyłączone na `vmbr1`**, bo reguły iptables dotyczą tylko IPv4
- **Szablon z cloud-init zamiast instalacji z ISO**
- **Klucz SSH zamiast hasła**
- **SSH w labie tylko z Proxmoxa**, bo przejęta maszyna nie zaloguje się wtedy na sąsiednie
- **Brak ambicji co do wymiany sprzętu** przy kilku godzinach dziennie użytku oszczędność byłaby minimalna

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
  x czy problem wraca po wymianie baterii CMOS: tak, nadal czasami
  x błędy pamięci w logach z bieżącego startu: brak, sterownik `i7core_edac` załadowany, nie nie wyklucza to problemu, bo diody świecą przed startem systemu.
  x błędy sprzętowe w logach z poprzednich startów (`journalctl | grep -iE 'hardware error|machine check'`): brak
  x system widzi wszystkie kości: 6 × 8 GB, sloty DIMM 1–6, ECC (`dmidecode -t memory`)
  x wyjęcie i ponowne włożenie kości RAM: nie pomogło, diody nadal czasami się świecą
  x pełny test Memtest86+ (noc 25/26.12): zaliczony, 0 błędów
  x czy serwer się zawiesza, czy diody tylko świecą przez chwilę; start zimny czy restart - restart i zminy start
  x wersja BIOS-u: A16 (`dmidecode -s bios-version`)
  x start z połową kości, potem z drugą połową - problem nadal istnieje

### Zły zegar po starcie - solved

- **Objaw:** logi jądra z bieżącego startu mają datę 13 kwietnia zamiast 25 grudnia
- **Przyczyna:** prawdopodobnie zegar sprzętowy wyzerowany przy wymianie baterii CMOS
- **Dlaczego ważne:** błędny czas psuje certyfikaty
- **Sprawdzenie:** `timedatectl`, `hwclock --show`
- **Poprawka:** ustawiony poprawny czas
- **Weryfikacja:** zegar sprzętowy zgodny z systemowym, NTP aktywne, `System clock synchronized: yes`

### SSH do KubeLab1 odrzuca poprawne hasło - solved

- **Objaw:** `Permission denied (publickey,password)`, mimo że to samo hasło działa w konsoli Proxmoxa
- **Przyczyna:** konsola Proxmoxa w przeglądarce pomija Shift, więc hasło zapisało się inaczej
- **Poprawka:** hasło zostaje bez zmian, przez SSH wpisuję je w zapisanej postaci, docelowo logowanie kluczem SSH

### Brak sudo w KubeLab1 - solved

- **Objaw:** `user is not in the sudoers file`
- **Przyczyna:** Debian nie dodaje użytkownika do grupy `sudo`, jeśli przy instalacji ustawiono hasło roota
- **Poprawka:** `usermod -aG sudo user` jako root, potem ponowne logowanie
- **Weryfikacja:** `sudo k3s kubectl get nodes` działa
