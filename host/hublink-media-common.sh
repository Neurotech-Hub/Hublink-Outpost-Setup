#!/bin/bash
# Shared helpers for the single HUBLINK mount at /media/<user>/HUBLINK.

ENV_FILE="/opt/hublink-outpost/.env"
LABEL="HUBLINK"
LOG_TAG="hublink-usb-media"

MEDIA_USER=""
MEDIA_PATH=""

log() {
    echo "$LOG_TAG: $*"
    logger -t "$LOG_TAG" "$*" 2>/dev/null || true
}

load_media_env() {
    if [ ! -f "$ENV_FILE" ]; then
        log "missing $ENV_FILE"
        return 1
    fi
    MEDIA_USER=$(awk -F= '/^USER=/{print $2; exit}' "$ENV_FILE")
    MEDIA_PATH=$(awk -F= '/^MEDIA_STORAGE_PATH=/{print $2; exit}' "$ENV_FILE")
    if [ -z "$MEDIA_USER" ]; then
        log "USER is empty in $ENV_FILE"
        return 1
    fi
    if [ -z "$MEDIA_PATH" ]; then
        MEDIA_PATH="/media/${MEDIA_USER}/HUBLINK"
    fi
}

is_mountpoint() {
    mountpoint -q "$1"
}

mount_source() {
    findmnt -n -o SOURCE --mountpoint "$1" 2>/dev/null || true
}

hublink_dev() {
    local dev=""
    if [ -e "/dev/disk/by-label/${LABEL}" ]; then
        dev=$(readlink -f "/dev/disk/by-label/${LABEL}")
    elif command -v blkid >/dev/null 2>&1; then
        dev=$(blkid -L "$LABEL" || true)
    fi
    if [ -n "$dev" ] && [ -b "$dev" ]; then
        echo "$dev"
    fi
}

source_is_live() {
    local src="$1"
    local dev="$2"
    [ -n "$src" ] || return 1
    # Bind mounts report the underlying device; require a live block node.
    local node="${src%%[*}"
    [ -b "$node" ] || return 1
    # A missing label means the stick is gone, even if the device node lingers.
    [ -n "$dev" ] || return 1
    [ "$(readlink -f "$node")" = "$(readlink -f "$dev")" ]
}

unmount_path() {
    local path="$1"
    is_mountpoint "$path" || return 0
    log "unmounting ${path}"
    if ! umount "$path" 2>/dev/null; then
        umount -l "$path" 2>/dev/null || true
    fi
    # udisks will not reuse a leftover directory, so remove an empty mount point.
    if [ -d "$path" ] && ! is_mountpoint "$path"; then
        rmdir "$path" 2>/dev/null || true
    fi
}

cleanup_stale_hublink_mounts() {
    local dev="${1:-}"
    local user_media="/media/${MEDIA_USER}"
    local path src

    [ -d "$user_media" ] || return 0

    shopt -s nullglob
    for path in "$user_media"/HUBLINK "$user_media"/HUBLINK[0-9]* "$user_media"/hublink "$user_media"/hublink[0-9]*; do
        [ -e "$path" ] || continue
        if is_mountpoint "$path"; then
            src=$(mount_source "$path")
            if source_is_live "$src" "$dev"; then
                continue
            fi
            unmount_path "$path"
        elif [ -d "$path" ] && [ -z "$(ls -A "$path" 2>/dev/null || true)" ]; then
            rmdir "$path" 2>/dev/null || true
        fi
    done
    shopt -u nullglob
}
