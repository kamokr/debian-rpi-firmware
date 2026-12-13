# debian-rpi-firmware

Debian 13 firmware base for Raspberry Pi 4 and 5: read-only root, A/B slots and
Docker, built with [rpi-image-gen](https://github.com/raspberrypi/rpi-image-gen).

**Status: early development.** The Pi 4 image boots in QEMU and on a real Pi 4. The Pi 5
image builds but has not been booted.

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

## Run on a real Pi

**Update the Pi's bootloader first.** A/B slots need a recent one, and the image does not
update it. With an old bootloader the Pi restarts in a loop, after the message
`/dev/mmcblk0p0 is invalid for boot mode 1`. In Raspberry Pi Imager, write
*Misc utility images > Bootloader > SD Card Boot* to a spare card and boot the Pi from it
once. The version 2026-10-30 is known to work on a Pi 4.

Then write the image to an SD card of 8 GB or more. Find the card's device name with
`lsblk`, by its size and model. On WSL 2, first attach the card reader as described in
[USB.md](USB.md).

```sh
lsblk -o NAME,SIZE,MODEL,TRAN,MOUNTPOINTS
```

**The next command erases the device given in `of=`, so check the name twice.** Replace
`/dev/sdX` with the whole card (`/dev/sdb`, `/dev/mmcblk0`), not a partition (`/dev/sdb1`,
`/dev/mmcblk0p1`):

```sh
sudo umount /dev/sdX?*    # "not mounted" errors are fine
sudo dd if=data/firmware-pi4.img of=/dev/sdX bs=4M oflag=direct conv=fsync status=progress
```

`oflag=direct` bypasses the write cache, so the progress shows what was really written.
When `dd` finishes, the data is on the card and it can be removed. Raspberry Pi Imager
can write the image too, with *Use custom*; do not apply its OS customisation settings.

Put the card in the Pi and turn it on. The wired port gets its address by DHCP:

```sh
ssh -i data/id_ed25519 admin@<address>
```

### Screen

`config/firmware-pi4.yaml` includes the layer `lcd-1024x600`, which sets a fixed mode on
both HDMI ports. **Remove it if the device has a different screen.**

It is needed for panels that only offer a mode with odd horizontal timings. The Pi 4 cannot
show such a mode, so the picture disappears when Linux loads its HDMI driver. `dmesg` then
shows `Cannot find any crtc or sizes`. The layer has two settings:

- `hdmi_cvt` in `config.txt`, for the first messages. The Linux driver ignores it.
- `video=` on the kernel command line, for everything after that. It asks for 59 Hz on
  purpose: with 60 Hz the kernel would pick the panel's own unusable mode again.

## Run in QEMU

Pi 4 image only:

```sh
./run.sh          # boot the default slot; "./run.sh b" boots slot B
./run.sh try      # boot the other slot for a trial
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

QEMU does not run the Pi's boot firmware and has no usable watchdog, so automatic
rollback can only be tested on a real Pi.

## Disk layout

| Partition | Size | Mode | Contents |
|---|---|---|---|
| bootconfig | 32 MB | read-only | `autoboot.txt`, which selects the slot |
| boot_a, boot_b | 128 MB each | read-only | firmware, kernel |
| system_a, system_b | 1 GB each | read-only (erofs) | OS, Docker engine |
| persistent | rest of the card | read-write (ext4) | `/mnt/storage0` |

## Updates and rollback

To install a new build on a running device, from the host:

```sh
./update.sh <address>    # add pi5 for the Pi 5 image
```

It writes the system to the slot that is not in use, checks the copy and restarts the
device into it for **one trial boot**. If the new system passes its health check, its slot
becomes the default. Otherwise the device returns to the old system:

| Problem during the trial | What brings the old system back |
|---|---|
| Power cut, crash or any restart | the bootloader uses the trial setting only once |
| Health check fails | the device restarts at once |
| Boot gets stuck | time limit of 5 minutes |
| System freezes | hardware watchdog: 90 s until systemd runs, then 15 s |

`update.sh` is for development: it does not check signatures and needs the SSH key.

On the device, `sudo firmware-slot status` shows the running and the default slot, and
`sudo firmware-slot try` starts a trial of the other slot, for example to go back to the
previous version.

### Health check

It checks that storage0 is writable and that Docker answers. The network is not checked,
so that an offline device can keep an update. Add a check for your app as a service:

```ini
[Unit]
After=docker.service
Before=boot-complete.target
OnFailure=firmware-rollback.service

[Service]
Type=oneshot
ExecStart=/usr/libexec/my-app-check

[Install]
RequiredBy=boot-complete.target
```

After the trial, a failed check is only logged. A new version must be able to share
Docker's data and `/mnt/storage0` with the old one, because a rollback does not undo
changes made there.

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

Docker's build cache is the exception: Docker does not sync it, and a damaged one stops
Docker from starting. It is therefore deleted before every start of Docker. Images,
containers and volumes are not affected.

### Logs and swap

System logs are limited to 64 MB, and each container's to 15 MB. Swap is compressed
and kept in RAM (zram), so it causes no writes to the card.
