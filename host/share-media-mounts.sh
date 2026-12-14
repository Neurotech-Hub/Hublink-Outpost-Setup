#!/bin/bash
# Make /media a shared mount so USB mounts appear inside the Outpost container.
# Docker bind propagation (rshared) only works when the host source is shared.
set -euo pipefail

ENV_FILE="/opt/hublink-outpost/.env"
MEDIA_USER=""

if [ -f "$ENV_FILE" ]; then
    MEDIA_USER=$(awk -F= '/^USER=/{print $2; exit}' "$ENV_FILE")
fi

mkdir -p /media

# /media is usually a plain directory on /. Bind it onto itself so it can be shared.
if ! findmnt -n /media >/dev/null 2>&1; then
    mount --bind /media /media
fi
mount --make-rshared /media

if [ -n "$MEDIA_USER" ]; then
    user_media="/media/${MEDIA_USER}"
    mkdir -p "$user_media"
    if ! findmnt -n "$user_media" >/dev/null 2>&1; then
        mount --bind "$user_media" "$user_media"
    fi
    mount --make-rshared "$user_media"
fi
