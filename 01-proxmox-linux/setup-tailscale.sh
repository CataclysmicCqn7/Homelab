#!/usr/bin/env bash
# Instaluje Tailscale na Proxmoxie i odcina lab od sieci Tailscale.
# Wymaga pliku vmbr1.conf w tym samym folderze.
# Uruchamiac na Proxmoxie: sudo bash setup-tailscale.sh
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
NEW="$HERE/vmbr1.conf"
IFACES=/etc/network/interfaces
BACKUP="/root/interfaces.przed-tailscale.$(date +%Y%m%d-%H%M%S)"
MARK='^# Siec labu: tylko wewnatrz serwera'

die() { echo "BLAD: $*" >&2; exit 1; }

# --- Kontrole ---
[ "$(id -u)" -eq 0 ] || die "uruchom przez sudo"
command -v pveversion >/dev/null || die "to nie jest Proxmox"
. /etc/os-release
[ "$VERSION_CODENAME" = "trixie" ] || die "skrypt jest dla Debiana trixie, a to $VERSION_CODENAME"
grep -q 'tailscale0' "$NEW" || die "brak nowego vmbr1.conf obok skryptu"
[ "$(grep -c "$MARK" "$IFACES")" -eq 1 ] || die "nie znajduje bloku vmbr1 w $IFACES"
OTHER="$(sed -n "/$MARK/,\$p" "$IFACES" | grep -E '^(iface|source)' | grep -v '^iface vmbr1 ' || true)"
[ -z "$OTHER" ] || die "za blokiem vmbr1 jest inna konfiguracja, zmien plik recznie"

# --- Firewall: podmiana bloku vmbr1 ---
cp -a "$IFACES" "$BACKUP"
{ sed "/$MARK/,\$d" "$BACKUP"; sed '1{/^$/d}' "$NEW"; } > "$IFACES"
# ifreload zwraca blad takze przy ostrzezeniach. Znane ostrzezenie o bridge-fd
# jest nieszkodliwe, kazdy inny komunikat przerywa skrypt.
PROBLEMS="$(ifreload -a -s 2>&1 | grep -vE '^warning: vmbr[01]: bridge-fd: value of out range "0"' | grep -v '^[[:space:]]*$' || true)"
if [ -n "$PROBLEMS" ]; then
  cp -a "$BACKUP" "$IFACES"
  echo "$PROBLEMS" >&2
  die "niepoprawna konfiguracja sieci, przywrocilem poprzednia"
fi
ifreload -a || true
ip -4 addr show vmbr0 | grep -q 'inet ' && ip -4 addr show vmbr1 | grep -q 'inet 10.10.10.1/' \
  || die "vmbr0 lub vmbr1 nie ma adresu (kopia sieci: $BACKUP)"
iptables -C FORWARD -i vmbr1 -o tailscale0 -m conntrack --ctstate NEW -j DROP \
  || die "brak reguly blokujacej lab, nie instaluje Tailscale (kopia sieci: $BACKUP)"

# --- Tailscale z oficjalnego repozytorium ---
BASE=https://pkgs.tailscale.com/stable/debian/trixie
curl -fsSL "$BASE.noarmor.gpg" -o /usr/share/keyrings/tailscale-archive-keyring.gpg
curl -fsSL "$BASE.tailscale-keyring.list" -o /etc/apt/sources.list.d/tailscale.list
apt-get -o DPkg::Lock::Timeout=300 update
apt-get -y -o DPkg::Lock::Timeout=300 install tailscale

echo
echo "Gotowe. Kopia konfiguracji sieci: $BACKUP"
echo "Teraz: sudo tailscale up --advertise-routes=10.10.10.0/24 --accept-dns=false"
