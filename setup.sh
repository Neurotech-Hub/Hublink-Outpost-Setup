#!/bin/bash

set -e  # Exit on error
log_file="/tmp/hublink-outpost-install.log"

INSTALL_PATH="/opt/hublink-outpost"
IMAGE_NAME="neurotechhub/hublink-outpost:latest"
APP_PORT="8080"
SETUP_REPO="https://github.com/Neurotech-Hub/Hublink-Outpost-Setup.git"

# Check if running as root
if [ "$EUID" -ne 0 ]; then
    echo "Please run as root (use sudo)"
    exit 1
fi

echo "Starting Hublink Outpost installation..." | tee -a "$log_file"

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
    echo "USER=$(logname)"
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
usermod -aG docker "$SUDO_USER"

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

# Ensure Docker is running
systemctl enable docker
systemctl start docker || true
if ! docker info &> /dev/null; then
    echo "Error: Docker is not running" | tee -a "$log_file"
    exit 1
fi

# Start the services
echo "Starting Hublink Outpost..." | tee -a "$log_file"
set -a
# shellcheck disable=SC1091
source .env
set +a

compose pull | tee -a "$log_file"
su - "$SUDO_USER" -c "cd $INSTALL_PATH && (docker compose up -d 2>/dev/null || docker-compose up -d)" \
    || compose up -d | tee -a "$log_file"

sleep 5
if docker ps --format "{{.Names}}" | grep -q "^hublink-outpost$"; then
    echo "Hublink Outpost container is running" | tee -a "$log_file"
else
    echo "Failed to start hublink-outpost. Check: docker logs hublink-outpost" | tee -a "$log_file"
    exit 1
fi

echo "Installation complete! Please log out and back in for group changes to take effect." | tee -a "$log_file"
echo "Web UI: http://localhost:$APP_PORT (or http://<pi-ip>:$APP_PORT)" | tee -a "$log_file"
echo "Image: $IMAGE_NAME" | tee -a "$log_file"
echo "USB data: /media/\$USER/HUBLINK when a drive labeled HUBLINK is connected." | tee -a "$log_file"
echo "No automatic image updates. To update: re-run this script, or:" | tee -a "$log_file"
echo "  cd $INSTALL_PATH && sudo git pull && docker compose pull && docker compose up -d" | tee -a "$log_file"
