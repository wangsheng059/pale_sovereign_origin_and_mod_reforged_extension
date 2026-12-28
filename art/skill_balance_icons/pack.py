"""Frame original triptychs with the project vanilla templates. No illustration is drawn here."""
from pathlib import Path
import sys
import tempfile
from PIL import Image, ImageOps
import numpy as np
here = Path(__file__).resolve().parent
sys.path[:0] = [str(here.parent / k) for k in ("cavalry_p3_icons", "faction_rework")]
import build_p3_icons as frames
import pack_faction as art

rows = [
    ("wyvern_scales", "fh_marshal_rally", "fh_marshal_rally_status"),
    ("flamewing_scales", "flamewing_phase2", "gryphon_apex"),
    ("eagle_eyes", "frost_eagle", "vulture_carrion"),
    ("gargoyle_stone", "vampiric_bat", "frost_raven"),
    ("barrow_crows", "fh_vizier_decree", "fh_vizier_decree_status"),
    ("fh_king_bane", "fh_aerie_dive", "fh_eagle_snipe"),
]
active = {"fh_marshal_rally","fh_vizier_decree"}
out = art.OUT / "gfx/skills"
atlas = {}
icons = []
sample = "--sample" in sys.argv
with tempfile.TemporaryDirectory() as tmp:
    frames.MASTER_DIR = frames.PROC224_DIR = tmp
    frames.TMPL_DIR = str(here.parent / "cavalry_p3_icons/templates")
    for i, row in enumerate(rows[:1] if sample else rows):
        im = Image.open(here / "masters" / f"sk{i}.png")
        w,h = im.size
        assert min(w//3,h) >= 224
        for j,key in enumerate(row):
            name = "pale_" + key
            tile = im.crop((round(w*j/3)+2,0,round(w*(j+1)/3)-2,h))
            tile.save(Path(tmp)/"tile.png")
            for suffix in ("","_sw"):
                frames.OUT_PATHS[name+suffix] = str(out / (name+suffix+".png"))
            if key in active:
                a,sw = frames.process_active_skill("tile.png",name,crop_frac=1)
                assert np.array_equal(a[:,:,3],sw[:,:,3])
                atlas[name] = art.spr(Image.fromarray(a),-28,28,(56,56),0)
                icons.extend([Image.fromarray(a),Image.fromarray(sw)])
            else:
                a,_ = frames.process_circular_icon("tile.png",name,"vanilla_status_median.png",crop_frac=1)
                icons.append(Image.fromarray(a))
                if key.endswith("_status") or key=="flamewing_phase2":
                    atlas["mini_"+name.removesuffix("_status")] = art.icon(Image.fromarray(a),20,43,0)
            assert a.shape==(56,56,4)
            assert not np.any((a[:,:,1]==255)&(a[:,:,0]==0)&(a[:,:,2]==0)&(a[:,:,3]>0))
    if not sample:
        assert len(atlas)==5
        print(art.B.write_packed_brush_and_png(atlas,art.OUT,"pale_balance.brush","gfx/pale_balance.png"))
review=Image.new("RGB",(len(icons)*60,120),(42,35,30))
review.paste((222,197,153),(0,60,review.width,120))
for i,im in enumerate(icons):
    for y in (2,62):
        review.paste(im,(2+60*i,y),im)
review.save(here / ("sample.png" if sample else "review.png"))
