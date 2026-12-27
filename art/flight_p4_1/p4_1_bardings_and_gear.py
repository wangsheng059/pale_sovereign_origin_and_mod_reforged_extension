"""
Phase P4-1 Wing Bardings, Beast Materials, Taxidermist Armor Upgrades/Consumables,
Active/Status Icons, FX, and World Map Figures (§3.3, §6.4, §8.1.4 E, H, I, J, K, L, M).

Strictly isolated under mod_src/art/flight_p4_1/.
"""

from __future__ import annotations

import math
import sys
from pathlib import Path
from typing import Dict, List, Sequence, Tuple

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

import p4_1_birds as B41

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "flight_p3"))
import p3_icons_fx_loading as P3IFX  # noqa: E402
import p3_painter as P  # noqa: E402

SS = 3

# Human armor-upgrade canvases from vanilla entity_0.brush
UPG_W, UPG_H = 140, 248
UPG_OX, UPG_OY = 70, 124

UDEAD_W, UDEAD_H = 191, 185
UDEAD_OX, UDEAD_OY = 95, 92


def _w2p(wx: float, wy: float, ox: int, oy: int) -> Tuple[float, float]:
    return ((ox + wx) * SS, (oy - wy) * SS)


def _poly(pts: Sequence[Tuple[float, float]], ox: int, oy: int) -> List[Tuple[float, float]]:
    return [_w2p(x, y, ox, oy) for x, y in pts]


# ---------------------------------------------------------------------------
# 1. Wing Bardings (feathered_caparison, raptor_scale_barding + 2 shared fits)
# ---------------------------------------------------------------------------

P41_BARDING_SPECS = [
    {
        "id": "feathered_caparison",
        "emit_base": True,
        "emit_icon": True,
        "mat": "hide",
        "variants": [
            {"tag": "",    "main": (176, 162, 132), "trim": (148, 56, 40),  "accent": (132, 96, 56)},   # v0: 亚麻红褐流苏
            {"tag": "_v1", "main": (56, 82, 118),   "trim": (206, 204, 196),"accent": (168, 152, 96)},  # v1: 蓝白织锦
            {"tag": "_v2", "main": (182, 156, 102), "trim": (122, 86, 48),  "accent": (184, 136, 72)},  # v2: 沙黄布铜铆
            {"tag": "_v3", "main": (48, 76, 54),    "trim": (134, 98, 56),  "accent": (164, 126, 68)},  # v3: 墨绿素布鹰羽
        ],
    },
    {
        "id": "raptor_scale_barding",
        "emit_base": True,
        "emit_icon": True,
        "mat": "small_scales",
        "variants": [
            {"tag": "",    "main": (178, 142, 66),  "trim": (98, 70, 44),   "accent": (212, 178, 92)},  # v0: 黄铜小鳞
            {"tag": "_v1", "main": (96, 100, 106),  "trim": (76, 56, 40),   "accent": (142, 146, 152)}, # v1: 旧铁小鳞
            {"tag": "_v2", "main": (118, 104, 72),  "trim": (72, 118, 92),  "accent": (88, 142, 112)},  # v2: 青铜绿锈鳞
            {"tag": "_v3", "main": (46, 44, 46),    "trim": (84, 62, 44),   "accent": (112, 108, 104)}, # v3: 漆黑皮鳞
        ],
    },
    {
        "id": "wyvern_hide_saddle",
        "emit_base": False,
        "emit_icon": False,
        "mat": "hide",
        "variants": [
            {"tag": "",    "main": (68, 92, 56),    "trim": (126, 106, 74), "accent": (128, 118, 102)},
            {"tag": "_v1", "main": (108, 76, 50),   "trim": (154, 134, 104),"accent": (118, 104, 88)},
            {"tag": "_v2", "main": (54, 52, 50),    "trim": (92, 74, 56),   "accent": (148, 148, 152)},
            {"tag": "_v3", "main": (104, 106, 104), "trim": (176, 164, 136),"accent": (168, 156, 128)},
        ],
    },
    {
        "id": "bone_wyvern_barding",
        "emit_base": False,
        "emit_icon": False,
        "mat": "scales",
        "variants": [
            {"tag": "",    "main": (184, 174, 146), "trim": (88, 78, 66),   "accent": (112, 108, 104)},
            {"tag": "_v1", "main": (74, 66, 60),    "trim": (118, 96, 76),  "accent": (124, 116, 110)},
            {"tag": "_v2", "main": (142, 148, 114), "trim": (74, 96, 56),   "accent": (104, 108, 96)},
            {"tag": "_v3", "main": (168, 160, 138), "trim": (96, 98, 102),  "accent": (146, 150, 156)},
        ],
    },
]


