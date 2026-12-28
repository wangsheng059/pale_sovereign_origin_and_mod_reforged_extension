"""Normalize left-native custom hand sprites in the existing v17 gear atlases."""
import struct
import sys
from pathlib import Path
from PIL import Image, ImageOps

here = Path(__file__).resolve().parent
sys.path.insert(0, str(here.parent/"flight_p1"))
from apply_overhead_ui_lift import parse_brush_v17_exact

root = here.parents[1]/"integration/pale_sovereign"
# Fixed position of the normalized sprite, including the two-handed lower grip.
# These coordinates are absolute so rerunning the packer cannot accumulate offsets.
locations = {
    "monk_staff": (6, 72, -59, 61), "censer_staff": (6, 72, -62, 60),
    "high_censer": (6, 72, -60, 62), "radiant_scepter": (2, 80, -61, 65),
    "greatsword": (-17, 79, -66, 42), "great_hammer": (-10, 80, -61, 47),
    "dawnstar_sword": (-19, 89, -69, 57),
}
for sheet in ("pale_crusader_gear","pale_crusader_boss_gear"):
    brush=root/"brushes"/(sheet+".brush")
    header, ref, _, _, records=parse_brush_v17_exact(brush.read_bytes())
    path=root/ref
    atlas=Image.open(path).convert("RGBA")
    edits={}
    for rec in records:
        if not rec["name"].startswith("icon_pc_"):
            continue
        for frame in rec["frames"]:
            l,r,b,t=frame["xy"]
            role=rec["name"].removeprefix("icon_pc_").removesuffix("_bloodied")
            if role not in locations:
                continue
            pos=locations[role]
            assert pos[1]-pos[0]==r-l and pos[3]-pos[2]==t-b
            struct.pack_into("<4f",rec["raw"],frame["rel_uvxy"]+16,*pos)
            if l+r>=0:
                continue
            u,v,w,h=frame["uv"]
            box=(round(u*atlas.width),round(w*atlas.height),round(v*atlas.width),round(h*atlas.height))
            edits[box]=rec["name"]
    for box,name in edits.items():
        # Mirror only this UV island. The atlas uses a bottom-up Y axis.
        atlas.paste(ImageOps.mirror(atlas.crop(box)),box)
        print(name,box)
    out=header+b"".join(r["raw"] for r in records)
    parse_brush_v17_exact(out)
    if edits:
        atlas.save(path,compress_level=9)
    brush.write_bytes(out)
