#!/usr/bin/env bash
# Proxmox Ubuntu 26.04 cloud-init template.
# Based on the official Proxmox Cloud-Init guide: https://pve.proxmox.com/wiki/Cloud-Init_Support
set -euo pipefail

DISK_IMAGE="ubuntu-26.04-server-cloudimg-amd64.img"
IMAGE_URL="https://cloud-images.ubuntu.com/releases/26.04/release/${DISK_IMAGE}"
TEMP_ID="1000"
STORAGE="local-lvm"
SSH_KEY="/user/dir/.ssh/workload-public-key.pub"
DISK_SIZE="60G"
HASH="28e6cfe70a195c262710462f8047639f7948b48adcb4a3f1417fe1a53850ab6d"

# Ensure the libguestfs-tools utilities are available for future command execution
apt-get update -y && apt-get install -y libguestfs-tools

# Pull the Ubuntu 26.04 image
rm -f "$DISK_IMAGE"
wget -q --show-progress "$IMAGE_URL"

# Validate Hash
img_hash=$(sha256sum "$DISK_IMAGE" | awk '{print $1}')
if [[ "$img_hash" != "$HASH" ]]; then
    echo "Hash mismatch. Aborting."
    exit 1
fi

# Resize disk to 60GB
qemu-img resize "$DISK_IMAGE" "$DISK_SIZE"

# Customise VM disk image without booting
virt-customize -a "$DISK_IMAGE" \
    --memsize 2048 \
    --install qemu-guest-agent \
    --ssh-inject "root:file:${SSH_KEY}" \
    --run-command "systemctl disable systemd-networkd-wait-online.service" \
    --run-command "cloud-init clean" \
    --run-command "rm -f /etc/ssh/ssh_host_*" \
    --run-command "truncate -s 0 /etc/machine-id"

# Hardware specifications
qm create "$TEMP_ID" \
    --name    "ubuntu-2604-shirudo-template" \
    --ostype  l26 \
    --memory  6144 \
    --balloon 0 \
    --cores   2 \
    --cpu     host \
    --scsihw  virtio-scsi-pci \
    --net0    virtio,bridge=vmbr2

# Set the template specifications
qm set "$TEMP_ID" --scsi0 "${STORAGE}:0,import-from=$(pwd)/${DISK_IMAGE}"
qm set "$TEMP_ID" --boot order=scsi0
qm set "$TEMP_ID" --ide2 "${STORAGE}:cloudinit"
qm set "$TEMP_ID" --vga std
qm set "$TEMP_ID" --agent enabled=1
qm set "$TEMP_ID" --ciuser test
qm set "$TEMP_ID" --sshkeys "$SSH_KEY"
qm set "$TEMP_ID" --ipconfig0 ip=dhcp

# Convert to template
qm template "$TEMP_ID"

echo "Done. Clone: qm clone ${TEMP_ID} <new-id> --name <name> --full"
