"""Export the unique frontier portraits, divided heads, fallen bodies and clan equipment."""
from __future__ import annotations

from PIL import Image, ImageOps
import numpy as np

import pack_units as P
from pack_units import (ART, FILES, MEASURED, master, cell, select, clip, clean, fit, soft_sprite,
                        tight, measured, include, add, ui)
from pack_beasts import pair, mark, label, BUST, FALL

SHEET = "pale_frontier_people"
# Width, height, depth below the socket origin, eye row in the cropped master (%),
# then the lower edge of the head from the near shoulder to the far shoulder.
# All references are painted right-facing. Only orc anatomy is left-native in game.
PEOPLE = {
    "orc_scar_snatcher": ("green_snatcher",92,98,54,29,"0,35 18,40 31,48 43,53 51,57 67,58 79,54 84,46 100,43"),
    "orc_bone_flayer": ("green_flayer",99,105,55,27,"0,34 24,34 36,44 43,49 55,53 66,57 77,56 83,45 100,44"),
    "orc_bone_flayer_axe": ("green_flayer_axe",101,105,55,28,"0,35 21,34 30,37 44,49 52,55 62,58 76,58 84,46 100,43"),
    "orc_bone_flayer_shield": ("orc_bone_flayer_shield",102,105,55,28,"0,37 21,41 33,45 45,50 62,55 78,54 84,47 100,48"),
    "orc_ironscar_ravager": ("green_ravager",106,104,55,25,"0,36 27,36 38,44 50,54 62,57 77,58 82,51 100,47"),
    "orc_feral_boar_reaver": ("green_reaver",97,110,55,33,"0,44 14,46 24,49 39,52 51,56 70,57 82,54 100,44"),
    "orc_crimson_chanter": ("chanter_ritual",100,109,55,27,"0,31 27,35 37,46 48,55 54,63 56,71 64,79 69,70 66,60 81,55 83,41 100,41"),
    "orc_bloodfang_boss": ("orc_bloodfang_boss",110,111,57,27,"0,35 24,36 39,44 49,54 67,58 78,57 82,47 100,44"),
    "orc_mirefang_boss": ("orc_mirefang_boss",110,112,57,28,"0,29 20,34 34,45 52,54 65,58 77,56 82,44 100,43"),
    "orc_skullsplitter_boss": ("orc_skullsplitter_boss",114,109,56,25,"0,34 30,36 40,46 57,55 68,59 77,57 83,47 100,44"),
    "wildman_skald": ("wildman_skald",86,104,54,24,"0,39 27,39 35,46 50,55 55,70 61,62 72,70 74,54 81,46 100,46"),
    "barbarian_firstborn": ("barbarian_firstborn",92,106,54,27,"0,36 23,41 42,51 53,56 66,58 75,53 80,39 100,36"),
    "barbarian_wolf_marauder": ("barbarian_wolf_marauder",90,111,55,30,"0,40 21,50 32,51 41,48 55,49 67,55 76,52 82,45 100,40"),
    "barbarian_frost_eagle_rider": ("barbarian_frost_eagle_rider",90,108,55,27,"0,39 25,43 32,48 36,62 43,68 47,60 46,49 60,50 72,47 79,42 100,41"),
    "barbarian_khan_boss": ("frostmane_khan",98,111,55,28,"0,34 22,33 32,43 41,51 45,66 41,78 49,80 53,65 62,66 71,56 79,44 100,39"),
    "skeleton_boss": ("conqueror_imperial",94,114,55,32,"0,48 21,49 29,52 46,56 48,51 62,51 70,51 76,57 80,51 100,49"),
    "skeleton_boss_eternal": ("conqueror_eternal",94,114,55,31,"0,48 21,49 29,52 46,56 48,51 62,52 70,52 76,57 80,51 100,49"),
}
SCAR = ("orc_scar_snatcher","orc_bone_flayer","orc_bone_flayer_axe","orc_bone_flayer_shield")
PIT = ("orc_ironscar_ravager","orc_feral_boar_reaver","orc_crimson_chanter","orc_skullsplitter_boss")
NORTH = ("wildman_skald","barbarian_firstborn","barbarian_wolf_marauder","barbarian_frost_eagle_rider")
LORDS = ("orc_bloodfang_boss","orc_mirefang_boss","barbarian_khan_boss","skeleton_boss")
FALLEN = {"scar":SCAR, "pit":PIT, "north":NORTH, "lords":LORDS}
RAISED = SCAR + PIT[:3] + NORTH
# Torso/head seam in each fallen painting, traced from the top down.
SEAMS = {
    "scar": (
        "55,0 54,19 50,44 51,61 56,74 59,94 67,100",
        "43,0 37,18 45,32 50,60 59,89 68,100",
        "50,0 53,17 50,30 51,49 57,67 66,85 75,100",
        "51,0 46,21 43,46 49,77 58,95 66,100"),
    "pit": (
        "53,0 52,21 49,46 54,72 65,100",
        "38,0 42,21 48,38 49,72 61,100",
        "41,0 42,21 48,40 48,77 57,100",
        "55,0 54,31 54,50 60,78 66,100"),
    "north": (
        "32,0 51,13 53,31 48,54 56,71 52,100",
        "50,0 43,20 50,43 55,69 62,100",
        "36,0 47,16 45,39 39,57 55,80 68,100",
        "43,0 51,24 46,47 41,78 62,100"),
    "lords": (
        "48,0 46,12 48,36 56,71 66,100",
        "42,0 45,23 48,51 56,79 66,100",
        "39,0 44,20 43,38 47,56 41,84 37,100",
        "51,0 49,17 46,45 54,64 62,82 75,100"),
}
CLANS = ("bloodfang","mirefang","skullsplitter")
HANDS = (
    ("hook_axe", (44,62), 8, 5),
    ("bone_cleaver", (43,66), 10, 5),
    ("second_cleaver", (32,51), 0, -9),
    ("bone_maul", (55,83), 3, 20),
    ("hook_poleaxe", (60,97), 5, 32),
    ("ritual_staff", (49,91), 7, 27),
)


