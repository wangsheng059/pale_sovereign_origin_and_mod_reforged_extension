"""
Master Reproducible Builder & Quantitative Gate Verifier for Flight System Phase P4-1 Formal Art
(Eagles, Frost Eagles, Carrion/Ash Vultures, 8 Mounts x 4, Bardings, Taxidermy, Icons, FX, World).

Strictly isolated under mod_src/art/flight_p4_1/ unless --install is explicitly passed.
"""

from __future__ import annotations

import argparse
import json
import shutil
import sys
import time
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageOps

import p4_1_bardings_and_gear as BG41
import p4_1_birds as B41

HERE = Path(__file__).resolve().parent
STAGED_DIR = HERE / "staged"
sys.path.insert(0, str(HERE.parent / "flight_p3"))
import p3_painter as P  # noqa: E402

MOD_DIR = P.ROOT / "mod_src/integration/pale_sovereign"

BG_TILES = {
    "grass": (68, 78, 48),
    "snow":  (182, 190, 196),
    "sand":  (164, 142, 102),
    "night": (26, 32, 42),
    "parch": (184, 166, 132),
    "slate": (36, 36, 40),
}


def _paste_world(panel: Image.Image, cx: int, cy: int, rgba: np.ndarray, ox: int, oy: int, sx: int = 0, sy: int = 0) -> None:
    tmp = Image.new("RGBA", panel.size, (0, 0, 0, 0))
    tmp.paste(Image.fromarray(rgba, mode="RGBA"), (cx + sx - ox, cy - sy - oy))
    panel.alpha_composite(tmp)


def _paste_van(panel: Image.Image, cx: int, cy: int, im: Image.Image, meta: dict, sx: int = 0, sy: int = 0, scale: float = 1.0) -> None:
    l, r, b, t = meta["xy"]
    if abs(scale - 1.0) > 1e-3:
        im = im.resize((max(2, int(round(im.width * scale))), max(2, int(round(im.height * scale)))), Image.Resampling.LANCZOS)
        px, py = int(round(cx + sx + l * scale)), int(round(cy - sy - t * scale))
    else:
        px, py = int(round(cx + sx + l)), int(round(cy - sy - t))
    tmp = Image.new("RGBA", panel.size, (0, 0, 0, 0))
    tmp.paste(im, (px, py))
    panel.alpha_composite(tmp)


