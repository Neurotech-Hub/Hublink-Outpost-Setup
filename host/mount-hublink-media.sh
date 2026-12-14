#!/bin/bash
# Mount the USB volume labeled HUBLINK at /media/<user>/HUBLINK.
# Outpost treats a plain folder as "no drive"; this path must be a real mount.
set -euo pipefail

ENV_FILE="/opt/hublink-outpost/.env"
LABEL="HUBLINK"
LOG_TAG="hublink-usb-media"

log() {
    echo "$LOG_TAG: $*"
    logger -t "$LOG_TAG" "$*" 2>/dev/null || true
}

if [ ! -f "$ENV_FILE" ]; then
    log "missing $ENV_FILE"
    exit 1
fi

MEDIA_USER=$(awk -F= '/^USER=/{print $2; exit}' "$ENV_FILE")
MEDIA_PATH=$(awk -F= '/^MEDIA_STORAGE_PATH=/{print $2; exit}' "$ENV_FILE")

if [ -z "$MEDIA_USER" ]; then
    log "USER is empty in $ENV_FILE"
    exit 1
fi

if [ -z "$MEDIA_PATH" ]; then
    MEDIA_PATH="/media/${MEDIA_USER}/HUBLINK"
fi

if ! id "$MEDIA_USER" >/dev/null 2>&1; then
    log "user $MEDIA_USER does not exist"
    exit 1
fi

uid=$(id -u "$MEDIA_USER")
gid=$(id -g "$MEDIA_USER")

/usr/local/lib/hublink-outpost/share-media-mounts.sh

dev=""
if [ -e "/dev/disk/by-label/${LABEL}" ]; then
    dev=$(readlink -f "/dev/disk/by-label/${LABEL}")
elif command -v blkid >/dev/null 2>&1; then
    dev=$(blkid -L "$LABEL" || true)
fi

if [ -z "$dev" ] || [ ! -b "$dev" ]; then
    log "no block device labeled ${LABEL}"
    exit 0
fi

mkdir -p "$(dirname "$MEDIA_PATH")"

already=""
if findmnt -n "$MEDIA_PATH" >/dev/null 2>&1; then
    already=$(findmnt -n -o SOURCE "$MEDIA_PATH" || true)
    log "${MEDIA_PATH} is already a mount (${already})"
    mount --make-rshared "$MEDIA_PATH" || true
    exit 0
fi

if [ -e "$MEDIA_PATH" ] && [ ! -d "$MEDIA_PATH" ]; then
    log "${MEDIA_PATH} exists and is not a directory"
    exit 1
fi

# A leftover folder (Docker, a failed automount, or writes to the SD card)
# hides the USB volume. Move it aside so the drive can mount at this path.
if [ -d "$MEDIA_PATH" ] && [ -n "$(ls -A "$MEDIA_PATH" 2>/dev/null || true)" ]; then
    backup="${MEDIA_PATH}.folder-$(date +%Y%m%d%H%M%S)"
    log "moving leftover folder ${MEDIA_PATH} to ${backup}"
    mv "$MEDIA_PATH" "$backup"
fi

mkdir -p "$MEDIA_PATH"

existing_target=$(findmnt -n -o TARGET --source "$dev" | head -n 1 || true)
if [ -n "$existing_target" ] && [ "$existing_target" != "$MEDIA_PATH" ]; then
    log "binding existing mount ${existing_target} to ${MEDIA_PATH}"
    mount --bind "$existing_target" "$MEDIA_PATH"
    mount --make-rshared "$MEDIA_PATH" || true
    exit 0
fi

fstype=$(blkid -o value -s TYPE "$dev" || true)
opts="rw"
case "$fstype" in
    vfat|fat|msdos|exfat|ntfs|ntfs3)
        opts="rw,uid=${uid},gid=${gid},umask=000"
        ;;
esac

log "mounting ${dev} (${fstype:-auto}) at ${MEDIA_PATH}"
if [ -n "$fstype" ]; then
    mount -t "$fstype" -o "$opts" "$dev" "$MEDIA_PATH"
else
    mount -o "$opts" "$dev" "$MEDIA_PATH"
fi
mount --make-rshared "$MEDIA_PATH" || true