def _paint_bird_barding_pair(
    fam: str,
    mat: str,
    vpal: dict,
    airborne: bool,
    damaged: bool,
    seed: int,
) -> Tuple[np.ndarray, np.ndarray]:
    W, H = B41.MNT_W * SS, B41.MNT_H * SS
    ox, oy = B41.MNT_OX, B41.MNT_OY
    dy_v = -2.0 if fam == "vulture" else 0.0

    # Back layer: saddle mantle / skirt & far wing-root cutout
    bc = np.zeros((H, W, 4), dtype=np.uint8)
    bm = Image.new("L", (W, H), 0)
    bd = ImageDraw.Draw(bm)
    bd.polygon(_poly([(-14, -3 + dy_v), (16, -3 + dy_v), (31, -21 + dy_v), (22, -41 + dy_v), (-6, -32 + dy_v)], ox, oy), fill=255)
    if airborne:
        bd.polygon(_poly([(-15, -2), (-27, 9), (-21, 15), (-8, 2)], ox, oy), fill=255)
    else:
        bd.polygon(_poly([(-15, -4), (-25, 7), (-31, -6), (-17, -13)], ox, oy), fill=255)
    bc = P.alpha_over(bc, P.shade_gouache_layer(np.asarray(bm, dtype=np.uint8), vpal["main"], material=mat, seed=seed + 11, outline_px=2))

    btm = Image.new("L", (W, H), 0)
    P.draw_tapered_limb(ImageDraw.Draw(btm), _poly([(-4, -29 + dy_v), (20, -38 + dy_v), (29, -22 + dy_v)], ox, oy), [2.1 * SS, 2.2 * SS, 1.9 * SS])
    bc = P.alpha_over(bc, P.shade_gouache_layer(np.asarray(btm, dtype=np.uint8), vpal["trim"], material="hide", seed=seed + 17, outline_px=1))

    # Front layer: avian keel breast guard + hollowed wing-shoulder cutout!
    fc = np.zeros((H, W, 4), dtype=np.uint8)
    fm = Image.new("L", (W, H), 0)
    fd = ImageDraw.Draw(fm)
    fd.polygon(_poly([(-35, -24 + dy_v), (-30, -4 + dy_v), (-15, -7 + dy_v), (-9, -26 + dy_v), (-22, -43 + dy_v), (-34, -38 + dy_v)], ox, oy), fill=255)
    if airborne:
        fd.polygon(_poly([(6, -10), (24, 8), (31, 1), (15, -18)], ox, oy), fill=255)
    else:
        fd.polygon(_poly([(4, -10), (19, 6), (28, -9), (12, -23)], ox, oy), fill=255)
    fc = P.alpha_over(fc, P.shade_gouache_layer(np.asarray(fm, dtype=np.uint8), vpal["main"], material=mat, seed=seed + 23, outline_px=2))

    ftm = Image.new("L", (W, H), 0)
    ftd = ImageDraw.Draw(ftm)
    P.draw_tapered_limb(ftd, _poly([(-33, -14 + dy_v), (-17, -18 + dy_v), (13, -15)], ox, oy), [2.0 * SS, 2.1 * SS, 1.8 * SS])
    for tx_a, ty_a in [(-31, -28 + dy_v), (-26, -34 + dy_v), (-20, -37 + dy_v)]:
        ftd.polygon(_poly([(tx_a - 1.8, ty_a + 2), (tx_a + 1.8, ty_a + 2), (tx_a, ty_a - 6)], ox, oy), fill=255)
    fc = P.alpha_over(fc, P.shade_gouache_layer(np.asarray(ftm, dtype=np.uint8), vpal["accent"], material="iron" if "scale" in mat else "hide", seed=seed + 29, outline_px=1))

    b_1x = P.downsample_clean_1x(bc, (B41.MNT_W, B41.MNT_H))
    f_1x = P.downsample_clean_1x(fc, (B41.MNT_W, B41.MNT_H))
    if damaged:
        b_1x = P.carve_wing_injury_damage(b_1x, undead=(mat == "scales"), airborne=airborne, seed=seed + 41)
        f_1x = P.carve_wing_injury_damage(f_1x, undead=(mat == "scales"), airborne=airborne, seed=seed + 43)
    return b_1x, f_1x