def render_p41_sheets(solo_res: dict, mnt_res: dict, bard_res: dict, gear_res: dict) -> list[Path]:
    ped_im, ped_meta = P.load_vanilla_sprite("bust_base_player")
    hum_body, hum_bmeta = P.load_vanilla_sprite("bust_body_01")
    hum_head, hum_hmeta = P.load_vanilla_sprite("bust_head_01")

    # --- SHEET 1: 3 Solo Flyers x4 + 8 Raptor/Vulture Mounts x4 + Riders + Bardings ---
    W1, H1 = 1960, 1760
    s1 = Image.new("RGBA", (W1, H1), (28, 28, 32, 255))
    d1 = ImageDraw.Draw(s1)
    d1.text((24, 12), "P4-1 FORMAL ART SHEET 1: 3 SOLO BIRDS (x4) & 8 RAPTOR/VULTURE MOUNTS (x4) + RIDERS + BARDINGS", fill=(235, 224, 196, 255))

    bgs = ["grass", "snow", "sand", "night"]
    ss = solo_res["samples"]
    for si, (sp_id, lbl) in enumerate([("wild_eagle", "Wild Eagle"), ("frost_eagle", "Frost Eagle"), ("bp_ash_vulture", "Ash Vulture")]):
        ry = 40 + si * 150
        d1.text((24, ry), f"{lbl} ({sp_id}) — v0..v3 Grounded, v0/v2 Air (+18 < +46 HP bar), Air WingDmg, Corpse:", fill=(214, 204, 176, 255))
        cols = [
            ("v0_fold", "v0 Fold", "grass", False), ("v1_fold", "v1 Fold", "snow", False),
            ("v2_fold", "v2 Fold", "sand", False),  ("v3_fold", "v3 Fold", "night", False),
            ("v0_air", "v0 Air+18", "grass", True), ("v2_air", "v2 Air+18", "snow", True),
            ("v0_wd", "Air WingDmg", "sand", True), ("v0_dead", "Corpse", "grass", False),
        ]
        for ci, (k_s, clbl, bg_k, is_air) in enumerate(cols):
            x0, y0 = 24 + ci * 238, ry + 18
            d1.rectangle([x0, y0, x0 + 226, y0 + 124], fill=(*BG_TILES[bg_k], 255), outline=(74, 68, 58, 255))
            cx, cy = x0 + 113, y0 + 84
            if "dead" in k_s:
                _paste_world(s1, cx, cy - 10, ss[f"{sp_id}_{k_s}"], 86, 61)
            else:
                _paste_van(s1, cx, cy, ped_im, ped_meta, scale=1.14)
                if is_air:
                    d1.ellipse([cx - 34, cy + 2, cx + 34, cy + 18], fill=(12, 10, 8, 120))
                    d1.rectangle([cx - 24, cy - 51, cx + 24, cy - 46], fill=(185, 38, 34, 230))
                _paste_world(s1, cx, cy, ss[f"{sp_id}_{k_s}"], B41.SOLO_OX, B41.SOLO_OY, 0, 18 if is_air else 0)
            d1.text((x0 + 6, y0 + 4), clbl, fill=(240, 236, 220, 255) if bg_k != "snow" else (26, 26, 30, 255))

    # 8 Flying Mounts (4 rows x 2 mounts per row, showing v0..v3 + Airborne Rider+Barding + Wreck)
    ms = mnt_res["samples"]
    bs = bard_res["samples"]
    all_mounts = [
        ("desert_eagle", "feathered_caparison"), ("tamed_eagle", "raptor_scale_barding"),
        ("frost_eagle_mount", "feathered_caparison"), ("golden_eagle", "raptor_scale_barding"),
        ("undead_eagle", "bone_wyvern_barding"), ("bone_eagle", "bone_wyvern_barding"),
        ("carrion_vulture", "wyvern_hide_saddle"), ("ash_vulture", "bone_wyvern_barding"),
    ]
    for mi, (mid, aid) in enumerate(all_mounts):
        ry = 500 + mi * 154
        d1.text((24, ry), f"Mount: {mid} — v0..v3 Grounded Rider, v0/v2 Airborne (+12/+27 + {aid}), Air WingDmg, Wreck:", fill=(214, 204, 176, 255))
        for ci in range(8):
            x0, y0 = 24 + ci * 238, ry + 18
            bg_k = bgs[ci % 4]
            d1.rectangle([x0, y0, x0 + 226, y0 + 128], fill=(*BG_TILES[bg_k], 255), outline=(74, 68, 58, 255))
            cx, cy = x0 + 113, y0 + 88
            if ci < 4:
                m = ms[f"{mid}_v{ci}"]
                _paste_van(s1, cx, cy, ped_im, ped_meta, scale=1.22)
                _paste_world(s1, cx, cy, m["back"], B41.MNT_OX, B41.MNT_OY)
                _paste_world(s1, cx, cy, m["saddle"], B41.MNT_OX, B41.MNT_OY)
                _paste_van(s1, cx, cy, hum_body, hum_bmeta, -2, 20)
                _paste_van(s1, cx, cy, hum_head, hum_hmeta, -2, 20)
                _paste_world(s1, cx, cy, m["front"], B41.MNT_OX, B41.MNT_OY)
                _paste_world(s1, cx, cy, m["tack"], B41.MNT_OX, B41.MNT_OY)
                clbl = f"v{ci} Grounded"
            elif ci in (4, 5, 6):
                vi_u = 0 if ci != 5 else 2
                wd = (ci == 6)
                m = ms[f"{mid}_v{vi_u}"]
                b = bs[f"{aid}_v{vi_u}"]
                _paste_van(s1, cx, cy, ped_im, ped_meta, scale=1.22)
                d1.ellipse([cx - 34, cy + 2, cx + 34, cy + 18], fill=(12, 10, 8, 120))
                _paste_world(s1, cx, cy, m["aback_wd" if wd else "aback"], B41.MNT_OX, B41.MNT_OY, 0, 12)
                _paste_world(s1, cx, cy, m["saddle"], B41.MNT_OX, B41.MNT_OY, 0, 12)
                _paste_world(s1, cx, cy, b["b_admg" if wd else "b_air"], B41.MNT_OX, B41.MNT_OY, 0, 12)
                _paste_van(s1, cx, cy, hum_body, hum_bmeta, -2, 25)
                _paste_van(s1, cx, cy, hum_head, hum_hmeta, -2, 25)
                _paste_world(s1, cx, cy, m["afront_wd" if wd else "afront"], B41.MNT_OX, B41.MNT_OY, 0, 12)
                _paste_world(s1, cx, cy, b["f_admg" if wd else "f_air"], B41.MNT_OX, B41.MNT_OY, 0, 12)
                clbl = "Air WingDmg" if wd else f"v{vi_u} Air+Armor"
            else:
                _paste_world(s1, cx, cy - 12, ms[f"{mid}_v0"]["wreck"], 86, 61)
                clbl = "Wreck v0"
            d1.text((x0 + 6, y0 + 4), clbl, fill=(240, 236, 220, 255) if bg_k != "snow" else (26, 26, 30, 255))

    p1 = HERE / "flight_p4_1_raptors_vultures_sheet.png"
    s1.convert("RGB").save(p1, optimize=True)

    # --- SHEET 2: Taxidermy Upgrades (2x4), Materials, Pets, Icons, FX, World, Camp Preview Sheets ---
    W2, H2 = 1880, 1180
    s2 = Image.new("RGBA", (W2, H2), (30, 30, 34, 255))
    d2 = ImageDraw.Draw(s2)
    d2.text((24, 12), "P4-1 FORMAL ART SHEET 2: TAXIDERMY UPGRADES (2x4), MATERIALS, PETS, SKILL/STATUS ICONS, FX, WORLD & CAMP SHEETS", fill=(235, 224, 196, 255))

    ts = gear_res["tax_samples"]
    d2.text((24, 42), "Taxidermist Armor Upgrades on Mercenary Bust (wyvern_scales 01..04 & ash_vulture_cloak 01..04):", fill=(214, 204, 176, 255))
    col_i = 0
    for uid in ("wyvern_scales", "ash_vulture_cloak"):
        for vi in range(4):
            idx = f"0{vi + 1}"
            x0, y0 = 24 + col_i * 226, 64
            bg_k = bgs[col_i % 4]
            d2.rectangle([x0, y0, x0 + 214, y0 + 164], fill=(*BG_TILES[bg_k], 255), outline=(74, 68, 58, 255))
            cx, cy = x0 + 107, y0 + 114
            _paste_van(s2, cx, cy, ped_im, ped_meta)
            _paste_world(s2, cx, cy, ts[f"{uid}_{idx}_back"], BG41.UPG_OX, BG41.UPG_OY)
            _paste_van(s2, cx, cy, hum_body, hum_bmeta)
            _paste_world(s2, cx, cy, ts[f"{uid}_{idx}_front"], BG41.UPG_OX, BG41.UPG_OY)
            _paste_van(s2, cx, cy, hum_head, hum_hmeta)
            d2.text((x0 + 6, y0 + 4), f"{uid[:12]}_{idx}", fill=(240, 236, 220, 255) if bg_k != "snow" else (26, 26, 30, 255))
            col_i += 1

    # Row 2: Parchment Strip (Materials, Paste, Barding Icons, Upgrade Icons, 12 Pet Icons)
    ry2 = 246
    d2.text((24, ry2), "P4-1 Inventory Icons (70x70): 3 Feather Materials, Venom Paste, 8 Bardings, 8 Armor Upgrades, 12 Tamed Bird Pets:", fill=(214, 204, 176, 255))
    d2.rectangle([24, ry2 + 20, W2 - 24, ry2 + 198], fill=(*BG_TILES["parch"], 255), outline=(92, 82, 66, 255))
    ix = 36
    for fn in ("eagle_feathers.png", "frost_eagle_plumes.png", "ash_vulture_feathers.png", "wyvern_venom_paste.png"):
        s2.alpha_composite(Image.open(STAGED_DIR / "gfx/ui/items/misc" / fn).convert("RGBA"), (ix, ry2 + 30))
        d2.text((ix + 2, ry2 + 104), fn.replace(".png", "")[:11], fill=(32, 26, 18, 255))
        ix += 82
    for aid in ("feathered_caparison", "raptor_scale_barding"):
        for vi in range(4):
            vt = "" if vi == 0 else f"_v{vi}"
            s2.alpha_composite(Image.open(STAGED_DIR / f"gfx/ui/items/mounts/armor/pale_marmor_{aid}{vt}.png").convert("RGBA"), (ix, ry2 + 30))
            d2.text((ix + 4, ry2 + 104), f"{aid[:8]}_v{vi}", fill=(32, 26, 18, 255))
            ix += 78
    for uid in ("wyvern_scales", "ash_vulture_cloak"):
        for vi in range(4):
            s2.alpha_composite(Image.open(STAGED_DIR / f"gfx/ui/items/armor_upgrades/upgrade_{uid}_0{vi+1}.png").convert("RGBA"), (ix, ry2 + 30))
            ix += 76

    # Lower sub-row: 12 Pet Icons
    px_i = 36
    for sp_id in ("wild_eagle", "frost_eagle", "bp_ash_vulture"):
        for vi in range(4):
            vt = "" if vi == 0 else f"_v{vi}"
            s2.alpha_composite(Image.open(STAGED_DIR / f"gfx/ui/items/accessory/companions/pale_pet_{sp_id}{vt}_70x70.png").convert("RGBA"), (px_i, ry2 + 122))
            px_i += 82

    # Row 3: Active Skill Icons (Color + _sw) + Status + FX + 3 World Figures
    ry3 = 460
    d2.text((24, ry3), "P4-1 Active Skill Icons (56x56 + Rec.601 1.00 _sw), Status + IconMini, Ember/Frost FX, & 3 World Figures:", fill=(214, 204, 176, 255))
    d2.rectangle([24, ry3 + 20, 860, ry3 + 186], fill=(*BG_TILES["slate"], 255), outline=(82, 76, 66, 255))
    for ai, sid in enumerate(["pale_eagle_peck", "pale_eagle_scratch", "pale_frost_peck", "pale_vulture_bite", "pale_vulture_ember", "pale_mount_vulture_ember"]):
        ax = 38 + ai * 96
        s2.alpha_composite(Image.open(STAGED_DIR / f"gfx/skills/{sid}.png").convert("RGBA"), (ax, ry3 + 30))
        s2.alpha_composite(Image.open(STAGED_DIR / f"gfx/skills/{sid}_sw.png").convert("RGBA"), (ax, ry3 + 94))
        d2.text((ax, ry3 + 156), sid.replace("pale_", "")[:11], fill=(216, 208, 188, 255))

    st_im = Image.open(STAGED_DIR / "gfx/skills/pale_frost_unbalance.png").convert("RGBA")
    s2.alpha_composite(st_im, (660, ry3 + 34))
    s2.alpha_composite(st_im.resize((20, 20), Image.Resampling.LANCZOS), (728, ry3 + 52))
    d2.text((660, ry3 + 104), "frost_unbalance", fill=(216, 208, 188, 255))

    # World figures
    wt = P.read_brush_any((STAGED_DIR / "brushes/pale_raptor_vulture_world.brush").read_bytes())
    wa = Image.open(STAGED_DIR / "gfx/pale_raptor_vulture_world.png").convert("RGBA")
    for wi, fn in enumerate(("figure_eagle", "figure_frost_eagle", "figure_vulture")):
        wx0 = 890 + wi * 175
        d2.rectangle([wx0, ry3 + 20, wx0 + 162, ry3 + 186], fill=(*BG_TILES["grass" if wi != 1 else "snow"], 255), outline=(76, 70, 58, 255))
        m = wt[fn]
        u0, u1, v0, v1 = m["uv"]
        fim = ImageOps.flip(wa.crop((round(u0 * wa.width), round(v0 * wa.height), round(u1 * wa.width), round(v1 * wa.height))))
        _paste_van(s2, wx0 + 81, ry3 + 118, fim, m)
        d2.text((wx0 + 6, ry3 + 24), fn, fill=(240, 236, 220, 255) if wi != 1 else (26, 26, 30, 255))

    # Row 4: Camp Preview Sheets Live Verification (flight_raptor_v0..v3.png & flight_vulture_v0..v3.png)
    ry4 = 668
    d2.text((24, ry4), "Camp Flight Preview Sheets Overview (flight_raptor_v0..v3.png [1548x1036] & flight_vulture_v0..v3.png [1548x444]):", fill=(214, 204, 176, 255))
    for vi in range(4):
        rm = Image.open(STAGED_DIR / f"gfx/ui/mounts/preview/flight_raptor_v{vi}.png").convert("RGBA").resize((430, 288), Image.Resampling.LANCZOS)
        vm = Image.open(STAGED_DIR / f"gfx/ui/mounts/preview/flight_vulture_v{vi}.png").convert("RGBA").resize((430, 123), Image.Resampling.LANCZOS)
        tx = 24 + vi * 458
        d2.rectangle([tx - 2, ry4 + 22, tx + 432, ry4 + 312], fill=(44, 42, 38, 255), outline=(92, 84, 68, 255))
        s2.alpha_composite(rm, (tx, ry4 + 24))
        d2.text((tx + 6, ry4 + 26), f"flight_raptor_v{vi}.png", fill=(236, 228, 206, 255))

        d2.rectangle([tx - 2, ry4 + 324, tx + 432, ry4 + 451], fill=(44, 42, 38, 255), outline=(92, 84, 68, 255))
        s2.alpha_composite(vm, (tx, ry4 + 326))
        d2.text((tx + 6, ry4 + 328), f"flight_vulture_v{vi}.png", fill=(236, 228, 206, 255))

    p2 = HERE / "flight_p4_1_gear_icons_camp_sheet.png"
    s2.convert("RGB").save(p2, optimize=True)
    return [p1, p2]


