
#!/usr/bin/env bash

set -Eeuo pipefail

MOUNT_POINT="/mnt/sysroot"
IMAGE=""
PARTITION=""
MODE="ro"

usage() {
    cat <<'EOF'
Usage:
  mount-sysroot-img.sh <image.img> [options]
  mount-sysroot-img.sh --umount [mountpoint]

Options:
  -m, --mountpoint PATH   Mount directory (default: /mnt/sysroot)
  -p, --partition NUM     Select partition number manually
  -w, --rw                Mount read-write
  -h, --help              Show help

Examples:
  mount-sysroot-img.sh rootfs.img
  mount-sysroot-img.sh rootfs.img -p 2
  mount-sysroot-img.sh rootfs.img -m /mnt/rk3566
  mount-sysroot-img.sh rootfs.img --rw
  mount-sysroot-img.sh --umount
EOF
}

die() {
    echo "[ERROR] $*" >&2
    exit 1
}

log() {
    echo "[INFO] $*"
}

unmount_sysroot() {
    local target="${1:-$MOUNT_POINT}"

    if ! mountpoint -q "$target"; then
        log "$target is not mounted"
        return 0
    fi

    local source
    source=$(findmnt -n -o SOURCE --target "$target")

    log "Unmounting $target ..."
    sudo umount "$target"

    # Resolve parent loop device for partition mounts.
    local parent
    parent=$(lsblk -n -o PKNAME "$source" 2>/dev/null | head -n1)

    if [[ -n "$parent" ]]; then
        source="/dev/$parent"
    fi

    if [[ "$source" == /dev/loop* ]]; then
        log "Detaching loop device $source"
        sudo losetup -d "$source"
    fi

    log "Unmount completed"
}

# Parse arguments
if [[ "${1:-}" == "--umount" ]]; then
    unmount_sysroot "${2:-$MOUNT_POINT}"
    exit 0
fi

while [[ $# -gt 0 ]]; do
    case "$1" in
        -m|--mountpoint)
            MOUNT_POINT="$2"
            shift 2
            ;;
        -p|--partition)
            PARTITION="$2"
            shift 2
            ;;
        -w|--rw)
            MODE="rw"
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        -*)
            die "Unknown option: $1"
            ;;
        *)
            if [[ -z "$IMAGE" ]]; then
                IMAGE="$1"
            else
                die "Unexpected argument: $1"
            fi
            shift
            ;;
    esac
done

[[ -n "$IMAGE" ]] || {
    usage
    exit 1
}

[[ -f "$IMAGE" ]] || die "Image not found: $IMAGE"

command -v losetup >/dev/null || die "losetup not found"
command -v lsblk >/dev/null || die "lsblk not found"
command -v mount >/dev/null || die "mount not found"

IMAGE=$(realpath "$IMAGE")

if mountpoint -q "$MOUNT_POINT"; then
    die "$MOUNT_POINT is already mounted"
fi

sudo mkdir -p "$MOUNT_POINT"

# Create loop device and scan partition table.
log "Attaching image: $IMAGE"

LOOP=$(sudo losetup --find --show --partscan \
    --read-only "$IMAGE") || die "Failed to create loop device"

cleanup() {
    if [[ -n "${LOOP:-}" ]]; then
        sudo losetup -d "$LOOP" 2>/dev/null || true
    fi
}

trap cleanup ERR

sudo udevadm settle

log "Loop device: $LOOP"

# Select root filesystem partition.
DEVICE=""

if [[ -n "$PARTITION" ]]; then
    DEVICE="${LOOP}p${PARTITION}"
    [[ -b "$DEVICE" ]] || die "Partition not found: $DEVICE"
else
    declare -a CANDIDATES=()

    while read -r name type fs; do
        [[ "$type" == "part" ]] || continue

        case "$fs" in
            ext4|ext3|ext2|btrfs|xfs|f2fs)
                CANDIDATES+=("$name")
                ;;
        esac
    done < <(lsblk -nrpo NAME,TYPE,FSTYPE "$LOOP")

    if [[ ${#CANDIDATES[@]} -eq 1 ]]; then
        DEVICE="${CANDIDATES[0]}"
    elif [[ ${#CANDIDATES[@]} -gt 1 ]]; then
        echo
        echo "Multiple Linux filesystem partitions found:"
        for i in "${!CANDIDATES[@]}"; do
            echo "  $((i + 1)). ${CANDIDATES[$i]}"
        done

        echo
        read -rp "Select partition [1-${#CANDIDATES[@]}]: " choice

        [[ "$choice" =~ ^[0-9]+$ ]] ||
            die "Invalid selection"

        (( choice >= 1 && choice <= ${#CANDIDATES[@]} )) ||
            die "Selection out of range"

        DEVICE="${CANDIDATES[$((choice - 1))]}"
    else
        # Handle images containing a filesystem directly.
        FS=$(sudo blkid -o value -s TYPE "$LOOP" || true)

        case "$FS" in
            ext4|ext3|ext2|btrfs|xfs|f2fs)
                DEVICE="$LOOP"
                ;;
            *)
                die "No supported Linux root filesystem found"
                ;;
        esac
    fi
fi

log "Selected root filesystem: $DEVICE"

# Mount filesystem.
log "Mounting $DEVICE to $MOUNT_POINT ($MODE)"

sudo mount -o "$MODE" "$DEVICE" "$MOUNT_POINT"

trap - ERR

echo
log "Sysroot mounted successfully!"
echo
echo "Image:      $IMAGE"
echo "Device:     $DEVICE"
echo "Mountpoint: $MOUNT_POINT"
echo "Mode:       $MODE"
echo

echo "Root filesystem:"
ls "$MOUNT_POINT"

echo
echo "Check architecture:"
file "$MOUNT_POINT/bin/sh" 2>/dev/null || true