def build_p41_bardings(staged_dir: Path) -> dict:
    entries: List[dict] = []
    samples: Dict[str, dict] = {}
    o_pt = (B41.MNT_OX, B41.MNT_OY)
    ic_dir = staged_dir / "gfx/ui/items/mounts/armor"
    ic_dir.mkdir(parents=True, exist_ok=True)
    prev_dir = staged_dir / "gfx/ui/mounts/preview"
    prev_dir.mkdir(parents=True, exist_ok=True)

    for bi, bspec in enumerate(P41_BARDING_SPECS):
        aid = bspec["id"]
        mat = bspec["mat"]
        for vi, vp in enumerate(bspec["variants"]):
            vtag = vp["tag"]
            seed_b = 7100 + bi * 100

            for fam in ("raptor", "vulture"):
                b_f, f_f = _paint_bird_barding_pair(fam, mat, vp, False, False, seed_b)
                b_fd, f_fd = _paint_bird_barding_pair(fam, mat, vp, False, True, seed_b)
                b_a, f_a = _paint_bird_barding_pair(fam, mat, vp, True, False, seed_b)
                b_ad, f_ad = _paint_bird_barding_pair(fam, mat, vp, True, True, seed_b)

                stems = [f"{aid}_{fam}{vtag}"]
                if fam == "raptor" and bspec["emit_base"]:
                    stems.append(f"{aid}{vtag}")
                for stem in stems:
                    entries.extend([
                        P.trim_sprite_to_entry(b_f.copy(), o_pt, f"pale_marmor_back_{stem}"),
                        P.trim_sprite_to_entry(f_f.copy(), o_pt, f"pale_marmor_front_{stem}"),
                        P.trim_sprite_to_entry(b_fd.copy(), o_pt, f"pale_marmor_back_{stem}_damaged"),
                        P.trim_sprite_to_entry(f_fd.copy(), o_pt, f"pale_marmor_front_{stem}_damaged"),
                        P.trim_sprite_to_entry(b_a.copy(), o_pt, f"pale_marmor_back_{stem}_air"),
                        P.trim_sprite_to_entry(f_a.copy(), o_pt, f"pale_marmor_front_{stem}_air"),
                        P.trim_sprite_to_entry(b_ad.copy(), o_pt, f"pale_marmor_back_{stem}_damaged_air"),
                        P.trim_sprite_to_entry(f_ad.copy(), o_pt, f"pale_marmor_front_{stem}_damaged_air"),
                    ])

                if fam == "raptor":
                    samples[f"{aid}_v{vi}"] = {"b_air": b_a, "f_air": f_a, "b_admg": b_ad, "f_admg": f_ad}
                    if bspec["emit_icon"]:
                        ic70 = B41._render_icon_70(P.alpha_over(b_f, f_f), badge=False)
                        ic70.save(ic_dir / f"pale_marmor_{aid}{vtag}.png", optimize=True)
                        ic70.save(ic_dir / f"pale_marmor_{aid}{vtag}_70x70.png", optimize=True)

                for side, suf, arr_l in [
                    ("back", "", b_f), ("front", "", f_f),
                    ("back", "_damaged", b_fd), ("front", "_damaged", f_fd),
                    ("back", "_air", b_a), ("front", "_air", f_a),
                    ("back", "_damaged_air", b_ad), ("front", "_damaged_air", f_ad),
                ]:
                    cim = B41._crop_camp_cell(arr_l)
                    if vi == 0:
                        cim.save(prev_dir / f"{aid}_{fam}_{side}{suf}.png", optimize=True)
                    cim.save(prev_dir / f"{aid}_{fam}_{side}{suf}_v{vi}.png", optimize=True)

    pack = P.pack_brush_v17(
        entries,
        staged_dir / "brushes/pale_marmor_raptor_vulture.brush",
        staged_dir / "gfx/pale_marmor_raptor_vulture.png",
        "gfx/pale_marmor_raptor_vulture.png",
        category_byte=1,
    )
    return {"brush_info": pack, "samples": samples}


# ---------------------------------------------------------------------------
# 2. Beast Materials (3x 70x70) & Taxidermist Gear (2x4 Armor Upgrades + Paste)
# ---------------------------------------------------------------------------

