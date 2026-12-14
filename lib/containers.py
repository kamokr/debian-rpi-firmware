#!/usr/bin/env python3
"""Fetch container images and merge Compose files into one for the device.

usage: containers.py <config> <version> <output directory> <source>...

A source is a Compose file, whose images are downloaded, or the directory of an app
with a Compose file and the images it needs, saved as *.tar or *.tar.gz.

Writes compose.yaml and, for each image, containers/<sha256>.tar.gz. The Compose
file lists these files with their checksums, so signing it covers the images too.
"""
import gzip
import hashlib
import json
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
from pathlib import Path

import yaml

MERGED = ("services", "volumes", "networks", "configs", "secrets")
COMPOSE_NAMES = ("compose.yaml", "compose.yml", "docker-compose.yaml", "docker-compose.yml")


class Loader(yaml.SafeLoader):
    """Leaves alone what YAML 1.1 misreads, such as ports 22:22 or the word no."""


Loader.yaml_implicit_resolvers = {
    first: [r for r in resolvers if r[0].rsplit(":", 1)[1] in ("null", "merge")]
    for first, resolvers in yaml.SafeLoader.yaml_implicit_resolvers.items()
}
Loader.add_implicit_resolver("tag:yaml.org,2002:bool", re.compile("^(true|false)$"), list("tf"))
Loader.add_implicit_resolver("tag:yaml.org,2002:int", re.compile("^(0|[1-9][0-9]*)$"), list("0123456789"))


def die(message):
    sys.exit(f"ERROR: {message}")


class Podman:
    """Podman with the normal image store, or with a separate one in a directory."""

    def __init__(self, store=None):
        self.command = ["podman"]
        if store:
            self.command += ["--root", f"{store}/root", "--runroot", f"{store}/run"]

    def __call__(self, *args):
        result = subprocess.run([*self.command, *args], stdout=subprocess.PIPE, text=True)
        if result.returncode:
            die(f"podman {args[0]} failed for {args[-1]}")
        return result.stdout


def full_name(image):
    """test-app:1.0 -> docker.io/library/test-app:1.0, like Docker does it"""
    first, slash, _ = image.partition("/")
    if not slash:
        image = f"docker.io/library/{image}"
    elif not ("." in first or ":" in first or first == "localhost"):
        image = f"docker.io/{image}"
    return image if ":" in image.rsplit("/", 1)[-1] or "@" in image else f"{image}:latest"


def check_paths(file, content):
    """Files next to the Compose file do not reach the device."""
    for name, service in content["services"].items():
        if "env_file" in service:
            die(f"{file}: service '{name}' uses env_file, which is not supported; use environment")
        for volume in service.get("volumes") or []:
            source = volume.get("source", "") if isinstance(volume, dict) else volume.split(":")[0]
            if str(source).startswith((".", "~")):
                die(f"{file}: service '{name}' mounts {source}, which does not exist on the device")
    for section in ("configs", "secrets"):
        for name, value in (content.get(section) or {}).items():
            if "file" in (value or {}):
                die(f"{file}: {section} '{name}' uses file:, which is not supported; use content:")


def merge(files):
    merged = {}
    for file in files:
        try:
            content = yaml.load(Path(file).read_text(), Loader)
        except (OSError, yaml.YAMLError) as error:
            die(error)
        if not isinstance(content, dict) or not content.get("services"):
            die(f"{file} has no services")
        check_paths(file, content)
        for section, entries in content.items():
            if section in ("name", "version"):     # no meaning here
                continue
            if section not in MERGED:
                die(f"{file}: '{section}' is not supported, only {', '.join(MERGED)}")
            for name, value in (entries or {}).items():
                known = merged.setdefault(section, {})
                # Containers may share a volume or network, but not a service
                if name in known and (section == "services" or known[name] != value):
                    die(f"{file}: {section} '{name}' is already defined in another file")
                known[name] = value
    return merged


def saved_images(directory):
    """The arm64 images saved in an app's directory: full name -> file"""
    found = {}
    for file in sorted([*directory.glob("*.tar"), *directory.glob("*.tar.gz")]):
        try:
            with tarfile.open(file) as tar:
                names = tar.getnames()
                manifest = json.load(tar.extractfile("manifest.json")) if "manifest.json" in names else []
                architectures = [json.load(tar.extractfile(i["Config"]))["architecture"] for i in manifest]
        except (OSError, EOFError, KeyError, ValueError, tarfile.TarError) as error:
            die(f"cannot read {file}: {error}")
        if not manifest and "oci-layout" in names:
            die(f"{file} is an OCI archive; save it with podman save --format docker-archive")
        if not manifest:
            print(f"{file}: not a saved image, ignored")
        for image, architecture in zip(manifest, architectures):
            if architecture != "arm64":
                print(f"{file}: for {architecture}, ignored")
                continue
            if not image.get("RepoTags"):
                die(f"{file} contains an image without a name; save it by name, not by ID")
            for tag in image["RepoTags"]:
                if full_name(tag) in found:
                    die(f"{tag} is in {found[full_name(tag)]} and in {file}")
                found[full_name(tag)] = file
    return found


