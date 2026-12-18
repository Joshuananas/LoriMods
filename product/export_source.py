"""Export the publishable source tree of Lori Mods.

Creates (recreates) ../LoriMods-source next to this repository: an explicit
whitelist of files — everything the product ships plus its build tooling and
the C sources of the module 12 binaries — then scans every exported file for
secrets/personal strings and FAILS if any is found.

Usage: python product/export_source.py [destination]
"""
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(Path(__file__).resolve().parent))
import manifest  # noqa: E402

DEST = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else (ROOT.parent / "LoriMods-source")

# Strings that must never appear in a published file (case-insensitive,
# binary-safe). Stored hex-encoded so this scanner file passes its own scan.
# The last entry is allowed only inside the exact public URL below.
FORBIDDEN = [bytes.fromhex(h).decode() for h in (
    "3531363864736333",                 # AP key, unit 1
    "6c3651734147363442703361",         # AP key, unit 2
    "623758326d5139704c34735438765231", # AP key, unit 3
    "35582f39764156686f7679553279674b", # AP key, unit 4
    "46726565626f78",                   # home AP name
    "456e696b6d61",                     # home AP name
    "3261613033346361",                 # phone serial
    "37633a66633a3363",                 # wlan MAC prefix
    "31323a38313a3430",                 # BT MAC prefix
    "32343a30353a3066",                 # BT MAC prefix
    "3139322e3136382e312e",             # LAN 1
    "3139322e3136382e36382e",           # LAN 2
    "31302e31312e33392e",               # LAN 3
    "467558696f3131",                   # user folder name
    "433a" + "5c5573657273",            # user profile path
    "2f686f6d652f",                     # build host home dir
    "69645f727361", "69645f65643235353139",
    "50524956415445204b4559",
    "7373682d7273612041414141", "7373682d656432353531392041414141",
    "6f70692d64617368", "61692d736572766572",
    "70692d6e6f6465", "70692d6d6f6e", "61736b70617373", "667578696f",
)]
PUBLIC_URL = "https://github.com/Joshuananas/LoriMods"

# --- Whitelist: (source relative to ROOT, destination relative to DEST) ---

def whitelist():
    pairs = []
    # 1. Everything the product ships (same relative paths).
    for src, _dst in manifest.files():
        pairs.append((src, src))
    # 2. Product build tooling.
    for f in ["product/build.ps1", "product/package.ps1", "product/manifest.py",
              "product/check_product.py", "product/export_source.py",
              "product/README.txt", "product/DISCLAIMER.txt",
              "product/launcher/LoriMods.cs", "product/launcher/lori.ico",
              "LICENSE", ".gitattributes"]:
        pairs.append((f, f))
    # CI workflow (published at .github/workflows/).
    pairs.append(("product/ci/build.yml", ".github/workflows/build.yml"))
    # 3. Sources of the module 12 binaries (GPL correspondence).
    for f in ["wifi-research/libaawifi_listener_probe.c",
              "wifi-research/native_start_info.h",
              "wifi-research/aawppd.c", "wifi-research/aawppd_offer.h",
              "wifi-research/captivefix.c",
              "wifi-research/build_chain.sh",
              "wifi-research/test_native_start_info.c",
              "wifi-research/test_native_start_worker.c"]:
        pairs.append((f, "src/aa-wireless/" + Path(f).name))
    return pairs


README_MD = """# Lori Mods — source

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

    product\\build.ps1      # produces dist\\Lori Mods\\
    product\\package.ps1    # produces dist\\LoriMods-<version>-windows.zip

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
"""

