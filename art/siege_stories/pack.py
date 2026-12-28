"""Package losslessly archived original sprite atlases using the project's brush writer."""
from pathlib import Path
import json
import sys
import tempfile
from hashlib import sha256
import numpy as np
from PIL import Image, ImageOps

here = Path(__file__).resolve().parent
sys.path[:0] = [str(here.parent / k) for k in ("cavalry_p3_icons", "faction_rework")]
import build_p3_icons as frames
import pack_faction as art

masters = here / "masters"
entries = {}
icons = []


def cells(name, cuts, ys):
    im = Image.open(masters / (name + ".png"))
    assert im.size == (1254, 1254) and im.mode == "RGBA"
    for row, (y, end) in enumerate(zip(ys, ys[1:])):
        for x, right in zip(cuts[row], cuts[row][1:]):
            cell = im.crop((x, y, right, end))
            yield cell.crop(cell.getbbox())


def prop(name, im, size, height=0, remains=False):
    pic = ImageOps.contain(im.convert("RGBa"), size, method=Image.Resampling.LANCZOS).convert("RGBA")
    w, h = pic.size
    entries["fh_" + name] = art.spr(pic, -(w//2), h//2 if remains else h+height, (170, 160), 0, remains)
    if not remains:
        art.save(art.centered(im, (56, 56), 2), art.UI / f"fh/{name}.png")
    icons.append(pic)


a = list(cells("siege", [[0,428,827,1254],[0,420,864,1254],[0,418,841,1254]], [0,411,860,1254]))
b = list(cells("remnant", [[0,418,830,1254],[0,413,825,1254],[0,414,833,1254]], [0,402,825,1254]))
for key, im, size in zip(("beacon_north","beacon_south","powder","brood","altar","staff"), a[:6],
                         [(104,121),(104,121),(122,98),(115,100),(122,124),(54,138)], strict=True):
    prop(key, im, size, -14)
for key, im in zip(("banner","powder","brood","beacon_north","beacon_south","altar"), a[6:]+b[:3], strict=True):
    prop("ruin_"+key, im, (155,79), remains=True)
for key, im in zip(("deserters","strays"), b[3:5], strict=True):
    sprite = art.centered(im, (90,80), 2)
    entries["fh_party_"+key] = art.spr(sprite,-45,64,(100,100),0)
    art.save(art.centered(im,(56,56),1),art.UI / f"fh/{key}.png")
    icons.append(sprite)
art.save(art.centered(b[5],(112,96),1),art.UI / "fh/merchant_rack.png")
for key, im, size in zip(("wisps","blast","silk"), b[6:], (83,127,103),strict=True):
    entries["fh_fx_"+key] = art.icon(im,size,24)
    icons.append(art.centered(im,(size,size)))
art.sheet(icons,6,(140,144),"siege_props")
im = Image.open(masters / "icons.png")
out = art.OUT / "gfx/skills"
icons = []
with tempfile.TemporaryDirectory() as tmp:
    frames.MASTER_DIR = frames.PROC224_DIR = tmp
    frames.TMPL_DIR = str(here.parent / "cavalry_p3_icons/templates")
    for i,key in enumerate(["fh_sabotage","career","commander","vengeance","trader","distress","tribute_clock","change","scouting"]):
        x, y = i%3*418, i//3*418
        im.crop((x+3,y+3,x+415,y+415)).save(Path(tmp)/"tile.png")
        if i == 0:
            for suffix in ("","_sw"):
                frames.OUT_PATHS[key+suffix] = str(out / (key+suffix+".png"))
            active,disabled=frames.process_active_skill("tile.png",key,crop_frac=1)
            assert np.array_equal(active[:,:,3],disabled[:,:,3])
            entries[key] = art.spr(Image.fromarray(active),-28,28,(56,56),0)
            icons.extend([Image.fromarray(active),Image.fromarray(disabled)])
        else:
            frames.OUT_PATHS[key] = str(art.UI/f"fh/{key}.png")
            active,_=frames.process_circular_icon("tile.png",key,"vanilla_status_median.png",crop_frac=1)
            icons.append(Image.fromarray(active))
art.sheet(icons,5,(61,61),"siege_skills")
art.pack("pale_fh_frontier",entries)
im = Image.open(masters / "panels.png").convert("RGB")
for key,y0,y1 in [("trader",0,456),("vengeance",459,913),("distress",917,1374)]:
    ImageOps.fit(im.crop((0,y0,im.width,y1)), (800,320), method=Image.Resampling.LANCZOS).save(
        art.UI/f"fh/{key}.jpg", quality=95,subsampling=0)
index = {"generator":"imagegen","masters":{p.name:sha256(p.read_bytes()).hexdigest() for p in sorted(masters.glob("*.png"))},"brushes":sorted(entries)}
(here/"manifest.json").write_text(json.dumps(index,indent=2)+"\n",encoding="utf8")
