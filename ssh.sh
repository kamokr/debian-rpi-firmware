#!/usr/bin/env bash
# Log in to the QEMU guest started by run.sh, or run a command in it
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Every fresh disk has a new host key, so the key is not checked or remembered
exec ssh -i "$DIR/config/keys/id_ed25519" -p "${SSH_PORT:-2222}" \
	-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR \
	admin@localhost "$@"
