"""Export ImageGen saddle masters using the game's exact approved layer masks and anchors."""
from __future__ import annotations

import argparse
from functools import lru_cache
from hashlib import sha256
import json
from pathlib import Path
import re
import sys

from PIL import Image, ImageOps
import numpy as np
from scipy import ndimage as ndi

HERE = Path(__file__).resolve().parent
MOD = HERE.parents[1]
DEST = MOD / "integration/pale_sovereign"
OUT = MOD / "dist/faction_tactical/ground"
MASTERS = HERE / "masters_tactical"
sys.path.insert(0, str(HERE.parent / "cavalry_p3"))
import p3_core as core

APPEARANCES = json.loads((HERE / "ground_appearances.json").read_text(encoding="utf8"))
ARMOR = {
    "linen_caparison": ("horse_armor_linen","warhorse"),
    "mail_barding": ("horse_armor_mail","warhorse"),
    "knight_barding": ("horse_armor_knight","knight_warhorse"),
    "blessed_barding": ("horse_armor_blessed","sanctum_warhorse"),
    "bone_barding": ("horse_armor_bone","bone_warhorse"),
    "nether_iron_barding": ("horse_armor_nether_iron","knight_warhorse"),
    "leather_beast_armor": ("beast_armor_leather","dire_mount_wolf"),
    "spiked_beast_armor": ("beast_armor_spiked","dire_mount_wolf"),
    "bone_plate_beast_armor": ("beast_armor_bone","dire_mount_wolf"),
    "crude_boar_armor": ("boar_armor_crude","war_boar"),
    "ironmane_boar_armor": ("boar_armor_ironmane","ironmane_boar"),
    "carpet_saddle": ("camel_armor_carpet","camel"),
    "scale_camel_barding": ("camel_armor_scale","camel"),
    "spider_carapace": ("spider_armor_carapace","spider"),
    "bone_scale_serpent_armor": ("serpent_armor_bone_scale","necroserpent"),
    "nether_gold_serpent_armor": ("serpent_armor_nether_gold","gilded_necroserpent"),
}
LEGACY = {
    "horse": ("warhorse","bone_warhorse"), "wolf": ("dire_mount_wolf","rotten_wolf"),
    "hyena": ("tamed_hyena","rotten_hyena"), "boar": ("war_boar","rotten_boar"),
    "camel": ("camel","bone_camel"), "spider": ("spider","undead_spider"),
    "hellhound": ("hellhound","hellhound"), "serpent": ("serpent_mount","necroserpent"),
}
LAYERS = ("back","saddle","front")
W, H, CX, CY = 172, 148, 80, 74
SHEETS = ["pale_mounts"+suffix for suffix in ("","_var1","_var2","_var3","_armors","_wrecks")]
COATS = json.loads((DEST/"gfx/ui/mounts/preview/manifest.json").read_text(encoding="utf8"))["ridingLayers"]["ids"]
assert len(APPEARANCES)==151 and len(COATS)==38
REFS, SHEET_MAP, BOXES, ALPHA = {}, {}, {}, {}
PREVIEW = OUT / "gfx/ui/mounts/preview"
ITEMS = OUT / "gfx/ui/items/mounts"
PROOF = OUT / "audit"


def table():
    for sheet in SHEETS:
        p = DEST / ("brushes/" + sheet + ".brush")
        img, wh, entries = core.parse_brush_verify(p.read_bytes(), check_uv_overlap=True)
        atlas = Image.open(DEST / img).convert("RGBA")
        assert wh == atlas.size
        REFS[img] = np.asarray(atlas).copy()
        for name, r in entries.items():
            SHEET_MAP[name] = img
            BOXES[name] = (tuple(round(a*b) for a,b in zip(r["uv"], (wh[0], wh[0], wh[1], wh[1]))), tuple(map(round, r["xy"])))
            ALPHA[name] = np.array(core.crop_from_gl_atlas(atlas,r))[:, :, 3].copy()


def plate(parts):
    blank = np.zeros((H,W),dtype=np.uint8)
    for key in parts:
        x,y = placement(key)
        a = ALPHA[key]
        v = blank[y:y+a.shape[0], x:x+a.shape[1]]
        assert a.shape == v.shape, (key, a.shape, v.shape)
        np.maximum(v,a,out=v)
    return blank