def _build_materials_and_taxidermy(staged_dir: Path) -> dict:
    W = 70 * SS
    misc_dir = staged_dir / "gfx/ui/items/misc"
    cons_dir = staged_dir / "gfx/ui/items/consumables"
    upg_dir = staged_dir / "gfx/ui/items/armor_upgrades"
    for d in (misc_dir, cons_dir, upg_dir):
        d.mkdir(parents=True, exist_ok=True)

    # A) 3 Feather Material Icons (70x70): eagle_feathers, frost_eagle_plumes, ash_vulture_feathers
    feather_defs = [
        ("eagle_feathers.png", (156, 108, 52), (218, 178, 106), "none"),
        ("frost_eagle_plumes.png", (184, 198, 212), (234, 244, 250), "ice"),
        ("ash_vulture_feathers.png", (52, 46, 44), (218, 104, 46), "ash"),
    ]
    for fn, main_c, tip_c, fx_mode in feather_defs:
        fc = np.zeros((W, W, 4), dtype=np.uint8)
        for fi, (x0, y0, x1, y1, w_f) in enumerate([(22, 60, 18, 14, 7.5), (34, 62, 36, 10, 8.5), (46, 60, 54, 16, 7.5)]):
            fm = Image.new("L", (W, W), 0)
            fd = ImageDraw.Draw(fm)
            fd.polygon([(x0 * SS, y0 * SS), ((x1 - w_f) * SS, (y1 + 14) * SS), (x1 * SS, y1 * SS), ((x1 + w_f) * SS, (y1 + 15) * SS)], fill=255)
            fc = P.alpha_over(fc, P.shade_gouache_layer(np.asarray(fm, dtype=np.uint8), main_c, material="fur", seed=8100 + fi, outline_px=2))
            tm = Image.new("L", (W, W), 0)
            ImageDraw.Draw(tm).polygon([((x1 - w_f * 0.6) * SS, (y1 + 9) * SS), (x1 * SS, y1 * SS), ((x1 + w_f * 0.6) * SS, (y1 + 9) * SS)], fill=230)
            fc = P.alpha_over(fc, P.shade_gouache_layer(np.asarray(tm, dtype=np.uint8), tip_c, material="bone" if fx_mode == "ice" else "fur", seed=8120 + fi, outline_px=1))
        Image.fromarray(P.downsample_clean_1x(fc, (70, 70)), mode="RGBA").save(misc_dir / fn, optimize=True)

    # B) Consumable: wyvern_venom_paste.png (wax-sealed clay jar oozing dark-green venom at rim)
    pc = np.zeros((W, W, 4), dtype=np.uint8)
    jm = Image.new("L", (W, W), 0)
    jd = ImageDraw.Draw(jm)
    jd.ellipse([17 * SS, 26 * SS, 53 * SS, 62 * SS], fill=255)
    jd.rectangle([23 * SS, 18 * SS, 47 * SS, 30 * SS], fill=255)
    pc = P.alpha_over(pc, P.shade_gouache_layer(np.asarray(jm, dtype=np.uint8), (128, 86, 58), material="hide", seed=8201, outline_px=2))

    wm = Image.new("L", (W, W), 0)
    ImageDraw.Draw(wm).polygon([(21 * SS, 15 * SS), (49 * SS, 15 * SS), (50 * SS, 23 * SS), (20 * SS, 23 * SS)], fill=255)
    pc = P.alpha_over(pc, P.shade_gouache_layer(np.asarray(wm, dtype=np.uint8), (146, 48, 38), material="hide", seed=8205, outline_px=2))

    vm = Image.new("L", (W, W), 0)
    vd = ImageDraw.Draw(vm)
    P.draw_tapered_limb(vd, [(28 * SS, 23 * SS), (27 * SS, 35 * SS)], [2.8 * SS, 2.0 * SS])
    P.draw_tapered_limb(vd, [(39 * SS, 23 * SS), (41 * SS, 41 * SS)], [3.0 * SS, 2.2 * SS])
    pc = P.alpha_over(pc, P.shade_gouache_layer(np.asarray(vm, dtype=np.uint8), (82, 188, 62), material="hide", seed=8209, outline_px=1))
    paste_im = Image.fromarray(P.downsample_clean_1x(pc, (70, 70)), mode="RGBA")
    paste_im.save(cons_dir / "wyvern_venom_paste.png", optimize=True)
    paste_im.save(misc_dir / "wyvern_venom_paste.png", optimize=True)

    # C) 2 Taxidermist Armor Upgrades x 4 Variants: wyvern_scales & ash_vulture_cloak
    tax_entries: List[dict] = []
    tax_samples: Dict[str, np.ndarray] = {}

    upg_specs = [
        (
            "wyvern_scales",
            "scales",
            [
                ("01", (48, 78, 52),  (124, 102, 68)),  # 墨绿
                ("02", (64, 80, 90),  (124, 102, 68)),  # 铁青
                ("03", (110, 62, 46), (132, 108, 72)),  # 赤褐
                ("04", (56, 58, 56),  (118, 98, 66)),   # 灰黑
            ],
        ),
        (
            "ash_vulture_cloak",
            "fur",
            [
                ("01", (76, 60, 48),  (164, 86, 44)),   # 黑褐
                ("02", (104, 102, 100),(176, 94, 48)),  # 灰羽
                ("03", (44, 42, 44),  (212, 206, 194)), # 炭黑白领
                ("04", (108, 70, 50), (178, 102, 48)),  # 锈褐
            ],
        ),
    ]

    UW, UH = UPG_W * SS, UPG_H * SS
    for u_i, (uid, umat, uvars) in enumerate(upg_specs):
        for vi, (idx, main_c, trim_c) in enumerate(uvars):
            sb = 8300 + u_i * 100 + vi * 10
            # Back cape / spiny mantle behind human torso (`xy ~ [-46, 48, -46, 16]`)
            bc = np.zeros((UH, UW, 4), dtype=np.uint8)
            bm = Image.new("L", (UW, UH), 0)
            ImageDraw.Draw(bm).polygon(_poly([(-40, 14), (42, 14), (46, -44), (-44, -42)], UPG_OX, UPG_OY), fill=255)
            bc = P.alpha_over(bc, P.shade_gouache_layer(np.asarray(bm, dtype=np.uint8), main_c, material=umat, seed=sb + 3, outline_px=2))
            back_1x = P.downsample_clean_1x(bc, (UPG_W, UPG_H))
            back_dmg = P.carve_wing_injury_damage(back_1x, undead=False, airborne=False, seed=sb + 5)

            # Front shoulder mantle & chest rope/collar (`xy ~ [-44, 44, -18, 16]`)
            fc = np.zeros((UH, UW, 4), dtype=np.uint8)
            fm = Image.new("L", (UW, UH), 0)
            fd = ImageDraw.Draw(fm)
            fd.polygon(_poly([(-41, 14), (-16, 12), (-8, -4), (10, -4), (18, 12), (41, 14), (43, -10), (16, -16), (-16, -16), (-43, -10)], UPG_OX, UPG_OY), fill=255)
            if uid == "wyvern_scales":
                for sx in (-34, -24, 24, 34):
                    fd.polygon(_poly([(sx - 3, 13), (sx, 20), (sx + 3, 13)], UPG_OX, UPG_OY), fill=255)
            fc = P.alpha_over(fc, P.shade_gouache_layer(np.asarray(fm, dtype=np.uint8), main_c, material=umat, seed=sb + 11, outline_px=2))

            tm = Image.new("L", (UW, UH), 0)
            P.draw_tapered_limb(ImageDraw.Draw(tm), _poly([(-26, 2), (0, -7), (26, 2)], UPG_OX, UPG_OY), [2.2 * SS, 2.5 * SS, 2.2 * SS])
            fc = P.alpha_over(fc, P.shade_gouache_layer(np.asarray(tm, dtype=np.uint8), trim_c, material="hide", seed=sb + 15, outline_px=1))
            front_1x = P.downsample_clean_1x(fc, (UPG_W, UPG_H))
            front_dmg = P.carve_wing_injury_damage(front_1x, undead=False, airborne=False, seed=sb + 17)

            # Dead corpse layers on 191x185 human corpse canvas
            def rot_dead(arr_u):
                ys, xs = np.where(arr_u[:, :, 3] > 12)
                crop = arr_u[int(ys.min()) : int(ys.max()) + 1, int(xs.min()) : int(xs.max()) + 1]
                rot = Image.fromarray(crop, mode="RGBA").rotate(-82, expand=True, resample=Image.Resampling.BICUBIC)
                out_d = Image.new("RGBA", (UDEAD_W, UDEAD_H), (0, 0, 0, 0))
                out_d.paste(rot, (UDEAD_OX - rot.width // 2, UDEAD_OY - rot.height // 2 + 8))
                return P.downsample_clean_1x(np.array(out_d, dtype=np.uint8, copy=True), (UDEAD_W, UDEAD_H))

            b_dead = rot_dead(back_1x)
            f_dead = rot_dead(front_1x)

            stem = f"upgrade_{uid}_{idx}"
            tax_entries.extend([
                P.trim_sprite_to_entry(back_1x, (UPG_OX, UPG_OY), f"{stem}_back"),
                P.trim_sprite_to_entry(back_dmg, (UPG_OX, UPG_OY), f"{stem}_back_damaged"),
                P.trim_sprite_to_entry(front_1x, (UPG_OX, UPG_OY), f"{stem}_front"),
                P.trim_sprite_to_entry(front_dmg, (UPG_OX, UPG_OY), f"{stem}_front_damaged"),
                P.trim_sprite_to_entry(b_dead, (UDEAD_OX, UDEAD_OY), f"{stem}_back_dead"),
                P.trim_sprite_to_entry(f_dead, (UDEAD_OX, UDEAD_OY), f"{stem}_front_dead"),
            ])

            merged_u = P.alpha_over(back_1x, front_1x)
            B41._render_icon_70(merged_u, badge=False).save(upg_dir / f"upgrade_{uid}_{idx}.png", optimize=True)
            # 70x140 paperdoll armor overlay icon
            ys, xs = np.where(merged_u[:, :, 3] > 12)
            cr = merged_u[int(ys.min()) : int(ys.max()) + 1, int(xs.min()) : int(xs.max()) + 1]
            sc140 = min(62.0 / max(1, cr.shape[1]), 124.0 / max(1, cr.shape[0]))
            tw, th = max(4, int(round(cr.shape[1] * sc140))), max(4, int(round(cr.shape[0] * sc140)))
            im140 = Image.new("RGBA", (70, 140), (0, 0, 0, 0))
            im140.paste(Image.fromarray(P.downsample_clean_1x(cr, (tw, th)), mode="RGBA"), ((70 - tw) // 2, 18))
            im140.save(upg_dir / f"inventory_upgrade_{uid}_{idx}.png", optimize=True)
            tax_samples[f"{uid}_{idx}_back"] = back_1x
            tax_samples[f"{uid}_{idx}_front"] = front_1x

    pack_tax = P.pack_brush_v17(
        tax_entries,
        staged_dir / "brushes/pale_taxidermy_p4_1.brush",
        staged_dir / "gfx/pale_taxidermy_p4_1.png",
        "gfx/pale_taxidermy_p4_1.png",
        category_byte=1,
    )
    return {"tax_brush": pack_tax, "samples": tax_samples}


# ---------------------------------------------------------------------------
# 3. P4-1 Active/Status Icons, FX & World Figures
# ---------------------------------------------------------------------------

def _draw_p41_icon(kind: str) -> np.ndarray:
    W = 56 * SS
    if kind == "status_frost_unbalance":
        base_im = P3IFX._paint_status_frame_56((32, 54, 72))
    else:
        bg_pal = {
            "eagle_peck": ((66, 48, 28), (32, 22, 14)),
            "eagle_scratch": ((68, 36, 28), (32, 16, 14)),
            "frost_peck": ((38, 62, 82), (18, 30, 42)),
            "vulture_bite": ((64, 34, 30), (30, 16, 14)),
            "vulture_ember": ((74, 42, 24), (34, 18, 12)),
        }
        t_c, b_c = bg_pal[kind]
        base_im = P3IFX._paint_active_frame_56(t_c, b_c)

    canvas = np.array(base_im, dtype=np.uint8, copy=True)
    m1, m2 = Image.new("L", (W, W), 0), Image.new("L", (W, W), 0)
    d1, d2 = ImageDraw.Draw(m1), ImageDraw.Draw(m2)

    def SP(pts):
        return [(x * SS, y * SS) for x, y in pts]

    c1, mat1 = (212, 174, 74), "bone"
    c2, mat2 = (226, 216, 194), "hide"

    if kind == "eagle_peck":
        # Hooked eagle head & beak striking left (§8.1.4 J)
        d1.polygon(SP([(45, 16), (26, 17), (22, 28), (45, 34)]), fill=255)
        c1, mat1 = (138, 98, 54), "fur"
        d2.polygon(SP([(26, 18), (12, 22), (10, 32), (16, 27), (25, 27)]), fill=255)
        c2, mat2 = (224, 180, 62), "bone"
    elif kind == "eagle_scratch":
        # Four razor talon slash marks diagonally across icon (§8.1.4 J)
        for off in (-9, -3, 3, 9):
            P.draw_tapered_limb(d1, SP([(15 + off * 0.5, 42 + off * 0.3), (28 + off * 0.5, 27 + off * 0.3), (42 + off * 0.5, 14 + off * 0.3)]), [1.1 * SS, 2.3 * SS, 1.0 * SS])
        c1, mat1 = (228, 198, 142), "bone"
    elif kind == "frost_peck":
        # Frost-rimmed eagle beak & flying ice shards (§8.1.4 J)
        d1.polygon(SP([(45, 17), (24, 18), (11, 24), (9, 33), (17, 28), (45, 33)]), fill=255)
        c1, mat1 = (192, 222, 238), "bone"
        for ix, iy in [(14, 14), (20, 39), (12, 41), (28, 12)]:
            d2.polygon(SP([(ix, iy - 3), (ix + 3, iy), (ix, iy + 3), (ix - 3, iy)]), fill=255)
        c2 = (142, 218, 246)
    elif kind == "vulture_bite":
        # Bald crimson-necked vulture head tearing flesh (§8.1.4 J)
        d1.polygon(SP([(45, 36), (31, 20), (20, 18), (18, 27), (32, 41)]), fill=255)
        c1, mat1 = (168, 72, 62), "hide"
        d2.polygon(SP([(21, 19), (11, 23), (10, 31), (19, 27)]), fill=255)
        d2.polygon(SP([(13, 34), (18, 36), (15, 43)]), fill=255)
        c2, mat2 = (196, 184, 158), "bone"
    elif kind == "vulture_ember":
        # Charred dark wing above scattering bright glowing embers (§8.1.4 J)
        d1.polygon(SP([(12, 21), (28, 13), (44, 18), (36, 26), (18, 25)]), fill=255)
        c1, mat1 = (58, 50, 48), "fur"
        for ex, ey, er in [(18, 34, 2.3), (27, 31, 2.6), (36, 35, 2.4), (23, 42, 2.1), (33, 43, 2.2)]:
            d2.ellipse([(ex - er) * SS, (ey - er) * SS, (ex + er) * SS, (ey + er) * SS], fill=255)
        c2 = (242, 138, 46)
    else:  # status_frost_unbalance
        # Booted foot encased in jagged blue-white rime ice (§8.1.4 K)
        d1.polygon(SP([(22, 15), (31, 15), (31, 31), (40, 36), (39, 41), (20, 41)]), fill=255)
        c1, mat1 = (112, 84, 58), "hide"
        d2.polygon(SP([(16, 42), (18, 31), (24, 36), (29, 28), (35, 35), (42, 30), (43, 42)]), fill=255)
        c2, mat2 = (168, 226, 246), "bone"

    if np.any(np.asarray(m1) > 8):
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(m1, dtype=np.uint8), c1, material=mat1, seed=8501, outline_px=2))
    if np.any(np.asarray(m2) > 8):
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(m2, dtype=np.uint8), c2, material=mat2, seed=8509, outline_px=2))
    return P.downsample_clean_1x(canvas, (56, 56), max_edge_luma=160.0)


