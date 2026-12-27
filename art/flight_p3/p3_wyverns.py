"""
Phase P3 Wyvern Formal Art Generator:
  A. 2 Solo Flyers x 4 Variants (wild_wyvern_young, wild_wyvern) -> pale_wyvern_beasts.brush
     + 8 turn-bar orientation icons + 8 tamed pet icons
  B. 4 Wyvern Flying Mounts x 4 Variants (wyvern_young, wyvern_tamed, undead_wyvern_young, undead_wyvern)
     -> pale_mounts_wyvern.brush + pale_mounts_wyvern_wrecks.brush
     + 16 mount 70x70 icons + 4 camp preview sheets (flight_wyvern_v0..v3.png, 1548x740)
  C. 3 Wing Bardings x 4 Variants (wyvern_hide_saddle, crude_wyvern_barding, bone_wyvern_barding)
     -> pale_marmor_wyvern.brush + 12 armor 70x70 icons + camp barding preview PNGs
"""

from __future__ import annotations

import math
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageOps

import p3_painter as P

SS = 3  # 3x supersampling for crisp gouache brushwork & closed ink contours

# 1x canvas & world origin (ox, oy) for solo flyers and wyvern mounts
SOLO_W, SOLO_H = 188, 156
SOLO_OX, SOLO_OY = 94, 78  # world X in [-94, +94], world Y in [-78, +78]

MNT_W, MNT_H = 188, 160
MNT_OX, MNT_OY = 94, 84    # world X in [-94, +94], world Y in [-76, +84]

# Camp preview cell geometry (ui/mods/pale_flight.js:343-435)
CAMP_CELL_W, CAMP_CELL_H = 172, 148
CAMP_OX, CAMP_OY = 80, 74
CAMP_COLS = 9

# Exact lexicographical order produced by flight_ui.nut:2249 `arr.sort()`
WYVERN_MOUNT_SORTED_IDS = [
    "undead_wyvern",
    "undead_wyvern_young",
    "wyvern_tamed",
    "wyvern_young",
]


# ---------------------------------------------------------------------------
# 1. Color & Pattern Palettes (Strictly Locked to §8.1.4 C, D, E)
# ---------------------------------------------------------------------------

LIVING_YOUNG_VARIANTS = [
    {   # v0: 沼绿斑纹 (Swamp-green mottled stripes)
        "tag": "", "vname": "v0_swamp_green",
        "scale": (72, 98, 58), " belly": (124, 132, 86), "mem": (88, 84, 60),
        "spine": (46, 58, 38), "eye": (214, 176, 46), "pattern": "mottle_stripe",
    },
    {   # v1: 泥褐暗鳞 (Mud-brown dark scales)
        "tag": "_v1", "vname": "v1_mud_brown",
        "scale": (92, 72, 52), " belly": (134, 114, 86), "mem": (76, 58, 46),
        "spine": (52, 40, 30), "eye": (210, 148, 42), "pattern": "dark_band",
    },
    {   # v2: 青灰石纹 (Slate-grey stone chevrons)
        "tag": "_v2", "vname": "v2_slate_stone",
        "scale": (82, 94, 96), " belly": (128, 134, 128), "mem": (68, 76, 80),
        "spine": (46, 54, 58), "eye": (220, 184, 58), "pattern": "stone_chevron",
    },
    {   # v3: 橄黄腹斑 (Olive-ochre spotted belly)
        "tag": "_v3", "vname": "v3_olive_ochre",
        "scale": (108, 106, 56), " belly": (156, 144, 84), "mem": (98, 86, 52),
        "spine": (64, 60, 34), "eye": (218, 152, 38), "pattern": "ochre_spots",
    },
]

LIVING_ADULT_VARIANTS = [
    {   # v0: 墨绿厚鳞 (Deep forest-emerald thick scales)
        "tag": "", "vname": "v0_deep_emerald",
        "scale": (48, 78, 52), " belly": (102, 114, 80), "mem": (74, 70, 54),
        "spine": (32, 46, 34), "eye": (224, 178, 44), "pattern": "thick_ridge",
        "broken_horn": False, "moss": False,
    },
    {   # v1: 铁青老鳞·断一角 (Iron-slate veteran scales, snapped horn)
        "tag": "_v1", "vname": "v1_iron_slate_broken_horn",
        "scale": (64, 78, 88), " belly": (110, 118, 120), "mem": (58, 64, 72),
        "spine": (38, 46, 54), "eye": (222, 166, 48), "pattern": "veteran_scars",
        "broken_horn": True, "moss": False,
    },
    {   # v2: 赤褐山鳞·暗褐翼膜 (Rust-crimson mountain scales, dark-umber membrane)
        "tag": "_v2", "vname": "v2_rust_mountain",
        "scale": (106, 62, 46), " belly": (138, 106, 78), "mem": (68, 46, 38),
        "spine": (58, 34, 26), "eye": (228, 186, 52), "pattern": "mountain_band",
        "broken_horn": False, "moss": False,
    },
    {   # v3: 灰黑沼鳞·背生苔 (Charcoal-bog scales with mossy dorsal ridge)
        "tag": "_v3", "vname": "v3_charcoal_moss",
        "scale": (56, 60, 56), " belly": (96, 100, 88), "mem": (52, 54, 48),
        "spine": (70, 96, 48), "eye": (206, 188, 56), "pattern": "bog_moss",
        "broken_horn": False, "moss": True,
    },
]

UNDEAD_YOUNG_VARIANTS = [
    {   # v0: 枯黄骨灰膜 (Sallow bone, ash-grey membrane)
        "tag": "", "vname": "v0_sallow_bone",
        "bone": (176, 162, 128), "mem": (84, 82, 78), "glow": (96, 198, 206), "pattern": "age_stain",
    },
    {   # v1: 灰白骨褐膜 (Ash-white bone, rotten brown membrane)
        "tag": "_v1", "vname": "v1_ash_bone",
        "bone": (188, 186, 176), "mem": (88, 68, 54), "glow": (88, 188, 204), "pattern": "dark_cracks",
    },
    {   # v2: 泥沁骨墨绿膜 (Bog-stained bone, dark moss-green membrane)
        "tag": "_v2", "vname": "v2_bog_bone",
        "bone": (146, 138, 108), "mem": (54, 72, 56), "glow": (102, 208, 186), "pattern": "moss_stain",
    },
    {   # v3: 霜蚀骨蓝灰膜 (Frost-etched bone, blue-grey membrane)
        "tag": "_v3", "vname": "v3_frost_bone",
        "bone": (174, 184, 190), "mem": (70, 82, 94), "glow": (120, 214, 232), "pattern": "frost_etch",
    },
]

UNDEAD_ADULT_VARIANTS = [
    {   # v0: 枯黄龙骨 (Weathered yellow dragon bone + rusted chains)
        "tag": "", "vname": "v0_weathered_dragon_bone",
        "bone": (172, 156, 120), "mem": (76, 70, 62), "glow": (92, 196, 208), "pattern": "age_stain",
    },
    {   # v1: 焦褐裂骨 (Charred brown cracked bone)
        "tag": "_v1", "vname": "v1_charred_bone",
        "bone": (122, 102, 82), "mem": (58, 48, 44), "glow": (98, 190, 204), "pattern": "char_cracks",
    },
    {   # v2: 青苔泽骨 (Moss-grown bog dragon bone)
        "tag": "_v2", "vname": "v2_moss_bog_bone",
        "bone": (142, 146, 114), "mem": (52, 68, 52), "glow": (104, 210, 182), "pattern": "bog_moss",
    },
    {   # v3: 霜白冻骨 (Frost-bleached pale dragon bone)
        "tag": "_v3", "vname": "v3_frost_white_bone",
        "bone": (194, 198, 202), "mem": (74, 84, 96), "glow": (126, 218, 236), "pattern": "frost_etch",
    },
]

BARDING_SPECS = [
    {
        "id": "wyvern_hide_saddle",
        "kind": "hide",
        "variants": [
            {"tag": "",    "main": (68, 92, 56),  "trim": (126, 106, 74), "metal": (128, 118, 102), "style": "green_scale_stitch"},
            {"tag": "_v1", "main": (108, 76, 50), "trim": (154, 134, 104),"metal": (118, 104, 88),  "style": "brown_fur_trim"},
            {"tag": "_v2", "main": (54, 52, 50),  "trim": (92, 74, 56),   "metal": (148, 148, 152), "style": "black_boar_studs"},
            {"tag": "_v3", "main": (104, 106, 104),"trim": (176, 164, 136),"metal": (168, 156, 128),"style": "grey_wolf_bone"},
        ],
    },
    {
        "id": "crude_wyvern_barding",
        "kind": "iron",
        "variants": [
            {"tag": "",    "main": (108, 86, 70), "trim": (86, 62, 44),  "metal": (142, 112, 86),  "style": "rusted_rivet"},
            {"tag": "_v1", "main": (62, 64, 68),  "trim": (78, 56, 40),  "metal": (156, 160, 166), "style": "black_iron_spikes"},
            {"tag": "_v2", "main": (96, 92, 86),  "trim": (158, 112, 64),"metal": (174, 128, 74),  "style": "copper_patch"},
            {"tag": "_v3", "main": (86, 84, 80),  "trim": (174, 162, 132),"metal": (132, 126, 116),"style": "bone_iron_splint"},
        ],
    },
    {
        "id": "bone_wyvern_barding",
        "kind": "bone",
        "variants": [
            {"tag": "",    "main": (184, 174, 146),"trim": (88, 78, 66),  "metal": (112, 108, 104), "style": "pale_bone_scale"},
            {"tag": "_v1", "main": (74, 66, 60),   "trim": (118, 96, 76), "metal": (124, 116, 110), "style": "charred_bone_scale"},
            {"tag": "_v2", "main": (142, 148, 114),"trim": (74, 96, 56),  "metal": (104, 108, 96),  "style": "moss_bone_scale"},
            {"tag": "_v3", "main": (168, 160, 138),"trim": (96, 98, 102), "metal": (146, 150, 156), "style": "wire_long_bone"},
        ],
    },
]


