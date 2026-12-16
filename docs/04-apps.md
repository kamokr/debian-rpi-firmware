# 4. Apps

[Contents](../README.md#documentation) · Previous: [3. Run in QEMU](03-qemu.md) · Next: [5. Run on a real Pi](05-real-pi.md)

## 4.1 Containers in a configuration

Containers are described by normal Docker Compose files, with one or more services each.
`config.yaml` lists them, each with a name (`a-z`, `0-9` and `_`). An entry is either a
Compose file, whose images come from a registry, or the directory of an
[app with its own images](#42-apps-with-their-own-images):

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
  `./build.sh example-firmware-pi4 containers`.

For a private registry, run `podman login` first.

Only the Compose file and the images reach the device. The build therefore refuses `build:`,
`env_file:` and mounts of files next to the Compose file. Put such files into the image.

All containers of a configuration are updated together, as one version, but only those that
changed are restarted. A device keeps its last containers if a configuration no longer
lists any.

## 4.2 Apps with their own images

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

Service names must be unique across all apps of a configuration, so prefer `kiosk` to `app`.

## 4.3 Health checks

The device decides with health checks whether new containers work: after an
[app update](06-updates.md#63-app-updates), and at every boot, where a failure during a
system update's trial boot sends the device back to the old system. The containers must run,
and those with a health check must be healthy, within 2 minutes. **Without a `healthcheck`, a
container counts as healthy as soon as it runs.** The build warns about every service that has
none.

A health check can come from the image (`HEALTHCHECK` in the Dockerfile) or from the Compose
file (`healthcheck:`), which overrides it. **Podman drops a Dockerfile's `HEALTHCHECK`** if the
image is built with `--format oci`, and also if an image built with `--format docker` is
saved with `--format oci-archive`. With Podman, build with `--format docker` and save with
`--format docker-archive`, or put the health check into the Compose file, where it always
works.

After the start, nothing reacts to a failed health check: Docker marks the container
`unhealthy` but does not restart it. `restart:` only acts when the process ends.

## 4.4 How the containers reach the device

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
   See [6.3 App updates](06-updates.md#63-app-updates).

A system update does not touch the containers: the new system finds Docker's data as the old
one left it. See [6.5 Compatibility between versions](06-updates.md#65-compatibility-between-versions).

---
[Contents](../README.md#documentation) · Previous: [3. Run in QEMU](03-qemu.md) · Next: [5. Run on a real Pi](05-real-pi.md)
