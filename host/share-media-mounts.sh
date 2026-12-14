#!/bin/bash
# Let Docker see later USB mounts without creating extra desktop drives.
# Binding /media or /media/<user> onto itself shows up as another mounted disk.
set -euo pipefail

ENV_FILE="/opt/hublink-outpost/.env"
MEDIA_USER=""

if [ -f "$ENV_FILE" ]; then
    MEDIA_USER=$(awk -F= '/^USER=/{print $2; exit}' "$ENV_FILE")
fi

unstack_self_bind() {
    local path="$1"
    local src=""
    while mountpoint -q "$path"; do
        src=$(findmnt -n -o SOURCE --mountpoint "$path" 2>/dev/null || true)
        case "$src" in
            *"[$path]"|*"[$path/"*)
                umount "$path" 2>/dev/null || umount -l "$path" 2>/dev/null || break
                ;;
            *)
                break
                ;;
        esac
    done
}

mkdir -p /media
if [ -n "$MEDIA_USER" ]; then
    mkdir -p "/media/${MEDIA_USER}"
    unstack_self_bind "/media/${MEDIA_USER}"
fi
unstack_self_bind /media

# systemd usually keeps / shared. Docker rshared needs that parent mount shared.
root_prop=$(findmnt -n -o PROPAGATION / || true)
case "$root_prop" in
    *shared*) ;;
    *) mount --make-rshared / ;;
esac
