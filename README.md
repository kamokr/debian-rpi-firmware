# debian-rpi-firmware

Firmware for devices based on the Raspberry Pi 4 and 5, built on Debian 13 with
[rpi-image-gen](https://github.com/raspberrypi/rpi-image-gen). One repository can hold
several products, each with its own settings, version and updates.

- **Read-only system in two slots (A/B).** An update goes into the unused slot and is kept
  only if it passes a health check. Otherwise the device returns to the old system.
- **Apps in Docker containers**, updated separately from the system. Their images come from a
  registry or from the app's own directory, and are included in the SD card image.
- **Signed updates** from an ordinary web server, installed every night.
- **Data on its own partition**, kept across updates, with support for extra disks.

## Status

**In development, not ready for production.**

| | Raspberry Pi 4 | Raspberry Pi 5 |
|---|---|---|
| Image builds | yes | yes |
| Runs on real hardware | yes, also with a 1024x600 LCD | not tested |
| Updates and rollback | tested, also with power cuts and crashes | not tested |
| Runs in QEMU | yes, without automatic rollback | not supported |

Still missing for production:

- The key that signs updates is an unprotected file on the build computer.
- The development login is in every image: user `admin`, with an SSH key and `sudo` without
  a password.
- There is no secure boot, so someone with access to the SD card can change the system.
- There is no process yet for tracking security fixes, or for writing cards in a factory.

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
Updates need `rauc squashfs-tools`. To run the image in QEMU: `qemu-system-arm device-tree-compiler mtools openssh-client`.

## Build

```sh
./build.sh                # lists the configurations
./build.sh firmware-pi4   # builds one of them
./build.sh all            # builds all of them
```

The first build downloads rpi-image-gen and creates two development keys in `config/keys/`:
one to log in over SSH and one to sign updates. **Back up this directory.** Git ignores it,
and devices in use only accept updates signed with that key.

The results of each build are in `build/<config>/<version>/`:

| File | Use |
|---|---|
| `firmware-pi4-0.6.12.img` | write to an SD card |
| `firmware-pi4-0.6.12.raucb` | signed update of the system |
| `firmware-pi4-0.6.12.app` and `containers/` | signed update of the containers |
| `firmware-pi4-0.6.12.sbom.zst` | list of the Debian packages in the system (SBOM) |
| `compose.yaml` | readable copy of the `.app` file, with the source of each image |

A complete build takes about 1.2 GB. To delete old ones:

```sh
./build.sh firmware-pi4 clean   # or all
```

This keeps the newest complete build and the newest containers, which the other scripts use.
**Copy releases that you want to keep to another place first**: a new build of the same source
is not identical, because it gets the current Debian packages. The keys, the build numbers and
published files on the server are not affected.

### Configurations

Each directory in `config/` with a `config.yaml` is one product:

```
config/
  firmware-pi4/    config.yaml, VERSION, build-number, own files
  firmware-pi5/    ...
  shared/          settings and containers used by several products
  keys/            private keys, not in git
```

To add a product, copy a directory, for example to `config/kiosk`, delete `build-number` in
it and run `./build.sh kiosk`. The directory name (lowercase letters, digits and `-`)
becomes the name of the image, the hostname, and the identity for updates: a `kiosk` device
refuses updates for `firmware-pi4`. **Do not rename a configuration that is in use.**

`config.yaml` selects the board, extra layers such as the screen, and the containers. It
includes `shared/common.yaml` and can override any of its settings. All paths in it start in
`config/`. You can add more shared files and include several:

```yaml
include:
  - shared/common.yaml
  - shared/kiosk-screen.yaml
```

After a change in `shared/`, build and publish all products that use it.

### Version numbers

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
BUILD_NUMBER=40 ./build.sh firmware-pi4
```

### Containers

Containers are described by normal Docker Compose files, with one or more services each.
`config.yaml` lists them, each with a name (`a-z`, `0-9` and `_`). An entry is either a
Compose file, whose images come from a registry, or the directory of an
[app with its own images](#apps-with-their-own-images):

```yaml
containers:
  web: shared/containers/web.yaml
  kiosk: ../../kiosk-app          # a directory next to this repository
```

```yaml
# config/shared/containers/web.yaml
services:
  web:
    image: registry.example.com/web:1
    restart: unless-stopped
    ports: ["80:8080"]
    healthcheck: ...
```

Containers listed in an included file are inherited. To replace one, use the same name; to
leave it out, give it an empty value: `web: ""`.

The build downloads the current image of each container and puts it into the SD card image
and into the update. Devices therefore need no registry, and no internet on the first boot.

- **Update a container:** build again. A tag like `web:1` gives the newest image with that
  tag; to stay on one image, add its digest (`web:1@sha256:...`).
- **Add or remove a container:** change `config.yaml`, then build again.
- **Build only the containers**, in seconds instead of minutes:
  `./build.sh firmware-pi4 containers`.

For a private registry, run `podman login` first.

Only the Compose file and the images reach the device. The build therefore refuses `build:`,
`env_file:` and mounts of files next to the Compose file. Put such files into the image.

#### Apps with their own images

An app can be developed and built in its own directory, outside this repository. This build
system only needs two things in it:

```
kiosk-app/
  docker-compose.yml          or compose.yaml
  kiosk-arm64.tar.gz          the images, saved with "podman save" or "docker save"
  Dockerfile, build.sh, ...   not used here
```

```sh
podman build --format docker --platform linux/arm64 -t docker.io/library/kiosk:1.0 .
podman save --format docker-archive docker.io/library/kiosk:1.0 | gzip > kiosk-arm64.tar.gz
```

**`build.sh` here does not build the app.** After a change, first build the app in its
directory, then run `./build.sh <config>` to make the update.

The name in `image:` must be the one the image was saved with (`kiosk:1.0`); the build stops
if they differ. There can be several images, each as `.tar` or `.tar.gz`, saved as a
docker-archive or as an OCI archive (`podman save --format oci-archive`,
`docker buildx build --output type=oci`); an OCI archive may hold images for several
processors. Files for other processors are ignored. Images that are not in the directory,
such as a database, are downloaded as usual; with `pull_policy: never` the build stops
instead.

**Podman drops a Dockerfile's `HEALTHCHECK`** if the image is built with `--format oci`, and
also if an image built with `--format docker` is saved with `--format oci-archive`. With
Podman, build with `--format docker` and save with `--format docker-archive`, or put the
health check into the Compose file, where it always works. The build warns about every
service that has no health check.

Service names must be unique across all apps of a configuration, so prefer `kiosk` to `app`.

#### On the device

All containers of a configuration are updated together, as one version, but only those that
changed are restarted. A device keeps its last containers if a configuration no longer
lists any.

#### How the containers reach the device

The build uses Podman, the device uses Docker. In between, every image travels as a plain
file that any version of either can load.

**Build** (`lib/containers.py`, then `build.sh`):

1. **One Compose file per entry.** Each entry under `containers:`, including inherited ones,
   gives one Compose file: the file itself, or the single Compose file in an app's
   directory. An app's saved images can be docker-archive files (`docker save`, or
   `podman save --format docker-archive`) or OCI archives; from an OCI archive with images
   for several processors, only the arm64 one is used.
2. **One Compose file for the device.** The entries' files are merged into one. Volumes and
   networks may appear in several files if they are identical, so containers can share them;
   a service may not.
3. **Images into Podman.** An image from a registry is pulled for `linux/arm64`: the
   registry's index lists one manifest per platform, and only the arm64 one's compressed
   layers are downloaded. An app's saved image is loaded into a separate, temporary store,
   so that it does not replace an image of the same name on the build computer.
4. **Images saved again, all the same way.** Each image is renamed to
   `firmware.local/<name>:<first 12 characters of its ID>`. The ID is the checksum of the
   image's configuration, so the name changes with the content and a new version never
   replaces an image the old one still uses. The image is saved as a docker-archive:
   `manifest.json`, the image configuration and one uncompressed tar per layer. That tar is
   compressed with gzip, without file name or time, so the same image always gives the same
   file, and named after its SHA-256: `containers/<sha256>.tar.gz`. Registry indexes,
   compressed layers and digests are not kept; `compose.yaml` keeps the source as a note.
5. **`compose.yaml`.** It lists each image with its name, the checksum of its file and its
   source (`x-app-images`), and points every service to its renamed image with
   `pull_policy: never`, so the device never asks a registry.
6. **The `.app` file.** `compose.yaml`, signed with `openssl cms` (CMS in DER form). The
   images are not signed themselves, but their checksums are in the signed file.
7. **The SD card image** gets the `.app` file and `containers/` in
   `/mnt/storage0/firmware/app/preload/`. `./build.sh <config> containers` skips this step.

**First boot:**

1. Docker starts with the `overlay2` storage driver. Its data, `/var/lib/docker`, is on
   storage0 and shared by both slots.
2. `firmware-app start` finds no installed app and installs the one in `preload/`: it checks
   the signature and the configuration name, checks each image file against its checksum and
   runs `docker load` on it where it is.
3. `docker load` checks each layer against the image configuration and unpacks it into
   `/var/lib/docker/overlay2/`, skipping layers it already has. From here on the image
   exists only in Docker's own storage, which depends on the Docker version but is never
   copied anywhere.
4. `docker compose up --wait` starts the containers. When they run, or are healthy if they
   have a `healthcheck`, the file is saved as `/mnt/storage0/firmware/app/compose.yaml`,
   `preload/` is deleted and unused images are removed. Later boots only start the containers
   again.

**Update** (nightly from the server, or with `./update.sh <address> <config> containers`):

1. The device gets the `.app` file, from `<server>/<config>/<version>/` or from the upload
   over SSH, and checks it like on the first boot.
2. It loads only the images it does not have, by name. An unchanged image is not even
   downloaded; a changed image is downloaded whole, even if only one layer changed.
3. `docker compose up --wait` with the new file restarts only the containers that changed.
   If they do not become healthy, the old file is started again; its images are still there.
   See [Containers on the device](#containers-on-the-device).

A system update does not touch the containers: the new system finds Docker's data as the old
one left it. A system with a different way of storing images, such as an older build that
used containerd's image store, cannot see them; see [Health check](#health-check).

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
sudo dd if=build/firmware-pi4/<version>/firmware-pi4-<version>.img of=/dev/sdX bs=4M oflag=direct conv=fsync status=progress
```

`oflag=direct` bypasses the write cache, so the progress shows what was really written.
When `dd` finishes, the data is on the card and it can be removed. Raspberry Pi Imager
can write the image too, with *Use custom*; do not apply its OS customisation settings.

Put the card in the Pi and turn it on. The wired port gets its address by DHCP:

```sh
ssh -i config/keys/id_ed25519 admin@<address>
```

### Screen

`config/firmware-pi4/config.yaml` includes the layer
`waveshare-7inch-HDMI-LCD-C-1024x600`. It is for the [Waveshare 7inch HDMI LCD (C)](https://www.waveshare.com/wiki/7inch_HDMI_LCD_%28C%29)
and sets a fixed mode on both HDMI ports. **Remove it if the device has a different screen.**

This panel only offers a mode with odd horizontal timings. The Pi 4 cannot show such a mode,
so the picture disappears when Linux loads its HDMI driver. `dmesg` then shows
`Cannot find any crtc or sizes`. The layer has two settings:

- `hdmi_cvt` in `config.txt`, for the first messages. The Linux driver ignores it.
- `video=` on the kernel command line, for everything after that. It asks for 59 Hz on
  purpose: with 60 Hz the kernel would pick the panel's own unusable mode again.

#### Hide the bootloader screen

Before `config.txt` is read, the Pi's bootloader can show a screen of its own, with a logo and
white text. Its resolution cannot be set, and it looks bad on this panel. `HDMI_DELAY=30` hides
it for the first 30 seconds instead of 5; fatal errors are still shown at once. The setting is
stored on the board, not on the SD card, so **do this once for every Pi**. Updates do not change it.

Do not use `rpi-eeprom-config --edit` or `--apply` on the device: they leave the new bootloader in
the boot partition of a slot, where the Pi may not find it. Use a spare card instead.

1. On the Pi, make a bootloader image from the current settings plus the new one:

   ```sh
   cd /tmp
   sudo rpi-eeprom-config | grep -v '^HDMI_DELAY=' > boot.conf
   printf '\n[all]\nHDMI_DELAY=30\n' >> boot.conf
   rpi-eeprom-config --config boot.conf --out pieeprom.bin \
       /usr/lib/firmware/raspberrypi/bootloader-2711/latest/pieeprom-2026-10-30.bin
   rpi-eeprom-digest -i pieeprom.bin -o pieeprom.sig
   rpi-eeprom-config pieeprom.bin    # check: shows the settings, with HDMI_DELAY=30
   ```

2. On the build computer, copy both files from the Pi:

   ```sh
   scp -i config/keys/id_ed25519 'admin@<address>:/tmp/pieeprom.*' .
   ```

3. Write the *SD Card Boot* bootloader card [as above](#run-on-a-real-pi), then replace
   `pieeprom.bin` and `pieeprom.sig` on it with these two files. Always replace both: the
   second is the checksum of the first.
4. Boot the Pi from that card. When the green LED blinks steadily, turn the Pi off and put its
   own card back. `sudo rpi-eeprom-config` now shows `HDMI_DELAY=30`.

If a network install screen still appears after power-on, repeat this with
`NET_INSTALL_AT_POWER_ON=0` as another line at the end of `boot.conf`. The default settings turn
that screen on.

## Run in QEMU

Only for configurations with a Pi 4:

```sh
./run.sh firmware-pi4          # boot the default slot; add "a" or "b" to choose one
./run.sh firmware-pi4 try      # boot the other slot for a trial
./ssh.sh                       # log in as admin, from another terminal
./run.sh firmware-pi4 reset    # delete the virtual SD card, to start from a fresh image
```

The virtual SD card is made from the newest image. After a rebuild, run `reset` to use the new
one. The guest sees a little under 1 GB of RAM, like the smallest supported device. Settings:

```sh
DISPLAY_MODE=none ./run.sh firmware-pi4                   # without a window
SSH_PORT=2223 ./run.sh firmware-pi4                       # set it for ssh.sh too; default 2222
CARD_SIZE=16G ./run.sh firmware-pi4                       # for a new disk; a power of two
EXTRA_DISKS="disk1.img disk2.img" ./run.sh firmware-pi4   # attach image files as USB disks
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

There are two kinds of updates, both signed: the **system** (RAUC bundle, A/B slots) and
the **containers**. Devices look for them every night on the server set in
`config/shared/common.yaml`: for the system between 03:00 and 04:00, for the containers
between 04:30 and 05:30.

To publish the newest system and the newest containers:

```sh
./publish.sh firmware-pi4   # or all
```

**Devices in use install them during the next night**, so test a build first, for example
with `update.sh`. The script uploads over SSH with rsync and then checks that the web server
delivers the files:

```
firmware-pi4/latest                              the current versions
firmware-pi4/0.6.12/firmware-pi4-0.6.12.raucb
firmware-pi4/0.6.14/firmware-pi4-0.6.14.app
firmware-pi4/0.6.14/containers/
```

The upload address is in `config/publish-target`, which git ignores. It is the directory
behind `fwupdate.server`:

```sh
echo user@example.com:/var/www/firmware > config/publish-target
```

`latest` is uploaded last, so that devices never look for a file that is not there yet. It
is not signed, because devices verify the update itself and refuse older ones. Old versions
stay on the server; delete them by hand, but not on the day of a new release, because a
device may still be downloading one.

With `./publish.sh firmware-pi4 prepare`, the files are only collected in `build/publish/`.

Any web server will do, if it supports range requests. To use another server for a single
device, write its address to `/mnt/storage0/config/update-server`. To check at once, run
[`sudo firmware-update check`](#firmware-update) or [`sudo firmware-app check`](#firmware-app).

**The generated signing key is for development only.** Anyone who has it can install
software on all devices that trust it.

### System

The device installs the update into the slot that is not in use and restarts into it for
**one trial boot**. If the new system passes its health check, its slot becomes the
default. Otherwise the device returns to the old system:

| Problem during the trial | What brings the old system back |
|---|---|
| Power cut, crash or any restart | the bootloader uses the trial setting only once |
| Health check fails | the device restarts at once |
| Boot gets stuck | time limit of 5 minutes |
| System freezes | hardware watchdog: 90 s until systemd runs, then 15 s |

After three failed trials a version is not tried again. Devices refuse bundles that are
older than the running system, for another configuration, or not signed with the right key.

To install the newest build on a device over SSH, without a server:

```sh
./update.sh <address> firmware-pi4               # system and containers
./update.sh <address> firmware-pi4 system        # only the system
./update.sh <address> firmware-pi4 containers    # only the containers, no restart
```

To go back to the previous version, pause the nightly updates first, or the device installs
the newest version again the next night:

```sh
sudo firmware-update hold
sudo firmware-slot try       # restarts into the other slot
```

The other system becomes the default as soon as it passes its health check, usually within a
minute. See [firmware-slot](#firmware-slot) and [firmware-update](#firmware-update) for
details.

### Containers on the device

The device downloads only images it does not have yet, checks them against the signed file,
and loads them while the old version keeps running. Then it switches. If the containers are
not healthy within 2 minutes, it starts the old version again; after three failed attempts
it stops trying. Without a `healthcheck`, a container counts as healthy as soon as it runs.

Named volumes are kept across updates. The command for the containers is
[firmware-app](#firmware-app).

### Health check

It checks that storage0 is writable, that Docker answers and that the installed app is
healthy. If the router answered before the update, it must answer in the new system too; a
device that was offline can still update. To add a check that does not fit into the app's
`healthcheck`, use a service:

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

Docker stores images with the `overlay2` driver, not in containerd's image store, so
that each image is written to the card once. Systems built before this change used
containerd's store: their images are not visible to the new system, so **write a new card
for such a device instead of updating it**.

## Commands on the device

All of them need root, so run them with `sudo`.

| Command | Purpose |
|---|---|
| [firmware-slot](#firmware-slot) | show the two system slots and switch between them |
| [firmware-update](#firmware-update) | update the system, pause the nightly updates |
| [firmware-app](#firmware-app) | show, start and update the containers |
| [storage-format](#storage-format) | prepare an optional disk |

### firmware-slot

The system exists twice, in slot a and slot b. The **default** slot starts after every normal
restart. The other one can only be started for a **trial**. The device does the steps of a
trial by itself, so `confirm` and `rollback` are rarely needed by hand.

| Command | Effect |
|---|---|
| `firmware-slot status` | Shows the slots, the version and whether updates are on hold. |
| `firmware-slot try` | Restarts into the other slot for a trial. |
| `firmware-slot confirm` | Ends a trial: keeps the running slot as the new default. |
| `firmware-slot rollback` | Ends a trial: restarts into the previous slot. |

**status** prints, for example:

```
running: b                  the slot in use now
default: b                  the slot that starts after a normal restart
trial:   no                 yes: the running slot is not the default yet
version: 0.6.17+46e85f9     version of the running system and its source commit
updates: automatic          or: on hold since <date>
```

**try** restarts the device at once. If the other system passes its health check, it
**becomes the default**: `try` is a real switch, not a preview. To return, run `try` again.
It refuses if the other slot holds no complete system, for example after an interrupted
update, or if the running slot is itself on trial. It also notes whether the network works
now, because the health check then requires it in the other system.

**confirm** is what the device runs when all health checks have passed. Run by hand, it
**does not wait for the checks**: the slot becomes the default immediately, and the device no
longer returns to the old system by itself. Use it only to keep a system although you know
that a check will fail, for example because the network cable was removed on purpose.

**rollback** is what the device runs when a health check fails or the trial takes longer than
5 minutes. Run by hand, it ends a trial early and restarts into the previous slot, which is
still the default. Any other restart during a trial has the same effect. If `firmware-update
check` installed the version, the device tries it again the next night, up to three times in
all. To prevent that, use `firmware-update hold`.

Without a trial, `confirm` and `rollback` change nothing and say so. A trial usually ends less
than a minute after the boot. After that, use `try`, not `rollback`, to get back to the other
system. To see how a trial ended, look at the log of the boot it ran in:

```sh
sudo journalctl -b -u firmware-health -u firmware-app -u firmware-confirm -u firmware-rollback
```

### firmware-update

| Command | Effect |
|---|---|
| `firmware-update check` | Installs the newest system from the update server, if it is newer. |
| `firmware-update install <source>` | Installs a certain `.raucb` file, from a path or an http(s) address. |
| `firmware-update hold` | Pauses the nightly updates of the system and the containers. |
| `firmware-update resume` | Allows the nightly updates again. |

**check** is what runs every night. It installs a newer version into the other slot and
**restarts the device** for a trial. After three failed attempts it gives up that version.

**install** also restarts the device for a trial. It accepts the running version again, but no
older one. It ignores the number of failed attempts, so it can retry a version that `check`
has given up.

**hold** stays in force across restarts and slot switches until `resume`. `check` and `install`
still work by hand. **A device on hold gets no security updates**, and the hold does not end
by itself. Systems before 0.6.16 ignore it.

`check` and `install` refuse to run while the system is on trial, because they would overwrite
the old system, which the device needs for a rollback.

### firmware-app

| Command | Effect |
|---|---|
| `firmware-app status` | Shows the installed version and its containers. |
| `firmware-app start` | Starts the installed containers and waits until they are healthy. |
| `firmware-app check` | Installs the newest containers from the update server, if they are newer. |
| `firmware-app install <source>` | Installs a certain `.app` file, from a path or an http(s) address. |

**start** runs at every boot. On the first boot it installs the containers that came with the
SD card image. Run it by hand to start containers that were stopped.

**check** is what runs every night. After three failed attempts it gives up a version.

**install** expects the directory `containers/` of the same build next to the `.app` file. It
accepts the installed version again, but no older one, and ignores the number of failed
attempts.

`check` and `install` do not restart the device, and they refuse to run while the system is on
trial. If the new containers do not become healthy, they start the old ones again.

### storage-format

```sh
sudo storage-format [--force] <1-9> <device>
```

Formats a disk with ext4, gives it the label `STORAGE<number>` and mounts it as
`/mnt/storage<number>`. **Everything on the disk is lost.** It refuses the system card, a disk
that is in use, and a number that another connected disk already has. It erases a disk that is
not empty only with `--force`.

## Scripts on the build computer

| Script | Purpose |
|---|---|
| `./build.sh` | List the configurations. |
| `./build.sh <config> [containers or clean]` | [Build](#build) images and updates, or only the containers, or delete old builds. |
| `./publish.sh <config> [prepare]` | [Upload](#updates-and-rollback) the newest updates to the server, or only collect the files. |
| `./update.sh <address> <config> [system]` | Install the newest build on a device [over SSH](#system). `containers` instead of `system` installs only those. |
| `./run.sh <config> [a, b, try or reset]` | Run the newest image [in QEMU](#run-in-qemu). |
| `./ssh.sh [command]` | Log in to QEMU, or run a command there. |

`build.sh` and `publish.sh` also accept `all` instead of a configuration.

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

See [storage-format](#storage-format) for what it refuses to erase.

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
