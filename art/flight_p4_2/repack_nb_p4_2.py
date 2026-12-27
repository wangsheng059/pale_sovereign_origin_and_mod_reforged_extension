r"""
Staged Pure-Post-Processing Repacker for Phase P4-2 — Gryphons (5 mounts + `wild_gryphon`),
Bespoke Bretonnian Pegasus (5 full-creature mounts + 25 bespoke wrecks via `repack_nb_bretonnia_pegasus`),
and `pale_flight_battle_sanctum_gryphon.jpg` + `pale_flight_battle_mountain_gryphons.jpg`:
  - `pale_mounts_pegasus_gryphon.brush` (10 mounts x 54 = 540 brushes)
  - `pale_mounts_pegasus_gryphon_wrecks.brush` (50 wrecks)
  - `pale_gryphon_beasts.brush` (`wild_gryphon` = 35 left-native enemy beast brushes + 4 orientation + 4 pet `70x70`)
  - `flight_gryphon_v0..v3.png` (`1548x888`, `0` border clip) & `flight_pegasus_v0..v3.png`
Zero `PIL.ImageDraw` procedural drawing; zero writes to `mod_src/integration/**`.
"""

from __future__ import annotations

import argparse
import json
import shutil
import sys
from pathlib import Path

ROOT = Path(r"D:\Battle Brothers V1.5.2.3")
sys.path.insert(0, str(ROOT / r"mod_src\art\flight_proof"))
sys.path.insert(0, str(ROOT / r"mod_src\art\flight_p4_2"))

import flight_nb_core as NB  # noqa: E402
import repack_nb_bretonnia_pegasus as BP  # noqa: E402

HERE = Path(__file__).resolve().parent
MASTERS_DIR = HERE / "masters"
PROOF_MASTERS = ROOT / r"mod_src\art\flight_proof\masters"

GRYPHON_SORTED_IDS = ["dread_gryphon", "royal_gryphon", "sanctum_gryphon", "tamed_gryphon", "undead_gryphon"]
PEGASUS_SORTED_IDS = ["bone_pegasus", "pegasus", "royal_pegasus", "sanctum_pegasus", "undead_pegasus"]

GRYPHON_GEOM = {
    "cx_m_1024": 510.0,
    "A_m_1024": 348.0,
    "Y_bot0_m": 882.0,
    "x_orig_left_1024": 162.0,
    "x_orig_right_1024": 858.0,
    "tail_lift_y": 55.0,
    "tail_lift_x0_1024": 85.0,
    "tail_lift_x1_1024": 148.0,
    "clip_left_below_rim": False,
    "vlock_x_1024": [0.0, 240.0, 480.0, 720.0, 1024.0],
    "vlock_y": [575.0, 590.0, 670.0, 706.0, 718.0],
    "min_cup_coverage": 0.86,
}

DREAD_GRYPHON_FOLDED_GEOM = {
    **GRYPHON_GEOM,
    "cx_m_1024": 528.0,
    "A_m_1024": 334.0,
    "x_orig_left_1024": 194.0,
    "x_orig_right_1024": 862.0,
}

DREAD_GRYPHON_SPREAD_GEOM = {
    **GRYPHON_GEOM,
    "cx_m_1024": 550.0,
    "A_m_1024": 318.0,
    "x_orig_left_1024": 232.0,
    "x_orig_right_1024": 868.0,
}

GRYPHON_SPECS = {
    "tamed_gryphon":   {"folded": "master_tamed_gryphon_folded.png",   "spread": "master_tamed_gryphon_spread.png",   "sc": 1.20, "rider": "human_knight",  "seat": (-7, 23), "undead": False, "geom": GRYPHON_GEOM},
    "royal_gryphon":   {"folded": "master_royal_gryphon_folded.png",   "spread": "master_royal_gryphon_spread.png",   "sc": 1.20, "rider": "human_knight",  "seat": (-7, 23), "undead": False, "geom": GRYPHON_GEOM},
    "sanctum_gryphon": {"folded": "master_sanctum_gryphon_folded.png", "spread": "master_sanctum_gryphon_spread.png", "sc": 1.20, "rider": "human_knight",  "seat": (-7, 23), "undead": False, "geom": GRYPHON_GEOM},
    "undead_gryphon":  {"folded": "master_undead_gryphon_folded.png",  "spread": "master_undead_gryphon_spread.png",  "sc": 1.20, "rider": "ascended_lich", "seat": (-7, 26), "undead": True,  "geom": GRYPHON_GEOM},
    "dread_gryphon":   {"folded": "master_dread_gryphon_folded.png",   "spread": "master_dread_gryphon_spread.png",   "sc": 1.21, "rider": "ascended_lich", "seat": (-7, 26), "undead": True,  "folded_geom": DREAD_GRYPHON_FOLDED_GEOM, "spread_geom": DREAD_GRYPHON_SPREAD_GEOM},
}