BUILD_MD = """# Building the AA-wireless binaries

Target: Mazda Connect CMU, ARMv7, glibc 2.11 (74.00.324A). All builds use the
`arm-linux-gnueabihf` cross toolchain (the project uses the one on a Debian
ARM host; any Linux arm-linux-gnueabihf-gcc of the same version works).

## libaawifi-chain.so  (expected md5: d676d908ca42c98c007b1234803a1dee)

Prerequisite: `libpatch-blmjciaapa.so` — third-party oem-aa-mod binary (AGPL,
see `USB_tout-en-un/LICENSES/NOTICE.txt`); a copy ships in
`USB_tout-en-un/aio/12-aa-wireless/payload/`. Place it next to the sources.

    sh build_chain.sh        # produces libaawifi-listener-chain.so

which runs:

    arm-linux-gnueabihf-gcc -std=c11 -Wall -Wextra -Werror -O2 \\
      -march=armv7-a -mfloat-abi=softfp -fPIC -fvisibility=hidden \\
      -fno-stack-protector -ffreestanding -nostdlib -shared \\
      -Wl,-z,noexecstack \\
      -DAA_SSID=\\"Mazda Connect\\" -DAA_CHANNEL=6 \\
      -DAA_ENABLE_FILE=\\"/data_persist/aawifi/enable\\" \\
      -Wl,-soname,libaawifi-listener-probe.so \\
      -Wl,--no-as-needed -Wl,-rpath,/data_persist/aawifi \\
      libaawifi_listener_probe.c libpatch-blmjciaapa.so \\
      -o libaawifi-listener-chain.so

The AP passphrase/BSSID are deliberately NOT build-time constants: they are
generated per unit at install time (see module 12 `install.sh`).

## aawppd  (expected md5: ed1a9f1753e98b21f91f2bec5ac141a2)

    arm-linux-gnueabihf-gcc -O2 -s -static aawppd.c -o aawppd

Static is mandatory — the CMU has no matching dynamic loader path for a
dynamically linked tool.

## captivefix  (expected md5: a56a3c077b402f731744036792a2e95c)

    arm-linux-gnueabihf-gcc -O2 -static captivefix.c -o captivefix

## Host unit tests (optional, native gcc)

    gcc -std=c11 -Wall -Wextra -Werror -O2 test_native_start_worker.c -o test_native_start_worker
    gcc -std=c11 -Wall -Wextra -Werror -O2 test_native_start_info.c -o test_native_start_info
"""


def scan_file(path):
    """Return the list of forbidden strings found in `path` (case-insensitive)."""
    data = path.read_bytes().lower()
    data = data.replace(PUBLIC_URL.lower().encode(), b"")
    return [s for s in FORBIDDEN if s.lower().encode() in data]


def main():
    if DEST.name != "LoriMods-source":
        raise SystemExit(f"refusing destination not named LoriMods-source: {DEST}")
    pairs = whitelist()
    missing = [s for s, d in pairs if not (ROOT / s).is_file()]
    if missing:
        raise SystemExit("missing whitelist sources:\n  " + "\n  ".join(missing))
    import shutil
    # Keep the published repository (.git) across exports; replace everything else.
    if DEST.exists():
        for child in DEST.iterdir():
            if child.name == ".git":
                continue
            shutil.rmtree(child) if child.is_dir() else child.unlink()
    for src, dst in pairs:
        target = DEST / dst
        target.parent.mkdir(parents=True, exist_ok=True)
        # "$(...).up" launchers: their name is the script run by the CMU and is
        # too long for Windows zip/Explorer (GitHub "Download ZIP", clones).
        # Published as _launcher.up + _launcher.name, the layout the product
        # already uses; LoriMods.ps1 restores the real name on the USB.
        if target.name.startswith("$(") and target.name.endswith(".up"):
            (target.parent / "_launcher.name").write_text(target.name + "\n", encoding="utf-8", newline="\n")
            target = target.parent / "_launcher.up"
        shutil.copyfile(ROOT / src, target)
    (DEST / ".gitignore").write_text("dist/\n__pycache__/\n*.pyc\n", encoding="utf-8", newline="\n")
    (DEST / "README.md").write_text(README_MD, encoding="utf-8", newline="\n")
    (DEST / "src/aa-wireless/BUILD.md").write_text(BUILD_MD, encoding="utf-8", newline="\n")
    bad = {}
    for p in sorted(DEST.rglob("*")):
        if p.is_file() and ".git" not in p.relative_to(DEST).parts:
            hits = scan_file(p)
            if hits:
                bad[p.relative_to(DEST).as_posix()] = hits
    if bad:
        for f, hits in bad.items():
            print(f"SCAN-FAIL {f}: {hits}", file=sys.stderr)
        raise SystemExit("forbidden strings found — export aborted")
    n = sum(1 for p in DEST.rglob("*") if p.is_file() and ".git" not in p.relative_to(DEST).parts)
    print(f"exported {n} files to {DEST}; scan clean")


if __name__ == "__main__":
    main()
