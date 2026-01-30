#!/bin/bash

VM_NAME=$1

if [ -z "$VM_NAME" ]; then
    echo "Usage: $0 <vm-name>"
    echo "Allowed names: web, app1, app2, db-master, db-replica, db-replace, monitoring"
    exit 1
fi

# --- Настройки по имени ---
case "$VM_NAME" in
    web)           MAC="52:54:00:aa:bb:10"; MEM=1024; VCPU=1 ;;
    app1)          MAC="52:54:00:aa:bb:11"; MEM=2048; VCPU=1 ;;
    app2)    	   MAC="52:54:00:aa:bb:12"; MEM=2048; VCPU=1 ;;
    db-master)     MAC="52:54:00:aa:bb:20"; MEM=3072; VCPU=1 ;;
    db-replica)    MAC="52:54:00:aa:bb:21"; MEM=3072; VCPU=1 ;;
    db-replace)    MAC="52:54:00:aa:bb:22"; MEM=3072; VCPU=1 ;;
    monitoring)    MAC="52:54:00:aa:bb:30"; MEM=3072; VCPU=1 ;;
    *)
        echo "Unknown VM name: $VM_NAME"
        exit 1
        ;;
esac

# --- Подготовка образа ---
IMG_DIR="/var/lib/libvirt/images"
BASE_IMG="$IMG_DIR/jammy-server-cloudimg-amd64.img"

mkdir -p "$IMG_DIR"

if [ ! -f "$BASE_IMG" ]; then
    echo "Downloading Ubuntu 22.04 cloud image..."
    wget -O "$BASE_IMG" https://cloud-images.ubuntu.com/jammy/current/jammy-server-cloudimg-amd64.img
fi

# --- Диск ВМ ---
DISK_PATH="/var/lib/libvirt/images/${VM_NAME}.qcow2"
if [ -f "$DISK_PATH" ]; then
    echo "Disk already exists: $DISK_PATH"
    exit 1
fi

qemu-img create -f qcow2 -F qcow2 -b "$BASE_IMG" "$DISK_PATH" 10G

# --- Cloud-init (без настройки сети!) ---
SSH_KEY_FILE="$HOME/.ssh/ans.pub"
if [ ! -f "$SSH_KEY_FILE" ]; then
    echo "Error: SSH public key not found at $SSH_KEY_FILE"
    exit 1
fi

cat > "/tmp/${VM_NAME}-cloud-init.yaml" << EOF
#cloud-config
hostname: ${VM_NAME}
users:
  - name: ansible
    sudo: ALL=(ALL) NOPASSWD:ALL
    groups: sudo
    shell: /bin/bash
    ssh_authorized_keys:
      - $(cat "$SSH_KEY_FILE")
package_upgrade: true
ssh_pwauth: false
chpasswd:
  list: |
    ansible:linux
  expire: false
EOF

# --- ISO ---
ISO_PATH="/var/lib/libvirt/images/${VM_NAME}-cloud-init.iso"
cloud-localds "$ISO_PATH" "/tmp/${VM_NAME}-cloud-init.yaml"

# --- Создание ВМ ---
virt-install \
    --name "$VM_NAME" \
    --memory "$MEM" \
    --vcpus "$VCPU" \
    --disk "$DISK_PATH" \
    --disk "$ISO_PATH,device=cdrom" \
    --os-variant ubuntu22.04 \
    --network network=default,model=virtio,mac="$MAC" \
    --graphics none \
    --import \
    --noautoconsole

echo "VM '$VM_NAME' created with MAC $MAC."
echo "Assigned IP (after boot): $(grep "$MAC" <<< "$(virsh net-dhcp-leases default)" | awk '{print $5}' | cut -d'/' -f1 || echo 'waiting...')"