def placement(key):
    x0,x1,y0,y1 = BOXES[key][1]
    return CX+x0,CY-y1


def bounds(mask):
    y,x = np.where(mask)
    if not len(x):
        raise ValueError("Empty silhouette")
    return (x.min(), y.min(), x.max()+1, y.max()+1)


@lru_cache(maxsize=8)
def source(stem,fall=False,serpent=False):
    path = MASTERS / (stem + ".png")
    cache=OUT/"keys"
    cache.mkdir(exist_ok=True)
    disk=cache/(stem+"_"+sha256(path.read_bytes()).hexdigest()[:16]+".png")
    if not disk.exists():
        with Image.open(path) as im:
            r,g,b = im.convert("RGB").getpixel((0,0))
        mode = "green" if g>max(r,b) else "magenta"
        rgba = core.chroma_key_master(str(path),mode=mode)
        Image.fromarray(rgba).save(disk,compress_level=1)
    im=Image.open(disk).convert("RGBA")
    if fall:
        im = im.rotate(-36 if serpent else -13, resample=Image.Resampling.BICUBIC, expand=True)
    return im.crop(bounds(np.asarray(im)[:,:,3]>60))


def edge_index(mask,axis):
    # The layers have the same anchor but different alpha cutouts. Use the outer
    # contour for registration so no paint can leak into the rider or the tack.
    lo = mask.argmax(axis=axis)
    hi = mask.shape[axis]-1-np.flip(mask,axis=axis).argmax(axis=axis)
    nz = np.flatnonzero(mask.any(axis=axis))
    pts = np.arange(len(lo))
    return [ndi.gaussian_filter1d(np.interp(pts,nz,a[nz]),1.5) for a in (lo,hi)]


def fit(stem, matte, fall=False, serpent=False):
    """Sample a new painting onto the original UV footprint. Input art is never edited in place."""
    a,b,c,d = bounds(matte>55)
    w,h = c-a,d-b
    sub = matte[b:d,a:c]
    ref = source(stem,fall,serpent)
    small = np.asarray(ref.resize((w*3,h*3),Image.Resampling.LANCZOS)).copy()
    live = small[:,:,3]>78
    nearest = ndi.distance_transform_edt(~live, return_distances=False,return_indices=True)
    rgb = small[nearest[0],nearest[1],:3]
    y,x = np.mgrid[:h,:w].astype('f')
    coords = []
    for axis,z in enumerate((y,x)):
        t0,t1 = edge_index(sub>60,axis)
        q0,q1 = edge_index(live,axis)
        q0,q1 = [np.interp(np.arange(len(t0))*3+1,np.arange(len(v)),v) for v in (q0,q1)]
        step = np.maximum(1,t1-t0)
        if axis==1:
            t0,t1,q0,q1,step = [v[:,None] for v in (t0,t1,q0,q1,step)]
        u = np.clip((z-t0)/step,0,1)
        # Limit localized offsets at horns, under the chin and on the saddle rim.
        adj = (q0-(t0*3+1))*(1-u)+(q1-(t1*3+1))*u
        coords.append(z*3+1+np.clip(adj,-22,22)*(0.87 if axis==0 else 0.25))
    field = np.zeros((H,W,3),dtype=np.uint8)
    for i in range(3):
        vals = ndi.map_coordinates(ndi.gaussian_filter(rgb[:,:,i].astype('f'),0.91),coords,order=1,mode="nearest")
        field[b:d,a:c,i] = np.clip(vals,0,255)
    # Extrude edge color into atlas padding, while retaining every alpha value.
    idx = ndi.distance_transform_edt(matte<56,return_distances=False,return_indices=True)
    return field[idx[0],idx[1]]


def put(key,paint):
    (u0,u1,v0,v1),_ = BOXES[key]
    crop = REFS[SHEET_MAP[key]][v0:v1,u0:u1,:]
    x,y = placement(key)
    rgb = paint[y:y+crop.shape[0],x:x+crop.shape[1]]
    assert rgb.shape == crop[:,:,:3].shape,key
    crop[:,:,:3] = np.flipud(rgb)
    assert np.array_equal(ALPHA[key],crop[::-1,:,3])


