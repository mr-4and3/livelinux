#!/bin/bash

usage() {
    cat <<EOF
Usage: $0 [OPTIONS]

commands:
  list-sticks           List available USB sticks and their IDs and exit

Options:
  --iso <path>          Path to the Linux ISO
  --disk <path>         Path to the QEMU disk image
  --size <size>         Size of the new disk image
  --ram <size>          VM RAM size
  --cores <number>      Number of VM CPU cores
  --shared-dir <path>   Host directory shared with the guest (default: ./shared)
  --usb-vendor <id>     USB vendor ID (for example 0781 or 0x0781)
  --usb-product <id>    USB product ID (for example 5567 or 0x5567)
  -h, --help            Show this help

Example:
  $0 --iso /path/to/mx-linux.iso --shared-dir ./shared --usb-vendor 0781 --usb-product 5567

In the guest, mount the shared directory with:
  sudo mkdir -p /mnt/host-share
  sudo mount -t 9p -o trans=virtio,version=9p2000.L hostshare /mnt/host-share
EOF
}

main() {

    # --- KONFIGURATION ---
    ISO_PATH=""   # Pfad zum MX Linux ISO anpassen!
    use_iso=false
    DISK_IMG="mx-linux.qcow2"
    DISK_SIZE="60G"
    RAM="4G"
    CORES="4"
    SHARED_DIR="./shared"

    # USB-IDs aus 'lsusb' (Format: 0x1234)
    USB_VENDOR=""
    USB_PRODUCT=""
    use_usb=false

    # Read arguments for ISO path, disk size, RAM, and cores if provided
    while [[ $# -gt 0 ]]; do
        case $1 in
            --iso)
                ISO_PATH="$2"
                shift 2
                ;;
            --usb-vendor)
                USB_VENDOR="$2"
                shift 2
                ;;
            --usb-product)
                USB_PRODUCT="$2"
                shift 2
                ;;
            --disk)
                DISK_IMG="$2"
                shift 2
                ;;
            --size)
                DISK_SIZE="$2"
                shift 2
                ;;
            --ram)
                RAM="$2"
                shift 2
                ;;
            --cores)
                CORES="$2"
                shift 2
                ;;
            --shared-dir)
                SHARED_DIR="$2"
                shift 2
                ;;
            -h|--help)
                usage
                exit 0
                ;;
            list-sticks)
                list_sticks
                exit 0
                ;;
            *)
                echo "Unbekannte Option: $1"
                exit 1
                ;;
        esac
    done

    # check if ISO file given, if yes check if it exists
    if [ -n "$ISO_PATH" ]; then
        if [ ! -f "$ISO_PATH" ]; then
            echo "Error: ISO-file don't exist: $ISO_PATH"
            exit 1
        else
            echo "Using ISO: $ISO_PATH"
            use_iso=true
        fi
    fi

    # check if usbstick is requested and if yes check if it is connected
    USB_VENDOR_HEX=${USB_VENDOR#0x}
    USB_PRODUCT_HEX=${USB_PRODUCT#0x}
    if [ -n "$USB_VENDOR" ] && [ -n "$USB_PRODUCT" ]; then
        if ! lsusb | grep -qi "$USB_VENDOR_HEX:$USB_PRODUCT_HEX"; then
            echo "Error: USB device with Vendor ID $USB_VENDOR and Product ID $USB_PRODUCT not found. Please connect the device and try again."
            list_sticks
            exit 1
        else
            echo "Using USB device with Vendor ID $USB_VENDOR and Product ID $USB_PRODUCT"
            use_usb=true
        fi
    fi

    # ---------------------

    # 1. Virtuelle Festplatte erstellen, falls nicht vorhanden
    if [ ! -f "$DISK_IMG" ]; then
        echo "Erstelle virtuelle Festplatte ($DISK_SIZE)..."
        qemu-img create -f qcow2 "$DISK_IMG" "$DISK_SIZE"
    fi

    # 2. Create Shared Directory
    if ! mkdir -p "$SHARED_DIR"; then
        echo "Error: Could not create shared directory: $SHARED_DIR" >&2
        exit 1
    fi
    SHARED_DIR=$(cd "$SHARED_DIR" && pwd -P) || {
        echo "Error: Could not resolve shared directory: $SHARED_DIR" >&2
        exit 1
    }

    # Notes: For shared directory, the guest needs to mount it with:
    echo "In the guest, mount the shared directory with:"
    echo "sudo mkdir -p /mnt/host-share"
    echo "sudo mount -t 9p -o trans=virtio,version=9p2000.L hostshare /mnt/host-share"

    # Note: For clipboard sharing, the guest needs to install spice-vdagent:
    echo "In the guest, install spice-vdagent for clipboard sharing:"
    echo "sudo apt update"
    echo "sudo apt install spice-vdagent"

    QEMU_ARGS=(
        -enable-kvm \
        -m "$RAM" \
        -smp "$CORES" \
        -cpu host \
        -vga virtio \
        -display spice-app \
        -drive file="$DISK_IMG",format=qcow2 \
        -boot d \
        -usb \
        -device qemu-xhci \
        -device usb-tablet \
        -virtfs "local,path=$SHARED_DIR,mount_tag=hostshare,security_model=mapped-xattr,id=hostshare" \
        -device virtio-serial-pci \
        -chardev qemu-vdagent,id=vdagent,clipboard=on,mouse=off \
        -device virtserialport,chardev=vdagent,name=com.redhat.spice.0 \
        -netdev user,id=net0 \
        -device virtio-net-pci,netdev=net0
    )

    if [ "$use_iso" = true ]; then
        QEMU_ARGS+=(-cdrom "$ISO_PATH")
    fi

    if [ "$use_usb" = true ]; then
        QEMU_ARGS+=(-device "usb-host,vendorid=0x${USB_VENDOR_HEX},productid=0x${USB_PRODUCT_HEX}")
    fi

    # 2. VM starten (benötigt sudo für direkten USB-Zugriff)
    echo "Starte MX Linux VM..."
    exec qemu-system-x86_64 "${QEMU_ARGS[@]}"
}

# list available drives and prompt user for target USB stick
# $1: NO_WARNING (optional, true/false) - if true, exit without stop the script, if no target drive is specified
list_sticks() {
    # List available drives and prompt user for target USB stick
    debug "* list available usb sticks "

    local STICKS
    STICKS=$(lsblk -S -dnpo NAME,TRAN | awk '$2 == "usb" || $2 == "disk" {print $1}' || true)
    local FOUND_STICKS=()

    while IFS= read -r NAME; do
        [ -n "$NAME" ] || continue
        SIZE=$(lsblk -dno SIZE "$NAME")
        MODEL=$(lsblk -dno MODEL "$NAME")
        TRAN=$(lsblk -dno TRAN "$NAME")
        VENDOR_ID=$(udevadm info --query=property --name="$NAME" 2>/dev/null |
            awk -F= '$1 == "ID_VENDOR_ID" { print $2; exit }')
        PRODUCT_ID=$(udevadm info --query=property --name="$NAME" 2>/dev/null |
            awk -F= '$1 == "ID_MODEL_ID" { print $2; exit }')
        VENDOR_ID=${VENDOR_ID:-unknown}
        PRODUCT_ID=${PRODUCT_ID:-unknown}
        FOUND_STICKS+=("Name: $NAME, Size: $SIZE, Model: $MODEL, Transport: $TRAN, Vendor ID: $VENDOR_ID, Product ID: $PRODUCT_ID")
    done <<< "$STICKS"

    if [ ${#FOUND_STICKS[@]} -eq 0 ]; then
        echo "[!] No USB sticks found."
        echo "Please insert a USB stick and rerun the script."
        exit 1
    fi

    echo "--------------------------------------------------------"

    echo "Available USB sticks:"
    for i in "${!FOUND_STICKS[@]}"; do
        echo "$((i + 1)). ${FOUND_STICKS[$i]}"
    done

    echo "--------------------------------------------------------"
}

# script entry point
main "$@"
