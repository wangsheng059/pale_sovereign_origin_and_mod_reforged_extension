r"""
Wave-3A Extras Repacker (`mod_src/art/flight_proof/repack_nb_wave3a_extras.py`).

Pure post-processing of authentic Nano Banana Wave-3A masters (ZERO `PIL.ImageDraw`, ZERO writes to
`mod_src/integration/**`; the integrated tree is only READ for legacy carry-over sprites):
  1. Pixel-locked 3D wyvern bardings (armored-edit vs bare-mount diff extraction on the shared bare warp field):
       - `flight_p3/staged_nb/brushes/pale_marmor_wyvern.brush` (`wyvern_hide_saddle`, `crude_wyvern_barding`,
         `bone_wyvern_barding` = 3 x 64 = 192 brushes)
       - `flight_p4_34/staged_nb/brushes/pale_marmor_bats_endgame.brush` (`nether_wyvern_barding` = 64 new brushes
         + legacy bat harness / `_giant` sprites carried over unchanged until their Wave-3B masters land = 224 total)
  2. World-map `figure_*` tokens from `world_figures_sheet_a/b` fitted into the existing figure `xy` boxes:
       - `pale_wyvern_world.brush` (p3), `pale_raptor_vulture_world.brush` (p4_1),
         `pale_gryphon_world.brush` (p4_2), `pale_dark_endgame_world.brush` (p4_34)
"""

from __future__ import annotations

import json
import os
import sys
from pathlib import Path

import numpy as np
from PIL import Image

ROOT = Path(r"D:\Battle Brothers V1.5.2.3")
sys.path.insert(0, str(ROOT / r"mod_src\art\flight_proof"))
sys.path.insert(0, str(ROOT / r"mod_src\art\cavalry_p3"))

import flight_nb_core as NB  # noqa: E402
import p3_core as C  # noqa: E402

ART = ROOT / r"mod_src\art"
INTEG = ROOT / r"mod_src\integration\pale_sovereign"
HERE = Path(__file__).resolve().parent

ADULT_WYVERN_GEOM = {
    "cx_m_1024": 596.0,
    "A_m_1024": 318.0,
    "Y_bot0_m": 981.0,
    "x_orig_left_1024": 278.0,
    "x_orig_right_1024": 962.0,
    "tail_lift_y": 132.0,
    "tail_lift_x0_1024": 240.0,
    "tail_lift_x1_1024": 312.0,
    "clip_left_below_rim": True,
    "vlock_x_1024": [0.0, 260.0, 380.0, 580.0, 790.0, 1024.0],
    "vlock_y": [640.0, 648.0, 658.0, 722.0, 756.0, 766.0],
}

LEATHER_GRADES = [
    {"tint_rgb": (150, 132, 104), "luma_gamma": 1.00, "sat_mult": 1.00},
    {"tint_rgb": (124, 112, 98),  "luma_gamma": 1.06, "sat_mult": 0.86},
    {"tint_rgb": (156, 118, 84),  "luma_gamma": 0.98, "sat_mult": 1.04},
    {"tint_rgb": (110, 104, 112), "luma_gamma": 1.10, "sat_mult": 0.80},
]
BONE_GRADES = [
    {"tint_rgb": (186, 176, 152), "luma_gamma": 1.00, "sat_mult": 1.00, "glow_rgb": None},
    {"tint_rgb": (176, 188, 196), "luma_gamma": 0.96, "sat_mult": 0.84, "glow_rgb": (152, 230, 250)},
    {"tint_rgb": (150, 128, 112), "luma_gamma": 1.10, "sat_mult": 0.92, "glow_rgb": (232, 96, 50)},
    {"tint_rgb": (164, 152, 176), "luma_gamma": 1.06, "sat_mult": 0.88, "glow_rgb": (188, 108, 242)},
]
NETHER_GRADES = [
    {"tint_rgb": (120, 132, 150), "luma_gamma": 1.00, "sat_mult": 1.00, "glow_rgb": None},
    {"tint_rgb": (112, 124, 146), "luma_gamma": 0.96, "sat_mult": 0.90, "glow_rgb": (152, 230, 250)},
    {"tint_rgb": (134, 110, 104), "luma_gamma": 1.08, "sat_mult": 0.94, "glow_rgb": (232, 96, 50)},
    {"tint_rgb": (122, 110, 144), "luma_gamma": 1.04, "sat_mult": 0.92, "glow_rgb": (188, 108, 242)},
]

