"""Compile the original demon horn layer and the integrated skill icons to a native v17 sheet."""
from io import BytesIO
from pathlib import Path
import hashlib
import json
import sys
import zipfile

import numpy as np
from PIL import Image

HERE = Path(__file__).resolve().parent
BASE = HERE.parents[1]
MOD = BASE / "integration/pale_sovereign"
sys.path.insert(0, str(HERE.parent / "cavalry_p3"))
from p3_core import crop_from_gl_atlas, pack_atlas_and_write_brush, parse_brush_verify

ICONS = {
    "sb2_chokentoss": 0, "sb_acciattack": 69, "sb_backstab": 61, "sb_beartrap": 40,
    "sb_devablow": 37, "sb_gale": 56, "sb_judo": 52, "sb_multishot": 11,
    "sb_pull": 57, "sb_stormfury": 60
}


def main():
    manifest = json.loads((BASE / "manifest.json").read_text(encoding="utf8"))
    src, = (item for item in manifest["sources"] if "剑宗首徒" in item["name"])
    archive = BASE.parent / manifest["snapshot"] / "packages" / src["name"]
    assert hashlib.sha256(archive.read_bytes()).hexdigest() == src["sha256"]
    sprites = {}
    with zipfile.ZipFile(archive) as z:
        for role, number in ICONS.items():
            path = f"ui/xx{number}.png"
            skill = z.read(f"scripts/skills/actives/{role}_skill.nut").decode("utf8")
            assert f'this.m.Icon = "{path}"' in skill
            src_icon = Image.open(BytesIO(z.read("gfx/" + path))).convert("RGBA")
            assert src_icon.size == (56, 56)
            sprites[f"pale_{role}"] = dict(rgba=np.array(src_icon), xy=(-28, 28, -28, 28),
                                          canvas=src_icon.size, is_decal=False)

    # The in-game effect applies its own crimson tint. Keep a neutral master and
    # store the layer at twice its display size. Avoid counting near-zero alpha padding.
    master = Image.open(HERE / "xxhorn_1_source.png")
    assert master.mode == "RGBA" and master.width >= 1024
    bounds = master.getchannel("A").point(lambda a: 255 if a > 1 else 0).getbbox()
    layer = master.crop(bounds).resize((124, 64), Image.Resampling.LANCZOS)
    sprites["xxhorn_1"] = dict(rgba=np.array(layer), xy=(-26, 36, 32, 64),
                               canvas=(104, 142), is_decal=False)
    atlas = MOD / "gfx/pale_integrated_overlays.png"
    brush = MOD / "brushes/pale_integrated_overlays.brush"
    ref = atlas.relative_to(MOD).as_posix()
    pack_atlas_and_write_brush(sprites, atlas, brush, ref)
    target, size, table = parse_brush_verify(brush.read_bytes())
    loaded = Image.open(atlas)
    assert target == ref and loaded.size == size and table.keys() == sprites.keys()
    for name, source in sprites.items():
        assert table[name]["xy"] == source["xy"]
        assert np.array_equal(np.asarray(crop_from_gl_atlas(loaded, table[name])), source["rgba"]), name
    print(len(sprites), "atlas entries verified byte-for-byte, texture size", size)


if __name__ == "__main__":
    main()
