# 3. Run in QEMU

[Contents](../README.md#documentation) · Previous: [2. Build](02-build.md) · Next: [4. Apps](04-apps.md)

QEMU emulates a Raspberry Pi 4, so an image can be tested without a Pi. Only for
configurations with a Pi 4:

```sh
./run.sh example-firmware-pi4          # boot the default slot; add "a" or "b" to choose one
./run.sh example-firmware-pi4 try      # boot the other slot for a trial
./ssh.sh                               # log in as admin, from another terminal
./run.sh example-firmware-pi4 reset    # delete the virtual SD card, to start from a fresh image
```

The virtual SD card is made from the newest image. After a rebuild, run `reset` to use the new
one. The guest sees a little under 1 GB of RAM, like the smallest supported device. Settings:

```sh
DISPLAY_MODE=none ./run.sh example-firmware-pi4                   # without a window
SSH_PORT=2223 ./run.sh example-firmware-pi4                       # set it for ssh.sh too; default 2222
CARD_SIZE=16G ./run.sh example-firmware-pi4                       # for a new disk; a power of two
EXTRA_DISKS="disk1.img disk2.img" ./run.sh example-firmware-pi4   # attach image files as USB disks
```

QEMU emulates the processor in software, so everything is much slower than on a Pi. The
first boot installs the containers from the card, which takes several minutes for large
images; `./ssh.sh` may not answer while it runs.

QEMU does not run the Pi's boot firmware and has no usable watchdog, so automatic
rollback can only be tested on a real Pi.

---
[Contents](../README.md#documentation) · Previous: [2. Build](02-build.md) · Next: [4. Apps](04-apps.md)
