# 5. Run on a real Pi

[Contents](../README.md#documentation) · Previous: [4. Apps](04-apps.md) · Next: [6. Updates and rollback](06-updates.md)

## 5.1 Update the bootloader

**Update the Pi's bootloader first.** A/B slots need a recent one, and the image does not
update it. With an old bootloader the Pi restarts in a loop, after the message
`/dev/mmcblk0p0 is invalid for boot mode 1`. In Raspberry Pi Imager, write
*Misc utility images > Bootloader > SD Card Boot* to a spare card and boot the Pi from it
once. The version 2026-10-30 is known to work on a Pi 4.

## 5.2 Write the SD card

Write the image to an SD card of 8 GB or more. Find the card's device name with `lsblk`, by
its size and model. On WSL 2, first attach the card reader as described in
[5.5](#55-attach-the-card-reader-to-wsl-2).

```sh
lsblk -o NAME,SIZE,MODEL,TRAN,MOUNTPOINTS
```

**The next command erases the device given in `of=`, so check the name twice.** Replace
`/dev/sdX` with the whole card (`/dev/sdb`, `/dev/mmcblk0`), not a partition (`/dev/sdb1`,
`/dev/mmcblk0p1`):

```sh
sudo umount /dev/sdX?*    # "not mounted" errors are fine
sudo dd if=build/example-firmware-pi4/<version>/example-firmware-pi4-<version>.img of=/dev/sdX bs=4M oflag=direct conv=fsync status=progress
```

`oflag=direct` bypasses the write cache, so the progress shows what was really written.
When `dd` finishes, the data is on the card and it can be removed. Raspberry Pi Imager
can write the image too, with *Use custom*; do not apply its OS customisation settings.

Put the card in the Pi and turn it on. The wired port gets its address by DHCP:

```sh
ssh -i config/keys/id_ed25519 admin@<address>
```

The first boot installs the containers that came with the image, which takes a few minutes
for large images.

## 5.3 Screen

`config/example-firmware-pi4/config.yaml` includes the layer
`waveshare-7inch-HDMI-LCD-C-1024x600`. It is for the [Waveshare 7inch HDMI LCD (C)](https://www.waveshare.com/wiki/7inch_HDMI_LCD_%28C%29)
and sets a fixed mode on both HDMI ports. **Remove it if the device has a different screen.**

This panel only offers a mode with odd horizontal timings. The Pi 4 cannot show such a mode,
so the picture disappears when Linux loads its HDMI driver. `dmesg` then shows
`Cannot find any crtc or sizes`. The layer has two settings:

- `hdmi_cvt` in `config.txt`, for the first messages. The Linux driver ignores it.
- `video=` on the kernel command line, for everything after that. It asks for 59 Hz on
  purpose: with 60 Hz the kernel would pick the panel's own unusable mode again.

## 5.4 Hide the bootloader screen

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

3. Write the *SD Card Boot* bootloader card [as in 5.1](#51-update-the-bootloader), then
   replace `pieeprom.bin` and `pieeprom.sig` on it with these two files. Always replace both:
   the second is the checksum of the first.
4. Boot the Pi from that card. When the green LED blinks steadily, turn the Pi off and put its
   own card back. `sudo rpi-eeprom-config` now shows `HDMI_DELAY=30`.

If a network install screen still appears after power-on, repeat this with
`NET_INSTALL_AT_POWER_ON=0` as another line at the end of `boot.conf`. The default settings turn
that screen on.

## 5.5 Attach the card reader to WSL 2

To share a USB device with WSL 2 on Windows, install usbipd-win, bind the device
as administrator, and attach it while a WSL 2 distribution is running.

**Requirements:**

- **OS and kernel:** Windows 11 (build 22000+) or Windows 10 on x64/ARM64, with
  an up-to-date WSL 2 kernel (`wsl --update`).
- **usbipd-win:** open PowerShell as administrator and run:

  ```powershell
  winget install --interactive --exact dorssel.usbipd-win
  ```

- **Linux USB tools (optional):** inside WSL 2, install `usbutils` (or
  `linux-tools-generic` and `hwdata` on Ubuntu) to check connected devices with
  `lsusb`.

**Share and attach a device:**

1. List the devices in PowerShell and note the `BUSID` of yours:

   ```powershell
   usbipd list
   ```

2. Bind the device, once per device, in an administrator PowerShell:

   ```powershell
   usbipd bind --busid <BUSID>
   ```

3. Start your WSL 2 distribution and keep it open, so a Linux instance is active.

4. Attach the device to WSL 2:

   ```powershell
   usbipd attach --wsl --busid <BUSID>
   ```

   While attached, the device is unavailable to Windows.

5. Check in the WSL terminal that the device appears:

   ```sh
   lsusb
   ```

**Detach when done:** unplug the USB device, or run in PowerShell:

```powershell
usbipd detach --busid <BUSID>
```

**References:**

- [Microsoft Learn: Connect USB devices](https://learn.microsoft.com/en-us/windows/wsl/connect-usb)
  (full system requirements and troubleshooting)
- [HackMD notes by akshaim](https://hackmd.io/@akshaim/r1fqAa_Da)
- [Video walkthrough](https://www.youtube.com/watch?v=ylIfyFu8UJk)

---
[Contents](../README.md#documentation) · Previous: [4. Apps](04-apps.md) · Next: [6. Updates and rollback](06-updates.md)