def _make_pattern_fn(mode: str):
    """Return distinct high-readability pigment/marking function so v0..v3 separate at 1x."""
    def fn(rgb: np.ndarray, ux: np.ndarray, uy: np.ndarray, mask: np.ndarray, seed: int) -> np.ndarray:
        out = rgb.copy()
        h, w, _ = out.shape
        n = P.fbm_noise(h, w, 12, seed + 303)
        if mode == "mottle_stripe":
            bands = np.sin(ux * 22.0 + uy * 7.0 + n * 1.8)
            sel = mask & (bands > 0.32)
            out[sel] *= np.array([0.74, 0.84, 0.70], dtype=np.float32)
        elif mode == "dark_band":
            bands = np.sin(uy * 18.0 + ux * 6.0 + n * 1.4)
            sel = mask & (bands > 0.25)
            out[sel] *= np.array([0.72, 0.68, 0.64], dtype=np.float32)
            belly = mask & (uy > 0.62)
            out[belly] = out[belly] * 0.75 + np.array([142.0, 122.0, 92.0], dtype=np.float32) * 0.25
        elif mode == "stone_chevron":
            chev = np.sin((ux - np.abs(uy - 0.45)) * 26.0 + n * 1.2)
            sel = mask & (chev > 0.36)
            out[sel] *= np.array([0.74, 0.78, 0.82], dtype=np.float32)
            hi = mask & (chev < -0.55)
            out[hi] = np.clip(out[hi] * 1.15 + 8.0, 0, 255)
        elif mode == "ochre_spots":
            spots = P.smooth_noise(h, w, 7, seed + 509)
            sel = mask & (spots > 0.32)
            out[sel] = out[sel] * 0.55 + np.array([168.0, 152.0, 74.0], dtype=np.float32) * 0.45
        elif mode == "thick_ridge":
            bands = np.sin(ux * 18.0 - uy * 5.0 + n * 1.5)
            sel = mask & (bands > 0.38)
            out[sel] *= np.array([0.72, 0.82, 0.74], dtype=np.float32)
        elif mode == "veteran_scars":
            # Pale diagonal battle scars across slate scales
            scar1 = np.abs((ux * 0.85 + uy * 0.55) - 0.64 + n * 0.03) < 0.018
            scar2 = np.abs((ux * 0.75 - uy * 0.62) - 0.18 + n * 0.03) < 0.016
            sel = mask & (scar1 | scar2)
            out[sel] = out[sel] * 0.45 + np.array([156.0, 162.0, 166.0], dtype=np.float32) * 0.55
        elif mode == "mountain_band":
            bands = np.sin(ux * 16.0 + uy * 10.0 + n * 1.6)
            sel = mask & (bands > 0.28)
            out[sel] *= np.array([0.76, 0.66, 0.60], dtype=np.float32)
        elif mode == "bog_moss":
            moss = mask & (uy < 0.44) & (n > 0.05)
            out[moss] = out[moss] * 0.42 + np.array([86.0, 118.0, 56.0], dtype=np.float32) * 0.58
        elif mode in ("dark_cracks", "char_cracks"):
            cracks = np.abs(P.smooth_noise(h, w, 6, seed + 401)) < 0.075
            sel = mask & cracks
            out[sel] *= 0.52
        elif mode == "moss_stain":
            moss = mask & (n > 0.14)
            out[moss] = out[moss] * 0.50 + np.array([76.0, 102.0, 62.0], dtype=np.float32) * 0.50
        elif mode == "frost_etch":
            frost = mask & (uy < 0.48) & (n > 0.08)
            out[frost] = np.clip(out[frost] * 0.65 + np.array([210.0, 224.0, 232.0], dtype=np.float32) * 0.35, 0, 245)
        return out
    return fn


# ---------------------------------------------------------------------------
# 2. Coordinate Transform Helper (World OpenGL -> Supersampled Image Pixels)
# ---------------------------------------------------------------------------

def _w2p(wx: float, wy: float, ox: int, oy: int) -> Tuple[float, float]:
    """Convert 1x world OpenGL (wx right+, wy up+) to SS supersampled pixel (px right+, py down+)."""
    return ((ox + wx) * SS, (oy - wy) * SS)


def _poly_w2p(pts: Sequence[Tuple[float, float]], ox: int, oy: int) -> List[Tuple[float, float]]:
    return [_w2p(x, y, ox, oy) for x, y in pts]


# ---------------------------------------------------------------------------
# 3. Wyvern Anatomy Painter (Living & Undead, Young & Adult, Solo & Mount)
# ---------------------------------------------------------------------------

def _paint_wing_layer(
    w_1x: int,
    h_1x: int,
    ox: int,
    oy: int,
    bones_world: Sequence[Sequence[Tuple[float, float]]],
    web_poly_world: Sequence[Tuple[float, float]],
    arm_radii_1x: Sequence[float],
    pal: dict,
    undead: bool,
    seed: int,
    claw_tip_world: Optional[Tuple[float, float]] = None,
) -> np.ndarray:
    """Paint a single wyvern wing (membrane + wing-finger spars + main forelimb + thumb claw) at SSx."""
    W, H = w_1x * SS, h_1x * SS
    canvas = np.zeros((H, W, 4), dtype=np.uint8)

    # 1) Leathery or tattered undead wing membrane
    mem_mask = Image.new("L", (W, H), 0)
    md = ImageDraw.Draw(mem_mask)
    md.polygon(_poly_w2p(web_poly_world, ox, oy), fill=255)
    if undead:
        # Fenestrations (rotten holes) inside undead wing membrane, locked across v0..v3!
        rng = np.random.default_rng(9101)
        poly_px = _poly_w2p(web_poly_world, ox, oy)
        cx_m = sum(p[0] for p in poly_px) / len(poly_px)
        cy_m = sum(p[1] for p in poly_px) / len(poly_px)
        for hi in range(4):
            ang = hi * 1.55 + 0.4
            rx = cx_m + math.cos(ang) * (10 + hi * 4) * SS * 0.45
            ry = cy_m + math.sin(ang) * (8 + hi * 3) * SS * 0.45
            rr = (2.6 + (hi % 2) * 1.3) * SS
            md.ellipse([rx - rr, ry - rr * 0.8, rx + rr, ry + rr * 0.8], fill=0)

    mem_layer = P.shade_gouache_layer(
        np.asarray(mem_mask, dtype=np.uint8),
        base_rgb=pal["mem"],
        material="membrane",
        seed=seed + 11,
        ink_outline=True,
        ink_rgb=P.INK_BONE if undead else P.INK_DARK,
        outline_px=2,
    )
    canvas = P.alpha_over(canvas, mem_layer)

    # 2) Wing-finger phalanges / spars + main muscular wing arm
    spar_mask = Image.new("L", (W, H), 0)
    sd = ImageDraw.Draw(spar_mask)
    # Main arm is bones_world[0]
    P.draw_tapered_limb(
        sd,
        _poly_w2p(bones_world[0], ox, oy),
        [r * SS for r in arm_radii_1x],
        fill=255,
    )
    # Finger spars
    for bi in range(1, len(bones_world)):
        P.draw_tapered_limb(
            sd,
            _poly_w2p(bones_world[bi], ox, oy),
            [2.2 * SS, 1.4 * SS, 0.8 * SS],
            fill=255,
        )

    arm_rgb = pal["bone"] if undead else pal["scale"]
    spar_layer = P.shade_gouache_layer(
        np.asarray(spar_mask, dtype=np.uint8),
        base_rgb=arm_rgb,
        material="bone" if undead else "small_scales",
        seed=seed + 23,
        ink_outline=True,
        ink_rgb=P.INK_BONE if undead else P.INK_DARK,
        outline_px=2,
        pattern_fn=_make_pattern_fn(pal["pattern"]),
    )
    canvas = P.alpha_over(canvas, spar_layer)

    # 3) Sharp curved wing-thumb hook claw at wrist joint
    if claw_tip_world is not None:
        wrist_x, wrist_y = bones_world[0][1]
        tx, ty = claw_tip_world
        claw_mask = Image.new("L", (W, H), 0)
        cd = ImageDraw.Draw(claw_mask)
        cd.polygon(
            _poly_w2p(
                [(wrist_x - 2.2, wrist_y + 1.5), (tx, ty), (wrist_x + 2.2, wrist_y - 1.5)],
                ox, oy,
            ),
            fill=255,
        )
        claw_layer = P.shade_gouache_layer(
            np.asarray(claw_mask, dtype=np.uint8),
            base_rgb=(176, 166, 138) if not undead else (142, 134, 114),
            material="bone",
            seed=seed + 31,
            outline_px=2,
        )
        canvas = P.alpha_over(canvas, claw_layer)

    return canvas


