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
4. Write a `.env` (`LOCAL_STORAGE_PATH`, `USER`, `TZ`)
5. Pull `neurotechhub/hublink-outpost:latest` and start the container

After install, open `http://<pi-ip>:8080`. Log out and back in once so your user is in the `docker` group.

### USB drive

1. Label the stick `HUBLINK` (FAT32 or ext4).
2. Mount appears at `/media/<user>/HUBLINK`.
3. Settings live in `hublink.json` on the stick; collected files under `data/`.
4. SQLite and scan staging stay on the Pi under `/opt/hublink-outpost`.

You can use [Hublink-CardFormatter](https://github.com/Neurotech-Hub/Hublink-CardFormatter) to prepare the stick.

### Environment (created by setup)

```env
LOCAL_STORAGE_PATH=/opt/hublink-outpost
USER=<pi username>
TZ=<from /etc/timezone>
```

Compose sets `ENVIRONMENT=prod`, `MEDIA_STORAGE_PATH=/media/${USER}/HUBLINK`, and `OUTPOST_PORT=8080`.

## Updating

Re-run the one-liner (fresh clone + pull + up), or:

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
ls /media/$USER/HUBLINK
curl -f http://localhost:8080/health
```

## Notes

- Image is **linux/arm64** only (`platform: linux/arm64` in compose).
- Container runs **privileged** with host networking for BlueZ and USB mounts.
- Gateway > Clock needs `cap_sys_time` (baked into the image) plus privileged mode.
- This setup does **not** mount `docker.sock`; there is no in-UI container restart.
