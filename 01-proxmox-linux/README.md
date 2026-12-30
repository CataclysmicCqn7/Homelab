# Etap 1: Fundament (Proxmox, sieć, hardening, backupy)

## Cel

Zbudować bazę pod dalsze etapy tak, jak w małej firmie: serwer wirtualizacji, odizolowana sieć, powtarzalne tworzenie maszyn, bezpieczny dostęp zdalny i backupy ze sprawdzonym odtworzeniem.

## Architektura

```mermaid
flowchart TB
    net((Internet))
    phone[Telefon / laptop poza domem]
    router[FunBox 6<br/>192.168.1.1<br/>brak otwartych portów]
    pc[Główny PC<br/>druga kopia backupów]

    subgraph t7500[Dell Precision T7500]
        pve[Proxmox VE 9<br/>192.168.1.200]
        kube[KubeLab1<br/>192.168.1.201<br/>k3s, Prometheus, Grafana]
        subgraph lab[vmbr1: sieć labu 10.10.10.0/24]
            test1[test1<br/>10.10.10.50<br/>Ubuntu 26.04]
        end
    end

    net --- router
    router --- pc
    router ---|vmbr0| pve
    router ---|vmbr0| kube
    pve ---|NAT i firewall| lab
    phone -. Tailscale .-> pve
    pc -. Tailscale .-> pve
```

| Element | Opis |
|---|---|
| Sprzęt | Xeon X5670 (6 rdzeni / 12 wątków), 48 GB DDR3 ECC |
| SSD 500 GB | maszyny wirtualne (LVM-thin) |
| HDD 1 TB | system Proxmoxa i backupy |
| `vmbr0` | sieć domowa: Proxmox i `KubeLab1` |
| `vmbr1` | sieć labu, istnieje tylko wewnątrz serwera |

## Co zrobiłem

- **Odizolowana sieć labu** z NAT-em i regułami firewalla: [vmbr1.conf](vmbr1.conf)
- **Szablon Ubuntu z cloud-init**, tworzony jednym skryptem ze sprawdzeniem sumy kontrolnej obrazu: [create-template.sh](create-template.sh)
- **Hardening nowych maszyn**: SSH tylko na klucz i bez roota, `ufw`, automatyczne poprawki: [bootstrap.sh](bootstrap.sh)
- **Hardening Proxmoxa**: SSH tylko na klucz i bez roota, `fail2ban`, 2FA do panelu: [harden-proxmox.sh](harden-proxmox.sh)
- **Dostęp zdalny przez Tailscale** bez otwierania portów na routerze: [setup-tailscale.sh](setup-tailscale.sh), [tailscale-policy.hujson](tailscale-policy.hujson)
- **Backupy** co tydzień na osobny dysk, z drugą kopią poza serwerem

Pełny przebieg z komendami: [NOTES.md](NOTES.md)

### Test izolacji labu

| Połączenie z maszyny w labie | Wynik |
|---|---|
| internet i DNS | działa |
| router domowy | zablokowane |
| panel Proxmoxa (oba adresy) | zablokowane |

### Hardening Proxmoxa: przed i po

| Ustawienie | Przed | Po |
|---|---|---|
| root przez SSH | hasłem | wyłączone |
| hasła w SSH | włączone | wyłączone, tylko klucz |
| `rpcbind` (port 111) | otwarty | wyłączony |
| zgadywanie haseł | bez ograniczeń | blokada po 5 błędach |
| panel WWW | samo hasło | hasło i kod TOTP |

### Test odtworzenia

Usunąłem maszynę i odtworzyłem ją z backupu w **1 min 10 s**. Wróciła z działającym SSH i tymi samymi regułami firewalla.

## Decyzje

- **Osobna sieć na lab**, bo własny DHCP (etap 2) i symulacje ataków (etap 4) nie mogą wpływać na sieć domową
- **Bridge zamiast VLAN-u**, bo nie wymaga zarządzalnego switcha
- **LVM-thin zamiast zwykłego LVM**, bo daje snapshoty i szybkie klonowanie z szablonu
- **Cloud-init zamiast instalacji z ISO**, bo każda maszyna powstaje szybko i z tymi samymi ustawieniami
- **SSH w labie tylko z Proxmoxa**, bo przejęta maszyna nie zaloguje się wtedy na sąsiednie
- **Tailscale zamiast przekierowania portów**, bo panel i SSH nie są widoczne z internetu
- **Hyper-threading zostaje włączony mimo L1TF (CVE-2018-3646)**, bo uruchamiam tylko własne maszyny; ryzyko przyjmuję świadomie
- **Serwer włączam tylko na czas nauki**, bo pobiera ok. 115 W; do zdalnego włączania służy Wake-on-LAN

## Problemy i rozwiązania

- **Maszyny bez sprzętowej wirtualizacji** → `dmesg` pokazał `VMX disabled by BIOS` → włączyłem VT-x w BIOS-ie, `/dev/kvm` się pojawił
- **Instalator Proxmoxa zawieszał się na starej karcie graficznej** → problem z trybem graficznym jądra → opcja `nomodeset`
- **Zegar cofnięty o kilka miesięcy** → prawdopodobnie reset po wymianie baterii CMOS → poprawiony czas i sprawdzona synchronizacja NTP

### Otwarte: serwer czasem nie startuje

Serwer czasami staje na diodach diagnostycznych 3 i 4 (konfiguracja pamięci), ale po starcie działa stabilnie.

- **Praktycznie wykluczone:** bateria CMOS i kości RAM (Memtest86+ bez błędów, każda kość sprawdzona osobno)
- **Zostają:** osadzenie procesora, płyta główna albo znany z forów Della problem z BIOS-em A16
- **Dlaczego jeszcze nie zmieniam BIOS-u:** nieudany zapis może trwale uszkodzić płytę

## Czego się nauczyłem / co dalej

- Najpierw logi, potem zmiany: przyczynę braku wirtualizacji wskazała jedna linia w `dmesg`
- Backup liczy się dopiero po udanym odtworzeniu
- Skrypt zmieniający sieć musi sam zrobić kopię i umieć ją przywrócić

**Znane ograniczenia:** `KubeLab1` nie przeszedł jeszcze hardeningu, a kopię backupów na PC robię ręcznie.

**Dalej:** etap 2, czyli Windows Server i Active Directory w sieci labu.
