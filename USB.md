To share a USB device with WSL 2 on Windows, install usbipd-win in PowerShell, bind the device as administrator, and attach it while a WSL 2 distribution is running. [1] (https://learn.microsoft.com/en-us/windows/wsl/connect-usb), [2] (https://www.youtube.com/watch?v=ylIfyFu8UJk)

Prerequisites & Setup

• OS & Kernel: Windows 11 (Build 22000+) or Windows 10 on x64/ARM64 with an up-to-date WSL 2 kernel (wsl --update).
• Install usbipd-win: Open PowerShell as Administrator and run:powershell
winget install --interactive --exact dorssel.usbipd-win
Używaj kodu z rozwagą.
• Optional Linux USB tools: Inside WSL 2, you can install usbutils (or linux-tools-generic and hwdata on Ubuntu) to check connected devices with lsusb.
• Refer to the Microsoft Learn Connect USB devices guide for full system requirements and troubleshooting. [1] (https://learn.microsoft.com/pl-pl/windows/wsl/connect-usb), [2] (https://hackmd.io/@akshaim/r1fqAa_Da), [3] (https://learn.microsoft.com/en-us/windows/wsl/connect-usb)

Share & Attach a USB Device

1. List devices: Run usbipd list in PowerShell and note the BUSID of your USB device.
2. Bind the device (once per device): In an Administrator PowerShell window, run:powershell
usbipd bind --busid <BUSID>
Używaj kodu z rozwagą.
3. Keep WSL 2 open: Start your WSL 2 distro so a Linux instance is active.
4. Attach to WSL 2: Run:powershell
usbipd attach --wsl --busid <BUSID>
Używaj kodu z rozwagą.
(While attached, the device is unavailable to Windows.)
5. Verify in Linux: Run lsusb inside your WSL terminal to confirm the device appears. [1] (https://learn.microsoft.com/en-us/windows/wsl/connect-usb), [2] (https://www.youtube.com/watch?v=ylIfyFu8UJk), [3] (https://hackmd.io/@akshaim/r1fqAa_Da)

Detach When Done

• Unplug the USB device, or run in PowerShell: [1] (https://learn.microsoft.com/en-us/windows/wsl/connect-usb), [2] (https://www.youtube.com/watch?v=ylIfyFu8UJk)
powershell
usbipd detach --busid <BUSID>
