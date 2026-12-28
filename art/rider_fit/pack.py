"""Slice the original nine alpha sprites and pack four material finishes per role."""
from pathlib import Path
import hashlib
import json
import sys
import numpy as np
from PIL import Image, ImageOps

here = Path(__file__).resolve().parent
sys.path.insert(0, str(here.parent / "faction_rework"))
import pack_faction as art

source = here / "masters/rider_kit.png"
atlas = Image.open(source)
assert atlas.size == (1254, 1254) and atlas.mode == "RGBA"
# One visible shoulder only. Greenskin body parts use a left-facing native brush.
# Input coordinates are right-facing; do not mirror weapons here.
roles = [
    ("noble_pegasus_scout", 27, -40, 4),
    ("noble_pegasus_knight", 31, -42, 6),
    ("noble_gryphon_knight", 35, -44, 7),
    ("goblin_bat_rider_mask", 40, -9, 20),
    ("goblin_sky_hunter_mask", 42, -10, 22),
    ("goblin_bat_rider", 24, -37, 1),
    ("goblin_sky_hunter", 28, -39, 5),
    ("orc_sky_raider", 35, -47, 7),
    ("orc_wyvern_rider", 42, -52, 10),
]
cuts = (0, 417, 836, 1254)
ys = (0, 418, 789, 1254)
finishes = [(1, 1, 1), (1.09, 1.015, .87), (.87, .97, 1.085), (.94, .89, .86)]
entries, proof = {}, []
for i, (name, w, x, y) in enumerate(roles):
    row, col = divmod(i, 3)
    tile = atlas.crop((cuts[col], ys[row], cuts[col + 1], ys[row + 1]))
    box = tile.getchannel("A").point(lambda v: 255 if v >= 5 else 0).getbbox()
    assert box and box[0] > 0 and box[1] > 0 and box[2] < tile.width and box[3] < tile.height, (name, box)
    im = tile.crop(box)
    if i >= 3:
        im = ImageOps.mirror(im)
        x = -x - w
    h = round(im.height * w / im.width)
    # Keep two texture pixels per world pixel for close combat zoom.
    piece = art.scaled(im, (2*w, 2*h))
    for v, tint in enumerate(finishes, 1):
        a = np.array(piece)
        a[:, :, :3] = np.clip(a[:, :, :3].astype(float) * tint, 0, 255).round().astype(np.uint8)
        key = f"pale_rider_{name}_{v:02d}"
        entries[key] = dict(rgba=a, xy=(x,x+w,y-h,y),canvas=(144,180),is_decal=False,oy_m=35)
        proof.append(Image.fromarray(a))
art.sheet(proof, 4, (96,96), "rider_kit")
art.pack("pale_rider_kit",entries)
(here/"manifest.json").write_text(json.dumps(dict(generator="imagegen",sha256=hashlib.sha256(source.read_bytes()).hexdigest(),
    anchors={k:v["xy"] for k,v in entries.items()}),indent=2)+"\n",encoding="utf8")