PEGASUS_SPECS = BP.BRETONNIA_PEGASUS_SPECS


def _species_grades(is_undead: bool):
    if is_undead:
        return [
            {"tint_rgb": (176, 168, 148), "luma_gamma": 1.00, "sat_mult": 1.00, "glow_rgb": None},
            {"tint_rgb": (182, 196, 208), "luma_gamma": 0.95, "sat_mult": 0.84, "glow_rgb": (152, 230, 250)},
            {"tint_rgb": (134, 120, 110), "luma_gamma": 1.18, "sat_mult": 0.88, "glow_rgb": (228, 94, 48)},
            {"tint_rgb": (162, 150, 172), "luma_gamma": 1.08, "sat_mult": 0.88, "glow_rgb": (186, 106, 240)},
        ]
    return [
        {"tint_rgb": (178, 142, 102), "luma_gamma": 1.00, "sat_mult": 1.00},
        {"tint_rgb": (196, 182, 160), "luma_gamma": 0.93, "sat_mult": 0.85},
        {"tint_rgb": (146, 108, 76),  "luma_gamma": 1.08, "sat_mult": 1.02},
        {"tint_rgb": (152, 154, 158), "luma_gamma": 1.04, "sat_mult": 0.72},
    ]


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out-dir", type=str, default=str(HERE / "staged_nb"))
    parser.add_argument("--beasts-only", action="store_true", help="Rebuild only solo wild_gryphon beast brush + icons.")
    args = parser.parse_args()

    out_root = Path(args.out_dir).resolve()
    assert "integration" not in out_root.as_posix().lower()
    MASTERS_DIR.mkdir(parents=True, exist_ok=True)
    out_root.mkdir(parents=True, exist_ok=True)
    if not args.beasts_only:
        BP.ensure_skeletal_pegasus_femur_trimmed()

    # Sync approved 16:9 dual-eye Tamed Gryphon & Sanctum Gryphon loading masters from flight_proof/masters/
    for fn in ("master_tamed_gryphon_folded.png", "master_tamed_gryphon_spread.png", "master_loading_sanctum_gryphon.png"):
        dst = MASTERS_DIR / fn
        if not dst.is_file() and (PROOF_MASTERS / fn).is_file():
            shutil.copy2(PROOF_MASTERS / fn, dst)

    all_mounts, all_wrecks, cells_by_mount, processed_mounts, audit_mounts = {}, {}, {}, [], {}
    ic_dir = out_root / "gfx/ui/items/mounts"
    ic_dir.mkdir(parents=True, exist_ok=True)

    combined_specs = [] if args.beasts_only else (list(GRYPHON_SPECS.items()) + list(PEGASUS_SPECS.items()))
    for mid, gd in combined_specs:
        fp, sp = MASTERS_DIR / gd["folded"], MASTERS_DIR / gd["spread"]
        if not fp.is_file() or not sp.is_file():
            continue
        cfg = {
            "default_chroma": "green",
            "socket_scale": gd["sc"],
            "socket_oy": 4.0,
            "inset_x": 4.85,
            "h_rim": 11.9,
            "rider_kind": gd["rider"],
            "rider_seat": gd["seat"],
            "folded_canvas_wh": (264, 208),
            "spread_canvas_wh": (348, 252),
            # #212: pegasus spread wings enlarged about their shoulder roots (horse torso pixels untouched)
            "spread_wing_scale": float(gd.get("wing_k", 1.0)),
        }
        if "folded_geom" in gd and "spread_geom" in gd:
            cfg["folded_geom"] = gd["folded_geom"]
            cfg["spread_geom"] = gd["spread_geom"]
        else:
            cfg.update(gd["geom"])
        grades = gd.get("grades") or _species_grades(gd["undead"])
        res = NB.process_complete_mount_species(mid, fp, sp, cfg, grades)
        all_mounts.update(res["mount_sprites"])
        if "wreck_master" in gd:
            all_wrecks.update(BP.build_bespoke_wreck_sprites(mid, MASTERS_DIR / gd["wreck_master"], grades))
        else:
            all_wrecks.update(res["wreck_sprites"])
        cells_by_mount[mid] = res["camp_cells"]
        for ic_nm, ic_im in res["icons_70"].items():
            ic_im.save(ic_dir / ic_nm, optimize=True)
        processed_mounts.append(mid)
        audit_mounts[mid] = {"variant_ious": res["variant_ious"], "v0_folded": res["audit"]["v0_folded"], "v0_spread": res["audit"]["v0_spread"]}

    atlases = {}
    if all_mounts:
        atlases["mounts"] = NB.write_packed_brush_and_png(all_mounts, out_root, "pale_mounts_pegasus_gryphon.brush", "gfx/pale_mounts_pegasus_gryphon.png")
        atlases["wrecks"] = NB.write_packed_brush_and_png(all_wrecks, out_root, "pale_mounts_pegasus_gryphon_wrecks.brush", "gfx/pale_mounts_pegasus_gryphon_wrecks.png")

    # Solo `wild_gryphon` (`pale_gryphon_beasts.brush` = 35 left-native brushes)
    processed_solos, audit_solos = [], {}
    wg_f = MASTERS_DIR / "master_wild_gryphon_folded.png"
    wg_s = MASTERS_DIR / "master_wild_gryphon_spread.png"
    if not wg_f.is_file():
        wg_f = MASTERS_DIR / "master_tamed_gryphon_folded.png"
    if not wg_s.is_file():
        wg_s = MASTERS_DIR / "master_tamed_gryphon_spread.png"
    if wg_f.is_file() and wg_s.is_file():
        wg_cfg = {
            "default_chroma": "green",
            "socket_scale": 1.20,
            "socket_oy": 4.0,
            "inset_x": 4.85,
            "h_rim": 11.9,
            **GRYPHON_GEOM,
            "folded_canvas_wh": (264, 208),
            "spread_canvas_wh": (348, 252),
        }
        wres = NB.process_complete_solo_flyer("wild_gryphon", wg_f, wg_s, wg_cfg, _species_grades(False))
        atlases["beasts"] = NB.write_packed_brush_and_png(wres["sprites"], out_root, "pale_gryphon_beasts.brush", "gfx/pale_gryphon_beasts.png")
        or_dir = out_root / "gfx/ui/orientation"
        pet_dir = out_root / "gfx/ui/items/companions"
        or_dir.mkdir(parents=True, exist_ok=True)
        pet_dir.mkdir(parents=True, exist_ok=True)
        for onm, oim in wres["orientation_pngs"].items():
            oim.save(or_dir / onm, optimize=True)
        for pnm, pim in wres["pet_icons_70"].items():
            pim.save(pet_dir / pnm, optimize=True)
        processed_solos.append("wild_gryphon")
        audit_solos["wild_gryphon"] = {"variant_ious": wres["variant_ious"], "audit": wres["audit"]}

    camp_written = []
    camp_written.extend(NB.assemble_family_camp_sheets("gryphon", GRYPHON_SORTED_IDS, cells_by_mount, out_root))
    camp_written.extend(NB.assemble_family_camp_sheets("pegasus", PEGASUS_SORTED_IDS, cells_by_mount, out_root))

    loading_metrics = {}
    if not args.beasts_only:
        for m_fn, out_fn in [
            ("master_loading_sanctum_gryphon.png", "pale_flight_battle_sanctum_gryphon.jpg"),
            ("master_loading_mountain_gryphons.png", "pale_flight_battle_mountain_gryphons.jpg"),
        ]:
            lp = MASTERS_DIR / m_fn
            if lp.is_file():
                loading_metrics[out_fn] = NB.calibrate_2k_loading_jpg(lp, out_root / "gfx/ui/screens" / out_fn)

    aud_p = out_root / "nb_repack_audit.json"
    if args.beasts_only and aud_p.is_file():
        prev = json.loads(aud_p.read_text(encoding="utf-8"))
        prev["processed_solos"] = processed_solos
        prev["audit_solos"] = audit_solos
        prev.setdefault("atlases", {})["beasts"] = atlases.get("beasts")
        aud_p.write_text(json.dumps(prev, indent=2), encoding="utf-8")
        print(json.dumps({"beasts_only": True, "processed_solos": processed_solos, "beasts_atlas": atlases.get("beasts")}, indent=2))
        return

    report = {
        "shard": "flight_p4_2",
        "processed_mounts": processed_mounts,
        "processed_solos": processed_solos,
        "pending_mounts": [k for k, _ in combined_specs if k not in processed_mounts],
        "atlases": atlases,
        "camp_sheets": camp_written,
        "loading_1080p_metrics": loading_metrics,
        "audit_mounts": audit_mounts,
        "audit_solos": audit_solos,
    }
    (out_root / "nb_repack_audit.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    print(json.dumps({"processed_mounts": processed_mounts, "processed_solos": processed_solos, "atlases": atlases, "camp_sheets": camp_written, "loading_1080p_metrics": loading_metrics}, indent=2))


if __name__ == "__main__":
    main()
