# 2. Build

[Contents](../README.md#documentation) · Previous: [1. Overview](01-overview.md) · Next: [3. Run in QEMU](03-qemu.md)

## 2.1 Requirements

A Debian 13 host with:

```sh
sudo apt install autoconf automake autopoint btrfs-progs build-essential cmake \
                 cryptsetup curl dctrl-tools dosfstools dpkg-dev flex gettext git \
                 libtool make mmdebstrap pkgconf podman pv python3 python3-debian \
                 python3-jsonschema python3-pip python3-yaml rsync uidmap \
                 uuid-runtime xz-utils zip
```

On a PC (not arm64), the build also needs `qemu-user-binfmt`, to run arm64 programs.
Updates need `rauc squashfs-tools`. To run the image in QEMU:
`qemu-system-arm device-tree-compiler mtools openssh-client`.

## 2.2 Building

```sh
./build.sh                          # lists the configurations
./build.sh example-firmware-pi4     # builds one of them
./build.sh all                      # builds all of them
./build.sh example-firmware-pi4 containers   # only the containers, in seconds
```

The first build downloads rpi-image-gen and creates two development keys in `config/keys/`:
one to log in over SSH and one to sign updates. **Back up this directory.** Git ignores it,
and devices in use only accept updates signed with that key.

The results of each build are in `build/<config>/<version>/`:

| File | Use |
|---|---|
| `example-firmware-pi4-0.6.12.img` | write to an SD card |
| `example-firmware-pi4-0.6.12.raucb` | signed update of the system |
| `example-firmware-pi4-0.6.12.app` and `containers/` | signed update of the containers |
| `example-firmware-pi4-0.6.12.sbom.zst` | list of the Debian packages in the system (SBOM) |
| `compose.yaml` | readable copy of the `.app` file, with the source of each image |

A complete build takes about 1.2 GB. To delete old ones:

```sh
./build.sh example-firmware-pi4 clean   # or all
```

This keeps the newest complete build and the newest containers, which the other scripts use.
**Copy releases that you want to keep to another place first**: a new build of the same source
is not identical, because it gets the current Debian packages. The keys, the build numbers and
published files on the server are not affected.

## 2.3 Configurations

Each directory in `config/` with a `config.yaml` is one product:

```
config/
  example-firmware-pi4/   config.yaml, VERSION, build-number, own files
  example-firmware-pi5/   ...
  shared/                 settings and containers used by several products
  keys/                   private keys, not in git
```

To add a product, copy a directory, for example to `config/kiosk`, delete `build-number` in
it and run `./build.sh kiosk`. The directory name (lowercase letters, digits and `-`)
becomes the name of the image, the hostname, and the identity for updates: a `kiosk` device
refuses updates for `example-firmware-pi4`. **Do not rename a configuration that is in use.**

`config.yaml` is an rpi-image-gen configuration, not a Compose file. It selects the board,
extra layers such as the screen, and the containers (see [4. Apps](04-apps.md)). It
includes `shared/common.yaml` and can override any of its settings. All paths in it start in
`config/`. You can add more shared files and include several:

```yaml
include:
  - shared/common.yaml
  - shared/kiosk-screen.yaml
```

After a change in `shared/`, build and publish all products that use it.

## 2.4 Version numbers

Each product has its own version: the number in its file `VERSION`, with two or three parts,
followed by its build number:

| `VERSION` | Version of build 12 |
|---|---|
| `0.6` | `0.6.12` |
| `0.6.0` | `0.6.0-12` |

Every build gets the next number, so devices accept every new build as newer. Change `VERSION`
by hand for a new release; it must never go down. When you change from two to three parts,
raise the first or second part as well, for example from `0.6` to `0.7.0`: `0.6.1-13` would
be older than `0.6.12`.

The last build number is in `build-number` next to it, which git ignores. If it is lost, or
if you build on another computer, set the number yourself, higher than any before:

```sh
BUILD_NUMBER=40 ./build.sh example-firmware-pi4
```

---
[Contents](../README.md#documentation) · Previous: [1. Overview](01-overview.md) · Next: [3. Run in QEMU](03-qemu.md)
