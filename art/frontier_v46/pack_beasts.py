"""Native unhold head/body, shell, chain and death layers for the Frontier animals."""
from __future__ import annotations

from PIL import Image, ImageOps
import numpy as np

import pack_units as P
from pack_units import (ART, MEASURED, master, cell, select, clip, clean, fit,
                        soft_sprite, tight, measured, include, add, ui)

SHEET = "pale_frontier_animals"
GIANTS = ("granite_unhold", "mire_unhold")
WILD = P.WILD + ("barbarian_undead_mammoth",)
BUST = (174, 172)
FALL = (172, 118)
MASKS = {
    "granite_unhold": [
        "199,391 240,362 313,337 387,409 450,508 556,618 627,724 711,826 803,897 835,916 892,876 925,841 990,843 1022,801 1060,780 1087,743 1114,683 1154,673 1180,721 1146,789 1154,822 1087,868 1037,907 944,944 869,994 858,1010 910,1085 686,1182 555,1184 531,1090 502,1027 430,952 352,834 316,755 274,628 217,540 183,490 217,463",
    ],
    "mire_unhold": [
        "44,784 88,732 89,692 145,658 184,640 205,609 238,628 295,649 373,694 441,762 453,811 489,791 562,824 587,849 645,813 709,804 783,827 828,885 900,858 957,835 1019,811 1092,754 1137,737 1195,764 1208,862 1090,809 1039,840 955,893 901,938 847,953 846,1013 817,1078 750,1121 675,1134 588,1108 540,1062 517,949 454,928 398,887 336,844 305,913 272,965 205,989 135,983 74,948 41,889 55,853",
        "-619,923 654,887 719,879 750,902 763,922",
        "-446,826 475,840 520,864 529,891 484,874",
    ],
}
RIPS = {
    "granite_unhold": [
        "-270,416 318,394 341,439 405,404 564,642 439,548 460,591 403,619 436,641 381,661 353,613 279,566 254,505 300,469",
        "-488,991 532,979 500,1025",
    ],
    "mire_unhold": [
        "-88,883 150,792 184,835 215,844 149,901 109,923",
        "-474,842 520,861 509,895 477,909",
    ],
}
SHELL = [
    "134,509 385,323 486,267 543,247 525,271 594,347 593,410 564,455 439,602 411,736 293,784 227,934 149,992 57,890 94,755 157,602",
    "370,234 405,147 559,133 560,167 493,247",
    "609,170 720,155 893,186 1013,301 1010,345 932,356 895,314 792,290 726,266",
]


def label(ident, photo, *, profile=False):
    # Match the small left-facing encounter portraits used by the native UI.
    image = photo.crop(photo.getbbox())
    small = P.center_icon(ImageOps.mirror(image), (46, 46))
    key = "fh_"+ident+"_orientation"
    add(key, small, (-23, 23), (46, 46), 0)
    ui("orientation/"+key+".png", small)
    if profile:
        ui("items/pale/pet_"+ident+".png", P.center_icon(image, (70, 70), 2))


def mark(p, w, h=None):
    src = cell("impact_layers", p, 3, 2)
    src = src.crop(tight(src, 24))
    return fit(src, (w, h or round(w*src.height/src.width)))


def pair(key, image, head, origin, dead=False, canvas=BUST):
    # Both pieces retain the same register, including for decapitation.
    front = clip(image, head)
    rear = clip(image, ~head)
    assert np.array_equal(np.array(Image.alpha_composite(rear, front)), np.array(image)), key
    for part, group in [("", rear), ("_head", front)]:
        add(key+part+("_dead" if dead else ""), group, origin, canvas, 35, dead)
    return front


