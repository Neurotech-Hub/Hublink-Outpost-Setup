#!/bin/bash
# Keep exactly one live HUBLINK mount at /media/<user>/HUBLINK.
set -euo pipefail

# shellcheck disable=SC1091
source /usr/local/lib/hublink-outpost/hublink-media-common.sh

load_media_env

if ! id "$MEDIA_USER" >/dev/null 2>&1; then
    log "user $MEDIA_USER does not exist"
    exit 1
fi

uid=$(id -u "$MEDIA_USER")
gid=$(id -g "$MEDIA_USER")

/usr/local/lib/hublink-outpost/share-media-mounts.sh

dev=$(hublink_dev || true)
cleanup_stale_hublink_mounts "$dev"

if [ -z "$dev" ]; then
    log "no block device labeled ${LABEL}"
    exit 0
fi

mkdir -p "$(dirname "$MEDIA_PATH")"

if is_mountpoint "$MEDIA_PATH" && source_is_live "$(mount_source "$MEDIA_PATH")" "$dev"; then
    log "${MEDIA_PATH} already mounted from ${dev}"
    mount --make-rshared "$MEDIA_PATH" || true
    exit 0
fi

if is_mountpoint "$MEDIA_PATH"; then
    unmount_path "$MEDIA_PATH"
fi

if [ -e "$MEDIA_PATH" ] && [ ! -d "$MEDIA_PATH" ]; then
    log "${MEDIA_PATH} exists and is not a directory"
    exit 1
fi

# A leftover folder hides the USB volume. Move it aside so this path can be reused.
if [ -d "$MEDIA_PATH" ] && [ -n "$(ls -A "$MEDIA_PATH" 2>/dev/null || true)" ]; then
    backup="${MEDIA_PATH}.folder-$(date +%Y%m%d%H%M%S)"
    log "moving leftover folder ${MEDIA_PATH} to ${backup}"
    mv "$MEDIA_PATH" "$backup"
fi

# If the desktop automounter already mounted this stick beside the canonical path,
# move that one mount onto HUBLINK instead of creating another.
existing_target=""
while IFS= read -r target; do
    [ -n "$target" ] || continue
    if [ "$target" != "$MEDIA_PATH" ]; then
        existing_target="$target"
        break
    fi
done < <(findmnt -n -o TARGET --source "$dev" || true)

mkdir -p "$MEDIA_PATH"

if [ -n "$existing_target" ]; then
    log "moving existing mount ${existing_target} to ${MEDIA_PATH}"
    if is_mountpoint "$MEDIA_PATH"; then
        unmount_path "$MEDIA_PATH"
        mkdir -p "$MEDIA_PATH"
    fi
    mount --move "$existing_target" "$MEDIA_PATH"
    rmdir "$existing_target" 2>/dev/null || true
else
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
fi

mount --make-rshared "$MEDIA_PATH" || true

# Drop any second mount of the same stick so the desktop keeps one drive.
while IFS= read -r target; do
    [ -n "$target" ] || continue
    if [ "$target" != "$MEDIA_PATH" ]; then
        log "removing extra mount ${target}"
        unmount_path "$target"
    fi
done < <(findmnt -n -o TARGET --source "$dev" || true)
