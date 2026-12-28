"""Validate atlas schemas and UI destinations before installing the replacement textures into source."""
from argparse import ArgumentParser
from collections import Counter
from hashlib import sha256
from pathlib import Path
from shutil import copyfile
import json

from PIL import Image
from export_mounts import OUT, DEST, SOURCES, core, MASTERS


def key_for(path):
    rel = str(path.as_posix())
    if rel.startswith("gfx/ui/items/companions/"):
        if path.name.startswith("pale_pet_bp_gargoyle"):
            # Orientation-only unit. Its generated pet icons have no inventory counterpart.
            return None
        rel = rel.replace("items/companions/", "items/accessory/companions/")
    return rel


def sha(path):
    return sha256(path.read_bytes()).hexdigest()


def verify(families):
    staged = {}
    inventory = {}
    for key in families:
        base = OUT / key
        report = json.loads((base / "layout.json").read_text(encoding="utf8"))
        for src in sorted(base.rglob("*.*")):
            path = src.relative_to(base)
            if not src.is_file() or path.parts[0] not in ("gfx", "brushes") or path.suffix not in (".png",".brush"):
                continue
            rel = key_for(path)
            if rel is None:
                continue
            target = DEST / rel
            assert target.is_file(), (key,rel)
            if rel in staged:
                if sha(src)!=sha(staged[rel]):
                    raise ValueError(f"Competing releases for {rel}")
                continue
            staged[rel] = src
            if key=="ground":
                assert sha(src)==report["files"][rel]
            if path.suffix==".brush":
                asset, wh, members=core.parse_brush_verify(src.read_bytes(),check_uv_overlap=True)
                old, size, original=core.parse_brush_verify(target.read_bytes(),check_uv_overlap=True)
                assert asset==old and set(members)==set(original), rel
                with Image.open(base/asset) as atlas:
                    assert atlas.size==wh, asset
                    rgba=atlas.convert("RGBA")
                for name,entry in members.items():
                    piece=core.crop_from_gl_atlas(rgba,entry)
                    assert piece.getchannel("A").getbbox(),name
                    x1,x2,y1,y2=entry["xy"]
                    assert max(abs(x1),abs(x2),abs(y1),abs(y2))<400,name
                inventory[path.name]=len(members)
            else:
                with Image.open(src) as im, Image.open(target) as old:
                    if len(path.parts)>2 or key=="ground":
                        assert im.size==old.size,(rel,im.size,old.size)
                    assert im.mode=="RGBA" and im.getchannel("A").getbbox(),rel
                    im.load()
    categories = Counter(Path(k).parent.as_posix() for k in staged)
    print(categories)
    print("masters", len(list(MASTERS.glob("*.png"))), "flight sprites",sum(inventory.values()), "sheets",len(inventory))
    print("files",len(staged),"changed",sum(sha(p)!=sha(DEST/k) for k,p in staged.items()))
    return staged,inventory


if __name__=="__main__":
    parser=ArgumentParser()
    parser.add_argument("--flight-only", action="store_true")
    parser.add_argument("--install-source", action="store_true")
    args=parser.parse_args()
    candidates,counts=verify(SOURCES if args.flight_only else SOURCES+["ground"])
    if args.install_source:
        assert not args.flight_only
        assert sum(v for k,v in counts.items() if k.startswith("pale_marmor_"))==1080
        for rel,source in candidates.items():
            target=DEST/rel
            if sha(target)!=sha(source):
                copyfile(source,target)
            assert sha(target)==sha(source)
        print("Verified staged hashes against installed mod source.")
        index = MASTERS.parent / "master_hashes.json"
        hashes = json.loads(index.read_text(encoding="utf8"))
        for original in sorted(MASTERS.glob("*.png")):
            assert original.with_suffix(".txt").stat().st_size > 30
            hashes[original.relative_to(MASTERS.parent).as_posix()] = sha(original)
        index.write_text(json.dumps(hashes, indent=2, sort_keys=True) + "\n", encoding="utf8")
    release={"flight_brush_counts":counts,"files":{k:sha(v) for k,v in candidates.items()}}
    (OUT/"release.json").write_text(json.dumps(release,indent=2),encoding="utf8")
