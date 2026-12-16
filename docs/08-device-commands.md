# 8. Commands on the device

[Contents](../README.md#documentation) · Previous: [7. Storage](07-storage.md)

All of them need root, so run them with `sudo`.

| Command | Purpose |
|---|---|
| [firmware-slot](#81-firmware-slot) | show the two system slots and switch between them |
| [firmware-update](#82-firmware-update) | update the system, pause the nightly updates |
| [firmware-app](#83-firmware-app) | show, start and update the containers |
| [storage-format](#84-storage-format) | prepare an optional disk |

## 8.1 firmware-slot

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

## 8.2 firmware-update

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

## 8.3 firmware-app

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

## 8.4 storage-format

```sh
sudo storage-format [--force] <1-9> <device>
```

Formats a disk with ext4, gives it the label `STORAGE<number>` and mounts it as
`/mnt/storage<number>`. **Everything on the disk is lost.** It refuses the system card, a disk
that is in use, and a number that another connected disk already has. It erases a disk that is
not empty only with `--force`.

---
[Contents](../README.md#documentation) · Previous: [7. Storage](07-storage.md)