def main() -> None:
    parser = argparse.ArgumentParser(description="Build & audit Phase P4-1 formal flight art.")
    parser.add_argument("--install", action="store_true", help="Copy staged files into mod_src/integration/pale_sovereign/ (OFF by default).")
    parser.add_argument("--preview-copy-dir", type=str, default="", help="Optional brain artifact directory for preview PNGs.")
    args = parser.parse_args()

    t0 = time.time()
    STAGED_DIR.mkdir(parents=True, exist_ok=True)

    print("[P4-1 Art 1/4] Building 3 Solo Birds x 4 Variants + 12 Orientation & 12 Pet Icons...")
    solo_res = B41.build_solo_raptors_vultures(STAGED_DIR)

    print("[P4-1 Art 2/4] Building 8 Raptor/Vulture Mounts x 4 Variants + Wrecks + 8 Camp Sheets...")
    mnt_res = B41.build_raptor_vulture_mounts(STAGED_DIR)

    print("[P4-1 Art 3/4] Building 4 Wing Bardings (Raptor & Vulture Fits) x 4 Variants + Previews...")
    bard_res = BG41.build_p41_bardings(STAGED_DIR)

    print("[P4-1 Art 4/4] Building Materials, Taxidermist Gear, Skill/Status Icons, FX & World Figures...")
    gear_res = BG41.build_p41_gear_icons_fx_world(STAGED_DIR, solo_res["orient_entries"])

    brush_summary = {}
    total_brushes = 0
    for bp in sorted((STAGED_DIR / "brushes").glob("*.brush")):
        v = P.verify_brush_strict(bp.read_bytes())
        brush_summary[bp.name] = {
            "atlas_wh": v["atlas_wh"],
            "brush_count": v["brush_count"],
            "eof_ok": v["eof_ok"],
            "uv_overlap": v["uv_overlap"],
        }
        total_brushes += v["brush_count"]

    staged_files = sorted(str(p.relative_to(STAGED_DIR)).replace("\\", "/") for p in STAGED_DIR.rglob("*") if p.is_file())
    sheets = render_p41_sheets(solo_res, mnt_res, bard_res, gear_res)

    if args.preview_copy_dir:
        cdir = Path(args.preview_copy_dir)
        cdir.mkdir(parents=True, exist_ok=True)
        for sp in sheets:
            shutil.copy2(sp, cdir / sp.name)

    if args.install:
        for rel in staged_files:
            dst = MOD_DIR / rel
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(STAGED_DIR / rel, dst)

    report = {
        "elapsed_sec": round(time.time() - t0, 2),
        "installed_to_mod": bool(args.install),
        "total_staged_files": len(staged_files),
        "total_brushes": total_brushes,
        "brushes": brush_summary,
        "solo_audit": solo_res["audit"],
        "mounts_audit": mnt_res["audit"],
        "preview_sheets": [str(s) for s in sheets],
    }
    (HERE / "p4_1_art_audit_report.json").write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"DONE in {report['elapsed_sec']}s: {len(staged_files)} staged files, {total_brushes} verified brushes across {len(brush_summary)} atlases!")


if __name__ == "__main__":
    main()
