"""Stage the translated Reforged 0.10.1 core and assets archives without touching a live installation."""
import hashlib
import io
import json
from pathlib import Path
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
BUNDLE = Path(r"C:\Users\61014\Downloads\重铸全面汉化整合版（内有使用说明）20270101.zip")
FOLDER = "reforged_20270101_gog"
# Only mod_reforged_core (1) and mod_reforged_assets (2) changed in 20270101.zip.
# Keep 4 (modern_hooks), 7 (modular_vanilla), 8 (nested_tooltips), 14 (zdata_cn) pinned to reforged_20261228_gog.
NAMES = {1: "mod_reforged_core", 2: "mod_reforged_assets"}


def main():
    mf = ROOT / "manifest.json"
    manifest = json.loads(mf.read_text(encoding="utf8"))
    folder = ROOT.parent / manifest["snapshot"] / "packages" / FOLDER
    folder.mkdir(parents=True, exist_ok=True)
    with ZipFile(BUNDLE) as bundle:
        for source in manifest["sources"]:
            num = source["number"]
            if num not in NAMES:
                continue
            path, = [
                p for p in bundle.namelist()
                if p.startswith("data/") and Path(p).name.startswith(NAMES[num]) and p.endswith(".zip")
            ]
            name = Path(path).name
            raw = bundle.read(path)
            with ZipFile(io.BytesIO(raw)) as archive:
                bad = archive.testzip()
                if bad:
                    raise ValueError(f"Corrupt member {bad} in {name}")
            dest = folder / name
            if dest.exists() and dest.read_bytes() != raw:
                raise ValueError(f"Refusing to replace a different snapshot: {dest}")
            if not dest.exists():
                dest.write_bytes(raw)
            old = source["name"]
            source.update(name=name, archive=FOLDER + "/" + name, sha256=hashlib.sha256(raw).hexdigest())
            for rule in manifest["conflicts"].values():
                for key in ("providers", "omit"):
                    rule[key] = [name if n == old else n for n in rule[key]]
                if rule.get("winner") == old:
                    rule["winner"] = name
            print(name, source["sha256"])
    text = json.dumps(manifest, indent=2, ensure_ascii=False) + "\n"
    if mf.read_text(encoding="utf8") != text:
        mf.write_bytes(text.encode("utf8"))


if __name__ == "__main__":
    main()
