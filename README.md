# Hublink Outpost Setup

Install and update **Hublink Outpost** on a Raspberry Pi 4 (64-bit Raspberry Pi OS). Outpost is the offline BLE collector: one Docker image, one local web UI on port 8080, files on a USB drive labeled `HUBLINK`.

## Quick start (Raspberry Pi)

```bash
curl -sSL https://raw.githubusercontent.com/Neurotech-Hub/Hublink-Outpost-Setup/main/setup.sh | sudo bash
```

This script will:

1. Install into `/opt/hublink-outpost`
2. Clone this repository’s compose files
3. Install Docker (and Compose) if needed
4. Write a `.env` (`LOCAL_STORAGE_PATH`, `USER`, `MEDIA_STORAGE_PATH`, `TZ`)
5. Mount a `HUBLINK` USB volume at `/media/<user>/HUBLINK` and share `/media` with the container
6. Disable the desktop keyring for the Pi login user
7. Add an **Update Outpost** desktop action
8. Make sure the host Bluetooth daemon is BlueZ 5.88 or newer
9. Pull `neurotechhub/hublink-outpost:latest` and start the container

After install, open `http://<pi-ip>:8080`. Log out and back in once so your user is in the `docker` group.

Appliance images use the user `hublink`, so the drive is `/media/hublink/HUBLINK`. Setup detects the Pi login user, so the same installer works when that account has a different name.

### USB drive

1. Label the stick `HUBLINK` (FAT32 or ext4).
2. Setup mounts it at `/media/<user>/HUBLINK`. On the usual `hublink` account that path is `/media/hublink/HUBLINK`.
3. Settings live in `hublink.json` on the stick; collected files under `data/`.
4. SQLite and scan staging stay on the Pi under `/opt/hublink-outpost`.

Outpost accepts the path only when it is a real mount. Setup keeps one mount at that path: unplugging the stick unmounts it, and plugging it back in reuses the same `HUBLINK` mount. A leftover folder at that location is moved aside (`HUBLINK.folder-<timestamp>`) and the drive is mounted in its place.

You can use [Hublink-CardFormatter](https://github.com/Neurotech-Hub/Hublink-CardFormatter) to prepare the stick.

### Keyring

Setup disables GNOME Keyring for the Pi login user: autostart entries are hidden, the user units are masked, LightDM PAM lines are commented, and Chromium is pointed at the basic password store. That keeps the unlock dialog off appliance desktops, including autologin.

### BlueZ

Outpost talks to the host `bluetoothd`, not to the BlueZ package inside the image. BlueZ before 5.88 can get stuck after a scan stops, and collection then fails until `bluetoothd` is restarted. Raspberry Pi OS based on Trixie ships 5.82. Setup reads `/usr/libexec/bluetooth/bluetoothd --version`. If that is older than 5.88, it builds BlueZ 5.88 from the kernel.org release with `-std=gnu17` (gcc 14's default C23 mode rejects one pointer return in that release), installs it over the distro daemon, and restarts `bluetooth`. Debian's own 5.88 package needs a newer glibc than Trixie has, so setup does not install that package and does not switch the OS to testing.

After a source install, setup holds `bluez` and `libbluetooth3` when the distro package is still older than 5.88, so `apt upgrade` cannot put the old daemon back. The **Update Outpost** action only updates the container. Re-run setup to check or repair the host daemon.

### Environment (created by setup)

```env
LOCAL_STORAGE_PATH=/opt/hublink-outpost
USER=<pi username>
MEDIA_STORAGE_PATH=/media/<pi username>/HUBLINK
TZ=<from /etc/timezone>
```

Compose sets `ENVIRONMENT=prod`, `MEDIA_STORAGE_PATH` from `.env`, and `OUTPOST_PORT=8080`.

### Cloud publishing (optional)

Nothing to edit at install. The Outpost image already carries its cloud app ids. To publish a dashboard for [Outpost Hub](https://outposthub.org/), open `http://<pi-ip>:8080/cloud` on the Gateway, pick one service (Google Drive, Dropbox, or GitHub), and sign in with the lab's own account. For GitHub, first install the Hublink Outpost GitHub App on a public repository the lab owns, then choose that repository on `/cloud`. The data goes to the lab's account or repository, never to a shared one.

## Updating

Use the **Update Outpost** desktop action. It opens a terminal and runs `docker compose pull && docker compose up -d` in `/opt/hublink-outpost`.

Re-run the one-liner (fresh clone + pull + up). That also refreshes the USB mount helpers, keyring settings, desktop action, and the host BlueZ check.

Or, for the container only:

```bash
cd /opt/hublink-outpost
sudo git pull
docker compose pull
docker compose up -d
```

There is **no Watchtower**. Offline units do not poll a registry. Alternatives:

1. Temporary network: `docker compose pull && docker compose up -d`
2. USB image tarball:
   ```bash
   # machine with the image
   docker pull --platform linux/arm64 neurotechhub/hublink-outpost:latest
   docker save neurotechhub/hublink-outpost:latest | gzip > hublink-outpost.tar.gz
   # on the Pi
   gunzip -c /path/to/hublink-outpost.tar.gz | docker load
   cd /opt/hublink-outpost && docker compose up -d
   ```

## Common commands

```bash
docker ps | grep hublink-outpost
docker logs -f hublink-outpost
cd /opt/hublink-outpost && docker compose restart
findmnt /media/$USER/HUBLINK
ls /media/$USER/HUBLINK
curl -f http://localhost:8080/health
```

## Notes

- Image is **linux/arm64** only (`platform: linux/arm64` in compose).
- Container runs **privileged** with host networking for BlueZ and USB mounts.
- `/media` is bind-mounted `rshared` so a drive plugged in after the container starts still appears inside it, and an unplug disappears from the container as well.
- Gateway > Clock needs `cap_sys_time` (baked into the image) plus privileged mode.
- This setup does **not** mount `docker.sock`; there is no in-UI container restart.

## License

The installer scripts and files in this repository are MIT licensed. See [`LICENSE`](LICENSE).

The Outpost Gateway image pulled by setup is proprietary software. Its license, third-party notices, SBOM, and corresponding-source archive are published with each image digest at [outposthub.org/notices/](https://outposthub.org/notices/). This repository is the public release index for those artifacts.

Publication of a new Gateway image waits for institutional approval of the proposed licenses and for the release gate in the Gateway repository. Do not treat a local or previously published `latest` tag as a completed compliance release.
