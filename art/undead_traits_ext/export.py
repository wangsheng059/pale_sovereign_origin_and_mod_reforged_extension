"""Release independent lossless paintings at their native in-game sizes."""
from argparse import ArgumentParser
from hashlib import sha256
import json
from pathlib import Path
import sys
from PIL import Image, ImageOps

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "faction_rework"))
from pack_faction import DRAW, UI, PROOFS, centered, save

TRAITS = """old_saddle sky_watcher vertigo zombie_bulwark_mass zombie_crooked_neck zombie_holy_dread skel_pole_hand skel_dune_marrow skel_tight_rein archer_wing_clipper archer_heavy_draw archer_shaky_wrist ghost_mist_shield ghost_phase_ride ghost_sanctum_burn sb_legion_anti_cav sb_knight_old_steed sb_barrow_giant_bane sb_hex_blight_gaze sb_blood_night_wing sb_soul_burn""".split()
SCENES = """evt_mount_gryphon_pride evt_mount_hyena_bones evt_flight_high_wind
evt_mount_tilt_drill evt_undead_ashen_shrine""".split()


SCENES += ["fh_pale_" + key for key in SCENES[:4]] + ["pale_intake"]


def export(sample=False):
    hashes = {}
    for name in (["old_saddle", "zombie_crooked_neck", "vertigo"] if sample else TRAITS + SCENES):
        source = HERE / "masters" / (name + ".png")
        assert source.with_suffix(".txt").stat().st_size > 90
        hashes[source.name] = sha256(source.read_bytes()).hexdigest()
        with Image.open(source) as original:
            if name in TRAITS:
                assert original.mode == "RGBA" and original.getchannel("A").getextrema() == (0,255)
                target = (PROOFS if sample else UI / "traits") / ("pale_" + name + ".png")
                save(centered(original, (56,56), 1), target)
                with Image.open(target) as decoded:
                    decoded.load()
                    assert decoded.mode == "RGBA" and decoded.size == (56,56)
                    assert not decoded.getpixel((0,0))[-1] and decoded.getpixel((28,28))[-1] > 225
                    assert min(decoded.getbbox()[2:]) >= 50
            else:
                target = UI / "events/pale" / (name + ".jpg")
                ImageOps.fit(original.convert("RGB"), (640,256), method=DRAW).save(
                    target, quality=95, progressive=True, subsampling=0, optimize=True)
                with Image.open(target) as decoded:
                    decoded.load()
                    assert decoded.mode == "RGB" and decoded.size == (640,256)
                    assert decoded.info.get("progressive") and all(s[1:3]==(1,1) for s in decoded.layer)
    assert len(set(hashes.values())) == len(hashes)
    if not sample:
        assert len(hashes) == 31
        (HERE/"master_hashes.json").write_text(json.dumps(hashes, indent=2, sort_keys=True)+"\n", encoding="utf8")
    print("Decoded", len(hashes), "paintings, unique sources and matching formats.")


if __name__ == "__main__":
    parser = ArgumentParser()
    parser.add_argument("--sample", action="store_true")
    export(parser.parse_args().sample)
