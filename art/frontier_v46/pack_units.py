"""Pack and verify the new mammoth, mount armor and wild creature layers.

Only generated masters supply pixels. Polygons are selection paths in the original
paintings, not painted geometry. No old game sprite is composited into a master.
"""
from __future__ import annotations

from functools import lru_cache
import hashlib
import json
from pathlib import Path
import sys

import numpy as np
from matplotlib.path import Path as Selection
from PIL import Image, ImageFilter, ImageOps
from scipy import ndimage as ndi

import tactical_proof as tp

ROOT = Path(__file__).resolve().parent
sys.path.insert(0, str(ROOT.parent / "faction_rework"))
import pack_faction as art

C = tp.C
V = art.OUT
GFX = V / "gfx"
SOURCE = ROOT / "masters_units"
CANVAS = 172, 148
ORIGIN = 80, 74
MAMMOTHS = ("tundra_mammoth", "war_mammoth", "undead_mammoth", "dread_war_mammoth")
WILD = ("wild_tundra_mammoth", "barbarian_tundra_mammoth", "wild_undead_mammoth")
ARMOR = {
    "mammoth_hide_war_harness": ("tundra_mammoth_hide", "tundra_mammoth"),
    "mammoth_iron_spiked_barding": ("war_mammoth_iron", "war_mammoth"),
    "nether_bone_mammoth_barding": ("undead_mammoth_bone", "undead_mammoth"),
    "bone_spike_boar_saddle": ("bone_spike_boar_saddle", "war_boar"),
    "blackstone_imperial_barding": ("blackstone_imperial_barding", "nightmare"),
}
ART = {}
FILES = {}
USED = {}
MEASURED = {}
LAYERS = {}
REFS = {}


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


@lru_cache(maxsize=7)
def master(key):
    path = SOURCE / (key + ".png")
    info = json.loads(path.with_suffix(".json").read_text("utf8"))
    assert info["sha256"] == digest(path) and info["generator"] == "imagegen", key
    USED[key] = info["sha256"]
    with Image.open(path) as img:
        assert img.mode == "RGBA" and img.getchannel("A").getextrema() in ((0, 254), (0, 255)), key
        return img.copy()


def clean(im):
    a = np.array(im)
    a[a[:, :, 3] < 8] = 0
    return Image.fromarray(a)


def tight(im, threshold=60):
    a = np.asarray(im)[:, :, 3] > threshold
    yy, xx = np.where(a)
    return int(xx.min()), int(yy.min()), int(xx.max()) + 1, int(yy.max()) + 1


