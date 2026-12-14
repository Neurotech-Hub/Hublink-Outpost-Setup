#!/bin/bash
# Unmount the HUBLINK stick when it is gone so the next insert can reuse the path.
set -euo pipefail

# shellcheck disable=SC1091
source /usr/local/lib/hublink-outpost/hublink-media-common.sh

load_media_env

dev=$(hublink_dev || true)

if [ -n "$dev" ] && is_mountpoint "$MEDIA_PATH" && source_is_live "$(mount_source "$MEDIA_PATH")" "$dev"; then
    # Device is still present and mounted at the canonical path.
    exit 0
fi

cleanup_stale_hublink_mounts "$dev"

if is_mountpoint "$MEDIA_PATH"; then
    src=$(mount_source "$MEDIA_PATH")
    if [ -z "$dev" ] || ! source_is_live "$src" "$dev"; then
        unmount_path "$MEDIA_PATH"
    fi
fi