BARDINGS = [
    # (barding_id, armored master stem, bare folded, bare spread, bare chroma, socket_scale, rider, grades, target shard, brush)
    ("wyvern_hide_saddle", "barding_wyvern_hide", "flight_p3/masters/master_wyvern_tamed", "magenta", 1.28, "orc_warrior", LEATHER_GRADES, "flight_p3", "pale_marmor_wyvern.brush"),
    ("crude_wyvern_barding", "barding_crude_wyvern", "flight_p3/masters/master_wyvern_tamed", "magenta", 1.28, "orc_warrior", LEATHER_GRADES, "flight_p3", "pale_marmor_wyvern.brush"),
    ("bone_wyvern_barding", "barding_bone_wyvern", "flight_p3/masters/master_undead_wyvern", "green", 1.28, "ascended_lich", BONE_GRADES, "flight_p3", "pale_marmor_wyvern.brush"),
    ("nether_wyvern_barding", "barding_nether_wyvern", "flight_p4_34/masters/master_nether_bone_wyvern", "green", 1.30, "ascended_lich", NETHER_GRADES, "flight_p4_34", "pale_marmor_bats_endgame.brush"),
]

WORLD_SHEETS = [
    ("world_figures_sheet_a", "green", ["figure_wyvern", "figure_eagle", "figure_frost_eagle", "figure_vulture", "figure_gryphon"]),
    ("world_figures_sheet_b", "magenta", ["figure_barrow_crows", "figure_frost_raven", "figure_vampiric_bat", "figure_gargoyle", "figure_flamewing_wyvern"]),
]
WORLD_BRUSHES = {
    "pale_wyvern_world.brush": ("flight_p3", ["figure_wyvern"]),
    "pale_raptor_vulture_world.brush": ("flight_p4_1", ["figure_eagle", "figure_frost_eagle", "figure_vulture"]),
    "pale_gryphon_world.brush": ("flight_p4_2", ["figure_gryphon"]),
    "pale_dark_endgame_world.brush": ("flight_p4_34", ["figure_barrow_crows", "figure_flamewing_wyvern", "figure_frost_raven", "figure_gargoyle", "figure_vampiric_bat"]),
}


def load_integrated_table(brush_name: str):
    bp = INTEG / "brushes" / brush_name
    img_rel, wh, tbl = C.parse_brush_verify(bp.read_bytes(), check_uv_overlap=False)
    atl = Image.open(INTEG / img_rel.replace("/", os.sep)).convert("RGBA")
    return atl, tbl


def legacy_sprite(atl: Image.Image, ent: dict) -> dict:
    rgba = np.asarray(C.crop_from_gl_atlas(atl, ent), dtype=np.uint8)
    x0, x1, y0, y1 = (float(v) for v in ent["xy"])
    cw = ent.get("canvas") or (ent.get("cw"), ent.get("ch"))
    if not cw or cw[0] is None:
        cw = (int(max(abs(x0), abs(x1)) * 2 + 8), int(max(abs(y0), abs(y1)) * 2 + 8))
    return {"rgba": rgba, "xy": (x0, x1, y0, y1), "canvas": tuple(int(v) for v in cw), "is_decal": bool(ent.get("is_decal", False)), "spill_mode": "green"}


