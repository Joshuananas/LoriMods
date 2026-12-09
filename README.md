# Lori Mods — source

Community mods for the Mazda Connect CMU of the MX-5 (ND), firmware
**74.00.324 / 74.00.324A** (other versions untested). The product prepares a
USB drive that installs/uninstalls tweaks on the head unit: menu and list
looping, no warning screens, no beeps, bigger album art, dead services
removal, fullscreen clock, per-tap menu confirmation, wireless Android Auto
(native, no extra hardware) and a small notification fix.

**To install, download the ready-to-use package from the
[Releases page](https://github.com/Joshuananas/LoriMods/releases/latest)**
(`LoriMods-<version>-windows.zip`, extract it, run `Lori Mods.exe`). The
"Code > Download ZIP" button gives this source tree, for developers.

This repository contains the full product source plus the C sources of the
binaries shipped by the wireless Android Auto module (GPL correspondence),
under `src/aa-wireless/` — see `src/aa-wireless/BUILD.md`.

## Build

Requires Windows + PowerShell + Python 3 + the .NET Framework compiler
(`csc.exe`, present on any Windows install):

    product\build.ps1      # produces dist\Lori Mods\
    product\package.ps1    # produces dist\LoriMods-<version>-windows.zip

`Prepare-CMU-USB.bat` launches the PowerShell tool that checks and fills a
USB drive (`Prepare-CMU-USB.ps1`, shipped in the product as `app/LoriMods.ps1`).

## Licence

GPL-3.0-or-later — see LICENSE. Third-party components keep their own
licences; see `USB_tout-en-un/LICENSES/NOTICE.txt` (oem-aa-mod, TouchTune,
MZD-AIO-TI).
