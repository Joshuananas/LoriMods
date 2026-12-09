"""Checks that dist/Lori Mods/ matches its sources (product/manifest.py).

    python product/check_product.py          human-readable report
    python product/check_product.py --hook   JSON for the Devin Stop hook
Rebuild with: powershell -NoProfile -ExecutionPolicy Bypass -File product/build.ps1
"""
import codecs
import hashlib, json, sys
from manifest import DIST, LAUNCHER_SOURCES, ROOT, files, generated

REBUILD = "powershell -NoProfile -ExecutionPolicy Bypass -File product/build.ps1"


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def problems():
    if not DIST.is_dir():
        return ["dossier produit absent (dist/Lori Mods)"]
    out = []
    expected = {"Lori Mods.exe", "app/build.json"}
    for src, dst in files():
        expected.add(dst)
        target = DIST / dst
        if not target.is_file():
            out.append(f"manquant : {dst}")
        elif sha(ROOT / src) != sha(target):
            out.append(f"perime : {dst} (different de sa source {src})")
    build = DIST / "app" / "build.json"
    if not (DIST / "Lori Mods.exe").is_file() or not build.is_file():
        out.append("executable ou build.json absent")
    else:
        stamp = json.loads(build.read_text(encoding="utf-8")).get("launcher", {})
        for src in LAUNCHER_SOURCES:
            if stamp.get(src) != sha(ROOT / src):
                out.append(f"executable perime : {src} modifie")
    for dst, content in generated():
        expected.add(dst)
        target = DIST / dst
        if not target.is_file():
            out.append(f"manquant : {dst}")
        elif target.read_bytes() != content.encode("utf-8"):
            out.append(f"perime : {dst} (contenu != manifest generated())")
    extra = sorted(p.relative_to(DIST).as_posix() for p in DIST.rglob("*")
                   if p.is_file() and p.relative_to(DIST).as_posix() not in expected)
    out += [f"fichier en trop : {e}" for e in extra]
    # Windows PowerShell 5.1 reads a BOM-less script as ANSI: non-ASCII text breaks parsing.
    for p in DIST.rglob("*.ps1"):
        data = p.read_bytes()
        if not data.startswith(codecs.BOM_UTF8) and any(b > 127 for b in data):
            out.append(f"BOM UTF-8 absent (PowerShell 5.1 lirait en ANSI) : {p.relative_to(DIST).as_posix()}")
    for p in DIST.rglob("*"):
        if p.is_file() and len(p.name) > 100:
            out.append(f"nom trop long (>100) : {p.relative_to(DIST).as_posix()}")
    return out


def main():
    issues = problems()
    if "--hook" in sys.argv:
        json.load(sys.stdin)
        reason = "Dossier produit Lori Mods a regenerer (" + REBUILD + ") :\n" + "\n".join(issues[:15])
        print(json.dumps({"decision": "block", "reason": reason} if issues else {}, ensure_ascii=True))
        return 0
    print("\n".join(issues) if issues else "Produit Lori Mods a jour")
    return 1 if issues else 0


if __name__ == "__main__":
    sys.exit(main())
