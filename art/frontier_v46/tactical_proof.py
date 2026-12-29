"""Assemble a temporary ground proof using the exact runtime sprite offsets.
All game references stay in the local proof folder. Only new original layers are exported.
"""
from __future__ import annotations

from functools import lru_cache
import io
import json
from pathlib import Path
import sys
from zipfile import ZipFile

from PIL import Image, ImageOps, ImageFilter
import numpy as np
from scipy import ndimage as ndi

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
V = ROOT / "integration/pale_sovereign"
MASTER = HERE / "masters_units"
PROOF = ROOT / "dist/frontier_checks"
sys.path.insert(0, str(HERE.parent / "cavalry_p3"))
import p3_core as C


@lru_cache(maxsize=9)
def parts(name):
    if name.startswith("pale_"):
        path, _, table = C.parse_brush_verify((V / "brushes" / (name + ".brush")).read_bytes(), True)
        return Image.open(V / path).convert("RGBA"), table
    with ZipFile(ROOT.parent / "data/data_001.dat") as archive:
        path, _, table = C.parse_brush_verify(archive.read("brushes/" + name + ".brush"), False)
        return Image.open(io.BytesIO(archive.read(path))).convert("RGBA"), table


def place(panel, key, sheet, pos, dx=0, dy=0, scale=1, flip=False):
    atlas, table = parts(sheet)
    C.paste_bb_sprite(panel, *pos, atlas, table[key], ox=dx, oy=dy, flip=flip, scale=scale)


