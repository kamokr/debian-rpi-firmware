# 6. Updates and rollback

[Contents](../README.md#documentation) · Previous: [5. Run on a real Pi](05-real-pi.md) · Next: [7. Storage](07-storage.md)

There are two kinds of updates, both signed: the **system** (RAUC bundle, A/B slots) and
the **containers**. Devices look for them every night on the server set in
`config/shared/common.yaml`: for the system between 03:00 and 04:00, for the containers
between 04:30 and 05:30.

**The generated signing key is for development only.** Anyone who has it can install
software on all devices that trust it.

## 6.1 Publishing

To publish the newest system and the newest containers:

```sh
./publish.sh example-firmware-pi4   # or all
```

**Devices in use install them during the next night**, so test a build first, for example
with `update.sh`. The script uploads over SSH with rsync and then checks that the web server
delivers the files:

```
example-firmware-pi4/latest                                      the current versions
example-firmware-pi4/0.6.12/example-firmware-pi4-0.6.12.raucb
example-firmware-pi4/0.6.14/example-firmware-pi4-0.6.14.app
example-firmware-pi4/0.6.14/containers/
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

With `./publish.sh example-firmware-pi4 prepare`, the files are only collected in
`build/publish/`.

Any web server will do, if it supports range requests. To use another server for a single
device, write its address to `/mnt/storage0/config/update-server`. To check at once, run
[`sudo firmware-update check`](08-device-commands.md#82-firmware-update) or
[`sudo firmware-app check`](08-device-commands.md#83-firmware-app).

## 6.2 System updates

The device installs the update into the slot that is not in use and restarts into it for
**one trial boot**. If the new system passes its [health check](#64-health-check), its slot
becomes the default. Otherwise the device returns to the old system:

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
./update.sh <address> example-firmware-pi4               # system and containers
./update.sh <address> example-firmware-pi4 system        # only the system
./update.sh <address> example-firmware-pi4 containers    # only the containers, no restart
```

To go back to the previous version, pause the nightly updates first, or the device installs
the newest version again the next night:

```sh
sudo firmware-update hold
sudo firmware-slot try       # restarts into the other slot
```

The other system becomes the default as soon as it passes its health check, usually within a
minute. See [firmware-slot](08-device-commands.md#81-firmware-slot) and
[firmware-update](08-device-commands.md#82-firmware-update) for details.

## 6.3 App updates

The device downloads only images it does not have yet, checks them against the signed file,
and loads them while the old version keeps running. Then it switches. If the containers are
not healthy within 2 minutes, it starts the old version again; after three failed attempts
it stops trying. Without a `healthcheck`, a container counts as healthy as soon as it runs;
see [4.3 Health checks](04-apps.md#43-health-checks).

**Old images are removed** after every successful update (`docker image prune --all`):
every image that no container uses is deleted. Until the switch, the images of both versions
are on the card, so an update needs free space for the changed images twice. Docker's quota
keeps 512 MB of storage0 free in any case, so an update that does not fit fails instead of
filling the card. After a failed update, the new images stay until the next successful one;
further attempts at the same version reuse them.

> **Warning:** the cleanup deletes the image of **every** container that does not exist at
> that moment, not only the app's. A container started outside the app's Compose file, for
> example by a systemd unit with `docker run --rm` (see
> [7.2](07-storage.md#72-storage1-to-storage9-optional-disks)), loses its image if an update
> runs while it is stopped, and the device has no registry to get it back from. Keep all
> containers in the app's Compose files.

Named volumes are kept across updates, also those of services that no longer exist: their
data is never deleted automatically. Remove such a volume by hand with `docker volume rm`.
The command for the containers is
[firmware-app](08-device-commands.md#83-firmware-app). How the files travel is described in
[4.4](04-apps.md#44-how-the-containers-reach-the-device).

## 6.4 Health check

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

After the trial, a failed check is only logged.

## 6.5 Compatibility between versions

A new version must be able to share Docker's data and `/mnt/storage0` with the old one,
because a rollback does not undo changes made there.

Docker stores images with the `overlay2` driver, not in containerd's image store, so
that each image is written to the card once. Systems built before this change used
containerd's store: their images are not visible to the new system, so **write a new card
for such a device instead of updating it**.

---
[Contents](../README.md#documentation) · Previous: [5. Run on a real Pi](05-real-pi.md) · Next: [7. Storage](07-storage.md)
