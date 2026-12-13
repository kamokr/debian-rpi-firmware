# debian-rpi-firmware

Debian 13 firmware base for Raspberry Pi 4 and 5: read-only root, A/B slots and
Docker, built with [rpi-image-gen](https://github.com/raspberrypi/rpi-image-gen).

**Status: early development.** Tested in QEMU only (Pi 4 image). The Pi 5 image builds but
has not been booted.

## Requirements

A Debian 13 host with:

```sh
sudo apt install autoconf automake autopoint btrfs-progs build-essential cmake \
                 cryptsetup curl dctrl-tools dosfstools dpkg-dev flex gettext git \
                 libtool make mmdebstrap pkgconf podman pv python3 python3-debian \
                 python3-jsonschema python3-pip python3-yaml rsync uidmap \
                 uuid-runtime xz-utils zip
```

On a PC (not arm64), the build also needs `qemu-user-binfmt`, to run arm64 programs.
To run the image in QEMU: `qemu-system-arm device-tree-compiler mtools openssh-client`.

## Build

```sh
./build.sh pi4    # or pi5
```

The first run downloads rpi-image-gen into `data/` and generates a development SSH
key pair there. The finished image is `data/firmware-pi4.img`. `data/` is in `.gitignore`; keep it out of the repository.

## Run in QEMU

Pi 4 image only:

```sh
./run.sh          # boot slot A; "./run.sh b" boots slot B
./ssh.sh          # log in as admin, from another terminal
./run.sh clean    # delete the QEMU disk, to start again from a fresh image
```

After a rebuild, run `./run.sh clean` to use the new image. The guest sees a little
under 1 GB of RAM, like the smallest supported device. To run without a window, set
`DISPLAY_MODE=none`. Other settings:

```sh
CARD_SIZE=16G ./run.sh                       # for a new disk; a power of two
EXTRA_DISKS="disk1.img disk2.img" ./run.sh   # attach image files as USB disks
```

QEMU does not run the Pi's boot firmware, so switching slots with `tryboot` and
automatic rollback can only be tested on a real Pi.

## Disk layout

| Partition | Size | Mode | Contents |
|---|---|---|---|
| bootconfig | 32 MB | read-only | `autoboot.txt`, which selects the slot |
| boot_a, boot_b | 128 MB each | read-only | firmware, kernel |
| system_a, system_b | 1 GB each | read-only (erofs) | OS, Docker engine |
| persistent | rest of the card | read-write (ext4) | `/mnt/storage0` |

## Storage

### storage0: the system card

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

### storage1 to storage9: optional disks

A disk is recognised by its ext4 label, `STORAGE1` to `STORAGE9`, so its number does
not depend on the port. It is mounted as soon as it appears, and a missing disk does
not delay the boot. To prepare a disk (**this erases it**):

```sh
sudo storage-format 1 /dev/sda    # becomes /mnt/storage1
```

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

### Power cuts

The filesystems recover by themselves at the next boot, but data an app has not
flushed with `fsync` can be lost, up to about the last minute of writes. Databases do
this by default; other apps must do it for data that matters.

### Logs and swap

System logs are limited to 64 MB, and each container's to 15 MB. Swap is compressed
and kept in RAM (zram), so it causes no writes to the card.
