# 7. Storage

[Contents](../README.md#documentation) · Previous: [6. Updates and rollback](06-updates.md) · Next: [8. Commands on the device](08-device-commands.md)

## 7.1 storage0: the system card

Grows to fill the card on the first boot. It holds:

- `/mnt/storage0/config`: working configuration of the device and its apps
- Docker images, containers and volumes, shared by both slots
- `/var` of each slot. It is **reset by an OS update**. To keep a directory, list it
  in `layer/firmware-base.d/customize.overlay/etc/rpi-image-gen/slot-shared.d/`.

A quota stops Docker from using the last 512 MB, so configuration can always be
saved. For the quota to work, Docker runs without the `CAP_SYS_RESOURCE` privilege.
Containers therefore cannot ask for higher limits than Docker itself has
(`--ulimit rtprio`, very high `nofile`) or for `--cap-add SYS_RESOURCE`. For
real-time priority use `--cap-add SYS_NICE`.

Changes in `/etc` are lost on reboot, except for SSH keys, accounts and similar files
that rpi-image-gen keeps.

## 7.2 storage1 to storage9: optional disks

A disk is recognised by its ext4 label, `STORAGE1` to `STORAGE9`, so its number does
not depend on the port. It is mounted as soon as it appears, and a missing disk does
not delay the boot. To prepare a disk (**this erases it**):

```sh
sudo storage-format 1 /dev/sda    # becomes /mnt/storage1
```

See [storage-format](08-device-commands.md#84-storage-format) for what it refuses to erase.

If a disk is missing, its mount point is an empty directory on the read-only root, so
writes to it fail instead of landing on the system card.

Docker can start before a disk is mounted. A container that uses one must therefore be
started by a systemd service tied to the disk, not by `--restart`:

```ini
[Unit]
BindsTo=mnt-storage1.mount
After=mnt-storage1.mount docker.service
Requires=docker.service

[Service]
ExecStart=/usr/bin/docker run --rm --name db -v /mnt/storage1/db:/data IMAGE
ExecStop=/usr/bin/docker stop db

[Install]
WantedBy=mnt-storage1.mount
```

It starts when the disk is mounted, never starts without it, and stops if the disk
is removed.

> **Warning:** while such a container is stopped, it does not exist, so an app update deletes
> its image along with the old ones (see [6.3](06-updates.md#63-app-updates)). Use such a unit
> only for an image that the device can download again from a registry; otherwise the
> container cannot start after the next app update.

## 7.3 Power cuts

The filesystems recover by themselves at the next boot, but data an app has not
flushed with `fsync` can be lost, up to about the last minute of writes. Databases do
this by default; other apps must do it for data that matters.

Docker's build cache is the exception: Docker does not sync it, and a damaged one stops
Docker from starting. It is therefore deleted before every start of Docker. Images,
containers and volumes are not affected.

## 7.4 Logs and swap

System logs are limited to 64 MB, and each container's to 15 MB. Swap is compressed
and kept in RAM (zram), so it causes no writes to the card.

---
[Contents](../README.md#documentation) · Previous: [6. Updates and rollback](06-updates.md) · Next: [8. Commands on the device](08-device-commands.md)
