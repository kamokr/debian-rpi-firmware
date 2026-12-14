#!/usr/bin/env python3
"""Fetch container images and merge Compose files into one for the device.

usage: containers.py <config> <version> <output directory> <compose file>...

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
from pathlib import Path

import yaml

MERGED = ("services", "volumes", "networks", "configs", "secrets")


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


def podman(*args):
    result = subprocess.run(["podman", *args], stdout=subprocess.PIPE, text=True)
    if result.returncode:
        die(f"podman {args[0]} failed for {args[-1]}")
    return result.stdout


def merge(files):
    merged = {}
    for file in files:
        try:
            content = yaml.load(Path(file).read_text(), Loader)
        except (OSError, yaml.YAMLError) as error:
            die(error)
        if not isinstance(content, dict) or not content.get("services"):
            die(f"{file} has no services")
        for section, entries in content.items():
            if section not in MERGED:
                die(f"{file}: '{section}' is not supported, only {', '.join(MERGED)}")
            for name, value in (entries or {}).items():
                known = merged.setdefault(section, {})
                # Containers may share a volume or network, but not a service
                if name in known and (section == "services" or known[name] != value):
                    die(f"{file}: {section} '{name}' is already defined differently in another file")
                known[name] = value
    return merged


def fetch(image, outdir):
    """Save the current version of an image; returns its name on the device and checksum."""
    # Images built on this computer are called localhost/... and are in no registry
    if not image.startswith("localhost/"):
        podman("pull", "--quiet", "--platform", "linux/arm64", image)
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
    packed.rename(outdir / f"{checksum}.tar.gz")
    digest = (info.get("RepoDigests") or [info["Id"]])[0]
    print(f"{image}: {name}, {(outdir / f'{checksum}.tar.gz').stat().st_size / 1e6:.1f} MB", flush=True)
    return name, checksum, digest


def main():
    if len(sys.argv) < 5:
        sys.exit(__doc__)
    config, version, out, files = sys.argv[1], sys.argv[2], Path(sys.argv[3]), sys.argv[4:]
    compose = merge(files)
    (out / "containers").mkdir(parents=True)
    images = {}
    for name, service in compose["services"].items():
        if not service.get("image") or "build" in service:
            die(f"service '{name}' needs 'image:' and no 'build:'")
        image = service["image"]
        if image not in images:
            images[image] = fetch(image, out / "containers")
        service["image"] = images[image][0]
        service["pull_policy"] = "never"

    # firmware-app on the device reads these lines without a YAML parser
    lines = [f"x-app-config: {config}", f"x-app-version: {version}", "# name on the device, checksum of the file, source"]
    lines += ["x-app-images:", *(f"- {' '.join(image)}" for image in images.values()), ""]
    body = yaml.safe_dump(compose, sort_keys=False, width=float("inf"), allow_unicode=True)
    (out / "compose.yaml").write_text("\n".join(lines) + "\n" + body)


main()
