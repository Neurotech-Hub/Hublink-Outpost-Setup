#!/bin/bash
# Unmount /media/<user>/HUBLINK when the USB volume is gone.
set -euo pipefail

ENV_FILE="/opt/hublink-outpost/.env"
MEDIA_PATH="/media/hublink/HUBLINK"

if [ -f "$ENV_FILE" ]; then
    configured=$(awk -F= '/^MEDIA_STORAGE_PATH=/{print $2; exit}' "$ENV_FILE")
    if [ -n "$configured" ]; then
        MEDIA_PATH="$configured"
    fi
fi

if ! findmnt -n "$MEDIA_PATH" >/dev/null 2>&1; then
    exit 0
fi

source_dev=$(findmnt -n -o SOURCE "$MEDIA_PATH" || true)
# Keep the mount if the labeled device is still present.
if [ -e /dev/disk/by-label/HUBLINK ]; then
    exit 0
fi
if [ -n "$source_dev" ] && [ -b "$source_dev" ]; then
    exit 0
fi

umount -l "$MEDIA_PATH" || true