def main() -> None:
    skip_bardings = "--skip-bardings" in sys.argv
    report = {"bardings": {}, "brushes": {}, "world_figures": {}}

    # ---- 1. Bardings ----
    per_brush = {}
    for bid, arm_stem, bare_stem, bare_ch, sc, rider, grades, shard, brush in ([] if skip_bardings else BARDINGS):
        arm_dir = ART / "flight_p3/masters"
        cfg = {
            "socket_scale": sc, "socket_oy": 4.0, "inset_x": 4.85 if sc < 1.29 else 4.88, "h_rim": 11.9 if sc < 1.29 else 12.0,
            "rider_kind": rider, "rider_seat": (-11, 34), "bare_chroma": bare_ch, "armored_chroma": "green",
            **ADULT_WYVERN_GEOM,
            "folded_canvas_wh": (284, 198), "spread_canvas_wh": (312, 228),
        }
        res = NB.process_barding_set(
            bid,
            {"folded": ART / f"{bare_stem}_folded.png", "spread": ART / f"{bare_stem}_spread.png"},
            {"folded": arm_dir / f"master_{arm_stem}_folded.png", "spread": arm_dir / f"master_{arm_stem}_spread.png"},
            cfg, grades,
        )
        assert len(res["sprites"]) == 64, f"{bid}: {len(res['sprites'])} != 64"
        per_brush.setdefault((shard, brush), {}).update(res["sprites"])
        report["bardings"][bid] = res["stats"]
        print(f"[BARDING] {bid}: 64 brushes | {res['stats']}")

    for (shard, brush), sprites in per_brush.items():
        atl_i, tbl_i = load_integrated_table(brush)
        carried = []
        for k, ent in tbl_i.items():
            if k not in sprites:
                sprites[k] = legacy_sprite(atl_i, ent)
                carried.append(k)
        missing = sorted(set(tbl_i) - set(sprites))
        assert not missing, f"{brush}: missing {missing[:5]}"
        out_root = ART / shard / "staged_nb"
        stem = brush[:-len('.brush')]
        report["brushes"][brush] = NB.write_packed_brush_and_png(sprites, out_root, brush, f"gfx/{stem}.png")
        report["brushes"][brush]["legacy_carried"] = len(carried)
        print(f"[BRUSH] {brush}: {len(sprites)} sprites ({len(carried)} legacy carried) -> {shard}/staged_nb")

    # ---- 2. World figures ----
    crops = {}
    for stem, ch, ids in WORLD_SHEETS:
        crops.update(NB.split_world_figure_sheet(ART / f"flight_proof/masters/master_{stem}.png", ids, default_chroma=ch))
    for brush, (shard, ids) in WORLD_BRUSHES.items():
        _, tbl_i = load_integrated_table(brush)
        sprites = {}
        for fid in ids:
            box = tuple(float(v) for v in tbl_i[fid]["xy"])
            spx = NB.fit_world_figure_sprite(crops[fid], box)
            qa = C.check_edge_metrics(fid, spx["rgba"], "green")
            assert qa["allSpill"] == 0.0 and qa["whiteEdgePx"] == 0, f"{fid}: {qa}"
            sprites[fid] = spx
            report["world_figures"][fid] = {"box": box, "size": list(spx["rgba"].shape[1::-1])}
        assert set(sprites) == set(tbl_i), f"{brush}: id mismatch {set(tbl_i) ^ set(sprites)}"
        stem = brush[:-len('.brush')]
        report["brushes"][brush] = NB.write_packed_brush_and_png(sprites, ART / shard / "staged_nb", brush, f"gfx/{stem}.png")
        print(f"[WORLD] {brush}: {sorted(sprites)} -> {shard}/staged_nb")

    audit_p = HERE / "wave3a_extras_audit.json"
    if skip_bardings and audit_p.is_file():
        prev = json.loads(audit_p.read_text(encoding="utf-8"))
        report["bardings"] = prev.get("bardings", {})
        report["brushes"].update({k: v for k, v in prev.get("brushes", {}).items() if "marmor" in k})
    audit_p.write_text(json.dumps(report, indent=2), encoding="utf-8")
    print("DONE")


if __name__ == "__main__":
    main()
