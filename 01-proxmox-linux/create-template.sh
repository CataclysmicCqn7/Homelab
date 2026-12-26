#!/usr/bin/env bash
# Tworzy szablon Ubuntu Server 26.04 LTS z cloud-init.
# Uruchamiac na Proxmoxie jako root: bash create-template.sh
set -euo pipefail

VMID=9000
NAME=ubuntu-2604-template
STORAGE=ssd
BRIDGE=vmbr1
CIUSER=mikolaj
SSHKEY=/root/mikolaj.pub

URL=https://cloud-images.ubuntu.com/releases/26.04/release
IMG=ubuntu-26.04-server-cloudimg-amd64.img
DIR=/var/lib/vz/template/cloud

if qm status "$VMID" >/dev/null 2>&1; then
  echo "BLAD: maszyna $VMID juz istnieje, nic nie zmieniam." >&2
  exit 1
fi

if ! ssh-keygen -l -f "$SSHKEY"; then
  echo "BLAD: brak poprawnego klucza publicznego w $SSHKEY." >&2
  exit 1
fi
if grep -q "PRIVATE KEY" "$SSHKEY"; then
  echo "BLAD: $SSHKEY to klucz prywatny, potrzebny jest plik .pub." >&2
  exit 1
fi

mkdir -p "$DIR"
cd "$DIR"
wget -nv -O SHA256SUMS "$URL/SHA256SUMS"
wget -nv --show-progress -O "$IMG" "$URL/$IMG"
grep -E " \*?${IMG}\$" SHA256SUMS | sha256sum -c -

qm create "$VMID" --name "$NAME" --ostype l26 \
  --cores 2 --cpu x86-64-v2-AES --memory 2048 \
  --scsihw virtio-scsi-single \
  --net0 "virtio,bridge=$BRIDGE" \
  --serial0 socket --vga serial0

qm set "$VMID" --scsi0 "$STORAGE:0,import-from=$DIR/$IMG,discard=on,ssd=1,iothread=1"
qm disk resize "$VMID" scsi0 20G
qm set "$VMID" --ide2 "$STORAGE:cloudinit" --boot order=scsi0
qm set "$VMID" --ciuser "$CIUSER" --sshkeys "$SSHKEY" --nameserver 1.1.1.1 --ciupgrade 1

qm template "$VMID"
echo "Gotowe: szablon $VMID ($NAME)"