def open_source(source):
    """Compose file and saved images of a source"""
    path = Path(source)
    if not path.is_dir():
        return path, {}
    files = [path / name for name in COMPOSE_NAMES if (path / name).is_file()]
    if len(files) != 1:
        die(f"{path} must contain one of {', '.join(COMPOSE_NAMES)}")
    saved = saved_images(path)
    services = merge(files)["services"]
    used = {full_name(service["image"]) for service in services.values() if service.get("image")}
    # Probably a forgotten change of the version in one of the two files
    for name in saved:
        if name not in used:
            die(f"{saved[name]} contains {name}, but no service in {files[0]} uses it")
    for name, service in services.items():
        image = service.get("image")
        if image and service.get("pull_policy") == "never" and full_name(image) not in saved:
            die(f"{files[0]}: no saved arm64 image {image} in {path}")
    return files[0], saved


def pack(podman, image, outdir, origin=None):
    """Save an image for the device; returns its name there, checksum and source."""
    info = json.loads(podman("image", "inspect", image))[0]
    if info["Architecture"] != "arm64":
        die(f"{image} is for {info['Architecture']}, not arm64")
    base = re.split("[:@]", image.rsplit("/", 1)[-1])[0]
    # The name changes with the content, so a new image never replaces the old one
    # on the device while the old version still needs it
    name = f"firmware.local/{base}:{info['Id'][:12]}"

    tar, packed = outdir / "image.tar", outdir / "image.tar.gz"
    podman("tag", info["Id"], name)
    podman("save", "--quiet", "--format", "docker-archive", "--output", str(tar), name)
    podman("untag", info["Id"], name)
    with tar.open("rb") as source, packed.open("wb") as raw:
        # Without name and time, the same image always gives the same file
        with gzip.GzipFile(filename="", mode="wb", fileobj=raw, compresslevel=6, mtime=0) as target:
            shutil.copyfileobj(source, target, 1 << 20)
    tar.unlink()
    with packed.open("rb") as file:
        checksum = hashlib.file_digest(file, "sha256").hexdigest()
    file = outdir / f"{checksum}.tar.gz"
    packed.rename(file)
    origin = origin or (info.get("RepoDigests") or [info["Id"]])[0]
    print(f"{image}: {name}, {file.stat().st_size / 1e6:.1f} MB", flush=True)
    return name, checksum, origin


def download(image, outdir):
    podman = Podman()
    # Images built on this computer are called localhost/... and are in no registry
    if not image.startswith("localhost/"):
        podman("pull", "--quiet", "--platform", "linux/arm64", image)
    return pack(podman, image, outdir)


def unpack(image, file, outdir):
    # In a separate store: loading into the normal one would replace an image of the
    # same name there, which may be newer
    with tempfile.TemporaryDirectory(dir=outdir.parent, ignore_cleanup_errors=True) as store:
        podman = Podman(store)
        podman("load", "--quiet", "--input", str(file))
        result = pack(podman, image, outdir, f"{file.name}:{image}")
        # The unpacked files belong to other user IDs
        subprocess.run(["podman", "unshare", "rm", "-rf", f"{store}/root", f"{store}/run"], check=True)
    return result


def main():
    if len(sys.argv) < 5:
        sys.exit(__doc__)
    config, version, out, sources = sys.argv[1], sys.argv[2], Path(sys.argv[3]), sys.argv[4:]
    files, saved = [], {}
    for source in sources:
        file, images = open_source(source)
        files.append(file)
        for name in images.keys() & saved.keys():
            die(f"{name} is in {saved[name]} and in {images[name]}")
        saved.update(images)
    compose = merge(files)
    (out / "containers").mkdir(parents=True)
    images = {}
    for name, service in compose["services"].items():
        if not service.get("image") or "build" in service:
            die(f"service '{name}' needs 'image:' and no 'build:'")
        image = full_name(service["image"])
        if image not in images:
            file = saved.get(image)
            outdir = out / "containers"
            images[image] = unpack(image, file, outdir) if file else download(image, outdir)
        service["image"] = images[image][0]
        service["pull_policy"] = "never"

    # firmware-app on the device reads these lines without a YAML parser
    lines = [f"x-app-config: {config}", f"x-app-version: {version}", "# name on the device, checksum of the file, source"]
    lines += ["x-app-images:", *(f"- {' '.join(image)}" for image in images.values()), ""]
    body = yaml.safe_dump(compose, sort_keys=False, width=float("inf"), allow_unicode=True)
    (out / "compose.yaml").write_text("\n".join(lines) + "\n" + body)


main()