def _paint_wyvern_torso_and_tail(
    w_1x: int,
    h_1x: int,
    ox: int,
    oy: int,
    adult: bool,
    undead: bool,
    pal: dict,
    seed: int,
    for_mount: bool = False,
) -> Tuple[np.ndarray, np.ndarray]:
    """
    Paint wyvern lower chest/rib pedestal bust (`back_body`) and mid-back/saddle-hollow/tail-stinger (`mid_saddle`)
    at SSx so mount layers split cleanly around the rider while solo flyers merge them seamlessly.
    """
    W, H = w_1x * SS, h_1x * SS
    sc = 1.12 if adult else 0.92

    # --- Lower chest & pedestal bust base ---
    chest_mask = Image.new("L", (W, H), 0)
    cd = ImageDraw.Draw(chest_mask)
    chest_poly = [
        (-40 * sc, -58),
        (-38 * sc, -24),
        (-28 * sc, -4),
        (-6 * sc, 4 if not for_mount else 0),
        (22 * sc, -2 if not for_mount else -5),
        (36 * sc, -22),
        (38 * sc, -58),
    ]
    cd.polygon(_poly_w2p(chest_poly, ox, oy), fill=255)
    chest_np = np.asarray(chest_mask, dtype=np.uint8)

    body_rgb = pal["bone"] if undead else pal["scale"]
    chest_rgba = P.shade_gouache_layer(
        chest_np,
        base_rgb=body_rgb,
        material="bone" if undead else "scales",
        seed=seed + 41,
        ink_rgb=P.INK_BONE if undead else P.INK_DARK,
        outline_px=2,
        pattern_fn=_make_pattern_fn(pal["pattern"]),
    )

    # Belly scutes (living) or exposed thoracic ribcage cavities (undead)
    detail_mask = Image.new("L", (W, H), 0)
    dd = ImageDraw.Draw(detail_mask)
    if undead:
        for ri in range(5):
            ry = -10 - ri * 6.5
            rx0 = -28 * sc + ri * 1.2
            rx1 = 10 * sc - ri * 0.8
            P.draw_tapered_limb(
                dd,
                _poly_w2p([(rx0, ry + 1.5), ((rx0 + rx1) * 0.5, ry - 2.0), (rx1, ry + 0.5)], ox, oy),
                [1.8 * SS, 2.2 * SS, 1.5 * SS],
                fill=255,
            )
        rib_hollow = P.shade_gouache_layer(
            np.asarray(detail_mask, dtype=np.uint8),
            base_rgb=(36, 30, 26),
            material="bone",
            seed=seed + 47,
            ink_outline=False,
        )
        rib_hollow[:, :, 3] = np.minimum(rib_hollow[:, :, 3], chest_np)
        chest_rgba = P.alpha_over(chest_rgba, rib_hollow)
    else:
        belly_poly = [
            (-34 * sc, -46), (-33 * sc, -18), (-18 * sc, -10), (-14 * sc, -46),
        ]
        dd.polygon(_poly_w2p(belly_poly, ox, oy), fill=255)
        belly_rgba = P.shade_gouache_layer(
            np.asarray(detail_mask, dtype=np.uint8),
            base_rgb=pal[" belly"],
            material="small_scales",
            seed=seed + 49,
            ink_outline=True,
            outline_px=1,
        )
        belly_rgba[:, :, 3] = np.minimum(belly_rgba[:, :, 3], chest_np)
        chest_rgba = P.alpha_over(chest_rgba, belly_rgba)

    # --- Saddle hollow / dorsal spine crest / coiled venomous tail stinger ---
    mid_canvas = np.zeros((H, W, 4), dtype=np.uint8)

    # Coiled barbed venomous tail on right-rear flank (adult prominent stinger; young shorter tail)
    tail_mask = Image.new("L", (W, H), 0)
    td = ImageDraw.Draw(tail_mask)
    if adult:
        tail_pts = [(18, -22), (38, -18), (52, -6), (54, 10), (44, 20)]
        P.draw_tapered_limb(td, _poly_w2p(tail_pts, ox, oy), [6.2 * SS, 4.8 * SS, 3.5 * SS, 2.5 * SS, 1.6 * SS])
    else:
        tail_pts = [(15, -22), (31, -18), (40, -7), (38, 5)]
        P.draw_tapered_limb(td, _poly_w2p(tail_pts, ox, oy), [4.6 * SS, 3.5 * SS, 2.3 * SS, 1.3 * SS])

    tail_rgba = P.shade_gouache_layer(
        np.asarray(tail_mask, dtype=np.uint8),
        base_rgb=body_rgb,
        material="bone" if undead else "scales",
        seed=seed + 53,
        outline_px=2,
        pattern_fn=_make_pattern_fn(pal["pattern"]),
    )
    mid_canvas = P.alpha_over(mid_canvas, tail_rgba)

    # Barbed tail stinger tip + green venom sheen on living adult/young
    sting_mask = Image.new("L", (W, H), 0)
    std = ImageDraw.Draw(sting_mask)
    tx, ty = tail_pts[-1]
    if adult:
        stinger_poly = [(tx - 3, ty - 2), (tx - 10, ty + 8), (tx + 1, ty + 4), (tx + 4, ty - 1)]
    else:
        stinger_poly = [(tx - 2, ty - 1), (tx - 6, ty + 6), (tx + 2, ty + 2)]
    std.polygon(_poly_w2p(stinger_poly, ox, oy), fill=255)
    sting_rgb = (128, 120, 104) if undead else (54, 62, 44)
    sting_rgba = P.shade_gouache_layer(np.asarray(sting_mask, dtype=np.uint8), sting_rgb, material="bone", seed=seed + 59, outline_px=2)
    mid_canvas = P.alpha_over(mid_canvas, sting_rgba)

    if not undead:
        vdrop = Image.new("L", (W, H), 0)
        vd = ImageDraw.Draw(vdrop)
        vx, vy = (tx - 9, ty + 6) if adult else (tx - 5, ty + 4)
        p_vx, p_vy = _w2p(vx, vy, ox, oy)
        vd.ellipse([p_vx - 1.8 * SS, p_vy - 1.5 * SS, p_vx + 1.8 * SS, p_vy + 2.8 * SS], fill=255)
        v_rgba = P.shade_gouache_layer(np.asarray(vdrop, dtype=np.uint8), (94, 178, 62), material="hide", seed=seed + 61, outline_px=1)
        mid_canvas = P.alpha_over(mid_canvas, v_rgba)

    # Dorsal spines (omitted inside rider saddle seat when for_mount=True, placed on rump behind rider!)
    spine_mask = Image.new("L", (W, H), 0)
    spd = ImageDraw.Draw(spine_mask)
    if for_mount:
        # Crude saddle seat cushion / spine bindings for tamed/undead mount
        pad_mask = Image.new("L", (W, H), 0)
        pd = ImageDraw.Draw(pad_mask)
        pad_poly = [(-14, -4), (0, 2), (16, -3), (14, -15), (-12, -14)]
        pd.polygon(_poly_w2p(pad_poly, ox, oy), fill=255)
        pad_rgb = (72, 56, 42) if not undead else (64, 58, 52)
        pad_rgba = P.shade_gouache_layer(np.asarray(pad_mask, dtype=np.uint8), pad_rgb, material="hide", seed=seed + 63, outline_px=2)
        mid_canvas = P.alpha_over(mid_canvas, pad_rgba)
        spine_anchors = [(20, -8, 6.5 if adult else 4.0), (28, -14, 5.5 if adult else 3.5)]
    else:
        spine_anchors = (
            [(-8, 4, 8.0), (2, 4, 7.5), (12, 1, 7.0), (21, -5, 6.0), (29, -12, 5.0)]
            if adult
            else [(-4, 2, 4.2), (6, 1, 3.8), (15, -4, 3.0)]
        )
    for sx, sy, sh in spine_anchors:
        spd.polygon(_poly_w2p([(sx - 3.2, sy - 1.5), (sx + 1.5, sy + sh), (sx + 3.5, sy - 2.0)], ox, oy), fill=255)
    sp_rgb = pal["bone"] if undead else pal["spine"]
    mid_canvas = P.alpha_over(
        mid_canvas,
        P.shade_gouache_layer(np.asarray(spine_mask, dtype=np.uint8), sp_rgb, material="bone", seed=seed + 67, outline_px=2),
    )

    return chest_rgba, mid_canvas


def _paint_wyvern_neck_and_head(
    w_1x: int,
    h_1x: int,
    ox: int,
    oy: int,
    adult: bool,
    undead: bool,
    pal: dict,
    seed: int,
    airborne: bool = False,
    tamed_gear: str = "none",  # "none" | "leather_halter" | "iron_collar" | "soul_chains"
) -> np.ndarray:
    """
    Paint left-facing 3/4 wyvern neck & head thrust forward-left so:
      1) Solo flyer head top stays <= +22 px grounded (+22 + 18 + 3 = +43 < +46 px HP bar!);
      2) Mount head/neck stays in X=[-68..-20], Y=[-28..+17], leaving rider torso & face 0% occluded!
    """
    W, H = w_1x * SS, h_1x * SS
    canvas = np.zeros((H, W, 4), dtype=np.uint8)
    body_rgb = pal["bone"] if undead else pal["scale"]

    # Forward-leaning neck curve (thrust cleanly forward-left so rider face at X=[-36..+26], Y=[+8..+80] is 100% clear!)
    ay = -2.0 if airborne else 0.0
    if adult:
        neck_pts = [(-20, -18), (-34, -9 + ay), (-48, 0 + ay)]
        neck_r = [12.0 * SS, 10.2 * SS, 8.5 * SS]
        hx, hy = -50.0, 2.0 + ay
        snout_len, head_h = 23.0, 10.0
    else:
        # Young wyvern: shorter neck, bigger head proportion (§8.1.4 C)
        neck_pts = [(-18, -17), (-30, -9 + ay), (-41, -1 + ay)]
        neck_r = [10.0 * SS, 8.8 * SS, 8.0 * SS]
        hx, hy = -43.0, 1.5 + ay
        snout_len, head_h = 20.5, 9.8

    neck_mask = Image.new("L", (W, H), 0)
    nd = ImageDraw.Draw(neck_mask)
    P.draw_tapered_limb(nd, _poly_w2p(neck_pts, ox, oy), neck_r)
    # Neck dorsal spines (kept <= +6 px so orc chin at Y>=+8 is 100% untouched)
    if adult:
        for nx_s, ny_s, nh_s in [(-27, -2 + ay, 5.2), (-38, 1 + ay, 5.4)]:
            nd.polygon(_poly_w2p([(nx_s - 3, ny_s - 1), (nx_s + 1, ny_s + nh_s), (nx_s + 3, ny_s - 2)], ox, oy), fill=255)
    else:
        nd.polygon(_poly_w2p([(-30, -2 + ay), (-28, 3.0 + ay), (-26, -2 + ay)], ox, oy), fill=255)

    neck_rgba = P.shade_gouache_layer(
        np.asarray(neck_mask, dtype=np.uint8),
        base_rgb=body_rgb,
        material="bone" if undead else "scales",
        seed=seed + 71,
        outline_px=2,
        pattern_fn=_make_pattern_fn(pal["pattern"]),
    )
    canvas = P.alpha_over(canvas, neck_rgba)

    # Rusted soul-binding chains (undead adult) or spiked iron collar (tamed adult) on neck (kept <= +5 px)
    if tamed_gear == "iron_collar":
        col_mask = Image.new("L", (W, H), 0)
        cld = ImageDraw.Draw(col_mask)
        cld.polygon(_poly_w2p([(-39, -6 + ay), (-28, 1 + ay), (-24, -3 + ay), (-35, -11 + ay)], ox, oy), fill=255)
        # Iron spikes protruding outward-left/down from collar
        for spx, spy, dx_s, dy_s in [(-33, -1 + ay, 1, 4), (-28, 1 + ay, 2, 4), (-37, -8 + ay, -4, -3)]:
            cld.polygon(_poly_w2p([(spx - 1.8, spy - 1.2), (spx + dx_s, spy + dy_s), (spx + 1.8, spy + 1.2)], ox, oy), fill=255)
        canvas = P.alpha_over(
            canvas,
            P.shade_gouache_layer(np.asarray(col_mask, dtype=np.uint8), (94, 96, 102), material="iron", seed=seed + 73, outline_px=2),
        )
    elif tamed_gear == "soul_chains":
        ch_mask = Image.new("L", (W, H), 0)
        chd = ImageDraw.Draw(ch_mask)
        for off_c in (0.0, 5.5):
            P.draw_tapered_limb(
                chd,
                _poly_w2p([(-39 + off_c * 0.6, -7 + off_c * 0.4 + ay), (-30 + off_c * 0.6, 0 + off_c * 0.3 + ay), (-21, -6 + off_c * 0.4)], ox, oy),
                [1.9 * SS, 2.0 * SS, 1.8 * SS],
            )
        canvas = P.alpha_over(
            canvas,
            P.shade_gouache_layer(np.asarray(ch_mask, dtype=np.uint8), (112, 78, 56), material="iron", seed=seed + 75, outline_px=2),
        )

    # Lower jaw (slightly parted to show fangs)
    jaw_mask = Image.new("L", (W, H), 0)
    jd = ImageDraw.Draw(jaw_mask)
    jaw_poly = [
        (hx + 2, hy - 5),
        (hx - snout_len * 0.88, hy - 8.5),
        (hx - snout_len * 0.78, hy - 12.2),
        (hx + 4, hy - 9.5),
    ]
    jd.polygon(_poly_w2p(jaw_poly, ox, oy), fill=255)
    canvas = P.alpha_over(
        canvas,
        P.shade_gouache_layer(np.asarray(jaw_mask, dtype=np.uint8), body_rgb, material="bone" if undead else "small_scales", seed=seed + 79, outline_px=2),
    )

    # Upper cranium, heavy brow ridge, and reptilian snout + swept-back occipital horns
    head_mask = Image.new("L", (W, H), 0)
    hd = ImageDraw.Draw(head_mask)
    cranium_poly = [
        (hx + 6, hy - 3),
        (hx + 5, hy + head_h * 0.78),
        (hx - snout_len * 0.45, hy + head_h * 0.68),
        (hx - snout_len, hy + 1.0),
        (hx - snout_len * 0.94, hy - 4.2),
        (hx - snout_len * 0.35, hy - 4.8),
    ]
    hd.polygon(_poly_w2p(cranium_poly, ox, oy), fill=255)

    # Brow / occipital horn (swept back-left at X <= -44, Y <= +14, completely outside rider chin box!; adult v1 has snapped horn stub!)
    broken_horn = pal.get("broken_horn", False)
    if adult:
        horn_tip = (hx + 3.0, hy + head_h * 0.90) if broken_horn else (hx + 5.5, hy + head_h * 1.18)
        hd.polygon(_poly_w2p([(hx - 3.5, hy + head_h * 0.58), horn_tip, (hx + 2.5, hy + head_h * 0.25)], ox, oy), fill=255)
    else:
        hd.polygon(_poly_w2p([(hx - 2.5, hy + head_h * 0.54), (hx + 3.5, hy + head_h * 0.95), (hx + 2.0, hy + head_h * 0.22)], ox, oy), fill=255)

    if undead:
        # Hollow nasal & temporal fenestra in undead wyvern skull
        nx_p, ny_p = _w2p(hx - snout_len * 0.68, hy - 0.5, ox, oy)
        hd.ellipse([nx_p - 2.2 * SS, ny_p - 1.4 * SS, nx_p + 2.2 * SS, ny_p + 1.4 * SS], fill=0)

    head_rgba = P.shade_gouache_layer(
        np.asarray(head_mask, dtype=np.uint8),
        base_rgb=body_rgb,
        material="bone" if undead else "small_scales",
        seed=seed + 83,
        outline_px=2,
        pattern_fn=_make_pattern_fn(pal["pattern"]),
    )
    canvas = P.alpha_over(canvas, head_rgba)

    # Sharp white/ivory fangs + venom drip (living) + glowing/slit eye
    fang_mask = Image.new("L", (W, H), 0)
    fd = ImageDraw.Draw(fang_mask)
    for fx_off in (0.82, 0.58, 0.36):
        fx = hx - snout_len * fx_off
        fd.polygon(_poly_w2p([(fx - 1.1, hy - 4.0), (fx - 0.3, hy - 7.3), (fx + 1.1, hy - 4.1)], ox, oy), fill=255)
    canvas = P.alpha_over(
        canvas,
        P.shade_gouache_layer(np.asarray(fang_mask, dtype=np.uint8), (212, 202, 176), material="bone", seed=seed + 89, outline_px=1),
    )

    # Venom droplets at jaw corner on living wyverns (especially young wyvern per §8.1.4 C)
    if not undead:
        vmask = Image.new("L", (W, H), 0)
        vmd = ImageDraw.Draw(vmask)
        vx1, vy1 = _w2p(hx - snout_len * 0.78, hy - 10.5, ox, oy)
        vmd.ellipse([vx1 - 1.5 * SS, vy1 - 1.6 * SS, vx1 + 1.5 * SS, vy1 + 3.0 * SS], fill=255)
        if not adult:
            vx2, vy2 = _w2p(hx - snout_len * 0.52, hy - 12.0, ox, oy)
            vmd.ellipse([vx2 - 1.2 * SS, vy2 - 1.2 * SS, vx2 + 1.2 * SS, vy2 + 2.4 * SS], fill=255)
        canvas = P.alpha_over(
            canvas,
            P.shade_gouache_layer(np.asarray(vmask, dtype=np.uint8), (104, 192, 66), material="hide", seed=seed + 91, outline_px=1),
        )

    # Eye socket + slit pupil / restrained cold-cyan soul spark
    eye_img = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ed = ImageDraw.Draw(eye_img)
    ex, ey = _w2p(hx - snout_len * 0.36, hy + 1.8, ox, oy)
    if undead:
        ed.ellipse([ex - 3.0 * SS, ey - 2.2 * SS, ex + 3.0 * SS, ey + 2.2 * SS], fill=(22, 18, 16, 255))
        gr, gg, gb = pal["glow"]
        ed.ellipse([ex - 2.0 * SS, ey - 1.3 * SS, ex + 1.6 * SS, ey + 1.3 * SS], fill=(gr, gg, gb, 215))
        ed.ellipse([ex - 0.9 * SS, ey - 0.7 * SS, ex + 0.8 * SS, ey + 0.7 * SS], fill=(220, 248, 250, 240))
    else:
        er, eg, eb = pal["eye"]
        ed.ellipse([ex - 2.7 * SS, ey - 2.0 * SS, ex + 2.7 * SS, ey + 2.0 * SS], fill=(26, 20, 16, 255))
        ed.ellipse([ex - 2.0 * SS, ey - 1.4 * SS, ex + 2.0 * SS, ey + 1.4 * SS], fill=(er, eg, eb, 255))
        ed.polygon([(ex - 0.4 * SS, ey - 1.3 * SS), (ex + 0.4 * SS, ey), (ex - 0.4 * SS, ey + 1.3 * SS), (ex - 0.9 * SS, ey)], fill=(18, 14, 12, 255))
    canvas = P.alpha_over(canvas, np.asarray(eye_img, dtype=np.uint8))

    # Halter muzzle strap for tamed mounts (wyvern_young leather halter; wyvern_tamed iron chain halter)
    if tamed_gear in ("leather_halter", "iron_collar"):
        h_mask = Image.new("L", (W, H), 0)
        hmd = ImageDraw.Draw(h_mask)
        mx = hx - snout_len * 0.56
        P.draw_tapered_limb(hmd, _poly_w2p([(mx, hy + 4.2), (mx + 1.5, hy - 8.5)], ox, oy), [1.6 * SS, 1.6 * SS])
        P.draw_tapered_limb(hmd, _poly_w2p([(mx + 1.0, hy - 6.8), (hx + 3.0, hy - 2.0)], ox, oy), [1.5 * SS, 1.5 * SS])
        h_rgb = (104, 72, 44) if tamed_gear == "leather_halter" else (118, 122, 128)
        h_mat = "hide" if tamed_gear == "leather_halter" else "iron"
        canvas = P.alpha_over(
            canvas,
            P.shade_gouache_layer(np.asarray(h_mask, dtype=np.uint8), h_rgb, material=h_mat, seed=seed + 97, outline_px=1),
        )

    return canvas


