"""Produce at-scale grass proofs from exported runtime brushes only."""
from pathlib import Path
import numpy as np
from PIL import Image

import tactical_proof as tp
from pack_units import V, MAMMOTHS, WILD, ARMOR, ORIGIN, CANVAS

OUT = tp.PROOF
SHEET = "pale_frontier_mammoths"
GEAR = tuple(ARMOR)


def save(name, board):
    OUT.mkdir(exist_ok=True, parents=True)
    board.save(OUT / (name + "_1x.png"))
    board.resize((board.width*2, board.height*2), Image.Resampling.NEAREST).save(OUT / (name + "_2x.png"))


def mount(board, pos, species, index=0, armor=None, broken=False, hurt=False, rider=None, flip=False, ground=True):
    special = species in MAMMOTHS
    big = species in MAMMOTHS[1::2]
    suffix = "_v"+str(index) if index else ""
    lookup = SHEET if special else "pale_mounts" + ("_var"+str(index) if index else "")
    scale = 1.055 if big else 1
    dy = 4 if big else 0
    if ground:
        socket = 1.32 if special else 1.24 if "boar" in species else 1.26
        tp.place(board, "bust_base_player", "entity_0", pos, 0, 4, socket)
    def piece(key, sheet=lookup):
        tp.place(board, key, sheet, pos, 0, dy, scale, flip)
    for side in ("back", "front"):
        piece(f"pale_mount_{side}_{species}{suffix}")
        if side == "back":
            piece(f"pale_mount_saddle_{species}{suffix}")
        if armor:
            piece("pale_marmor_"+side+"_"+armor+("_damaged" if broken else ""), SHEET)
        if side == "back" and rider:
            rider(board, pos, big, flip)
    if hurt:
        piece("pale_mount_inj_"+species+suffix)
    if special:
        piece("pale_tack_"+species)
    else:
        piece("pale_tack_"+species, "pale_mounts_tack")


def standard(board, pos, big, flip):
    assert not flip
    tp.rider(board, pos, dx=-13, dy=36 if big else 34)


def verify_previews():
    catalogue = tp.parts(SHEET)[1]
    assert set(catalogue).isdisjoint(tp.parts("pale_frontier_v46")[1])
    for name, parts in ARMOR.items():
        for side in ("back", "front"):
            for state in ("", "_damaged"):
                expected = Image.open(V/f"gfx/ui/mounts/preview/{name}_{side}{state}.png")
                made = Image.new("RGBA", CANVAS)
                tp.place(made, "pale_marmor_"+side+"_"+name+state, SHEET, ORIGIN)
                assert np.array_equal(np.asarray(made), np.asarray(expected)), name
    for species in MAMMOTHS:
        for i in range(4):
            for side in ("back", "front", "inj", "tack"):
                prefix = "fh_"+species+("_v"+str(i) if side != "tack" else "")
                path = V/f"gfx/ui/mounts/preview/{prefix}_{side}.png"
                made = Image.new("RGBA", CANVAS)
                if side == "tack":
                    tp.place(made,"pale_tack_"+species,SHEET,ORIGIN)
                else:
                    for piece in (("back","saddle") if side == "back" else (side,)):
                        tp.place(made,"pale_mount_"+piece+"_"+species+("_v"+str(i) if i else ""),SHEET,ORIGIN)
                assert np.array_equal(np.asarray(made), np.array(Image.open(path))), path


def proofs():
    verify_previews()
    w, h = 192, 188
    all_coats = tp.grass(w*5, h*4)
    all_wrecks = tp.grass(w*5, 110*4)
    kits = tp.grass(w*5, h*5)
    for j, species in enumerate(MAMMOTHS):
        ref = ("warhorse", "serpent_mount", "war_boar", "warhorse")[j]
        tp.benchmark(all_coats, ref, (90, j*h+98), (1.26, 1.28, 1.24, 1.26)[j])
        tp.place(all_wrecks, "pale_mount_wreck_"+ref+"_v0", "pale_mounts_wrecks", (96, j*110+50))
        for i in range(4):
            x = (i+1)*w+90
            mount(all_coats,(x,j*h+98),species,i)
            tp.place(all_wrecks,f"pale_mount_wreck_{species}_v{i}",SHEET,(x,j*110+50))
    for j, (armor, (_, species)) in enumerate(ARMOR.items()):
        def show(i, animal, variant=0, gear=armor, worn=False, hurt=False, rider=None, flip=False):
            mount(kits, (i*w+90+12*flip,j*h+100), animal, variant, gear, worn, hurt, rider, flip)
        show(0,species,gear=None)
        show(1,species,rider=standard if j<3 else None)
        show(2,species,1,worn=True,hurt=True)
        show(3,("undead_mammoth","dread_war_mammoth","dread_war_mammoth","ironmane_boar","bone_warhorse")[j],2)
        show(4,species,3,worn=True,hurt=True,flip=True)
    save("mammoth_skins", all_coats)
    save("mammoth_falls", all_wrecks)
    save("mammoth_equipment", kits)
    print("Verified every layer of all 16 previews and both states of five bardings.")


if __name__ == "__main__":
    proofs()
