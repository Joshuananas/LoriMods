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

Each release ships `LoriMods-<version>-windows.zip` with its
`.sha256` file; check that the zip's SHA-256 matches before running it.
Some antivirus engines flag the unsigned .NET launcher with generic
machine-learning detections (VirusTotal 3/65 for 1.0.2, none from the major
engines); the full source is here.

## What's new in 1.0.2

- **No more random head-unit reboots with wireless Android Auto.** 1.0.1 set
  the system clock during boot, which could make the Mazda interface time out
  ("State Timeout") and restart the head unit. 1.0.2 never changes the system
  clock; the time needed to check Android Auto certificates is given directly
  from the head unit's built-in clock (native `aap_set_cert_verification_time`,
  as Mazda does for wired Android Auto).
- USB drive list refreshes after eject (no more false "incompatible drive"
  message).
- Update check at startup, enabled by default (can be turned off).
- Footer layout fix at the default window size.

Full history: [Releases](https://github.com/Joshuananas/LoriMods/releases).

This repository contains the full product source plus the C sources of the
binaries shipped by the wireless Android Auto module (GPL correspondence),
under `src/aa-wireless/` — see `src/aa-wireless/BUILD.md`.

## Build

Requires Windows + PowerShell + Python 3 + the .NET Framework compiler
(`csc.exe`, present on any Windows install):

    product\build.ps1      # produces dist\Lori Mods\
    product\package.ps1    # produces dist\LoriMods-<version>-windows.zip

`LoriMods.ps1` is the PowerShell tool that checks and fills the USB drive;
it ships in the product as `app/LoriMods.ps1`, started by `Lori Mods.exe`.

## Code signing policy

Free code signing provided by [SignPath.io](https://about.signpath.io/), certificate by [SignPath Foundation](https://signpath.org/) (application in progress: releases up to 1.0.2 are unsigned).

Only `Lori Mods.exe`, built by this repository's GitHub Actions workflow (`.github/workflows/build.yml`) from the tagged source, is signed. The files that run on the car (shell scripts, ARM binaries, third-party modules) are not Windows executables and are not signed.

- Committers and reviewers: [Joshuananas](https://github.com/Joshuananas)
- Approvers: [Joshuananas](https://github.com/Joshuananas)

### Privacy policy

The PC tool has two network actions: opening the support page (Ko-fi) in the browser when the user clicks a support link, and a check at startup for a newer release on GitHub (api.github.com). The update check is enabled by default and can be turned off with the checkbox at the bottom of the window; the setting is remembered. No personal data is sent besides what any web request contains, such as the IP address. On the car, the wireless Android Auto module only connects the user's phone to the head unit over the car's own Wi-Fi.

## Licence

GPL-3.0-or-later — see LICENSE. Third-party components keep their own
licences; see `USB_tout-en-un/LICENSES/NOTICE.txt` (oem-aa-mod, TouchTune,
MZD-AIO-TI).
