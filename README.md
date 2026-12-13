# debian-rpi-firmware

Debian 13 firmware base for Raspberry Pi 4 and 5: read-only root, A/B slots and
Docker, built with [rpi-image-gen](https://github.com/raspberrypi/rpi-image-gen).

**Status: early development.**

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
`DISPLAY_MODE=none`.

QEMU does not run the Pi's boot firmware, so switching slots with `tryboot` and
automatic rollback can only be tested on a real Pi.

## Disk layout

| Partition | Size | Mode | Contents |
|---|---|---|---|
| bootconfig | 32 MB | slot switch only | `autoboot.txt` |
| boot_a, boot_b | 128 MB each | read-only | firmware, kernel |
| system_a, system_b | 1 GB each | read-only (erofs) | OS, Docker engine |
| persistent | 4 GB | read-write (ext4) | `/mnt/storage0`: configuration, Docker data, `/var` |