def decals(key, raw, w, split, offset=0):
    corpse = soft_sprite(raw, w)
    x, y = -(w//2), corpse.height//2
    face = select(corpse, (100, 100), [split])
    pair(key, corpse, face, (x,y), True, FALL)
    for i, kind in enumerate(("_arrows", "_javelin")):
        width = round(w*(.26 if i==0 else .34))
        shaft = mark(i, width)
        add(key+"_dead"+kind, shaft, (x+round(.35*w)-width+offset, shaft.height+4), FALL, 35, True)
    add(key+"_head_dead_bloodpool", mark(3, round(.28*w), 17), (-16, 9), FALL, 35, True)


def trauma(key, photo, pos, *, dead=False, face=None):
    w,h = photo.size
    if face is not None:
        marks = P.injury(dead).crop((7, 148-h, 7+w, 148))
        marks = clip(marks, np.array(photo)[:, :, 3]>128)
        add(key+"_injured_face", clip(marks,face), pos, BUST)
        marks = clip(marks, ~face)
    else:
        marks = Image.new("RGBA", (w,h))
        marks.alpha_composite(mark(5 if dead else 3, 30, 25), (27,h-37))
        marks.alpha_composite(mark(5 if dead else 4, 17, 15), (w-33,h-33))
        marks.alpha_composite(mark(5 if dead else 4, 12, 11), (w-48, round(.44*h)))
    add(key+"_injured", clip(marks, np.array(photo)[:, :, 3]>128), pos, BUST)


def beast():
    for n, identity in enumerate(WILD):
        src = master(identity)
        body = measured(identity, src, soft_sprite(src,162,wh=(162,111)))
        key, origin = "fh_unit_"+identity, (-73,37)
        mask = select(body,(100,100),["55,0 100,0 100,100 83,100 79,79 67,71 62,68 61,54 56,40 53,28"])
        head = pair(key,body,mask,origin)
        trauma(key,body,origin,dead=n>=2,face=mask)
        if n < 2:
            label(identity,head,profile=True)
        down = cell("wild_mammoth_wrecks",n) if n < 3 else master("barbarian_undead_mammoth_down")
        decals(key,down,151,"62,0 100,0 100,100 28,100 41,84 56,66 54,44 57,27")


def fitted(ident, kind, paths, wh):
    raw = master(ident+"_"+kind)
    base = master(ident)
    a = np.asarray(base)[:,:,3] > 127
    b = np.asarray(raw)[:,:,3] > 127
    overlap = float((a & b).sum()/(a | b).sum())
    assert overlap >= .97, (ident,kind,overlap)
    sub = clip(raw, select(raw, (1254,1254), paths))
    aligned = fit(sub.crop(tight(base)), wh, .45)
    MEASURED[ident+"_"+kind] = {"body_iou":round(overlap,5)}
    return aligned


def giant(index):
    ident = GIANTS[index]
    w, h = 130, 128 if not index else 122
    pos = (-65, h-55)
    overlaps = {}
    for n, variant in enumerate(("chains","worn")):
        name = "fh_unit_"+ident+"_"+variant
        overlay = fitted(ident,variant,MASKS[ident]+(RIPS[ident] if n else []),(w,h))
        overlaps[variant] = np.asarray(overlay)[:,:,3]>32
        add(name,overlay,pos,BUST)
    if not index:
        cracks = fitted(ident,"fractured",SHELL,(w,h))
        add("fh_unit_granite_unhold_fractured",cracks,pos,BUST)
        for gear, mask in overlaps.items():
            add("fh_unit_granite_unhold_fractured_"+gear,clip(cracks,~mask),pos,BUST)
    for dead in (False,True):
        raw = master(ident+("_undead" if dead else ""))
        skin = ident+("_undead" if dead else "")
        photo = measured(skin,raw,soft_sprite(raw,w,wh=(w,h)))
        for chained in (False,True):
            key = "fh_unit_"+skin+("_bound" if chained else "")
            zone = "48,12 63,8 100,11 100,54 89,62 71,70 61,68 51,61 45,43 39,21"
            head = pair(key,photo,select(photo,(100,100),[zone]),pos)
            trauma(key,photo,pos,dead=dead)
            if not dead and (not index or chained):
                name = ("orc_bog_unhold" if index else "orc_rock_unhold") if chained else "wild_rock_unhold"
                label(name,head,profile=True)
            down = cell(ident+"_slain",int(chained)+2*int(dead))
            decals(key,down,142,"62,0 100,0 100,100 63,100 55,83 52,56 61,36")


def main():
    beast()
    giant(0)
    giant(1)
    # This armor has a 140x150 custom canvas, unlike the native corpse sheets.
    for i, suffix in enumerate(("arrows","javelin")):
        add("bust_pale_ancient_obelisk_plate_dead_"+suffix,mark(i,33+i*6),(-39,23+i*3),(140,150),20,True)
    include(SHEET,ART,"beasts.json")


if __name__ == "__main__":
    main()