def grass(w, h):
    atlas, table = parts("terrain")
    bits = []
    for key in ("tile_grass_01", "tile_grass_02"):
        tile = C.crop_from_gl_atlas(atlas, table[key]).crop((40, 38, 130, 76))
        assert tile.getextrema()[3][0] == 255
        bits.append(tile)
    out = Image.new("RGBA", (w, h))
    for j, y in enumerate(range(0, h, tile.height)):
        for i, x in enumerate(range(0, w, tile.width)):
            sample = bits[(i//2+j//2) % 2]
            if j % 2:
                sample = ImageOps.flip(sample)
            if i % 2:
                sample = ImageOps.mirror(sample)
            out.paste(sample, (x, y))
    return out


def sprite(raw, w):
    raw = raw.convert("RGBA")
    a = np.array(raw.getchannel("A"))
    box = Image.fromarray((a > 40).astype("uint8")).getbbox()
    src = raw.crop(box)
    return src.convert("RGBa").resize((w, round(src.height*w/src.width)), Image.Resampling.LANCZOS).convert("RGBA")


def split(pic):
    # Route the near neck, the pommel and the girth in front of the native rider layers.
    x, y = np.meshgrid(np.arange(pic.width)/pic.width, np.arange(pic.height)/pic.height)
    boundary = np.interp(x, (0,.198,.252,.296,.352,.40,.44,.47,.51,.545,.569,.61,.83,1),
                       (.53,.44,.434,.404,.395,.38,.346,.231,.217,.255,.17,.0,0,0))
    front = y > boundary
    a = np.array(pic)
    b = a.copy()
    a[front] = 0
    b[~front] = 0
    return Image.fromarray(a), Image.fromarray(b)


def stats(photo):
    src = np.asarray(photo)
    m = src[:, :, 3] >= 128
    y, x = np.where(m)
    vals = np.dot(src[:, :, :3].astype(float), [0.299, 0.587, 0.114])
    interior = ndi.binary_erosion(m, iterations=1)
    return dict(wh=list(photo.size), med=round(np.median(vals[m]),1), p90=round(np.percentile(vals[m], 90),1),
                texture=round(np.sqrt(np.mean(np.square(ndi.laplace(vals)[interior]))),1),
                flat_frac=round(np.unique(x[y>=y.max()-.012*(y.max()-y.min()+1)]).size/int(x.max()-x.min()+1),4))


def rider(panel, pos, head=True, arms=False, dx=-13, dy=34):
    place(panel,"bust_naked_body_01","entity_0",pos,dx,dy,.94)
    place(panel,"bust_body_96","entity_5",pos,dx,dy,.94)
    if head:
        place(panel,"bust_head_12","entity_0",pos,dx,dy)
        place(panel,"hair_brown_10","entity_0",pos,dx,dy)
        place(panel,"beard_brown_07","entity_0",pos,dx,dy)
    else:
        place(panel,"bust_helmet_194","entity_5",pos,dx,dy)
    if arms:
        place(panel,"icon_pale_fh_khan_cleaver","pale_frontier_v46",pos,dx-78,dy+12)


def mounted(panel, pos, pic, occupied=False, head=True, arms=False):
    place(panel,"bust_base_player","entity_0",pos,0,4,1.32)
    back, front = split(pic)
    location = (pos[0]-round(.452*pic.width),pos[1]+74-pic.height)
    panel.alpha_composite(back,location)
    if occupied:
        rider(panel,pos,head,arms)
    panel.alpha_composite(front,location)


def benchmark(panel, key, pos, scale):
    place(panel, "bust_base_player", "entity_0", pos, 0,4,scale)
    for part in ("back","saddle","front"):
        place(panel, "pale_mount_"+part+"_"+key, "pale_mounts",pos)


def portrait(key, width, soften=0):
    path = MASTER / (key + ".png")
    if not path.exists():
        path = HERE / "masters_studies" / (key + ".png")
    im = sprite(Image.open(path), width)
    if soften:
        im = im.convert("RGBa").filter(ImageFilter.GaussianBlur(soften)).convert("RGBA")
    return im


def heroes():
    board=grass(1110,202)
    forms=(("rock_unhold",142,1.30,73,0),("orc_ironscar_ravager",112,1.23,69,.32),("frostmane_khan",98,1.08,60,.33))
    origin=109
    benchmark(board,"warhorse",(83,origin),1.26)
    for x,(key,width,scale,base,soft) in zip((253,412,570),forms):
        pic=portrait(key,width,soft)
        print(key,stats(pic))
        place(board,"bust_base_beasts" if key=="rock_unhold" else "bust_base_player", "entity_0",(x,origin),0,4,scale)
        board.alpha_composite(pic,(x-pic.width//2,origin+base-pic.height))
        if key=="frostmane_khan":
            place(board,"icon_pale_fh_khan_cleaver","pale_frontier_v46",(x,origin),-7,-14)
    for x,arms in [(769,False),(997,True)]:
        beast=portrait("tundra_mammoth",162)
        back,front=split(beast)
        place(board,"bust_base_player","entity_0",(x,origin),0,4,1.32)
        where=x-round(.452*beast.width),origin+74-beast.height
        board.alpha_composite(back,where)
        board.alpha_composite(pic,(x-13-pic.width//2,origin+21-pic.height))
        if arms:
            place(board,"icon_pale_fh_khan_cleaver","pale_frontier_v46",(x,origin),-20,14)
        board.alpha_composite(front,where)
    board.save(PROOF / "frontier_roster_1x.png")
    board.resize((board.width*2,board.height*2),Image.Resampling.NEAREST).save(PROOF / "frontier_roster_2x.png")


def main():
    PROOF.mkdir(parents=True,exist_ok=True)
    heroes()
    raw=Image.open(MASTER / "tundra_mammoth.png").convert("RGBA")
    animal=sprite(raw,162)
    board=grass(880,188)
    benchmark(board,"warhorse",(82,97),1.26)
    benchmark(board,"serpent_mount",(237,97),1.26)
    mounted(board,(401,97),animal)
    mounted(board,(589,97),animal,True)
    mounted(board,(777,97),animal,True,False)
    board.save(PROOF / "tundra_fit_1x.png")
    board.resize((1760,376),Image.Resampling.NEAREST).save(PROOF / "tundra_fit_2x.png")
    print(json.dumps(dict(original=stats(raw),sprite=stats(animal))))


if __name__ == "__main__":
    main()
