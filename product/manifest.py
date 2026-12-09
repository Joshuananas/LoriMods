"""Lori Mods product folder: single source of truth for what ships.

Used by product/build.ps1 (through `--list`) and product/check_product.py.
Every path is relative to the repository root; `dist` is relative to the
product folder dist/Lori Mods/.
"""
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DIST = ROOT / "dist" / "Lori Mods"
LAUNCHER_SOURCES = ["product/launcher/LoriMods.cs", "product/launcher/lori.ico"]
IMAGE_PATTERNS = ["flag-*.png", "touchtune.png", "kofi-support.gif", "lori-loading.gif",
                  "lori-logo-header.png", "aio*.png", "aio*.gif", "oem-aa.png", "oem-aa.gif"]


def files():
    """(source, destination-in-dist) pairs, excluding the compiled launcher."""
    pairs = [("Prepare-CMU-USB.ps1", "app/LoriMods.ps1"), ("product/README.txt", "README.txt"),
             ("product/launcher/lori.ico", "app/lori.ico"), ("product/DISCLAIMER.txt", "DISCLAIMER.txt"),
             ("LICENSE", "LICENSE"), ("USB_tout-en-un/LICENSES/NOTICE.txt", "THIRD-PARTY-NOTICES.txt")]
    for path in sorted((ROOT / "USB_tout-en-un").rglob("*")):
        if path.is_file():
            rel = path.relative_to(ROOT).as_posix()
            dst = rel
            # Launcher .up files whose name IS the script ("$(...).up") are
            # renamed: their names would exceed the 260-char zip entry limit
            # (and MAX_PATH once extracted). Prepare-CMU-USB.ps1 restores the
            # real name from the neighbouring _launcher.name (see generated()).
            if path.name.startswith("$(") and path.name.endswith(".up"):
                dst = path.parent.relative_to(ROOT).as_posix() + "/_launcher.up"
            pairs.append((rel, "app/" + dst))
    images = {p for pattern in IMAGE_PATTERNS for p in (ROOT / "images").glob(pattern) if p.is_file()}
    for path in sorted(images):
        pairs.append((path.relative_to(ROOT).as_posix(), "app/images/" + path.name))
    return pairs


def generated():
    """(destination-in-dist, text content) pairs for generated files.

    For each renamed "$(...).up" launcher, a _launcher.name file carrying the
    real on-USB filename (one line, LF).
    """
    out = []
    for path in sorted((ROOT / "USB_tout-en-un").rglob("*")):
        if path.is_file() and path.name.startswith("$(") and path.name.endswith(".up"):
            dst = path.parent.relative_to(ROOT).as_posix() + "/_launcher.name"
            out.append(("app/" + dst, path.name + "\n"))
    return out


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1] == "--generated":
        for dst, content in generated():
            print(f"{dst}\t{content.rstrip()}")
    else:
        for src, dst in files():
            print(f"{src}\t{dst}")
