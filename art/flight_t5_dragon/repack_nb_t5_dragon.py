r"""
Staged Pure-Post-Processing Repacker for Spec Addendum 4 — T5 `bone_dragon` (`冥渊骨龙`).
Zero `PIL.ImageDraw` procedural drawing; zero writes to `mod_src/integration/**`.

Processes `master_bone_dragon_v0_folded.png` & `master_bone_dragon_v0_spread.png` (`16:9` -> `1820x1024`)
into `staged_nb/` (or `--out-dir`):
  - `brushes/pale_mounts_t5_dragon.brush` + `gfx/pale_mounts_t5_dragon.png` (54 exact brushes across `v0..v3`, `IoU == 1.000 >= 0.97`)
  - `brushes/pale_mounts_t5_dragon_wrecks.brush` + `gfx/pale_mounts_t5_dragon_wrecks.png` (5 fallen wreck brushes)
  - `gfx/ui/items/mounts/pale_mount_bone_dragon[_v1.._v3]_70x70.png` (4 left-facing 70x70 icons)
"""

from __future__ import annotations

import argparse
import json
import shutil
import sys
from pathlib import Path

ROOT = Path(r"D:\Battle Brothers V1.5.2.3")
sys.path.insert(0, str(ROOT / r"mod_src\art\flight_proof"))

import flight_nb_core as NB  # noqa: E402

HERE = Path(__file__).resolve().parent
MASTERS_DIR = HERE / "masters"
PROOF_MASTERS = ROOT / r"mod_src\art\flight_proof\masters"

BONE_DRAGON_CFG = {
    "default_chroma": "green",
    "socket_scale": 1.28,
    "socket_oy": 4.0,
    "inset_x": 4.90,
    "h_rim": 12.0,
    "rider_kind": "ascended_lich",
    # #261: SizeClass 11 crown of the wyvern staircase (`_air` ~301 px), seated deeper in cup so Rider.Y = 26 clears HP bar
    "rider_seat": (-9, 26),
    "cx_m_1024": 640.0,
    "A_m_1024": 300.0,
    "Y_bot0_m": 916.0,
    "x_orig_left_1024": 340.0,
    "x_orig_right_1024": 940.0,
    "tail_lift_y": 0.0,
    "clip_left_below_rim": False,
    "vlock_x_1024": [0.0, 380.0, 600.0, 820.0, 1024.0],
    "vlock_y": [600.0, 635.0, 700.0, 736.0, 746.0],
    "min_cup_coverage": 0.90,
    "folded_canvas_wh": (272, 196),
    "spread_canvas_wh": (336, 236),
}

# Undead bone-patina & soul-fire variants strictly respecting 模组美术规范.md (never living coat colors!)
BONE_DRAGON_VARIANT_GRADES = [
    {"name": "v0_classic_abyssal_bone", "tint_rgb": (200, 192, 174), "luma_gamma": 1.00, "sat_mult": 1.00, "glow_rgb": None},
    {"name": "v1_glacial_frost_bone",   "tint_rgb": (196, 208, 218), "luma_gamma": 0.94, "sat_mult": 0.82, "glow_rgb": (156, 232, 252)},
    {"name": "v2_charred_nether_bone",  "tint_rgb": (146, 132, 122), "luma_gamma": 1.24, "sat_mult": 0.88, "glow_rgb": (236, 98, 52)},
    {"name": "v3_sepulchral_violet",    "tint_rgb": (176, 164, 186), "luma_gamma": 1.08, "sat_mult": 0.90, "glow_rgb": (192, 112, 246)},
]


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out-dir", type=str, default=str(HERE / "staged_nb"), help="Staged output directory (never integration/ while locked).")
    args = parser.parse_args()

    out_root = Path(args.out_dir).resolve()
    assert "integration" not in out_root.as_posix().lower(), "Direct write to integration/ forbidden while locked!"
    MASTERS_DIR.mkdir(parents=True, exist_ok=True)

    # Sync approved 16:9 large-wing Bone Dragon masters into flight_t5_dragon/masters/ if not yet copied
    for fn in ("master_bone_dragon_v0_folded.png", "master_bone_dragon_v0_spread.png"):
        dst = MASTERS_DIR / fn
        if not dst.is_file() and (PROOF_MASTERS / fn).is_file():
            shutil.copy2(PROOF_MASTERS / fn, dst)

    f_p = MASTERS_DIR / "master_bone_dragon_v0_folded.png"
    s_p = MASTERS_DIR / "master_bone_dragon_v0_spread.png"
    assert f_p.is_file() and s_p.is_file(), f"Missing Bone Dragon masters in {MASTERS_DIR}"

    res = NB.process_complete_mount_species("bone_dragon", f_p, s_p, BONE_DRAGON_CFG, BONE_DRAGON_VARIANT_GRADES)
    assert len(res["mount_sprites"]) == 54, f"Expected 54 mount brushes, got {len(res['mount_sprites'])}"
    assert len(res["wreck_sprites"]) == 5, f"Expected 5 wreck brushes, got {len(res['wreck_sprites'])}"

    b_mnt = NB.write_packed_brush_and_png(res["mount_sprites"], out_root, "pale_mounts_t5_dragon.brush", "gfx/pale_mounts_t5_dragon.png")
    b_wrk = NB.write_packed_brush_and_png(res["wreck_sprites"], out_root, "pale_mounts_t5_dragon_wrecks.brush", "gfx/pale_mounts_t5_dragon_wrecks.png")

    ic_dir = out_root / "gfx/ui/items/mounts"
    ic_dir.mkdir(parents=True, exist_ok=True)
    for ic_name, ic_im in res["icons_70"].items():
        ic_im.save(ic_dir / ic_name, optimize=True)

    report = {
        "shard": "flight_t5_dragon",
        "out_root": str(out_root),
        "mount_atlas": b_mnt,
        "wreck_atlas": b_wrk,
        "icons_70_written": sorted(res["icons_70"].keys()),
        "variant_ious": res["variant_ious"],
        "audit": res["audit"],
    }
    (out_root / "nb_repack_audit.json").write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8")
    print(json.dumps({"mount_atlas": b_mnt, "wreck_atlas": b_wrk, "variant_ious": res["variant_ious"]}, indent=2))


if __name__ == "__main__":
    main()