def stack(names, scale=1.0):
    im = Image.new("RGBA",(W,H))
    if scale>1.0:
        # The camp preview needs a clear border even for enlarged serpent variants.
        reach=max(-BOXES[key][1][2] for key in names)
        right=max(BOXES[key][1][1] for key in names)
        scale=min(scale,(H-CY-1.6)/max(1,reach),(W-CX-1.6)/max(1,right))
    for key in names:
        (u0,u1,v0,v1),(x0,x1,y0,y1) = BOXES[key]
        sprite = Image.fromarray(REFS[SHEET_MAP[key]][v0:v1,u0:u1,:][::-1])
        w,h = round((x1-x0)*scale), round((y1-y0)*scale)
        if (w,h)!=sprite.size:
            sprite=sprite.resize((w,h),Image.Resampling.LANCZOS)
        im.alpha_composite(sprite,(round(CX+x0*scale),round(CY-y1*scale)))
    l,t,r,b=im.getbbox()
    assert l>0 and r<W and t>0 and b<H,(names,im.getbbox())
    return im


def keys(k):
    return ["pale_mount_"+part+"_"+k for part in LAYERS]


def parts(armor,broken=False):
    return ["pale_marmor_"+pose+"_"+armor+("_damaged" if broken else "") for pose in ("back","front")]


