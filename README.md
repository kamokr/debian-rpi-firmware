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

## Quick start

On a Debian 13 computer, after installing the [requirements](docs/02-build.md#21-requirements):

```sh
./build.sh                          # lists the configurations
./build.sh example-firmware-pi4     # builds one: SD card image and updates
./run.sh example-firmware-pi4       # boots it in QEMU
./ssh.sh                            # logs in to it, from another terminal
```

To run it on a Pi, [write the image to an SD card](docs/05-real-pi.md). The first build creates
the keys in `config/keys/`: **back up this directory**, because devices only accept updates
signed with its key.

## Documentation

| Chapter | Contents |
|---|---|
| [1. Overview](docs/01-overview.md) | how the parts fit together: slots, storage, updates, the repository |
| [2. Build](docs/02-build.md) | requirements, building, configurations, version numbers |
| [3. Run in QEMU](docs/03-qemu.md) | testing an image without a Pi |
| [4. Apps](docs/04-apps.md) | adding containers, apps with their own images, health checks, image formats |
| [5. Run on a real Pi](docs/05-real-pi.md) | bootloader, writing the SD card, screen |
| [6. Updates and rollback](docs/06-updates.md) | publishing, system and app updates, the trial boot |
| [7. Storage](docs/07-storage.md) | the data partition, extra disks, power cuts, logs |
| [8. Commands on the device](docs/08-device-commands.md) | `firmware-slot`, `firmware-update`, `firmware-app`, `storage-format` |

## Scripts on the build computer

| Script | Purpose |
|---|---|
| `./build.sh` | List the configurations. |
| `./build.sh <config> [containers or clean]` | [Build](docs/02-build.md) images and updates, or only the containers, or delete old builds. |
| `./publish.sh <config> [prepare]` | [Upload](docs/06-updates.md#61-publishing) the newest updates to the server, or only collect the files. |
| `./update.sh <address> <config> [system]` | Install the newest build on a device [over SSH](docs/06-updates.md#62-system-updates). `containers` instead of `system` installs only those. |
| `./run.sh <config> [a, b, try or reset]` | Run the newest image [in QEMU](docs/03-qemu.md). |
| `./ssh.sh [command]` | Log in to QEMU, or run a command there. |

`build.sh` and `publish.sh` also accept `all` instead of a configuration.
