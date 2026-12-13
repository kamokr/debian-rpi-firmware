# Attaching a USB device to WSL 2

To share a USB device with WSL 2 on Windows, install usbipd-win, bind the device
as administrator, and attach it while a WSL 2 distribution is running.

## Prerequisites and setup

- **OS and kernel:** Windows 11 (build 22000+) or Windows 10 on x64/ARM64, with
  an up-to-date WSL 2 kernel (`wsl --update`).
- **usbipd-win:** open PowerShell as administrator and run:

  ```powershell
  winget install --interactive --exact dorssel.usbipd-win
  ```

- **Linux USB tools (optional):** inside WSL 2, install `usbutils` (or
  `linux-tools-generic` and `hwdata` on Ubuntu) to check connected devices with
  `lsusb`.

## Share and attach a device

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

## Detach when done

Unplug the USB device, or run in PowerShell:

```powershell
usbipd detach --busid <BUSID>
```

## References

- [Microsoft Learn: Connect USB devices](https://learn.microsoft.com/en-us/windows/wsl/connect-usb)
  (full system requirements and troubleshooting)
- [HackMD notes by akshaim](https://hackmd.io/@akshaim/r1fqAa_Da)
- [Video walkthrough](https://www.youtube.com/watch?v=ylIfyFu8UJk)