def _wing_geometry(adult: bool, airborne: bool, side: str) -> Tuple[list, list, list, Tuple[float, float]]:
    """Return (bones_world, web_poly_world, arm_radii_1x, claw_tip) for folded/spread back/front wings."""
    s = 1.12 if adult else 0.86
    if not airborne:
        if side == "back":
            bones = [
                [(-14 * s, -8), (-24 * s, 14 * s), (-44 * s, -22)],
                [(-24 * s, 14 * s), (-52 * s, -4)],
                [(-24 * s, 14 * s), (-36 * s, -30)],
            ]
            web = [(-14 * s, -12), (-24 * s, 14 * s), (-52 * s, -4), (-45 * s, -14), (-44 * s, -23), (-36 * s, -30), (-22 * s, -26)]
            claw = (-25 * s, 19 * s)
        else:  # front folded wing sweeps back-right over lower flank, leaving rider torso & face 100% open
            bones = [
                [(8, -10), (28 * s, 5 * s), (56 * s, -28)],
                [(28 * s, 5 * s), (62 * s, -10)],
                [(28 * s, 5 * s), (46 * s, -38)],
                [(28 * s, 5 * s), (28 * s, -42)],
            ]
            web = [(6, -18), (28 * s, 5 * s), (62 * s, -10), (54 * s, -18), (56 * s, -28), (46 * s, -38), (36 * s, -36), (28 * s, -42), (10, -34)]
            claw = (27 * s, 10.0 * s)
        radii = [4.6 * s, 3.6 * s, 2.0 * s]
    else:
        if side == "back":
            # Spread far wing sweeps up-left cleanly below +34 px
            bones = [
                [(-10, -4), (-38 * s, 20 * s), (-76 * s, 27 * s)],
                [(-38 * s, 20 * s), (-72 * s, 10 * s)],
                [(-38 * s, 20 * s), (-58 * s, -4 * s)],
                [(-38 * s, 20 * s), (-38 * s, -14 * s)],
            ]
            web = [(-10, -14), (-38 * s, 20 * s), (-76 * s, 27 * s), (-68 * s, 18 * s), (-72 * s, 10 * s), (-60 * s, 3 * s), (-58 * s, -4 * s), (-45 * s, -8 * s), (-38 * s, -14 * s), (-18, -18)]
            claw = (-36 * s, 25.5 * s)
        else:
            # Spread near wing sweeps wide right & up-back (X = +16..+82), keeping X=[-36..+28], Y=[+6..+80] 100% clear for rider face!
            bones = [
                [(14, -10), (42 * s, 15 * s), (78 * s, 28 * s)],
                [(42 * s, 15 * s), (76 * s, 11 * s)],
                [(42 * s, 15 * s), (62 * s, -6 * s)],
                [(42 * s, 15 * s), (42 * s, -18 * s)],
            ]
            web = [(12, -20), (42 * s, 15 * s), (78 * s, 28 * s), (70 * s, 19 * s), (76 * s, 11 * s), (63 * s, 3 * s), (62 * s, -6 * s), (48 * s, -11 * s), (42 * s, -18 * s), (18, -24)]
            claw = (40 * s, 20.5 * s)
        radii = [4.8 * s, 3.7 * s, 2.0 * s]
    return bones, web, radii, claw


# ---------------------------------------------------------------------------
# 4. Build Part A: 2 Solo Flyers x 4 Variants (wild_wyvern_young, wild_wyvern)
# ---------------------------------------------------------------------------