def build_p41_gear_icons_fx_world(staged_dir: Path, orient_entries: Sequence[dict]) -> dict:
    tax_res = _build_materials_and_taxidermy(staged_dir)

    skills_dir = staged_dir / "gfx/skills"
    skills_dir.mkdir(parents=True, exist_ok=True)
    ui_entries: List[dict] = list(orient_entries)

    active_list = [
        ("pale_eagle_peck", "eagle_peck"),
        ("pale_eagle_scratch", "eagle_scratch"),
        ("pale_frost_peck", "frost_peck"),
        ("pale_vulture_bite", "vulture_bite"),
        ("pale_vulture_ember", "vulture_ember"),
        ("pale_mount_vulture_ember", "vulture_ember"),
    ]
    cache_m = {}
    for sid, mk in active_list:
        if mk not in cache_m:
            cache_m[mk] = _draw_p41_icon(mk)
        rgba = cache_m[mk].copy()
        sw = P.make_sw_grayscale_icon(rgba)
        assert np.array_equal(rgba[:, :, 3], sw[:, :, 3])
        Image.fromarray(rgba, mode="RGBA").save(skills_dir / f"{sid}.png", optimize=True)
        Image.fromarray(sw, mode="RGBA").save(skills_dir / f"{sid}_sw.png", optimize=True)
        ui_entries.append({"name": sid, "img": Image.fromarray(rgba, mode="RGBA"), "rgba": rgba, "canvas": (56, 56), "xy": (-28.0, 28.0, -28.0, 28.0)})

    st_rgba = _draw_p41_icon("status_frost_unbalance")
    Image.fromarray(st_rgba, mode="RGBA").save(skills_dir / "pale_frost_unbalance.png", optimize=True)
    st_mini = Image.fromarray(st_rgba, mode="RGBA").resize((20, 20), Image.Resampling.LANCZOS)
    ui_entries.append({"name": "pale_frost_unbalance", "img": Image.fromarray(st_rgba, mode="RGBA"), "rgba": st_rgba, "canvas": (56, 56), "xy": (-28.0, 28.0, -28.0, 28.0)})
    ui_entries.append({"name": "pale_frost_unbalance_mini", "img": st_mini, "rgba": np.array(st_mini, dtype=np.uint8, copy=True), "canvas": (20, 20), "xy": (-10.0, 10.0, -10.0, 10.0)})

    icons_pack = P.pack_brush_v17(
        ui_entries,
        staged_dir / "brushes/pale_flight_p4_1_icons.brush",
        staged_dir / "gfx/ui/pale_flight_p4_1_icons.png",
        "gfx/ui/pale_flight_p4_1_icons.png",
        category_byte=2,
    )

    # FX: ember projectile + splash, ash_vulture ember aura, frost_eagle frost rime
    fx_entries: List[dict] = []
    ep = Image.new("RGBA", (64, 40), (0, 0, 0, 0))
    ed = ImageDraw.Draw(ep)
    for cx_e, cy_e, r_e, col_e in [(20, 20, 6, (242, 134, 44, 240)), (32, 15, 4, (248, 192, 72, 245)), (35, 25, 4, (226, 86, 38, 225)), (46, 20, 3, (180, 64, 34, 185))]:
        ed.ellipse([cx_e - r_e, cy_e - r_e, cx_e + r_e, cy_e + r_e], fill=col_e)
    ep = ep.filter(ImageFilter.GaussianBlur(radius=0.8))
    fx_entries.append({"name": "pale_proj_vulture_ember", "img": ep, "rgba": np.array(ep, dtype=np.uint8, copy=True), "canvas": (64, 40), "xy": (-32.0, 32.0, -20.0, 20.0)})

    esp = Image.new("RGBA", (84, 68), (0, 0, 0, 0))
    esd = ImageDraw.Draw(esp)
    for ai in range(8):
        ang = ai * (math.pi / 4.0) + 0.2
        esd.ellipse([42 + int(math.cos(ang) * 18) - 4, 34 + int(math.sin(ang) * 13) - 4, 42 + int(math.cos(ang) * 18) + 4, 34 + int(math.sin(ang) * 13) + 4], fill=(242, 138, 46, 225))
    esp = esp.filter(ImageFilter.GaussianBlur(radius=1.0))
    fx_entries.append({"name": "pale_proj_vulture_ember_splash", "img": esp, "rgba": np.array(esp, dtype=np.uint8, copy=True), "canvas": (84, 68), "xy": (-42.0, 42.0, -34.0, 34.0)})

    aura = Image.new("RGBA", (56, 56), (0, 0, 0, 0))
    ad = ImageDraw.Draw(aura)
    for ax, ay in [(18, 28), (28, 18), (38, 30), (26, 38)]:
        ad.ellipse([ax - 3, ay - 3, ax + 3, ay + 3], fill=(228, 108, 42, 135))
    aura = aura.filter(ImageFilter.GaussianBlur(radius=1.6))
    fx_entries.append({"name": "pale_fx_ash_vulture_ember_aura", "img": aura, "rgba": np.array(aura, dtype=np.uint8, copy=True), "canvas": (56, 56), "xy": (-28.0, 28.0, -28.0, 28.0)})

    rime = Image.new("RGBA", (56, 56), (0, 0, 0, 0))
    rd = ImageDraw.Draw(rime)
    for rx, ry in [(16, 24), (28, 16), (40, 26), (24, 38), (35, 36)]:
        rd.polygon([(rx, ry - 4), (rx + 3, ry), (rx, ry + 4), (rx - 3, ry)], fill=(184, 228, 246, 145))
    rime = rime.filter(ImageFilter.GaussianBlur(radius=0.8))
    fx_entries.append({"name": "pale_fx_frost_eagle_rime", "img": rime, "rgba": np.array(rime, dtype=np.uint8, copy=True), "canvas": (56, 56), "xy": (-28.0, 28.0, -28.0, 28.0)})

    fx_pack = P.pack_brush_v17(
        fx_entries,
        staged_dir / "brushes/pale_flight_p4_1_fx.brush",
        staged_dir / "gfx/pale_flight_p4_1_fx.png",
        "gfx/pale_flight_p4_1_fx.png",
        category_byte=1,
    )

    # World Figures (`68x106` aligned to figure_unhold_01): figure_eagle, figure_frost_eagle, figure_vulture
    world_entries: List[dict] = []
    fw, fh, fox, foy = 68, 106, 34, 58
    for fname, w_col, b_col, perched in [
        ("figure_eagle", (102, 72, 40), (144, 104, 56), False),
        ("figure_frost_eagle", (134, 148, 164), (196, 206, 216), False),
        ("figure_vulture", (58, 48, 38), (154, 84, 74), True),
    ]:
        fc = np.zeros((fh * SS, fw * SS, 4), dtype=np.uint8)
        wm = Image.new("L", (fw * SS, fh * SS), 0)
        wd = ImageDraw.Draw(wm)
        if not perched:
            wd.polygon(_poly([(-5, 6), (-29, 22), (-24, 8), (-12, -4), (-2, -8)], fox, foy), fill=255)
            wd.polygon(_poly([(5, 6), (29, 22), (24, 8), (12, -4), (2, -8)], fox, foy), fill=255)
        else:
            # Hunched perched scavenger vulture (§8.1.4 M)
            wd.polygon(_poly([(-14, 6), (14, 8), (18, -22), (-16, -22)], fox, foy), fill=255)
        fc = P.alpha_over(fc, P.shade_gouache_layer(np.asarray(wm, dtype=np.uint8), w_col, material="fur", seed=8701, outline_px=2))

        bm = Image.new("L", (fw * SS, fh * SS), 0)
        bd = ImageDraw.Draw(bm)
        if not perched:
            P.draw_tapered_limb(bd, _poly([(-12, 10), (-3, 2), (7, -14)], fox, foy), [4.2 * SS, 5.0 * SS, 3.2 * SS])
        else:
            P.draw_tapered_limb(bd, _poly([(-16, 4), (-6, 10), (2, -16)], fox, foy), [4.5 * SS, 6.2 * SS, 4.5 * SS])
        fc = P.alpha_over(fc, P.shade_gouache_layer(np.asarray(bm, dtype=np.uint8), b_col, material="hide" if perched else "fur", seed=8709, outline_px=2))
        f1x = P.downsample_clean_1x(fc, (fw, fh))
        world_entries.append(P.trim_sprite_to_entry(f1x, (fox, foy), fname))

    world_pack = P.pack_brush_v17(
        world_entries,
        staged_dir / "brushes/pale_raptor_vulture_world.brush",
        staged_dir / "gfx/pale_raptor_vulture_world.png",
        "gfx/pale_raptor_vulture_world.png",
        category_byte=1,
    )

    return {
        "tax_brush": tax_res["tax_brush"],
        "tax_samples": tax_res["samples"],
        "icons_brush": icons_pack,
        "fx_brush": fx_pack,
        "world_brush": world_pack,
    }
