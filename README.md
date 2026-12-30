# Homelab

Domowe laboratorium do nauki administracji, chmury i bezpieczeństwa, zbudowane na Dell Precision T7500 z Proxmox VE. Każdy etap ma opis, decyzje, napotkane problemy i pliki konfiguracyjne.

![Schemat homelabu](docs/diagram.png)

## Etapy

| Etap | Zakres | Stan |
|---|---|---|
| [1. Fundament](01-proxmox-linux/README.md) | Proxmox, izolowana sieć, hardening, szablon VM, Tailscale, backupy | na ukończeniu |
| 2. Windows i AD | Windows Server, domena, GPO, DNS, DHCP, Entra ID, PowerShell | planowany |
| 3. Docker i self-hosting | Docker Compose, reverse proxy, CI/CD, monitoring | planowany |
| 4. Security | Wazuh, symulacje ataków, własne reguły wykrywania | planowany |
| 5. Automatyzacja | Ansible, Terraform, k3s | planowany |

## Najważniejsze wyniki

- Lab odizolowany od sieci domowej, potwierdzone testami
- Usunięta maszyna odtworzona z backupu w 1 min 10 s
- Dostęp zdalny bez żadnego otwartego portu na routerze

## Zasady

- Konfiguracja jako pliki i skrypty, a nie opis klikania
- Żadnych sekretów w repo
- Każda ważna decyzja ma zapisany powód