def _paint_wyvern_corpse(
    adult: bool,
    undead: bool,
    pal: dict,
    seed: int,
    is_wreck: bool = False,
) -> Tuple[np.ndarray, Optional[np.ndarray]]:
    """
    Paint horizontal ground corpse (`_dead` or mount `wreck`), plus severed `_dead_head` for solo flyers.
    Per §8.1.4 C, adult wild_wyvern corpse explicitly spreads flattened wing membranes pressed onto the ground!
    """
    cw, ch = 180, 128
    ox, oy = 90, 64
    W, H = cw * SS, ch * SS
    canvas = np.zeros((H, W, 4), dtype=np.uint8)
    body_rgb = pal["bone"] if undead else pal["scale"]
    sc = 1.12 if adult else 0.88

    # Ground blood/ichor pool under solo corpse (not under mount wreck)
    if not is_wreck and not undead:
        bmask = Image.new("L", (W, H), 0)
        bd = ImageDraw.Draw(bmask)
        p0 = _w2p(-44 * sc, 16, ox, oy)
        p1 = _w2p(42 * sc, -24, ox, oy)
        bd.ellipse([p0[0], p0[1], p1[0], p1[1]], fill=195)
        blood = P.shade_gouache_layer(np.asarray(bmask, dtype=np.uint8), (78, 18, 16), material="hide", seed=seed + 101, ink_outline=False)
        canvas = P.alpha_over(canvas, blood)

    # Flattened wing membranes sprawled onto the ground (extra wide flattened wings on adult!)
    wmask = Image.new("L", (W, H), 0)
    wd = ImageDraw.Draw(wmask)
    if adult:
        upper_wing = [(-18, 4), (-48, 34), (-74, 24), (-64, 8), (-42, -4)]
        lower_wing = [(4, -4), (48, 30), (76, 14), (62, -16), (26, -26)]
    else:
        upper_wing = [(-14, 4), (-36, 24), (-52, 14), (-34, -4)]
        lower_wing = [(4, -4), (36, 20), (54, 6), (38, -16)]
    wd.polygon(_poly_w2p(upper_wing, ox, oy), fill=255)
    wd.polygon(_poly_w2p(lower_wing, ox, oy), fill=255)
    canvas = P.alpha_over(
        canvas,
        P.shade_gouache_layer(np.asarray(wmask, dtype=np.uint8), pal["mem"], material="membrane", seed=seed + 107, outline_px=2),
    )

    # Collapsed ribcage/torso + limp tail
    tmask = Image.new("L", (W, H), 0)
    td = ImageDraw.Draw(tmask)
    P.draw_tapered_limb(
        td,
        _poly_w2p([(-34 * sc, -4), (-8 * sc, 2), (22 * sc, -6), (52 * sc, -18)], ox, oy),
        [13 * sc * SS, 15 * sc * SS, 10 * sc * SS, 3.0 * SS],
    )
    if is_wreck:
        # Limp head attached on mount wreck
        P.draw_tapered_limb(td, _poly_w2p([(-32 * sc, -4), (-56 * sc, -14)], ox, oy), [8.5 * sc * SS, 5.2 * sc * SS])
    else:
        # Limp neck stump (head is separate sprite or attached when not decapitated — note BB beast corpse draws _dead + _dead_head!)
        P.draw_tapered_limb(td, _poly_w2p([(-30 * sc, -4), (-44 * sc, -10)], ox, oy), [8.5 * sc * SS, 6.5 * sc * SS])

    canvas = P.alpha_over(
        canvas,
        P.shade_gouache_layer(
            np.asarray(tmask, dtype=np.uint8),
            body_rgb,
            material="bone" if undead else "scales",
            seed=seed + 113,
            outline_px=2,
            pattern_fn=_make_pattern_fn(pal["pattern"]),
        ),
    )

    # Wing bone spars across collapsed wings
    smask = Image.new("L", (W, H), 0)
    sd = ImageDraw.Draw(smask)
    P.draw_tapered_limb(sd, _poly_w2p([(-12, 2), (-46 * sc, 28 * sc), (-68 * sc, 20 * sc)], ox, oy), [3.4 * SS, 2.5 * SS, 1.3 * SS])
    P.draw_tapered_limb(sd, _poly_w2p([(6, -4), (44 * sc, 24 * sc), (68 * sc, 10 * sc)], ox, oy), [3.6 * SS, 2.6 * SS, 1.4 * SS])
    canvas = P.alpha_over(
        canvas,
        P.shade_gouache_layer(np.asarray(smask, dtype=np.uint8), body_rgb, material="bone" if undead else "small_scales", seed=seed + 119, outline_px=2),
    )

    if is_wreck and undead:
        # Broken rusted chain remnant on undead wyvern wreck
        cmask = Image.new("L", (W, H), 0)
        cd = ImageDraw.Draw(cmask)
        P.draw_tapered_limb(cd, _poly_w2p([(-24, 4), (-14, -14), (-2, -18)], ox, oy), [1.8 * SS, 1.8 * SS, 1.6 * SS])
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(cmask, dtype=np.uint8), (108, 76, 54), material="iron", seed=seed + 123, outline_px=1))

    corpse_1x = P.downsample_clean_1x(canvas, (cw, ch))
    if is_wreck:
        return corpse_1x, None

    # Separate severed head (`_dead_head`) positioned at (-52, -14) so attached death & decapitation both work cleanly!
    hcanvas = np.zeros((H, W, 4), dtype=np.uint8)
    hmask = Image.new("L", (W, H), 0)
    hd = ImageDraw.Draw(hmask)
    hx, hy = -48 * sc, -12
    hd.polygon(
        _poly_w2p(
            [(hx + 8, hy + 6), (hx - 18 * sc, hy + 2), (hx - 20 * sc, hy - 7), (hx + 6, hy - 9)],
            ox, oy,
        ),
        fill=255,
    )
    h_rgba = P.shade_gouache_layer(
        np.asarray(hmask, dtype=np.uint8),
        body_rgb,
        material="bone" if undead else "small_scales",
        seed=seed + 127,
        outline_px=2,
        pattern_fn=_make_pattern_fn(pal["pattern"]),
    )
    hcanvas = P.alpha_over(hcanvas, h_rgba)
    head_1x = P.downsample_clean_1x(hcanvas, (cw, ch))
    return corpse_1x, head_1x


