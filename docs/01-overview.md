# 1. Overview

[Contents](../README.md#documentation) · Next: [2. Build](02-build.md)

## 1.1 The parts of a device

```
 SD card
 ┌────────────┬──────────────────┬──────────────────┬──────────────────────────────┐
 │ bootconfig │ slot A           │ slot B           │ persistent = /mnt/storage0   │
 │ autoboot   │ boot_a, system_a │ boot_b, system_b │ configuration, Docker's data │
 │ .txt       │ (read-only)      │ (read-only)      │ (read-write, rest of card)   │
 └────────────┴──────────────────┴──────────────────┴──────────────────────────────┘
       │ selects the slot     ▲                ▲                   ▲
       │                      └── system update ┘                  └── app update
```

- **The system** (kernel, Debian, Docker) exists twice, in slot A and slot B. Only one runs;
  the other receives the next system update. Both are read-only.
- **The apps** run in Docker containers. Their images and data are on storage0, which both
  slots share, so a system update does not touch them.
- **The data** of the device and its apps is on storage0, or on optional extra disks,
  `/mnt/storage1` to `/mnt/storage9`. See [7. Storage](07-storage.md).

## 1.2 Disk layout

| Partition | Size | Mode | Contents |
|---|---|---|---|
| bootconfig | 32 MB | read-only | `autoboot.txt`, which selects the slot |
| boot_a, boot_b | 128 MB each | read-only | firmware, kernel |
| system_a, system_b | 1 GB each | read-only (erofs) | OS, Docker engine |
| persistent | rest of the card | read-write (ext4) | `/mnt/storage0` |

## 1.3 Updates

There are two kinds of updates, both signed, and both installed every night from an ordinary
web server:

- **System update** (RAUC bundle, `.raucb`): goes into the slot that is not running. The
  device restarts into it for one trial boot and keeps it only if its health check passes.
- **App update** (`.app` file and image files): replaces the containers while the device keeps
  running. If the new containers do not become healthy, the old ones are started again.

See [6. Updates and rollback](06-updates.md).

## 1.4 The repository

| Path | Contents |
|---|---|
| `build.sh`, `publish.sh`, `update.sh`, `run.sh`, `ssh.sh` | the commands you run, see [the list](../README.md#scripts-on-the-build-computer) |
| `config/` | one directory per product (configuration), `shared/` for settings used by several, `keys/` for the private keys |
| `layer/` | the rpi-image-gen layers of this project: `firmware-base` (storage, quotas, disks, logs), `firmware-slots` (trial boot, health check, rollback), `firmware-update` (system updates), `firmware-app` (containers), and screen layers |
| `lib/` | code shared by the scripts; `containers.py` prepares the containers |
| `build/` | downloads, work files and results; not in git, everything in it can be built again |

---
[Contents](../README.md#documentation) · Next: [2. Build](02-build.md)
