"""Stage the translated Reforged 0.10.0 distribution without touching a live installation."""
import hashlib
import io
import json
from pathlib import Path
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
BUNDLE = ROOT.parent / "data_removed_mods/重铸全面汉化整合版（内有使用说明）20261228.zip"
FOLDER = "reforged_20261228_gog"
NAMES = {1:"mod_reforged_core", 2:"mod_reforged_assets", 4:"mod_modern_hooks",
         7:"mod_modular_vanilla", 8:"mod_nested_tooltips", 14:"zdata_cn"}


def adjust_vanilla(raw):
    # GOG reports 1.5.2-2. Keep the same minimum used by the core and our prior Modular Vanilla.
    target = "scripts/!mods_preload/mod_modular_vanilla.nut"
    out = io.BytesIO()
    with ZipFile(io.BytesIO(raw)) as src, ZipFile(out, "w") as dst:
        for info in src.infolist():
            data = src.read(info)
            if info.filename == target:
                if data.count(b"vanilla >= 1.5.2-3") != 1:
                    raise ValueError("Unexpected version gate")
                data = data.replace(b"vanilla >= 1.5.2-3", b"vanilla >= 1.5.2-2")
            dst.writestr(info, data)
    return out.getvalue()


def adjust_ui(raw):
    # The upstream UI statically includes a separate, optional character editor.
    out = io.BytesIO()
    with ZipFile(io.BytesIO(raw)) as src, ZipFile(out, "w") as dst:
        for info in src.infolist():
            data = src.read(info)
            if info.filename == "ui/main.html":
                if data.count(b"mods/world_breditor_screen.") != 2:
                    raise ValueError("Unexpected UI dependencies")
                data = b"".join(x for x in data.splitlines(keepends=True) if b"mods/world_breditor_screen." not in x)
            dst.writestr(info, data)
    return out.getvalue()


def main():
    mf = ROOT / "manifest.json"
    manifest = json.loads(mf.read_text(encoding="utf8"))
    folder = ROOT.parent / manifest["snapshot"] / "packages" / FOLDER
    folder.mkdir(exist_ok=True)
    with ZipFile(BUNDLE) as bundle:
        for source in manifest["sources"]:
            num = source["number"]
            if num not in NAMES:
                continue
            path, = [p for p in bundle.namelist() if p.startswith("data/") and Path(p).name.startswith(NAMES[num]) and p.endswith(".zip")]
            name = Path(path).name
            raw = bundle.read(path)
            if num == 14:
                raw = adjust_ui(raw)
            if num == 7:
                raw = adjust_vanilla(raw)
            with ZipFile(io.BytesIO(raw)) as archive:
                if archive.testzip():
                    raise ValueError(name)
            dest = folder / name
            if dest.exists() and dest.read_bytes() != raw:
                raise ValueError(f"Refusing to replace a different snapshot: {dest}")
            if not dest.exists():
                dest.write_bytes(raw)
            old = source["name"]
            source.update(name=name, archive=FOLDER+"/"+name, sha256=hashlib.sha256(raw).hexdigest())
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
