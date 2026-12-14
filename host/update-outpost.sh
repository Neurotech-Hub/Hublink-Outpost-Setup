#!/bin/bash
# Desktop update: pull the Outpost image and recreate the container.
set -euo pipefail

INSTALL_PATH="/opt/hublink-outpost"
LOG_FILE="/tmp/hublink-outpost-update.log"

pause() {
    echo
    read -r -p "Press Enter to close..." _ || true
}

fail() {
    echo "$1"
    echo "$1" >> "$LOG_FILE"
    pause
    exit 1
}

if [ "$(id -u)" -ne 0 ] && ! docker info >/dev/null 2>&1; then
    if sudo -n true >/dev/null 2>&1; then
        exec sudo -n "$0" "$@"
    fi
    fail "Docker is not available to this user. Log out and back in, then try again."
fi

echo "Updating Hublink Outpost..." | tee "$LOG_FILE"

if [ ! -f "$INSTALL_PATH/docker-compose.yml" ]; then
    fail "Compose file not found in $INSTALL_PATH. Re-run setup first."
fi

cd "$INSTALL_PATH"

if docker compose version >/dev/null 2>&1; then
    docker compose pull | tee -a "$LOG_FILE"
    docker compose up -d | tee -a "$LOG_FILE"
elif command -v docker-compose >/dev/null 2>&1; then
    docker-compose pull | tee -a "$LOG_FILE"
    docker-compose up -d | tee -a "$LOG_FILE"
else
    fail "Docker Compose is not installed."
fi

echo "Update complete. Outpost is running the pulled image." | tee -a "$LOG_FILE"
pause
