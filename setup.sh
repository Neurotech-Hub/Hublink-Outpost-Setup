#!/bin/bash

set -e  # Exit on error
log_file="/tmp/hublink-outpost-install.log"

INSTALL_PATH="/opt/hublink-outpost"
IMAGE_NAME="neurotechhub/hublink-outpost:latest"
APP_PORT="8080"
SETUP_REPO="https://github.com/Neurotech-Hub/Hublink-Outpost-Setup.git"
HOST_LIB="/usr/local/lib/hublink-outpost"

# Check if running as root
if [ "$EUID" -ne 0 ]; then
    echo "Please run as root (use sudo)"
    exit 1
fi

# Desktop user that owns the USB automount. curl | sudo bash has no tty, so
# logname is unreliable; prefer SUDO_USER, then uid 1000 (the first Pi user).
resolve_pi_user() {
    local candidate=""
    if [ -n "${SUDO_USER:-}" ] && [ "$SUDO_USER" != "root" ]; then
        candidate="$SUDO_USER"
    fi
    if [ -z "$candidate" ]; then
        candidate=$(logname 2>/dev/null || true)
    fi
    if [ -z "$candidate" ] || [ "$candidate" = "root" ]; then
        candidate=$(getent passwd 1000 | cut -d: -f1)
    fi
    if [ -z "$candidate" ] || ! id "$candidate" >/dev/null 2>&1; then
        echo "Could not determine the Pi login user for /media/<user>/HUBLINK" | tee -a "$log_file"
        exit 1
    fi
    echo "$candidate"
}

PI_USER=$(resolve_pi_user)
MEDIA_STORAGE_PATH="/media/${PI_USER}/HUBLINK"

echo "Starting Hublink Outpost installation..." | tee -a "$log_file"
echo "Pi user: $PI_USER" | tee -a "$log_file"
echo "USB media path: $MEDIA_STORAGE_PATH" | tee -a "$log_file"

# Stop any existing outpost containers first (only hublink-outpost)
if command -v docker &> /dev/null && systemctl is-active --quiet docker; then
    echo "Stopping existing Hublink Outpost containers..." | tee -a "$log_file"

    # Move out of the install path in case we're in it
    cd /

    if [ -f "$INSTALL_PATH/docker-compose.yml" ]; then
        echo "Stopping hublink-outpost via docker compose..." | tee -a "$log_file"
        (cd "$INSTALL_PATH" && (docker compose down 2>/dev/null || docker-compose down)) \
            || echo "compose down failed, continuing..." | tee -a "$log_file"
    fi

    echo "Checking for any remaining hublink-outpost containers..." | tee -a "$log_file"
    if docker ps --format "{{.Names}}" | grep -q "hublink.*outpost"; then
        echo "Found hublink-outpost containers, stopping them..." | tee -a "$log_file"
        docker ps --format "{{.Names}}" | grep "hublink.*outpost" | xargs -r docker stop \
            || echo "Failed to stop some hublink-outpost containers, continuing..." | tee -a "$log_file"
    else
        echo "No hublink-outpost containers found to stop" | tee -a "$log_file"
    fi
elif command -v docker &> /dev/null; then
    echo "Docker is installed but not running, skipping container cleanup..." | tee -a "$log_file"
else
    echo "Docker not found, skipping container cleanup..." | tee -a "$log_file"
fi

# Remove existing directory completely and recreate fresh
echo "Preparing installation directory..." | tee -a "$log_file"
cd /
rm -rf "$INSTALL_PATH"
mkdir -p "$INSTALL_PATH"

# Clone the repository
echo "Downloading Hublink Outpost Setup..." | tee -a "$log_file"
git clone "$SETUP_REPO" "$INSTALL_PATH" 2>> "$log_file" || {
    echo "Git clone failed! See $log_file for details" | tee -a "$log_file"
    cat "$log_file"
    exit 1
}
cd "$INSTALL_PATH" || exit 1
echo "Repository cloned successfully" | tee -a "$log_file"

# Create/update .env file
echo "Creating environment configuration..." | tee -a "$log_file"
{
    echo "LOCAL_STORAGE_PATH=$INSTALL_PATH"
    echo "USER=$PI_USER"
    echo "MEDIA_STORAGE_PATH=$MEDIA_STORAGE_PATH"
    echo "TZ=$(cat /etc/timezone 2>/dev/null || echo America/Chicago)"
} > .env