def export_icon(image,path,portrait=True):
    if not (DEST/path.relative_to(OUT)).exists():
        if path.name.startswith("pale_mount_spectral_warhorse"):
            return
        raise ValueError("Missing UI target "+str(path))
    path.parent.mkdir(exist_ok=True,parents=True)
    l,t,r,b = image.getbbox()
    if portrait:
        size = min(b-t,round((r-l)*.64))
        image = ImageOps.mirror(image.crop((r-size,t,r,t+size)))
    else:
        image=image.crop((l,t,r,b))
    thumb=ImageOps.contain(image,(68,68),Image.Resampling.LANCZOS)
    box=Image.new("RGBA",(70,70))
    box.alpha_composite(thumb,((70-thumb.width)//2,(70-thumb.height)//2))
    box.save(path)


def proof(name, samples, columns):
    board=Image.new("RGBA",(W*columns,H*((len(samples)+columns-1)//columns)),(73,66,54,255))
    for i,im in enumerate(samples):
        board.alpha_composite(im,((i%columns)*W,i//columns*H))
    board.convert("RGB").save(PROOF / (name+".png"))


def export(sample=False):
    for p in (PREVIEW, ITEMS, PROOF):
        p.mkdir(parents=True,exist_ok=True)
    table()
    arrivals = [k for k,s in APPEARANCES.items() if (MASTERS/(s+".png")).is_file()]
    if not sample and len(arrivals)<len(APPEARANCES):
        raise ValueError(sorted(set(APPEARANCES)-set(arrivals)))
    for k in arrivals:
        ids=keys(k)
        paint=fit(APPEARANCES[k],plate(ids))
        for key in ids:
            put(key,paint)
        export_icon(stack(ids), ITEMS/("pale_mount_"+k+"_70x70.png"))
    import build_mounts_p3 as legacy
    for k in COATS:
        if k not in arrivals:
            continue
        scale = legacy.TIER_SCALES.get(k,1.0)
        if k=='hellfire_destrier':
            scale=min(1.32/1.26,scale)
        stack(keys(k),scale).save(PREVIEW/(k+"_composite.png"))
    proof("ground_bases", [stack(keys(k)) for k in COATS if k in arrivals],6)
    for vi in range(4):
        names = [k for k in COATS if vi==0 or vi<3 or k!="spectral_warhorse"]
        suffix="" if vi==0 else "_v"+str(vi)
        sheet=Image.new("RGBA",(W*9,H*13))
        for i,mid in enumerate(names):
            k=mid+suffix
            names3=keys(k)
            for j,group in enumerate([names3[:2],names3[2:],["pale_mount_inj_"+k]]):
                if j==2 and mid=="spectral_warhorse":
                    continue
                tile=stack(group)
                sheet.paste(tile,((3*(i%3)+j)*W,(i//3)*H))
                if vi==0 and mid in ("warhorse","dire_mount_wolf","spectral_warhorse"):
                    if j==2:
                        tile.save(PREVIEW/(mid+"_injury.png"))
                    else:
                        for layer in group:
                            stack([layer]).save(PREVIEW/(mid+"_"+layer.split("_")[2]+".png"))
        if not sample:
            sheet.save(PREVIEW/("riding_layers"+suffix+".png"))
            proof("appearances"+str(vi),[stack(keys(mid+suffix)) for mid in names],6)
    armor_review=[]
    for front in sorted(ALPHA):
        if not front.startswith("pale_marmor_front_") or front.endswith("_damaged"):
            continue
        aid=front[len("pale_marmor_front_"):]
        original=re.sub("_(wolf|hellhound|hyena)$","",aid)
        src,base=ARMOR[original]
        if aid!=original:
            base={"wolf":"dire_mount_wolf","hyena":"tamed_hyena","hellhound":"hellhound"}[aid.rsplit("_",1)[1]]
        body=keys(base)
        full=plate(body+parts(aid))
        paint=fit("master_"+src+"_v4",full)
        for broken in (False,True):
            a1,a2=parts(aid,broken)
            for layer in (a1,a2):
                put(layer,paint)
                stack([layer]).save(PREVIEW/(layer[len("pale_marmor_"):].split("_",1)[1].removesuffix("_damaged")+"_"+layer.split("_")[2]+("_damaged" if broken else "")+".png"))
            combination=stack(body[:2]+[a1,body[2],a2])
            if aid=="mail_barding":
                combination.save(PREVIEW/("warhorse_mail_barding"+("_damaged" if broken else "")+"_composite.png"))
            if aid==original:
                armor_review.append(combination)
                if not broken:
                    icon = aid.removesuffix("_armor") if aid!="scale_camel_barding" else "scale_camel"
                    export_icon(stack([a1,a2]),ITEMS/"armor"/("pale_marmor_"+icon+".png"),False)
    proof("barding",armor_review,6)
    wrecks=[]
    for k in sorted(ALPHA):
        if not k.startswith("pale_mount_wreck_"):
            continue
        mid=k[len("pale_mount_wreck_"):]
        if mid.endswith(("_living","_undead")):
            family, dead=mid.rsplit("_",1)
            mid=LEGACY[family][int(dead=="undead")]
        mid=mid.removesuffix("_v0")
        if mid not in arrivals:
            continue
        put(k,fit(APPEARANCES[mid],plate([k]),True,"serpent" in mid))
        if k.endswith("_v0"):
            wrecks.append(stack([k]))
    proof("fallen",wrecks,6)
    if sample:
        print("Inspection",len(arrivals))
        return
    for img,buffer in REFS.items():
        clean = np.asarray(Image.open(DEST/img).convert("RGBA"))
        assert np.array_equal(clean[:,:,3],buffer[:,:,3])
        assert buffer.shape == clean.shape
        Image.fromarray(buffer).save(OUT/img)
    paths = list((OUT/"gfx").rglob("*.png"))
    for file in paths:
        current=DEST/file.relative_to(OUT)
        assert current.exists(),file
        with Image.open(current) as a, Image.open(file) as b:
            assert a.size==b.size and b.mode=="RGBA",file
    assert len(list(ITEMS.glob("*.png"))) == len(arrivals)-3
    assert len(list((ITEMS/"armor").glob("*.png"))) == len(ARMOR)
    report=dict(appearances=len(arrivals),layers=len(ALPHA),armors=len(ARMOR),fall=len(wrecks),files={f.relative_to(OUT).as_posix():sha256(f.read_bytes()).hexdigest() for f in paths})
    (OUT/"layout.json").write_text(json.dumps(report,indent=2),encoding="utf8")
    print("Released to staging",len(paths),"files with original alpha, UVs, offsets and dimensions.")


if __name__=="__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument("--sample",action="store_true")
    export(parser.parse_args().sample)