def cell(key, index, cols=2, rows=2):
    im = master(key)
    x, y = index % cols, index // cols
    tile = im.crop((x*im.width//cols, y*im.height//rows, (x+1)*im.width//cols, (y+1)*im.height//rows))
    a = np.asarray(tile)[:, :, 3]
    assert max(a[0].max(), a[-1].max(), a[:, 0].max(), a[:, -1].max()) < 44, (key, index)
    return clean(tile)


def fit(source, wh, soft=0.0):
    small = source.convert("RGBa").resize(wh, Image.Resampling.LANCZOS)
    if soft:
        small = small.filter(ImageFilter.GaussianBlur(soft))
    return clean(small.convert("RGBA"))


def soft_sprite(raw, width, limit=54.7, wh=None):
    raw = raw.crop(tight(raw, 40))
    wh = wh or (width, round(raw.height * width / raw.width))
    for blur in (0, .22, .28, .32, .36, .39, .42, .44, .46, .49, .51, .53, .55, .58, .60, .63):
        piece = fit(raw, wh, blur)
        if tp.stats(piece)["texture"] <= limit:
            return piece
    raise ValueError(("difficult texture", tp.stats(piece)))


def measured(key, raw, img):
    raw_flat = tp.stats(raw)["flat_frac"]
    stats = tp.stats(img)
    stats["source_flat"] = raw_flat
    MEASURED[key] = stats
    assert raw_flat <= .28 and stats["texture"] <= 55, (key, stats)
    return img


def clip(im, mask):
    a = np.array(im)
    a[~mask] = 0
    return Image.fromarray(a)


def select(im, ratio, polygons):
    # Extract inside/outside mattes by tracing the outline of the supplied garment.
    out = np.zeros((im.height, im.width), bool)
    for p in polygons:
        minus = p[0] == "-"
        vertices = np.array([list(map(float, pair.split(","))) for pair in p.lstrip("-").split()])
        vertices *= (im.width / ratio[0], im.height / ratio[1])
        x, y = np.floor(np.min(vertices, axis=0)).astype(int)
        u, v = np.ceil(np.max(vertices, axis=0)).astype(int)
        x, y = max(0,x), max(0,y)
        u, v = min(u,im.width), min(v,im.height)
        yy, xx = np.mgrid[y:v, x:u]
        keep = Selection(vertices).contains_points(np.column_stack((xx.ravel()+.5, yy.ravel()+.5)))
        sub = out[y:v, x:u]
        sub[keep.reshape(sub.shape)] = not minus
    return out


def add(key, im, xy=None, canvas=CANVAS, offset=35, decal=False):
    assert key not in ART
    if xy is None:
        assert im.size == CANVAS
        xy = -ORIGIN[0], ORIGIN[1]
        LAYERS[key] = im
    ART[key] = art.spr(im, *xy, canvas, offset, decal)


def ui(path, im):
    assert path not in FILES and im.getbbox()
    art.save(im, GFX / "ui" / path)
    FILES[path] = list(im.size)


def stack(*pieces):
    im = Image.new("RGBA", CANVAS)
    for p in pieces:
        im.alpha_composite(p)
    return im


def pad(im, x=7, end=148):
    out = Image.new("RGBA", CANVAS)
    out.alpha_composite(im, (x, end-im.height))
    assert out.getbbox()[2] < CANVAS[0]
    return out


def center_icon(im, size, margin=1):
    out = Image.new("RGBA", size)
    sub = ImageOps.contain(im.crop(im.getbbox()), (size[0]-2*margin, size[1]-2*margin), Image.Resampling.LANCZOS)
    out.alpha_composite(sub, ((size[0]-sub.width)//2, (size[1]-sub.height)//2))
    return out


def icon_pair(appearance, img):
    folder = "items/mounts/pale_mount_" + appearance
    l, t, r, b = img.getbbox()
    side = min(b-t, round((r-l)*.64))
    port = ImageOps.mirror(img.crop((r-side, t, r, t+side)))
    ui(folder+"_70x70.png", center_icon(port, (70, 70)))
    ui(folder+"_70x140.png", center_icon(img, (70, 140)))


def verify(name, brushes):
    path, dims, entries = C.parse_brush_verify((V / "brushes" / (name+".brush")).read_bytes(), True)
    atlas = Image.open(V / path).convert("RGBA")
    assert atlas.size == dims and set(entries) == set(brushes)
    for key, r in entries.items():
        want = brushes[key]
        got = C.crop_from_gl_atlas(atlas, r)
        assert r["xy"] == tuple(want["xy"]) and (r["sw"], r["sh"]) == want["canvas"], key
        assert np.array_equal(np.array(got), want["rgba"]), key
    return path


def include(sheet, assembled, record):
    assert len(assembled) == len(set(assembled))
    info = art.pack(sheet, assembled)
    path = verify(sheet, assembled)
    result = dict(masters=USED, atlas=info, png=digest(V/path), brushes=sorted(assembled),
                  metrics=MEASURED, paths=dict(sorted(FILES.items())))
    (ROOT / record).write_text(json.dumps(result, ensure_ascii=False, indent=2)+"\n", encoding="utf8")
    print(sheet, len(assembled), "brushes", len(USED), "masters", len(FILES), "UI images")

@lru_cache(maxsize=2)
def injury(dead):
    # Keep only the colored wounds and the original ink immediately surrounding them.
    im = master("undead_mammoth_injured" if dead else "tundra_mammoth_injured")
    r, g, b, alpha = np.asarray(im).astype("int16").transpose(2, 0, 1)
    if dead:
        roi = select(im, im.size, [
            "720,478 901,319 971,412 956,540 835,634",
            "1008,304 1066,327 1127,316 1139,368 1109,422 1082,376 1024,396 995,371",
            "1150,672 1240,668 1300,774 1268,837 1161,820",
        ])
        mark = (g-r > 7) & (b-r > 6)
        ink = ndi.binary_dilation(mark & roi, iterations=9) & (r < 37) & (g < 39)
        mark = mark | ink
    else:
        roi = select(im, im.size, [
            "721,458 842,352 886,426 866,511 803,570 727,506",
            "1005,300 1072,343 1034,427 1010,394",
            "1340,749 1393,709 1390,768 1340,792",
        ])
        mark = (r > g*2.6) & (g < 41) & (r > b*1.6) & (r > 23)
    keep = ndi.binary_closing(mark & roi, iterations=2)
    keep = ndi.binary_dilation(keep, iterations=3)
    sub = clip(im, keep)
    ref = master("undead_mammoth" if dead else "tundra_mammoth")
    return pad(fit(sub.crop(tight(ref)), (162, 111)))


def carcass(key, im, w=151):
    photo = soft_sprite(im, w)
    add(key, photo, (-photo.width//2, photo.height//2), (172, 118), 35, True)


def mount_parts():
    for family in MAMMOTHS:
        dead = family in MAMMOTHS[2:]
        for v in range(4):
            appearance = family + ("_v"+str(v) if v else "")
            source = "war_mammoth_silver" if appearance == "war_mammoth_v3" else appearance
            raw = master(source)
            photo = measured(appearance, raw, soft_sprite(raw, 162, wh=(162, 111)))
            behind, fore = tp.split(photo)
            # Isolate the painted leather seat. Never paint or fill a missing seam.
            seat = select(behind, (162, 111), [
                "38,20 84,20 83,34 63,47 47,46 38,39",
            ])
            back, saddle, front = pad(clip(behind, ~seat)), pad(clip(behind, seat)), pad(fore)
            image = pad(photo)
            assert np.array_equal(np.asarray(stack(back, saddle, front)), np.asarray(image)), appearance
            wounds = clip(injury(dead), np.array(image)[:, :, 3] >= 160)
            assert (np.array(wounds)[:, :, 3] > 55).sum() > 85
            prefix = f"mounts/preview/fh_{family}_v{v}_"
            for side, piece in (("back", back), ("saddle", saddle), ("front", front), ("inj", wounds)):
                add("pale_mount_"+side+"_"+appearance, piece)
                if side != "saddle":
                    ui(prefix+side+".png", stack(back, saddle) if side == "back" else piece)
            icon_pair(appearance, image)
            down = master(source+"_wreck") if source == "war_mammoth_silver" else cell(family+"_wrecks", v)
            carcass(f"pale_mount_wreck_{family}_v{v}", down)
            if not v:
                # The raised pommel and buckle remain visible in front of the rider.
                metal = select(image, CANVAS, [
                    "81,63 83,59 89,59 90,61 88,64 88,67 91,70 86,70 82,68",
                    "60,117 67,117 69,118 69,126 61,126",
                ])
                tack = clip(image, metal)
                add("pale_tack_"+family, tack)
                ui("mounts/preview/fh_"+family+"_tack.png", tack)


# Selection coordinates in 610 x 407 proofs of the three 1536 x 1024 master pairs.
# The raised saddle, skin and especially the eyes and tusks belong to the mount.
SELECTIONS = [
    [
        "387,106 410,73 454,62 492,70 508,89 504,112 492,107 462,117 437,111 418,105 399,113",
        "48,285 69,241 104,197 132,147 161,128 163,152 179,178 198,183 186,216 204,243 246,241 262,201 261,164 285,152 303,175 362,224 382,253 399,277 420,282 441,263 451,292 450,315 417,357 348,323 294,283 258,298 224,311 196,324 159,349 121,313 74,289",
    ],
    [
        "396,92 421,62 452,48 486,64 506,98 489,94 473,100 455,110 436,99 419,96 405,103",
        "27,240 51,196 78,161 114,142 161,131 164,155 145,193 134,250 274,261 275,203 264,181 275,162 307,204 349,241 380,245 392,269 413,277 434,264 444,273 448,299 467,328 449,349 382,387 303,348 269,355 190,355 111,341 62,314 36,283",
    ],
    [
        "395,81 424,61 440,59 462,37 479,59 493,85 472,85 462,93 445,85 414,90 399,99",
        "20,244 31,209 71,169 94,145 107,135 107,148 126,126 146,115 144,132 163,129 163,149 141,200 133,246 261,264 269,237 263,194 289,153 310,140 324,137 346,166 366,192 382,209 378,247 346,218 302,208 283,195 277,224 295,243 350,263 365,251 386,269 405,278 430,277 441,259 454,330 429,355 418,372 391,357 360,378 340,359 311,378 277,347 270,319 251,342 228,297 203,297 193,341 175,316 164,317 157,338 139,315 125,310 117,325 98,298 83,284 70,300 61,268 44,261 34,286 25,260",
    ],
    [
        "181,801 224,693 248,671 313,654 342,689 401,683 409,754 434,784 465,800 472,923 408,948 395,960 381,928 349,921 330,945 316,915 268,896 250,916 249,882 216,865 199,881 200,851 178,828",
        "589,714 657,765 709,798 773,827 889,850 870,907 772,897 685,864 583,812",
    ],
    [
        "890,357 947,318 1021,342 1039,325 1050,352 1097,318 1112,363 1084,380 1047,443 1031,446 999,403 943,374 901,382",
        "127,752 160,648 218,562 285,529 351,522 388,546 340,610 283,786 467,829 478,976 514,999 489,1004 376,985 311,953 192,923 138,859",
        "527,864 563,818 589,818 616,637 668,536 690,597 729,615 772,546 839,477 875,449 900,555 948,599 957,646 945,701 974,770 1001,894 965,951 887,999 751,1033 561,1023 575,954",
    ],
]
BROKEN = [
    ["-133,211 149,200 150,227 162,221 177,242 166,275 146,298 123,308 125,266 121,239",
     "-89,262 109,255 116,275 112,303 94,288",
     "-80,174 117,144 103,167 95,184 83,193"],
    ["-81,261 103,253 108,278 115,273 102,312 79,303 58,278",
     "-146,303 168,298 161,334 141,332"],
    ["-112,180 131,173 139,191 103,214 108,198",
     "-110,286 154,266 173,272 144,291 132,311 105,305",
     "-310,165 325,166 322,182 302,180",
     "-369,349 413,306 405,335 374,369"],
    ["-317,857 375,817 420,816 409,850 357,872",
     "-213,758 277,724 262,757 191,790",
     "-712,882 764,827 805,816 756,866 731,895"],
    ["-174,825 202,737 240,718 269,815 237,889 205,858",
     "-579,859 600,817 647,793 676,838 680,886 600,939",
     "-775,560 845,477 844,585 800,645 747,664",
     "-364,942 447,953 424,991 354,955"],
]

@lru_cache(maxsize=4)
def reference(identity):
    if identity in MAMMOTHS:
        return master(identity)
    name = {"war_boar": "master_boar_bare_v4", "nightmare": "master_nightmare_v4"}[identity]
    path = ROOT.parent / "faction_rework/masters_tactical" / (name+".png")
    return Image.fromarray(C.chroma_key_master(str(path), mode="green"))


def original_part(identity, part):
    key = f"pale_mount_{part}_{identity}"
    if key in LAYERS:
        return LAYERS[key]
    output = Image.new("RGBA", CANVAS)
    tp.place(output, key, "pale_mounts", ORIGIN)
    return output


def register(im, ratio, select_paths, identity, key):
    # IoU is measured before masking. Keep it independent of the delivery alpha.
    ref = reference(identity)
    a = np.array(ref)[:, :, 3] >= 128
    b = np.array(im)[:, :, 3] >= 128
    score = float((a & b).sum() / (a | b).sum())
    MEASURED[key] = {"body_iou": round(score, 5)}
    assert score >= .97, (key, score)
    fitted = clip(im, select(im, ratio, select_paths))
    back, saddle, front = (original_part(identity, p) for p in ("back", "saddle", "front"))
    mount = stack(back, saddle, front)
    l, t, r, b = tight(mount)
    dress = fit(fitted.crop(tight(ref)), (r-l, b-t), .33)
    full = pad(dress, l, b)
    # The skirt belongs to the rear until it crosses the actual native front layer.
    near = np.asarray(front)[:, :, 3] > 70
    return clip(full, ~near), clip(full, near)


def gear():
    for i, (armor, (source, skin)) in enumerate(ARMOR.items()):
        for worn in (False, True):
            version = "_damaged" if worn else ""
            end = ("_broken" if i == 4 else "_damaged") if worn else "_armor"
            raw = master(source+end)
            back, front = register(raw, (610, 407) if i < 3 else (1254, 1254),
                                   SELECTIONS[i]+(BROKEN[i] if worn else []), skin, armor+version)
            for side, piece in (("back", back), ("front", front)):
                add("pale_marmor_"+side+"_"+armor+version, piece)
                ui(f"mounts/preview/{armor}_{side}{version}.png", piece)


def main():
    mount_parts()
    gear()
    include("pale_frontier_mammoths", ART, "mammoths.json")


if __name__ == "__main__":
    main()