# Install Docker if not present
if ! command -v docker &> /dev/null; then
    echo "Installing Docker..." | tee -a "$log_file"
    curl -sSL https://get.docker.com | sh >> "$log_file" 2>&1

    echo "Enabling Docker service..." | tee -a "$log_file"
    systemctl enable docker
    systemctl start docker
else
    echo "Docker already installed, skipping installation..." | tee -a "$log_file"
fi

# Add current user to docker group
echo "Adding user to docker group..." | tee -a "$log_file"
usermod -aG docker "$PI_USER"

# Prefer the Compose plugin; fall back to standalone docker-compose
compose() {
    if docker compose version &> /dev/null; then
        docker compose "$@"
    elif command -v docker-compose &> /dev/null; then
        docker-compose "$@"
    else
        return 127
    fi
}

if ! compose version &> /dev/null && ! command -v docker-compose &> /dev/null; then
    echo "Installing Docker Compose plugin fallback (standalone)..." | tee -a "$log_file"
    apt-get update && apt-get install -y jq >> "$log_file" 2>&1
    COMPOSE_VERSION=$(curl -s https://api.github.com/repos/docker/compose/releases/latest | jq -r .tag_name)
    curl -L "https://github.com/docker/compose/releases/download/${COMPOSE_VERSION}/docker-compose-$(uname -s)-$(uname -m)" \
        -o /usr/local/bin/docker-compose
    chmod +x /usr/local/bin/docker-compose
fi

# Verify installations
echo "Verifying installations..." | tee -a "$log_file"
docker --version | tee -a "$log_file"
compose version 2>/dev/null | tee -a "$log_file" || docker-compose --version | tee -a "$log_file"

# systemd MountFlags=slave hides later USB mounts from containers.
if systemctl cat docker.service 2>/dev/null | grep -q 'MountFlags=slave'; then
    echo "Setting Docker mount propagation to shared..." | tee -a "$log_file"
    mkdir -p /etc/systemd/system/docker.service.d
    cat > /etc/systemd/system/docker.service.d/hublink-mount-propagation.conf <<'EOF'
[Service]
MountFlags=shared
EOF
    systemctl daemon-reload
    systemctl restart docker
fi

# Ensure Docker is running
systemctl enable docker
systemctl start docker || true
if ! docker info &> /dev/null; then
    echo "Error: Docker is not running" | tee -a "$log_file"
    exit 1
fi

install_host_media() {
    echo "Installing USB media mount helpers..." | tee -a "$log_file"
    mkdir -p "$HOST_LIB"
    install -m 755 "$INSTALL_PATH/host/hublink-media-common.sh" "$HOST_LIB/hublink-media-common.sh"
    install -m 755 "$INSTALL_PATH/host/share-media-mounts.sh" "$HOST_LIB/share-media-mounts.sh"
    install -m 755 "$INSTALL_PATH/host/mount-hublink-media.sh" "$HOST_LIB/mount-hublink-media.sh"
    install -m 755 "$INSTALL_PATH/host/umount-hublink-media.sh" "$HOST_LIB/umount-hublink-media.sh"
    install -m 644 "$INSTALL_PATH/host/hublink-media-share.service" /etc/systemd/system/hublink-media-share.service
    install -m 644 "$INSTALL_PATH/host/hublink-usb-media.service" /etc/systemd/system/hublink-usb-media.service
    install -m 644 "$INSTALL_PATH/host/99-hublink-media.rules" /etc/udev/rules.d/99-hublink-media.rules
    systemctl daemon-reload
    systemctl enable --now hublink-media-share.service
    systemctl enable hublink-usb-media.service
    udevadm control --reload-rules
    if [ -e /dev/disk/by-label/HUBLINK ]; then
        systemctl start hublink-usb-media.service || "$HOST_LIB/mount-hublink-media.sh" | tee -a "$log_file" || true
    else
        "$HOST_LIB/umount-hublink-media.sh" | tee -a "$log_file" || true
    fi
}

install_host_media

install_desktop_update() {
    echo "Installing the Update Outpost desktop action..." | tee -a "$log_file"
    local home desktop_dir desktop_file
    home=$(getent passwd "$PI_USER" | cut -d: -f6)
    desktop_dir="$home/Desktop"
    if command -v xdg-user-dir >/dev/null 2>&1; then
        desktop_dir=$(sudo -u "$PI_USER" xdg-user-dir DESKTOP 2>/dev/null || echo "$home/Desktop")
    fi

    install -m 755 "$INSTALL_PATH/host/update-outpost.sh" "$HOST_LIB/update-outpost.sh"
    install -m 644 "$INSTALL_PATH/host/hublink-outpost-update.desktop" /usr/share/applications/hublink-outpost-update.desktop

    install -d -o "$PI_USER" -g "$PI_USER" -m 755 "$home/.local/share/applications"
    install -o "$PI_USER" -g "$PI_USER" -m 644 \
        "$INSTALL_PATH/host/hublink-outpost-update.desktop" \
        "$home/.local/share/applications/hublink-outpost-update.desktop"

    install -d -o "$PI_USER" -g "$PI_USER" -m 755 "$desktop_dir"
    desktop_file="$desktop_dir/Update Outpost.desktop"
    install -o "$PI_USER" -g "$PI_USER" -m 755 \
        "$INSTALL_PATH/host/hublink-outpost-update.desktop" \
        "$desktop_file"
    sudo -u "$PI_USER" gio set "$desktop_file" metadata::trusted true >/dev/null 2>&1 || true
}

install_desktop_update

# BlueZ before 5.88 can leave bluetoothd stuck after a scan stops
# (bluez/bluez#807). Trixie ships 5.82, and Debian's 5.88 package needs a
# newer glibc than Trixie has, so build 5.88 when the host daemon is older.
BLUEZ_MIN="5.88"
BLUEZ_SHA256="6952c39eb5f8b0ee712cc50ab3bcff03be17c410dd97ca640f4849d9a1653ba3"

host_bluez_version() {
    local bin="/usr/libexec/bluetooth/bluetoothd"
    [ -x "$bin" ] || bin=$(command -v bluetoothd || true)
    [ -n "$bin" ] || return 0
    "$bin" --version 2>/dev/null | sed -n 's/.*\([0-9][0-9]*\.[0-9][0-9]*\).*/\1/p' | head -1
}

version_at_least() {
    [ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -1)" = "$2" ]
}

hold_distro_bluez_if_older() {
    local packaged
    packaged=$(dpkg-query -W -f='${Version}' bluez 2>/dev/null || true)
    packaged=${packaged%%-*}
    if [ -n "$packaged" ] && ! version_at_least "$packaged" "$BLUEZ_MIN"; then
        apt-mark hold bluez libbluetooth3 >> "$log_file" 2>&1 || true
        echo "Holding the distro bluez packages so apt cannot replace $BLUEZ_MIN." | tee -a "$log_file"
    fi
}

ensure_host_bluez() {
    local current build
    current=$(host_bluez_version)
    if [ -n "$current" ] && version_at_least "$current" "$BLUEZ_MIN"; then
        echo "Host BlueZ $current is new enough." | tee -a "$log_file"
        hold_distro_bluez_if_older
        return
    fi

    echo "Host BlueZ is ${current:-missing}; building BlueZ $BLUEZ_MIN." | tee -a "$log_file"
    apt-get update >> "$log_file" 2>&1
    apt-get install -y build-essential pkg-config libglib2.0-dev libdbus-1-dev \
        libudev-dev libreadline-dev libical-dev libdw-dev libasound2-dev >> "$log_file" 2>&1

    # Debian's libudev.pc leaves udevdir empty, and there is no udev.pc, so
    # BlueZ's own lookup fails. Pass the directory explicitly.
    local udev_dir
    udev_dir=$(pkg-config --variable=udevdir libudev 2>/dev/null || true)
    [ -n "$udev_dir" ] || udev_dir=/usr/lib/udev

    build=$(mktemp -d)
    curl -fsSL "https://www.kernel.org/pub/linux/bluetooth/bluez-${BLUEZ_MIN}.tar.xz" \
        -o "$build/bluez.tar.xz"
    echo "$BLUEZ_SHA256  $build/bluez.tar.xz" | sha256sum -c - >> "$log_file"
    tar -xJf "$build/bluez.tar.xz" -C "$build"
    (
        cd "$build/bluez-${BLUEZ_MIN}"
        # Keep Debian's bluetooth.service and install the daemon where it points.
        # gcc 14 defaults to C23, where ad.c's "return false" from a pointer
        # function is an error, so build with the GNU C17 dialect.
        CFLAGS="-O2 -std=gnu17" \
        ./configure --prefix=/usr --sysconfdir=/etc --localstatedir=/var \
            --libdir=/usr/lib --enable-library --disable-systemd \
            --with-dbusconfdir=/usr/share \
            --with-udevdir="$udev_dir" \
            >> "$log_file" 2>&1
        make -j"$(nproc)" >> "$log_file" 2>&1
        make install >> "$log_file" 2>&1
    )
    rm -rf "$build"
    ldconfig
    # Debian also ships the same daemon at /usr/sbin/bluetoothd.
    if [ -e /usr/sbin/bluetoothd ]; then
        install -m 755 /usr/libexec/bluetooth/bluetoothd /usr/sbin/bluetoothd
    fi

    systemctl daemon-reload
    systemctl restart bluetooth
    current=$(host_bluez_version)
    if [ -z "$current" ] || ! version_at_least "$current" "$BLUEZ_MIN"; then
        echo "BlueZ upgrade failed: host bluetoothd is ${current:-missing}, need $BLUEZ_MIN. See $log_file" | tee -a "$log_file"
        exit 1
    fi
    if ! systemctl is-active --quiet bluetooth; then
        echo "bluetooth.service did not start after the BlueZ upgrade. See $log_file" | tee -a "$log_file"
        exit 1
    fi
    hold_distro_bluez_if_older
    echo "Host BlueZ is now $current." | tee -a "$log_file"
}

ensure_host_bluez

echo "Disabling the desktop keyring..." | tee -a "$log_file"
install -m 755 "$INSTALL_PATH/host/disable-keyring.sh" "$HOST_LIB/disable-keyring.sh"
"$HOST_LIB/disable-keyring.sh" "$PI_USER" | tee -a "$log_file"

# Start the services
echo "Starting Hublink Outpost..." | tee -a "$log_file"
set -a
# shellcheck disable=SC1091
source .env
set +a

compose pull | tee -a "$log_file"
# Run compose as root so interpolation uses .env, not a login-shell USER.
compose up -d | tee -a "$log_file"

sleep 5
if docker ps --format "{{.Names}}" | grep -q "^hublink-outpost$"; then
    echo "Hublink Outpost container is running" | tee -a "$log_file"
else
    echo "Failed to start hublink-outpost. Check: docker logs hublink-outpost" | tee -a "$log_file"
    exit 1
fi

if mountpoint -q "$MEDIA_STORAGE_PATH"; then
    echo "USB media is mounted at $MEDIA_STORAGE_PATH" | tee -a "$log_file"
    if docker exec hublink-outpost python3 -c "import os,sys; p=os.environ.get('MEDIA_STORAGE_PATH',''); sys.exit(0 if p and os.path.ismount(p) else 1)"; then
        echo "Container sees $MEDIA_STORAGE_PATH as a mounted drive" | tee -a "$log_file"
    else
        echo "Container does not yet see $MEDIA_STORAGE_PATH as a mount. Replug the USB drive or reboot." | tee -a "$log_file"
    fi
else
    echo "No HUBLINK mount at $MEDIA_STORAGE_PATH yet. Plug in a drive labeled HUBLINK." | tee -a "$log_file"
fi

echo "Installation complete! Please log out and back in for group changes to take effect." | tee -a "$log_file"
echo "Web UI: http://localhost:$APP_PORT (or http://<pi-ip>:$APP_PORT)" | tee -a "$log_file"
echo "Image: $IMAGE_NAME" | tee -a "$log_file"
echo "USB data: $MEDIA_STORAGE_PATH when a drive labeled HUBLINK is connected." | tee -a "$log_file"
echo "No automatic image updates. Use the Update Outpost desktop action, re-run this script, or:" | tee -a "$log_file"
echo "  cd $INSTALL_PATH && sudo git pull && docker compose pull && docker compose up -d" | tee -a "$log_file"
