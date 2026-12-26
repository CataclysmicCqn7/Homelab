#!/usr/bin/env bash
# Hardening nowej maszyny Ubuntu w labie.
# Uruchamiac na maszynie: sudo bash bootstrap.sh
# Inne zrodlo SSH: sudo SSH_SOURCE=10.10.10.5 bash bootstrap.sh
set -euo pipefail

SSH_SOURCE="${SSH_SOURCE:-10.10.10.1}"
SSHD_CONF=/etc/ssh/sshd_config.d/00-hardening.conf

die() { echo "BLAD: $*" >&2; exit 1; }

# --- Kontrole, zanim cokolwiek zmienimy ---
[ "$(id -u)" -eq 0 ] || die "uruchom przez sudo"
. /etc/os-release
[ "$ID" = "ubuntu" ] || die "skrypt jest dla Ubuntu, a to $ID"

ADMIN="${SUDO_USER:-}"
[ -n "$ADMIN" ] && [ "$ADMIN" != "root" ] || die "uruchom jako zwykly uzytkownik przez sudo"
ADMIN_HOME="$(getent passwd "$ADMIN" | cut -d: -f6)"
ssh-keygen -l -f "$ADMIN_HOME/.ssh/authorized_keys" >/dev/null 2>&1 \
  || die "$ADMIN nie ma klucza SSH, po hardeningu nie daloby sie zalogowac"

PEERS="$(ss -Htn state established 'sport = :22' | awk '{print $4}')"
if [ -n "$PEERS" ] && ! grep -qF "${SSH_SOURCE}:" <<<"$PEERS"; then
  die "nie laczysz sie z $SSH_SOURCE, firewall odcialby Ci dostep"
fi

# --- Aktualizacje i pakiety ---
export DEBIAN_FRONTEND=noninteractive
APT=(apt-get -y -o DPkg::Lock::Timeout=300)
"${APT[@]}" update
"${APT[@]}" full-upgrade
"${APT[@]}" install qemu-guest-agent ufw unattended-upgrades

cat > /etc/apt/apt.conf.d/20auto-upgrades <<'CONF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
CONF

# --- SSH ---
cat > "$SSHD_CONF" <<'CONF'
PermitRootLogin no
PasswordAuthentication no
KbdInteractiveAuthentication no
X11Forwarding no
CONF
mkdir -p /run/sshd
if ! sshd -t; then
  rm -f "$SSHD_CONF"
  die "niepoprawna konfiguracja SSH, zmiana cofnieta"
fi
systemctl try-reload-or-restart ssh

# --- Firewall ---
ufw default deny incoming
ufw default allow outgoing
ufw allow from "$SSH_SOURCE" to any port 22 proto tcp comment 'SSH'
ufw --force enable

echo
echo "Gotowe. Nie zamykaj tej sesji, dopoki nie sprawdzisz logowania w drugim oknie."
