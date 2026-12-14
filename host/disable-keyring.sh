#!/bin/bash
# Stop gnome-keyring on this appliance so login and USB automount are not
# blocked by an unlock dialog. Applied to the desktop user from .env.
set -euo pipefail

pi_user="${1:-}"
if [ -z "$pi_user" ]; then
    echo "disable-keyring.sh: desktop user is required" >&2
    exit 1
fi

if ! id "$pi_user" >/dev/null 2>&1; then
    echo "disable-keyring.sh: user $pi_user does not exist" >&2
    exit 1
fi

home=$(getent passwd "$pi_user" | cut -d: -f6)
uid=$(id -u "$pi_user")

install -d -o "$pi_user" -g "$pi_user" -m 755 "$home/.config/autostart"
install -d -o "$pi_user" -g "$pi_user" -m 755 "$home/.config/systemd/user"

for name in gnome-keyring-pkcs11 gnome-keyring-secrets gnome-keyring-ssh gnome-keyring-daemon; do
    cat > "$home/.config/autostart/${name}.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=${name}
Hidden=true
X-GNOME-Autostart-enabled=false
EOF
    chown "$pi_user:$pi_user" "$home/.config/autostart/${name}.desktop"
    chmod 644 "$home/.config/autostart/${name}.desktop"
done

# Mask the user units so a later login cannot start the daemon.
ln -sfn /dev/null "$home/.config/systemd/user/gnome-keyring-daemon.service"
ln -sfn /dev/null "$home/.config/systemd/user/gnome-keyring-daemon.socket"
chown -h "$pi_user:$pi_user" \
    "$home/.config/systemd/user/gnome-keyring-daemon.service" \
    "$home/.config/systemd/user/gnome-keyring-daemon.socket"

# Display-manager PAM starts the keyring at login. Comment those lines once.
for pam in /etc/pam.d/lightdm /etc/pam.d/lightdm-autologin /etc/pam.d/lightdm-greeter; do
    if [ -f "$pam" ] && grep -q 'pam_gnome_keyring\.so' "$pam"; then
        sed -i '/pam_gnome_keyring\.so/{
            /^[[:space:]]*# hublink-outpost:/! s/^/# hublink-outpost: /
        }' "$pam"
    fi
done

# Chromium otherwise asks to create or unlock a keyring on autologin desktops.
if [ -d /etc/chromium.d ]; then
    cat > /etc/chromium.d/hublink-outpost-password-store <<'EOF'
# Outpost appliance: do not use the desktop keyring.
export CHROMIUM_FLAGS="$CHROMIUM_FLAGS --password-store=basic"
EOF
    chmod 644 /etc/chromium.d/hublink-outpost-password-store
fi

pkill -u "$pi_user" -x gnome-keyring-daemon >/dev/null 2>&1 || true

if [ -d "/run/user/${uid}" ]; then
    sudo -u "$pi_user" XDG_RUNTIME_DIR="/run/user/${uid}" \
        systemctl --user daemon-reload >/dev/null 2>&1 || true
fi
