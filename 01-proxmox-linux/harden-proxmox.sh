#!/usr/bin/env bash
# Hardening Proxmoxa: SSH tylko na klucz i bez roota, rpcbind wylaczony, fail2ban.
# Uruchamiac na Proxmoxie z wlasnego konta: sudo bash harden-proxmox.sh
set -euo pipefail

SSHD_CONF=/etc/ssh/sshd_config.d/00-hardening.conf

die() { echo "BLAD: $*" >&2; exit 1; }

# --- Kontrole, zanim cokolwiek zmienimy ---
[ "$(id -u)" -eq 0 ] || die "uruchom przez sudo"
command -v pveversion >/dev/null || die "to nie jest Proxmox"

ADMIN="${SUDO_USER:-}"
[ -n "$ADMIN" ] && [ "$ADMIN" != "root" ] \
  || die "zaloguj sie na wlasne konto i uzyj sudo, root przez SSH zostanie wylaczony"
ADMIN_HOME="$(getent passwd "$ADMIN" | cut -d: -f6)"
ssh-keygen -l -f "$ADMIN_HOME/.ssh/authorized_keys" >/dev/null 2>&1 \
  || die "$ADMIN nie ma klucza SSH, po hardeningu nie daloby sie zalogowac"

# --- fail2ban ---
export DEBIAN_FRONTEND=noninteractive
apt-get -o DPkg::Lock::Timeout=300 update
apt-get -y -o DPkg::Lock::Timeout=300 install fail2ban python3-systemd nftables

cat > /etc/fail2ban/filter.d/proxmox.conf <<'CONF'
[Definition]
failregex = pvedaemon\[.*authentication failure; rhost=<HOST> user=.* msg=.*
ignoreregex =
journalmatch = _SYSTEMD_UNIT=pvedaemon.service
CONF

cat > /etc/fail2ban/jail.d/homelab.local <<'CONF'
[DEFAULT]
bantime = 1h
findtime = 10m
maxretry = 5

[sshd]
enabled = true
backend = systemd

[proxmox]
enabled = true
backend = systemd
filter = proxmox
port = 8006
CONF

fail2ban-client -t || die "niepoprawna konfiguracja fail2ban, SSH nie zostalo zmienione"
systemctl enable fail2ban
systemctl restart fail2ban

# --- rpcbind (port 111), potrzebny tylko do NFS ---
systemctl disable --now rpcbind.socket rpcbind.service

# --- SSH ---
cat > "$SSHD_CONF" <<'CONF'
PermitRootLogin no
PasswordAuthentication no
KbdInteractiveAuthentication no
X11Forwarding no
CONF
if ! sshd -t; then
  rm -f "$SSHD_CONF"
  die "niepoprawna konfiguracja SSH, zmiana cofnieta"
fi
systemctl reload ssh

echo
echo "Gotowe. Nie zamykaj tej sesji, dopoki nie sprawdzisz logowania w drugim oknie."