def cropped(key, index, xs, ys):
    # Nonuniform art sheets use transparent gutters, not a forced equal grid.
    image = master(key)
    assert (image.width, image.height) == (xs[-1], ys[-1])
    row, col = divmod(index,len(xs)-1)
    part = image.crop((xs[col],ys[row],xs[col+1],ys[row+1]))
    a = np.array(part.getchannel("A"))
    assert max(a[0].max(), a[-1].max(), a[:,0].max(), a[:,-1].max()) < 48, (key,index)
    return clean(part)


def segment(ident):
    lookup = "skeleton_boss" if ident=="skeleton_boss_eternal" else ident
    for k, entries in FALLEN.items():
        if lookup in entries:
            return k, entries.index(lookup)
    raise ValueError(ident)


def token(ident, raised=False):
    return "fh_unit_" + ident + ("_risen" if raised else "")


def source(ident, raised):
    if not raised:
        return master(PEOPLE[ident][0])
    k,i = segment(ident)
    cols,rows = (3,1) if k=="pit" else (2,2)
    return cell("risen_"+k+"_arch",i,cols,rows)


def fallen(ident, raised, key, width):
    k,i = segment(ident)
    path = ("ash_" if raised else "")+"fallen_"+k
    raw = cropped(path,i,[0,775,1536],[0,503,1024]) if path=="ash_fallen_pit" else cell(path,i)
    w = round(width * 1.08)
    image = soft_sprite(raw,w)
    h = image.height
    origin = -w//2, h//2
    head = select(image,(100,100),[SEAMS[k][i]+" 100,100 100,0"])
    # Splitting the same flattened drawing at original resolution avoids a seam
    # when the engine spawns the pieces separately after decapitation.
    torso = clip(image,~head)
    face = clip(image,head)
    add(key+"_head_dead",face,origin,FALL,35,True)
    assert np.array_equal(np.asarray(image),np.asarray(Image.alpha_composite(torso,face)))
    # The corpse armor slot is also the lookup stem for warlord arrow/bolt decals.
    # Partition the shoulder without duplicating or discarding translucent pixels.
    panel = select(torso,(100,100),["6,48 23,25 37,36 33,68 12,72"])
    shoulder = clip(torso,panel)
    body = clip(torso,~panel)
    assert np.array_equal(np.asarray(torso),np.asarray(Image.alpha_composite(body,shoulder)))
    add(key+"_dead",body,origin,FALL,35,True)
    add(key+"_kit_dead",shoulder,origin,FALL,35,True)
    for n,kind in enumerate(("arrows","javelin","guts")):
        decal = mark((0,1,3)[n],round(w*(.27,.34,.24)[n]))
        xy = (origin[0]+round(w*.29)-decal.width//2,decal.height+(3 if n<2 else -3))
        add(key+"_kit_dead_"+kind,decal,xy,FALL,35,True)
    add(key+"_head_dead_bloodpool",mark(3,24,14),(-17,5),FALL,35,True)


def damage(key, picture, pos, face, raised):
    w,h = picture.size
    inside = np.asarray(picture.getchannel("A"))>160
    for label_, cut, i, x, y, width in [
        ("_injured",~face,5 if raised else 3,.25,.72,.35),
        ("_head_injured",face,5 if raised else 4,.51,.40,.20)]:
        layer = Image.new("RGBA",(w,h))
        scar = mark(i,round(w*width))
        layer.alpha_composite(scar,(round(w*x)-scar.width//2,round(h*y)-scar.height//2))
        clipped = clip(layer,inside & cut)
        if key.startswith("fh_unit_orc_"):
            clipped = ImageOps.mirror(clipped)
        add(key+label_,clipped,pos,BUST)


def portrait(ident, raised):
    master_key,w,h,bottom,eye,trace = PEOPLE[ident]
    raw = source(ident,raised)
    key = token(ident,raised)
    picture = measured(key,raw,soft_sprite(raw,w,wh=(w,h)))
    MEASURED[key]["eye_y"] = round(h*(1-eye/100)-bottom,2)
    MEASURED[key]["bottom"] = bottom
    head = select(picture,(100,100),["0,0 "+trace+" 100,0"])
    pos = -(w//2),h-bottom
    damage(key,picture,pos,head,raised)
    if ident.startswith("orc_"):
        picture,head = ImageOps.mirror(picture),np.fliplr(head)
    front = pair(key,picture,head,pos)
    face = ImageOps.mirror(front) if ident.startswith("orc_") else front
    if not raised:
        label(ident,face)
    fallen(ident,raised,key,w)

def equipment():
    for i, clan in enumerate(CLANS):
        size, pos = ((43,67),(12,7)) if i < 2 else ((44,56),(8,3))
        for row, suffix in enumerate(("", "_damaged", "_destroyed")):
            raw = cropped("clan_shields",i+3*row,[0,426,828,1254],[0,468,930,1254])
            if row == 2:
                add("fh_"+clan+"_wreck", soft_sprite(raw,70,wh=(70,42)), (-35,21), FALL, 35, True)
            else:
                add("shield_fh_"+clan+suffix,soft_sprite(raw,size[0],wh=size),pos,(130,142))
        if i == 2:
            continue
        for n, suffix in enumerate(("paint","plate","worn")):
            raw = cell("clan_marks",i*3+n,3,2)
            wh = (31,23) if n == 0 else (36,32)
            pic = soft_sprite(raw,wh[0],wh=wh)
            add("fh_clan_"+clan+"_"+suffix,ImageOps.mirror(pic),(13,5 if n==0 else 10),BUST)
    for i, (kind, wh, x, y) in enumerate(HANDS):
        raw = cropped("ironscar_arsenal",i,[0,512,1024,1536],[0,473,1024])
        add("icon_fh_"+kind,soft_sprite(raw,wh[0],wh=wh),(x,y),(140,142))
    for key, entry in ART.items():
        if key.startswith(("shield_", "icon_")):
            assert entry["xy"][0] >= 0, key


def main():
    for ident in PEOPLE:
        portrait(ident, False)
        if ident in RAISED:
            portrait(ident, True)
    equipment()
    include(SHEET,ART,"people.json")


if __name__ == "__main__":
    main()
