"""Decode production layers and compare to the native unhold family on grass."""
from __future__ import annotations

from pathlib import Path
from PIL import Image, ImageOps

import pack_beasts as B
import tactical_proof as tp
from proof_units import save


def vanilla(panel, pos, species):
    ref = Image.new("RGBA", (186, 194))
    tp.place(panel, "bust_base_beasts", "entity_0", pos)
    for part in ("body", "head"):
        key = f"bust_unhold_{part}_0{species}"
        tp.place(panel,key,"entity_4",pos,flip=True)
        tp.place(ref,key,"entity_4",(90,104),flip=True)
    ref = ref.crop(ref.getbbox())
    dest = tp.ROOT / "dist/v46"
    dest.mkdir(exist_ok=True,parents=True)
    ref.save(dest/f"ref_troll_{species}.png")
    a = ref.getchannel("A").point(lambda n: 255 if n >= 128 else 0)
    print("native",species,"visible",ref.crop(a.getbbox()).size)


def beast(panel,pos,skin,*,hurt=False,bound=False,crack=False,broken=False,flip=False,corpse=None):
    is_mount = skin in B.WILD
    actual = skin+("_bound" if bound else "")
    base = "fh_unit_"+actual
    armor = "fh_unit_"+skin.removesuffix("_undead")
    def paint(layer,scale=1.0):
        tp.place(panel,layer,B.SHEET,pos,flip=flip,scale=scale)
    if corpse is not None:
        for part in ("_dead","_head_dead"):
            paint(base+part,.9)
        if corpse:
            paint(base+"_dead_"+corpse,.9)
        return
    tp.place(panel, "bust_base_beasts", "entity_0", pos, 0, 4 if is_mount else 1, 1.32 if is_mount else 1.1)
    paint(base)
    if hurt:
        paint(base+"_injured")
    if bound:
        paint(armor+("_worn" if broken else "_chains"))
    paint(base+"_head")
    if crack:
        paint("fh_unit_granite_unhold_fractured"+(("_worn" if broken else "_chains") if bound else ""))
    if is_mount and hurt:
        paint(base+"_injured_face")


def main():
    w,h=189,182
    board = tp.grass(6*w, 4*h)
    for col, species in enumerate((2,1,3)):
        vanilla(board,(90+w*col,92),species)
    forms = (("granite_unhold",False),("granite_unhold",True),("mire_unhold",True))
    for col,(key,arm) in enumerate(forms):
        beast(board,(90+w*(col+3),92),key,bound=arm)
    for i, (name,bind) in enumerate(forms):
        for state in range(6):
            dead=state in (3,4)
            skin=name+("_undead" if dead else "")
            pos=(90+w*state,92+(i+1)*h)
            beast(board,pos,skin,bound=bind and state!=5,hurt=state in (1,2,4),
                  crack=i<2 and state in (2,4,5),broken=state in (2,4),flip=state==1)
    save("native_giants",board)
    critters=tp.grass(w*4,h*2)
    falls=tp.grass(w*4,118*3)
    for x,skin in enumerate(B.WILD):
        for j in range(2):
            beast(critters,(88+w*x+12*j,92+j*h),skin,hurt=bool(j),flip=bool(j))
        beast(falls,(92+w*x,59),skin,corpse=("","javelin","arrows","")[x])
    for y,skin in enumerate(B.GIANTS):
        for x in range(4):
            beast(falls,(92+w*x,177+y*118),skin+("_undead" if x>=2 else ""),bound=bool(x%2),
                  corpse=("","arrows","javelin","")[x])
    save("free_mammoths",critters)
    save("frontier_falls",falls)


if __name__ == "__main__":
    main()