def _paint_injury_slash_overlay(rgba_ref: np.ndarray, undead: bool, seed: int) -> np.ndarray:
    """Paint crisp blood/crack overlay clipped strictly inside rgba_ref's opaque silhouette."""
    h, w, _ = rgba_ref.shape
    interior = rgba_ref[:, :, 3] >= 200
    pil_in = Image.fromarray((interior.astype(np.uint8) * 255), mode="L").filter(ImageFilter.MinFilter(size=5))
    mask_in = np.asarray(pil_in, dtype=np.float32) / 255.0

    ov = Image.new("RGBA", (w * 2, h * 2), (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    ys, xs = np.where(interior)
    if len(ys) > 20:
        cx = int(np.median(xs)) * 2
        cy = int(np.median(ys)) * 2
        c_outer = (54, 42, 32, 190) if undead else (76, 18, 16, 195)
        c_inner = (22, 16, 12, 240) if undead else (126, 22, 18, 240)
        for dx0, dy0, dx1, dy1, wd in [(-26, -18, 18, 16, 6), (-12, 6, 24, 24, 5), (8, -22, 28, -2, 4)]:
            d.line([(cx + dx0, cy + dy0), (cx + dx1, cy + dy1)], fill=c_outer, width=wd + 3)
            d.line([(cx + dx0, cy + dy0), (cx + dx1, cy + dy1)], fill=c_inner, width=wd)

    sm = np.asarray(ov.resize((w, h), Image.Resampling.LANCZOS), dtype=np.float32)
    sm[:, :, 3] *= mask_in
    sm[sm[:, :, 3] < 14.0, 3] = 0.0
    return np.clip(np.round(sm), 0, 255).astype(np.uint8)


def _render_icon_70x70_from_bust(rgba_1x: np.ndarray, collar_badge: bool = False) -> Image.Image:
    """Fit left-facing wyvern/mount bust cleanly into a 70x70 transparent inventory icon."""
    ys, xs = np.where(rgba_1x[:, :, 3] > 16)
    crop = rgba_1x[max(0, int(ys.min()) - 1) : int(ys.max()) + 2, max(0, int(xs.min()) - 1) : int(xs.max()) + 2]
    ch, cw, _ = crop.shape
    scale = min(64.0 / max(1, cw), 62.0 / max(1, ch))
    tw, th = max(4, int(round(cw * scale))), max(4, int(round(ch * scale)))
    sm = P.downsample_clean_1x(crop, (tw, th))

    out = Image.new("RGBA", (70, 70), (0, 0, 0, 0))
    out.paste(Image.fromarray(sm, mode="RGBA"), ((70 - tw) // 2, (70 - th) // 2 + 1))

    if collar_badge:
        # Subtle tamed rawhide leash ring at bottom-right corner for pet accessory icons
        bd = ImageDraw.Draw(out)
        bd.ellipse([50, 50, 65, 65], fill=(64, 46, 30, 235), outline=(28, 20, 14, 255), width=2)
        bd.ellipse([54, 54, 61, 61], outline=(178, 152, 98, 245), width=2)
    return out


def build_solo_wyverns(staged_dir: Path) -> dict:
    """Build pale_wyvern_beasts.brush (66 brushes), 8 orientation icons, and 8 pet icons."""
    entries: List[dict] = []
    orient_entries: List[dict] = []
    audit_solo: Dict[str, dict] = {}

    # Borrow real vanilla arrow & javelin corpse overlays for _dead_arrows / _dead_javelin
    van_arrows_im, van_arrows_meta = P.load_vanilla_sprite("bust_body_01_dead_arrows")
    van_jav_im, van_jav_meta = P.load_vanilla_sprite("bust_body_01_dead_javelin")

    species_defs = [
        ("wild_wyvern_young", False, LIVING_YOUNG_VARIANTS),
        ("wild_wyvern", True, LIVING_ADULT_VARIANTS),
    ]

    for sp_idx, (sp_id, is_adult, variants) in enumerate(species_defs):
        folded_canvases = []
        air_canvases = []
        for vi, pal in enumerate(variants):
            sfx = pal["tag"]
            seed_base = 1000 + sp_idx * 200  # Keep geometric seed constant across v0..v3 for locked IoU!

            # 1) Folded grounded bust
            bw_b, web_b, rad_b, cl_b = _wing_geometry(is_adult, False, "back")
            bw_f, web_f, rad_f, cl_f = _wing_geometry(is_adult, False, "front")
            back_w = _paint_wing_layer(SOLO_W, SOLO_H, SOLO_OX, SOLO_OY, bw_b, web_b, rad_b, pal, False, seed_base + vi, cl_b)
            chest_hi, mid_hi = _paint_wyvern_torso_and_tail(SOLO_W, SOLO_H, SOLO_OX, SOLO_OY, is_adult, False, pal, seed_base + vi, for_mount=False)
            head_hi = _paint_wyvern_neck_and_head(SOLO_W, SOLO_H, SOLO_OX, SOLO_OY, is_adult, False, pal, seed_base + vi, airborne=False)
            front_w = _paint_wing_layer(SOLO_W, SOLO_H, SOLO_OX, SOLO_OY, bw_f, web_f, rad_f, pal, False, seed_base + 50 + vi, cl_f)

            comp_hi = back_w
            for lyr in (chest_hi, mid_hi, head_hi, front_w):
                comp_hi = P.alpha_over(comp_hi, lyr)
            folded_1x = P.downsample_clean_1x(comp_hi, (SOLO_W, SOLO_H))
            folded_1x = P.apply_pedestal_arc_clip(folded_1x, (SOLO_OX, SOLO_OY), arc_bottom_y=-46.0, arc_rx=44.0 if is_adult else 38.0, arc_ry=14.0)
            folded_canvases.append(folded_1x)

            # 2) Folded wing-injured
            folded_wd = P.carve_wing_injury_damage(folded_1x, undead=False, airborne=False, seed=seed_base + vi)

            # 3) Spread airborne bust
            abw_b, aweb_b, arad_b, acl_b = _wing_geometry(is_adult, True, "back")
            abw_f, aweb_f, arad_f, acl_f = _wing_geometry(is_adult, True, "front")
            aback_w = _paint_wing_layer(SOLO_W, SOLO_H, SOLO_OX, SOLO_OY, abw_b, aweb_b, arad_b, pal, False, seed_base + 10 + vi, acl_b)
            ahead_hi = _paint_wyvern_neck_and_head(SOLO_W, SOLO_H, SOLO_OX, SOLO_OY, is_adult, False, pal, seed_base + 10 + vi, airborne=True)
            afront_w = _paint_wing_layer(SOLO_W, SOLO_H, SOLO_OX, SOLO_OY, abw_f, aweb_f, arad_f, pal, False, seed_base + 60 + vi, acl_f)

            acomp_hi = aback_w
            for lyr in (chest_hi, mid_hi, ahead_hi, afront_w):
                acomp_hi = P.alpha_over(acomp_hi, lyr)
            air_1x = P.downsample_clean_1x(acomp_hi, (SOLO_W, SOLO_H))
            air_1x = P.apply_pedestal_arc_clip(air_1x, (SOLO_OX, SOLO_OY), arc_bottom_y=-46.0, arc_rx=44.0 if is_adult else 38.0, arc_ry=14.0)
            air_canvases.append(air_1x)

            # 4) Spread wing-injured
            air_wd = P.carve_wing_injury_damage(air_1x, undead=False, airborne=True, seed=seed_base + 90 + vi)

            # 5) Corpse & decapitated head
            corpse_1x, dhead_1x = _paint_wyvern_corpse(is_adult, False, pal, seed_base + vi, is_wreck=False)

            b_root = f"bust_{sp_id}{sfx}"
            e_fold = P.trim_sprite_to_entry(folded_1x, (SOLO_OX, SOLO_OY), b_root)
            e_air = P.trim_sprite_to_entry(air_1x, (SOLO_OX, SOLO_OY), f"{b_root}_air")
            e_wd = P.trim_sprite_to_entry(folded_wd, (SOLO_OX, SOLO_OY), f"{b_root}_wingdmg")
            e_awd = P.trim_sprite_to_entry(air_wd, (SOLO_OX, SOLO_OY), f"{b_root}_air_wingdmg")
            e_dead = P.trim_sprite_to_entry(corpse_1x, (90, 64), f"{b_root}_dead")
            e_dhead = P.trim_sprite_to_entry(dhead_1x, (90, 64), f"{b_root}_dead_head")
            entries.extend([e_fold, e_air, e_wd, e_awd, e_dead, e_dhead])

            # Per-variant unique padded arrow/javelin corpse overlays (zero UV overlap!)
            arr_np = np.asarray(van_arrows_im, dtype=np.uint8).copy()
            jav_np = np.asarray(van_jav_im, dtype=np.uint8).copy()
            entries.append({
                "name": f"{b_root}_dead_arrows",
                "img": Image.fromarray(arr_np, mode="RGBA"),
                "rgba": arr_np,
                "canvas": (180, 128),
                "xy": tuple(van_arrows_meta["xy"]),
            })
            entries.append({
                "name": f"{b_root}_dead_javelin",
                "img": Image.fromarray(jav_np, mode="RGBA"),
                "rgba": jav_np,
                "canvas": (180, 128),
                "xy": tuple(van_jav_meta["xy"]),
            })

            # Turn-bar orientation icon (70x70 PNG + 46x46 orientation brush) & Pet accessory icon (70x70)
            orient_70 = _render_icon_70x70_from_bust(air_1x, collar_badge=False)
            orient_path = staged_dir / "gfx/ui/orientation" / f"{sp_id}{sfx}_orientation.png"
            orient_path.parent.mkdir(parents=True, exist_ok=True)
            orient_70.save(orient_path, optimize=True)

            orient_46 = orient_70.resize((46, 46), Image.Resampling.LANCZOS)
            orient_entries.append({
                "name": f"{sp_id}{sfx}_orientation",
                "img": orient_46,
                "rgba": np.asarray(orient_46, dtype=np.uint8),
                "canvas": (46, 46),
                "xy": (-23.0, 23.0, -23.0, 23.0),
            })

            pet_70 = _render_icon_70x70_from_bust(folded_1x, collar_badge=True)
            pet_path = staged_dir / "gfx/ui/items/accessory/companions" / f"pale_pet_{sp_id}{sfx}_70x70.png"
            pet_path.parent.mkdir(parents=True, exist_ok=True)
            pet_70.save(pet_path, optimize=True)

            # Quantitative checks on head clearance (< +28 grounded so +18+3 <= +45 < +46 HP bar) & wingdmg cut
            ped = P.audit_pedestal_fit(folded_1x, (SOLO_OX, SOLO_OY), arc_bottom_y=-46.0, arc_rx=44.0 if is_adult else 38.0, arc_ry=14.0)
            q_fold = P.audit_rgba_quality(folded_1x)
            q_wd = P.audit_rgba_quality(folded_wd)
            q_air = P.audit_rgba_quality(air_1x)
            q_awd = P.audit_rgba_quality(air_wd)
            assert q_wd["opaque_px"] < q_fold["opaque_px"] * 0.96, f"{b_root}_wingdmg tear too small"
            assert q_awd["opaque_px"] < q_air["opaque_px"] * 0.95, f"{b_root}_air_wingdmg tear too small"
            audit_solo[b_root] = {
                "pedestal": ped,
                "grounded_top_y": e_fold["xy"][3],
                "air_top_y": e_air["xy"][3],
                "folded_px": q_fold["opaque_px"],
                "wingdmg_px": q_wd["opaque_px"],
                "spill": q_fold["neon_spill"] + q_air["neon_spill"],
                "white_edge": q_fold["white_edge_px"] + q_air["white_edge_px"],
            }

        # Verify silhouette lock across v0..v3 (IoU >= 0.97)
        ious = [round(P.compute_mask_iou(folded_canvases[0], folded_canvases[k]), 4) for k in range(1, 4)]
        assert min(ious) >= 0.97, f"{sp_id} variant IoU < 0.97: {ious}"
        audit_solo[f"{sp_id}_variant_ious"] = ious

        # Shared injured blood overlays & decapitation bloodpool
        inj_fold = _paint_injury_slash_overlay(folded_canvases[0], undead=False, seed=seed_base + 77)
        inj_air = _paint_injury_slash_overlay(air_canvases[0], undead=False, seed=seed_base + 88)
        entries.append(P.trim_sprite_to_entry(inj_fold, (SOLO_OX, SOLO_OY), f"bust_{sp_id}_injured"))
        entries.append(P.trim_sprite_to_entry(inj_air, (SOLO_OX, SOLO_OY), f"bust_{sp_id}_air_injured"))

        bp = Image.new("RGBA", (96, 56), (0, 0, 0, 0))
        bpd = ImageDraw.Draw(bp)
        bpd.ellipse([10, 14, 86, 46], fill=(82, 16, 14, 215))
        bpd.ellipse([22, 20, 74, 40], fill=(48, 10, 10, 235))
        bp_np = np.asarray(bp, dtype=np.uint8)
        entries.append({
            "name": f"bust_{sp_id}_head_bloodpool",
            "img": bp,
            "rgba": bp_np,
            "canvas": (180, 128),
            "xy": (-48.0, 48.0, -56.0, 0.0),
        })

    pack_info = P.pack_brush_v17(
        entries,
        staged_dir / "brushes/pale_wyvern_beasts.brush",
        staged_dir / "gfx/pale_wyvern_beasts.png",
        "gfx/pale_wyvern_beasts.png",
        category_byte=1,
    )
    return {
        "brush_info": pack_info,
        "audit": audit_solo,
        "orient_entries": orient_entries,
    }


# ---------------------------------------------------------------------------
# 5. Build Part B: 4 Wyvern Flying Mounts x 4 Variants + Camp Preview Sheets
# ---------------------------------------------------------------------------

def _crop_camp_cell(rgba_mnt: np.ndarray) -> Image.Image:
    """Map 1x mount layer (MNT_W x MNT_H, origin=(MNT_OX, MNT_OY)) onto 172x148 camp cell aligned at (80, 74)."""
    cell = Image.new("RGBA", (CAMP_CELL_W, CAMP_CELL_H), (0, 0, 0, 0))
    dx = CAMP_OX - MNT_OX
    dy = CAMP_OY - MNT_OY
    cell.paste(Image.fromarray(rgba_mnt, mode="RGBA"), (dx, dy))
    return cell


def build_wyvern_mounts(staged_dir: Path) -> dict:
    """
    Build pale_mounts_wyvern.brush, pale_mounts_wyvern_wrecks.brush,
    16 mount 70x70 icons, and 4 camp preview sheets flight_wyvern_v0..v3.png (1548x740).
    """
    mount_defs = {
        "wyvern_young":        {"adult": False, "undead": False, "gear": "leather_halter", "vars": LIVING_YOUNG_VARIANTS},
        "wyvern_tamed":        {"adult": True,  "undead": False, "gear": "iron_collar",    "vars": LIVING_ADULT_VARIANTS},
        "undead_wyvern_young": {"adult": False, "undead": True,  "gear": "none",           "vars": UNDEAD_YOUNG_VARIANTS},
        "undead_wyvern":       {"adult": True,  "undead": True,  "gear": "soul_chains",    "vars": UNDEAD_ADULT_VARIANTS},
    }

    mount_entries: List[dict] = []
    wreck_entries: List[dict] = []
    audit_mounts: Dict[str, dict] = {}
    preview_cells: Dict[Tuple[int, str, int], Image.Image] = {}  # (varIdx, mountID, slot0..9) -> 172x148 Image
    sample_layers_for_sheet: Dict[str, dict] = {}

    # Load real vanilla orc rider head to prove 0.0% face overlap quantitatively!
    orc_head_im, orc_head_meta = P.load_vanilla_sprite("bust_orc_01_head_01")
    orc_head_np = np.asarray(orc_head_im, dtype=np.uint8)
    # Place orc head at wyvern orc seat [-4, 27] inside MNT canvas
    orc_face_mask = np.zeros((MNT_H, MNT_W), dtype=bool)
    hl, hr, hb, ht = orc_head_meta["xy"]
    hx0 = int(round(MNT_OX - 4 + hl))
    hy0 = int(round(MNT_OY - (27 + ht)))
    for py in range(orc_head_np.shape[0]):
        for px in range(orc_head_np.shape[1]):
            ty, tx = hy0 + py, hx0 + px
            if 0 <= ty < MNT_H and 0 <= tx < MNT_W and orc_head_np[py, px, 3] >= 128:
                orc_face_mask[ty, tx] = True
    orc_face_px = max(1, int(np.sum(orc_face_mask)))

    for m_idx, mid in enumerate(WYVERN_MOUNT_SORTED_IDS):
        mdef = mount_defs[mid]
        is_adult = mdef["adult"]
        is_undead = mdef["undead"]
        gear = mdef["gear"]
        variants = mdef["vars"]
        seed_base = 2200 + (100 if is_adult else 0) + (50 if is_undead else 0)

        v_silhouettes = []
        first_fold_comp = None
        first_air_comp = None

        for vi, pal in enumerate(variants):
            sfx = pal["tag"]

            # Shared torso & saddle layers
            chest_hi, mid_hi = _paint_wyvern_torso_and_tail(
                MNT_W, MNT_H, MNT_OX, MNT_OY, is_adult, is_undead, pal, seed_base + vi, for_mount=True
            )
            saddle_1x = P.downsample_clean_1x(mid_hi, (MNT_W, MNT_H))

            # --- FOLDED LAYERS (back, saddle, front, tack) ---
            bw_b, web_b, rad_b, cl_b = _wing_geometry(is_adult, False, "back")
            bw_f, web_f, rad_f, cl_f = _wing_geometry(is_adult, False, "front")
            back_w_hi = _paint_wing_layer(MNT_W, MNT_H, MNT_OX, MNT_OY, bw_b, web_b, rad_b, pal, is_undead, seed_base + vi, cl_b)
            back_hi = P.alpha_over(back_w_hi, chest_hi)
            back_1x = P.downsample_clean_1x(back_hi, (MNT_W, MNT_H))
            back_1x = P.apply_pedestal_arc_clip(back_1x, (MNT_OX, MNT_OY), arc_bottom_y=-54.0, arc_rx=48.0 if is_adult else 42.0, arc_ry=15.0)

            head_hi = _paint_wyvern_neck_and_head(
                MNT_W, MNT_H, MNT_OX, MNT_OY, is_adult, is_undead, pal, seed_base + vi, airborne=False, tamed_gear=gear
            )
            front_w_hi = _paint_wing_layer(MNT_W, MNT_H, MNT_OX, MNT_OY, bw_f, web_f, rad_f, pal, is_undead, seed_base + 30 + vi, cl_f)
            front_hi = P.alpha_over(front_w_hi, head_hi)
            front_1x = P.downsample_clean_1x(front_hi, (MNT_W, MNT_H))
            front_1x = P.apply_pedestal_arc_clip(front_1x, (MNT_OX, MNT_OY), arc_bottom_y=-54.0, arc_rx=48.0 if is_adult else 42.0, arc_ry=15.0)

            # Rein tack layer (from halter back to rider's grip)
            tack_mask = Image.new("L", (MNT_W * SS, MNT_H * SS), 0)
            tkd = ImageDraw.Draw(tack_mask)
            rx_start = -54 if is_adult else -46
            P.draw_tapered_limb(tkd, _poly_w2p([(rx_start, -1), (-26, 2), (-4, 10)], MNT_OX, MNT_OY), [1.5 * SS, 1.4 * SS, 1.3 * SS])
            tack_rgb = (116, 86, 56) if not is_undead and not is_adult else (112, 110, 108)
            tack_hi = P.shade_gouache_layer(np.asarray(tack_mask, dtype=np.uint8), tack_rgb, material="iron" if is_adult else "hide", seed=seed_base + 99, outline_px=1)
            tack_1x = P.downsample_clean_1x(tack_hi, (MNT_W, MNT_H))

            # Wing-injured folded
            back_wd = P.carve_wing_injury_damage(back_1x, undead=is_undead, airborne=False, seed=seed_base + vi)
            front_wd = P.carve_wing_injury_damage(front_1x, undead=is_undead, airborne=False, seed=seed_base + 15 + vi)

            # --- SPREAD AIRBORNE LAYERS (back_air, saddle_air, front_air) ---
            abw_b, aweb_b, arad_b, acl_b = _wing_geometry(is_adult, True, "back")
            abw_f, aweb_f, arad_f, acl_f = _wing_geometry(is_adult, True, "front")
            aback_w_hi = _paint_wing_layer(MNT_W, MNT_H, MNT_OX, MNT_OY, abw_b, aweb_b, arad_b, pal, is_undead, seed_base + 5 + vi, acl_b)
            aback_hi = P.alpha_over(aback_w_hi, chest_hi)
            aback_1x = P.downsample_clean_1x(aback_hi, (MNT_W, MNT_H))
            aback_1x = P.apply_pedestal_arc_clip(aback_1x, (MNT_OX, MNT_OY), arc_bottom_y=-54.0, arc_rx=48.0 if is_adult else 42.0, arc_ry=15.0)

            ahead_hi = _paint_wyvern_neck_and_head(
                MNT_W, MNT_H, MNT_OX, MNT_OY, is_adult, is_undead, pal, seed_base + 5 + vi, airborne=True, tamed_gear=gear
            )
            afront_w_hi = _paint_wing_layer(MNT_W, MNT_H, MNT_OX, MNT_OY, abw_f, aweb_f, arad_f, pal, is_undead, seed_base + 35 + vi, acl_f)
            afront_hi = P.alpha_over(afront_w_hi, ahead_hi)
            afront_1x = P.downsample_clean_1x(afront_hi, (MNT_W, MNT_H))
            afront_1x = P.apply_pedestal_arc_clip(afront_1x, (MNT_OX, MNT_OY), arc_bottom_y=-54.0, arc_rx=48.0 if is_adult else 42.0, arc_ry=15.0)

            saddle_air_1x = saddle_1x.copy()
            aback_wd = P.carve_wing_injury_damage(aback_1x, undead=is_undead, airborne=True, seed=seed_base + 45 + vi)
            afront_wd = P.carve_wing_injury_damage(afront_1x, undead=is_undead, airborne=True, seed=seed_base + 55 + vi)
            saddle_air_wd = saddle_air_1x.copy()

            # Register all 14 brushes for this mount variant
            o_pt = (MNT_OX, MNT_OY)
            mount_entries.extend([
                P.trim_sprite_to_entry(back_1x, o_pt, f"pale_mount_back_{mid}{sfx}"),
                P.trim_sprite_to_entry(saddle_1x, o_pt, f"pale_mount_saddle_{mid}{sfx}"),
                P.trim_sprite_to_entry(front_1x, o_pt, f"pale_mount_front_{mid}{sfx}"),
                P.trim_sprite_to_entry(tack_1x, o_pt, f"pale_tack_{mid}{sfx}"),
                P.trim_sprite_to_entry(back_wd, o_pt, f"pale_mount_back_{mid}{sfx}_wingdmg"),
                P.trim_sprite_to_entry(saddle_1x, o_pt, f"pale_mount_saddle_{mid}{sfx}_wingdmg"),
                P.trim_sprite_to_entry(front_wd, o_pt, f"pale_mount_front_{mid}{sfx}_wingdmg"),
                P.trim_sprite_to_entry(aback_1x, o_pt, f"pale_mount_back_{mid}{sfx}_air"),
                P.trim_sprite_to_entry(saddle_air_1x, o_pt, f"pale_mount_saddle_{mid}{sfx}_air"),
                P.trim_sprite_to_entry(afront_1x, o_pt, f"pale_mount_front_{mid}{sfx}_air"),
                P.trim_sprite_to_entry(aback_wd, o_pt, f"pale_mount_back_{mid}{sfx}_air_wingdmg"),
                P.trim_sprite_to_entry(saddle_air_wd, o_pt, f"pale_mount_saddle_{mid}{sfx}_air_wingdmg"),
                P.trim_sprite_to_entry(afront_wd, o_pt, f"pale_mount_front_{mid}{sfx}_air_wingdmg"),
            ])

            # Ground wreck decal (v0..v3 + base alias on v0)
            wreck_1x, _ = _paint_wyvern_corpse(is_adult, is_undead, pal, seed_base + 70 + vi, is_wreck=True)
            wreck_entries.append(P.trim_sprite_to_entry(wreck_1x, (90, 64), f"pale_mount_wreck_{mid}_v{vi}"))
            if vi == 0:
                wreck_entries.append(P.trim_sprite_to_entry(wreck_1x.copy(), (90, 64), f"pale_mount_wreck_{mid}"))

            # Full composite for 70x70 inventory icon & silhouette/pedestal/face-overlap audit
            fold_comp = P.alpha_over(P.alpha_over(back_1x, saddle_1x), P.alpha_over(front_1x, tack_1x))
            air_comp = P.alpha_over(P.alpha_over(aback_1x, saddle_air_1x), P.alpha_over(afront_1x, tack_1x))
            v_silhouettes.append(fold_comp)
            if vi == 0:
                first_fold_comp = fold_comp
                first_air_comp = air_comp
            sample_layers_for_sheet[f"{mid}_v{vi}"] = {
                "back": back_1x, "saddle": saddle_1x, "front": front_1x, "tack": tack_1x,
                "aback": aback_1x, "asaddle": saddle_air_1x, "afront": afront_1x,
                "aback_wd": aback_wd, "afront_wd": afront_wd, "wreck": wreck_1x,
            }

            icon_70 = _render_icon_70x70_from_bust(fold_comp, collar_badge=False)
            ic_path = staged_dir / "gfx/ui/items/mounts" / f"pale_mount_{mid}{sfx}_70x70.png"
            ic_path.parent.mkdir(parents=True, exist_ok=True)
            icon_70.save(ic_path, optimize=True)

            # Populate 10 camp preview cells for (vi, mid):
            # 0,1: folded (back+saddle, front+tack)
            # 2,3: folded wingdmg (back_wd+saddle, front_wd+tack)
            # 4,5,6: spread (back_air, saddle_air, front_air+tack)
            # 7,8,9: spread wingdmg (back_air_wd, saddle_air_wd, front_air_wd+tack)
            preview_cells[(vi, mid, 0)] = _crop_camp_cell(P.alpha_over(back_1x, saddle_1x))
            preview_cells[(vi, mid, 1)] = _crop_camp_cell(P.alpha_over(front_1x, tack_1x))
            preview_cells[(vi, mid, 2)] = _crop_camp_cell(P.alpha_over(back_wd, saddle_1x))
            preview_cells[(vi, mid, 3)] = _crop_camp_cell(P.alpha_over(front_wd, tack_1x))
            preview_cells[(vi, mid, 4)] = _crop_camp_cell(aback_1x)
            preview_cells[(vi, mid, 5)] = _crop_camp_cell(saddle_air_1x)
            preview_cells[(vi, mid, 6)] = _crop_camp_cell(P.alpha_over(afront_1x, tack_1x))
            preview_cells[(vi, mid, 7)] = _crop_camp_cell(aback_wd)
            preview_cells[(vi, mid, 8)] = _crop_camp_cell(saddle_air_wd)
            preview_cells[(vi, mid, 9)] = _crop_camp_cell(P.alpha_over(afront_wd, tack_1x))

            # Audit pedestal fit & rider face overlap (must be 0.0%!)
            ped = P.audit_pedestal_fit(fold_comp, (MNT_OX, MNT_OY), arc_bottom_y=-54.0, arc_rx=48.0 if is_adult else 42.0, arc_ry=15.0)
            front_op = (front_1x[:, :, 3] >= 96) | (afront_1x[:, :, 3] >= 96)
            face_ov = float(np.sum(front_op & orc_face_mask)) / float(orc_face_px)
            assert face_ov == 0.0, f"{mid}{sfx} front layer overlaps rider face: {face_ov:.3f}"
            assert ped["tilt_deg"] <= 0.5 and ped["mean_dy"] <= 0.7 and ped["miss"] == 0, f"Pedestal fail {mid}{sfx}: {ped}"
            audit_mounts[f"{mid}{sfx}"] = {"pedestal": ped, "face_overlap_pct": round(face_ov * 100.0, 2)}

        ious = [round(P.compute_mask_iou(v_silhouettes[0], v_silhouettes[k]), 4) for k in range(1, 4)]
        assert min(ious) >= 0.97, f"Mount {mid} variant IoU < 0.97: {ious}"
        audit_mounts[f"{mid}_variant_ious"] = ious

        # Shared mount injury overlays (`pale_mount_inj_<id>` & `_air`)
        inj_f = _paint_injury_slash_overlay(first_fold_comp, undead=is_undead, seed=seed_base + 111)
        inj_a = _paint_injury_slash_overlay(first_air_comp, undead=is_undead, seed=seed_base + 122)
        mount_entries.append(P.trim_sprite_to_entry(inj_f, (MNT_OX, MNT_OY), f"pale_mount_inj_{mid}"))
        mount_entries.append(P.trim_sprite_to_entry(inj_a, (MNT_OX, MNT_OY), f"pale_mount_inj_{mid}_air"))

    # Assemble 4 Camp Preview Sheets: flight_wyvern_v0..v3.png (9 cols x 5 rows = 1548 x 740)
    rows_cnt = math.ceil((len(WYVERN_MOUNT_SORTED_IDS) * 10) / CAMP_COLS)
    sheet_w, sheet_h = CAMP_COLS * CAMP_CELL_W, rows_cnt * CAMP_CELL_H
    for vi in range(4):
        sheet = Image.new("RGBA", (sheet_w, sheet_h), (0, 0, 0, 0))
        for fam_idx, mid in enumerate(WYVERN_MOUNT_SORTED_IDS):
            for slot in range(10):
                cell_idx = fam_idx * 10 + slot
                col = cell_idx % CAMP_COLS
                row = cell_idx // CAMP_COLS
                sheet.paste(preview_cells[(vi, mid, slot)], (col * CAMP_CELL_W, row * CAMP_CELL_H))
        sp_out = staged_dir / "gfx/ui/mounts/preview" / f"flight_wyvern_v{vi}.png"
        sp_out.parent.mkdir(parents=True, exist_ok=True)
        sheet.save(sp_out, optimize=True)

    pack_mounts = P.pack_brush_v17(
        mount_entries,
        staged_dir / "brushes/pale_mounts_wyvern.brush",
        staged_dir / "gfx/pale_mounts_wyvern.png",
        "gfx/pale_mounts_wyvern.png",
        category_byte=1,
    )
    pack_wrecks = P.pack_brush_v17(
        wreck_entries,
        staged_dir / "brushes/pale_mounts_wyvern_wrecks.brush",
        staged_dir / "gfx/pale_mounts_wyvern_wrecks.png",
        "gfx/pale_mounts_wyvern_wrecks.png",
        category_byte=1,
    )
    return {
        "mounts_brush": pack_mounts,
        "wrecks_brush": pack_wrecks,
        "audit": audit_mounts,
        "samples": sample_layers_for_sheet,
    }


# ---------------------------------------------------------------------------
# 6. Build Part C: 3 Wing Bardings x 4 Variants (Pixel-Locked to Wyvern)
# ---------------------------------------------------------------------------

def _paint_wyvern_barding_pair(
    kind: str,
    vpal: dict,
    airborne: bool,
    damaged: bool,
    seed: int,
) -> Tuple[np.ndarray, np.ndarray]:
    """
    Paint `back` (saddle blanket, crupper, rear flank scales/plates) and `front`
    (breastplate, neck gorget, wing-root cutout guard) pixel-locked to MNT canvas!
    """
    W, H = MNT_W * SS, MNT_H * SS
    mat = "scales" if kind == "bone" else ("iron" if kind == "iron" else "hide")

    # --- BACK LAYER (rear flank & saddle skirt) ---
    b_canvas = np.zeros((H, W, 4), dtype=np.uint8)
    b_mask = Image.new("L", (W, H), 0)
    bd = ImageDraw.Draw(b_mask)
    skirt_poly = [(-15, -3), (17, -2), (34, -22), (24, -44), (-6, -34)]
    bd.polygon(_poly_w2p(skirt_poly, MNT_OX, MNT_OY), fill=255)
    # Far wing-root cuff
    if airborne:
        bd.polygon(_poly_w2p([(-16, -2), (-29, 10), (-22, 16), (-9, 2)], MNT_OX, MNT_OY), fill=255)
    else:
        bd.polygon(_poly_w2p([(-16, -4), (-27, 8), (-33, -6), (-18, -14)], MNT_OX, MNT_OY), fill=255)

    b_rgba = P.shade_gouache_layer(np.asarray(b_mask, dtype=np.uint8), vpal["main"], material=mat, seed=seed + 11, outline_px=2)
    b_canvas = P.alpha_over(b_canvas, b_rgba)

    # Trim / straps / bone ribs on back skirt
    bt_mask = Image.new("L", (W, H), 0)
    btd = ImageDraw.Draw(bt_mask)
    P.draw_tapered_limb(btd, _poly_w2p([(-4, -31), (22, -41), (32, -23)], MNT_OX, MNT_OY), [2.1 * SS, 2.2 * SS, 1.9 * SS])
    b_canvas = P.alpha_over(
        b_canvas,
        P.shade_gouache_layer(np.asarray(bt_mask, dtype=np.uint8), vpal["trim"], material="bone" if kind == "bone" else "hide", seed=seed + 17, outline_px=1),
    )

    # --- FRONT LAYER (chest breastplate, lower neck guard, near wing-root cutout) ---
    f_canvas = np.zeros((H, W, 4), dtype=np.uint8)
    f_mask = Image.new("L", (W, H), 0)
    fd = ImageDraw.Draw(f_mask)
    chest_guard = [(-37, -26), (-32, -4), (-16, -7), (-10, -28), (-24, -45), (-36, -40)]
    fd.polygon(_poly_w2p(chest_guard, MNT_OX, MNT_OY), fill=255)
    # Near wing-root cutout pauldron (angled cleanly around folded vs spread wing shoulder!)
    if airborne:
        w_cuff = [(4, -10), (24, 9), (32, 2), (16, -18)]
    else:
        w_cuff = [(3, -10), (19, 8), (29, -8), (12, -24)]
    fd.polygon(_poly_w2p(w_cuff, MNT_OX, MNT_OY), fill=255)

    f_rgba = P.shade_gouache_layer(np.asarray(f_mask, dtype=np.uint8), vpal["main"], material=mat, seed=seed + 23, outline_px=2)
    f_canvas = P.alpha_over(f_canvas, f_rgba)

    # Metal studs / copper patches / bone splints / spikes across front breastplate
    ft_mask = Image.new("L", (W, H), 0)
    ftd = ImageDraw.Draw(ft_mask)
    P.draw_tapered_limb(ftd, _poly_w2p([(-34, -14), (-18, -18), (14, -15)], MNT_OX, MNT_OY), [2.0 * SS, 2.2 * SS, 1.8 * SS])
    if vpal["style"] == "black_iron_spikes":
        for sx, sy in [(-36, -18), (-35, -30), (22, -2 if not airborne else 5)]:
            ftd.polygon(_poly_w2p([(sx, sy + 2), (sx - 5, sy + 4), (sx + 1, sy - 2)], MNT_OX, MNT_OY), fill=255)
    elif vpal["style"] == "copper_patch":
        ftd.polygon(_poly_w2p([(-29, -20), (-19, -22), (-20, -34), (-30, -32)], MNT_OX, MNT_OY), fill=255)
    else:
        for rx, ry in [(-31, -12), (-24, -26), (-30, -36), (16, -8)]:
            px, py = _w2p(rx, ry, MNT_OX, MNT_OY)
            ftd.ellipse([px - 1.8 * SS, py - 1.8 * SS, px + 1.8 * SS, py + 1.8 * SS], fill=255)

    f_canvas = P.alpha_over(
        f_canvas,
        P.shade_gouache_layer(np.asarray(ft_mask, dtype=np.uint8), vpal["trim"] if vpal["style"] == "copper_patch" else vpal["metal"], material="iron", seed=seed + 29, outline_px=1),
    )

    back_1x = P.downsample_clean_1x(b_canvas, (MNT_W, MNT_H))
    front_1x = P.downsample_clean_1x(f_canvas, (MNT_W, MNT_H))

    if damaged:
        back_1x = P.carve_wing_injury_damage(back_1x, undead=(kind == "bone"), airborne=airborne, seed=seed + 41)
        front_1x = P.carve_wing_injury_damage(front_1x, undead=(kind == "bone"), airborne=airborne, seed=seed + 43)

    return back_1x, front_1x


def build_wyvern_bardings(staged_dir: Path) -> dict:
    """Build pale_marmor_wyvern.brush (120 brushes), 12 70x70 icons, and camp barding preview PNGs."""
    entries: List[dict] = []
    samples: Dict[str, dict] = {}
    o_pt = (MNT_OX, MNT_OY)

    for b_idx, bspec in enumerate(BARDING_SPECS):
        aid = bspec["id"]
        kind = bspec["kind"]
        for vi, vpal in enumerate(bspec["variants"]):
            vtag = vpal["tag"]
            seed_b = 3300 + b_idx * 100

            b_fold, f_fold = _paint_wyvern_barding_pair(kind, vpal, False, False, seed_b)
            b_fdmg, f_fdmg = _paint_wyvern_barding_pair(kind, vpal, False, True, seed_b)
            b_air, f_air = _paint_wyvern_barding_pair(kind, vpal, True, False, seed_b)
            b_admg, f_admg = _paint_wyvern_barding_pair(kind, vpal, True, True, seed_b)

            # Emit family-specific `_wyvern<vtag>` AND direct `<aid><vtag>` for v0..v3
            stems = [f"{aid}_wyvern{vtag}", f"{aid}{vtag}"]
            for stem in stems:
                entries.extend([
                    P.trim_sprite_to_entry(b_fold.copy(), o_pt, f"pale_marmor_back_{stem}"),
                    P.trim_sprite_to_entry(f_fold.copy(), o_pt, f"pale_marmor_front_{stem}"),
                    P.trim_sprite_to_entry(b_fdmg.copy(), o_pt, f"pale_marmor_back_{stem}_damaged"),
                    P.trim_sprite_to_entry(f_fdmg.copy(), o_pt, f"pale_marmor_front_{stem}_damaged"),
                    P.trim_sprite_to_entry(b_air.copy(), o_pt, f"pale_marmor_back_{stem}_air"),
                    P.trim_sprite_to_entry(f_air.copy(), o_pt, f"pale_marmor_front_{stem}_air"),
                    P.trim_sprite_to_entry(b_admg.copy(), o_pt, f"pale_marmor_back_{stem}_damaged_air"),
                    P.trim_sprite_to_entry(f_admg.copy(), o_pt, f"pale_marmor_front_{stem}_damaged_air"),
                ])

            # 70x70 inventory icon (in gfx/ui/items/mounts/armor/ matching mounts.nut & P1 convention)
            merged_icon = P.alpha_over(b_fold, f_fold)
            ic70 = _render_icon_70x70_from_bust(merged_icon, collar_badge=False)
            ic_dir = staged_dir / "gfx/ui/items/mounts/armor"
            ic_dir.mkdir(parents=True, exist_ok=True)
            ic70.save(ic_dir / f"pale_marmor_{aid}{vtag}.png", optimize=True)
            ic70.save(ic_dir / f"pale_marmor_{aid}{vtag}_70x70.png", optimize=True)

            # Camp preview PNGs (172x148 aligned at (80, 74)) matching ui/mods/pale_flight.js:422-426
            prev_dir = staged_dir / "gfx/ui/mounts/preview"
            prev_dir.mkdir(parents=True, exist_ok=True)
            prev_pairs = [
                ("back", "", b_fold),
                ("front", "", f_fold),
                ("back", "_damaged", b_fdmg),
                ("front", "_damaged", f_fdmg),
                ("back", "_air", b_air),
                ("front", "_air", f_air),
                ("back", "_damaged_air", b_admg),
                ("front", "_damaged_air", f_admg),
            ]
            for side, suf, arr_l in prev_pairs:
                cell_im = _crop_camp_cell(arr_l)
                if vi == 0:
                    cell_im.save(prev_dir / f"{aid}_wyvern_{side}{suf}.png", optimize=True)
                cell_im.save(prev_dir / f"{aid}_wyvern_{side}{suf}_v{vi}.png", optimize=True)

            samples[f"{aid}_v{vi}"] = {
                "b_fold": b_fold, "f_fold": f_fold,
                "b_air": b_air, "f_air": f_air,
                "b_admg": b_admg, "f_admg": f_admg,
            }

    pack_info = P.pack_brush_v17(
        entries,
        staged_dir / "brushes/pale_marmor_wyvern.brush",
        staged_dir / "gfx/pale_marmor_wyvern.png",
        "gfx/pale_marmor_wyvern.png",
        category_byte=1,
    )
    return {"brush_info": pack_info, "samples": samples}
