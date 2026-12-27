"""
Phase P4-2 Pegasus Flying Mounts (5 x 4 = 20 appearances) & 3 Horse-Barding Pegasus Fits:
  - Mounts: pegasus, royal_pegasus, sanctum_pegasus (CLEAN forehead, NO horn! banner_91.png palette),
            undead_pegasus, bone_pegasus
  - Camp Preview Sheets: flight_pegasus_v0..v3.png (172x148 cells, (80,74) anchor, sorted IDs:
      bone_pegasus, pegasus, royal_pegasus, sanctum_pegasus, undead_pegasus)
  - Horse-Barding Pegasus Fits: linen_caparison, mail_barding, bone_barding (1 variant each per §8.1.4 E)
      with tailored wing-root cutouts & leather/iron/bone shoulder cuffs for folded & _air poses!
"""

from __future__ import annotations

import math
from pathlib import Path
from typing import Dict, List, Sequence, Tuple

import numpy as np
from PIL import Image, ImageDraw

import p4_2_painter as P

SS = 3

# 1x working canvas & world origin (ox, oy) matching 172x148 (80, 74) with zero border clipping!
MNT_W, MNT_H = 184, 160
MNT_OX, MNT_OY = 88, 82

CAMP_CELL_W, CAMP_CELL_H = 172, 148
CAMP_OX, CAMP_OY = 80, 74
CAMP_COLS = 9

# Exact lexicographical order produced by flight_ui.nut:2249 `arr.sort()`
PEGASUS_SORTED_IDS = [
    "bone_pegasus",
    "pegasus",
    "royal_pegasus",
    "sanctum_pegasus",
    "undead_pegasus",
]


def _w2p(wx: float, wy: float, ox: int = MNT_OX, oy: int = MNT_OY) -> Tuple[float, float]:
    return ((ox + wx) * SS, (oy - wy) * SS)


def _poly(pts: Sequence[Tuple[float, float]], ox: int = MNT_OX, oy: int = MNT_OY) -> List[Tuple[float, float]]:
    return [_w2p(x, y, ox, oy) for x, y in pts]


def crop_camp_cell(rgba_mnt: np.ndarray) -> Image.Image:
    """Map 1x mount layer (MNT_W x MNT_H, origin=(MNT_OX, MNT_OY)) onto 172x148 camp cell aligned at (80, 74)."""
    cell = Image.new("RGBA", (CAMP_CELL_W, CAMP_CELL_H), (0, 0, 0, 0))
    dx = CAMP_OX - MNT_OX
    dy = CAMP_OY - MNT_OY
    cell.paste(Image.fromarray(rgba_mnt, mode="RGBA"), (dx, dy))
    return cell


# ---------------------------------------------------------------------------
# 1. Pegasus Variant Palettes (§8.1.4 D)
# ---------------------------------------------------------------------------

PEGASUS_DEFS = {
    "pegasus": {
        "src_horse": "warhorse",
        "src_wreck": "pale_mount_wreck_warhorse_v0",
        "undead": False,
        "wing_mode": "living",
        "royal": False,
        "sanctum": False,
        "variants": [
            {"tag": "",    "coat": (212, 206, 196), "covert": (218, 212, 202), "prim": (196, 190, 180), "tip": None,            "dapple": False},
            {"tag": "_v1", "coat": (166, 170, 176), "covert": (182, 186, 192), "prim": (146, 150, 158), "tip": (112, 116, 124), "dapple": True},
            {"tag": "_v2", "coat": (158, 108, 74),  "covert": (216, 208, 192), "prim": (198, 188, 170), "tip": (168, 142, 114), "dapple": False},
            {"tag": "_v3", "coat": (118, 126, 134), "covert": (136, 144, 152), "prim": (104, 112, 120), "tip": (76, 82, 90),    "dapple": True},
        ],
    },
    "royal_pegasus": {
        "src_horse": "knight_warhorse",
        "src_wreck": "pale_mount_wreck_knight_warhorse_v0",
        "undead": False,
        "wing_mode": "living",
        "royal": True,
        "sanctum": False,
        "variants": [
            {"tag": "",    "coat": (222, 218, 208), "covert": (226, 222, 212), "prim": (206, 200, 188), "tip": None,            "plume": (168, 42, 38),  "dapple": False},
            {"tag": "_v1", "coat": (176, 182, 190), "covert": (192, 198, 206), "prim": (154, 160, 170), "tip": (122, 128, 138), "plume": (48, 86, 138),  "dapple": True},
            {"tag": "_v2", "coat": (96, 100, 106),  "covert": (218, 214, 206), "prim": (196, 192, 184), "tip": (138, 142, 148), "plume": (184, 146, 62), "dapple": False},
            {"tag": "_v3", "coat": (206, 182, 132), "covert": (224, 214, 188), "prim": (206, 194, 164), "tip": (178, 154, 110), "plume": (146, 48, 42),  "dapple": False},
        ],
    },
    "sanctum_pegasus": {
        "src_horse": "sanctum_warhorse",
        "src_wreck": "pale_mount_wreck_sanctum_warhorse_v0",
        "undead": False,
        "wing_mode": "living",
        "royal": False,
        "sanctum": True,
        "variants": [
            {"tag": "",    "coat": (224, 220, 212), "covert": (228, 224, 216), "prim": (208, 204, 196), "tip": None,            "dapple": False},
            {"tag": "_v1", "coat": (194, 200, 208), "covert": (212, 216, 222), "prim": (178, 184, 194), "tip": (148, 156, 168), "dapple": True},
            {"tag": "_v2", "coat": (218, 206, 182), "covert": (224, 214, 192), "prim": (204, 192, 168), "tip": (182, 166, 136), "dapple": False},
            {"tag": "_v3", "coat": (182, 190, 198), "covert": (202, 208, 214), "prim": (166, 174, 184), "tip": (132, 140, 150), "dapple": False},
        ],
    },
    "undead_pegasus": {
        "src_horse": "rotten_warhorse",
        "src_wreck": "pale_mount_wreck_rotten_warhorse_v0",
        "undead": True,
        "wing_mode": "rotten",
        "royal": False,
        "sanctum": False,
        "variants": [
            {"tag": "",    "coat": (116, 114, 108), "covert": (108, 106, 100), "prim": (86, 84, 80),   "bone": (172, 162, 136), "dapple": False},
            {"tag": "_v1", "coat": (104, 84, 68),   "covert": (94, 76, 62),    "prim": (72, 58, 48),   "bone": (158, 142, 114), "dapple": False},
            {"tag": "_v2", "coat": (122, 136, 134), "covert": (112, 124, 122), "prim": (88, 98, 98),   "bone": (178, 184, 176), "dapple": True},
            {"tag": "_v3", "coat": (82, 70, 86),    "covert": (76, 66, 80),    "prim": (58, 50, 62),   "bone": (154, 146, 142), "dapple": False},
        ],
    },
    "bone_pegasus": {
        "src_horse": "bone_warhorse",
        "src_wreck": "pale_mount_wreck_bone_warhorse_v0",
        "undead": True,
        "wing_mode": "skeletal",
        "royal": False,
        "sanctum": False,
        "variants": [
            {"tag": "",    "coat": (192, 182, 156), "covert": (126, 122, 114), "prim": (114, 110, 102), "bone": (194, 184, 158), "dapple": False},
            {"tag": "_v1", "coat": (96, 82, 70),    "covert": (56, 52, 50),    "prim": (46, 44, 42),    "bone": (104, 88, 76),   "dapple": False},
            {"tag": "_v2", "coat": (168, 150, 112), "covert": (116, 112, 102), "prim": (98, 94, 86),    "bone": (172, 154, 116), "dapple": False},
            {"tag": "_v3", "coat": (174, 190, 198), "covert": (122, 134, 142), "prim": (104, 116, 126), "bone": (178, 194, 202), "dapple": True},
        ],
    },
}


# ---------------------------------------------------------------------------
# 2. Pegasus Wing Geometry (Right-Facing 3/4 Perspective, Zero Face Overlap)
# ---------------------------------------------------------------------------

def _pegasus_wing_coords(airborne: bool, side: str) -> dict:
    """
    Right-facing 3/4 Pegasus wing coordinates in world space:
      - Rider sits at [-2, 24] with head at X=[-23..+27], Y=[+4..+72].
      - Near wing (`front`) attaches at shoulder (+8, -14) and sweeps back-left so at X > -25 it stays Y <= -2,
        fanning upward only at X = -28..-75 (completely behind the rider's back, 0% face overlap!).
      - Far wing (`back`) attaches at far shoulder (+22, -6) and sweeps behind neck/head to (+84, +48) when airborne.
      - Strictly inside 172x148 (80,74) camp cell bounds: X in [-76, +86], Y in [-56, +52]!
    """
    if not airborne:
        if side == "back":
            return {
                "root": (18.0, -8.0),
                "wrist": (-10.0, 2.0),
                "tip": (-54.0, -8.0),
                "primaries": [(-60, -6), (-58, -13), (-54, -20), (-48, -26), (-41, -31)],
                "secondaries": [(-33, -34), (-24, -35), (-14, -34)],
            }
        else:  # folded near wing sweeps sleekly back-left along flank below rider hip!
            return {
                "root": (10.0, -16.0),
                "wrist": (-16.0, -6.0),
                "tip": (-58.0, -14.0),
                "primaries": [(-64, -10), (-62, -18), (-58, -25), (-52, -32), (-44, -38), (-35, -42)],
                "secondaries": [(-26, -44), (-16, -44), (-6, -41), (3, -36)],
            }
    else:
        if side == "back":
            # Far spread wing rises majestically behind the far shoulder toward upper-right (+24..+84, +6..+50)
            return {
                "root": (22.0, -6.0),
                "wrist": (48.0, 24.0),
                "tip": (82.0, 48.0),
                "primaries": [(85, 48), (84, 39), (81, 30), (76, 21), (70, 13), (62, 6)],
                "secondaries": [(54, 0), (45, -5), (36, -9), (28, -12)],
            }
        else:
            # Near spread wing sweeps from shoulder (+8, -15) down-back to (-25, +2), then fans high up-left (-75, +46)!
            return {
                "root": (8.0, -16.0),
                "wrist": (-32.0, 12.0),
                "tip": (-73.0, 44.0),
                "primaries": [(-75, 45), (-75, 36), (-73, 26), (-69, 17), (-63, 8), (-56, 0), (-48, -7)],
                "secondaries": [(-39, -13), (-30, -18), (-20, -22), (-10, -24)],
            }


def _apply_dapple_or_frost_coat(rgba_1x: np.ndarray, pal: dict, undead: bool, seed: int) -> np.ndarray:
    """Add subtle painted dapple rings (living) or frost/lichen bone mottling (undead) at 1x."""
    if not pal.get("dapple", False):
        return rgba_1x
    out = rgba_1x.astype(np.float32)
    h, w, _ = out.shape
    vis = out[:, :, 3] >= 150
    spots = P.smooth_noise(h, w, 4, seed + 503)
    luma = 0.299 * out[:, :, 0] + 0.587 * out[:, :, 1] + 0.114 * out[:, :, 2]
    non_ink = vis & (luma > 42.0)
    hi = non_ink & (spots > 0.28)
    lo = non_ink & (spots < -0.34)
    out[hi, :3] = np.clip(out[hi, :3] * 1.13 + 8.0, 0.0, 240.0)
    out[lo, :3] = np.clip(out[lo, :3] * 0.88, 0.0, 240.0)
    return P.sanitize_rgba_1x(np.round(out).astype(np.uint8))


def _paint_royal_or_sanctum_trim_ss(
    royal: bool,
    sanctum: bool,
    pal: dict,
    seed: int,
) -> Tuple[np.ndarray, np.ndarray]:
    """
    Paint bespoke SSx front & tack adornments for:
      - royal_pegasus: braided neck mane plaits, gilded bronze chest rosette & feathered poll plume
      - sanctum_pegasus: CLEAN forehead (NO horn!), banner_91.png maroon-crimson & ivory cloth chest/saddle trim + antique old-gold Latin cross bridle & reins!
    """
    W, H = MNT_W * SS, MNT_H * SS
    front_acc = np.zeros((H, W, 4), dtype=np.uint8)
    tack_acc = np.zeros((H, W, 4), dtype=np.uint8)

    if royal:
        # Braided mane plaits along right-facing horse crest (+30..+54, +8..+34) + heraldic poll plume
        bmask = Image.new("L", (W, H), 0)
        bd = ImageDraw.Draw(bmask)
        for bx, by in [(33, 8), (38, 14), (43, 20), (48, 26)]:
            px, py = _w2p(bx, by)
            bd.ellipse([px - 2.3 * SS, py - 2.0 * SS, px + 2.3 * SS, py + 2.0 * SS], fill=255)
        front_acc = P.alpha_over(
            front_acc,
            P.shade_gouache_layer(np.asarray(bmask, dtype=np.uint8), pal["covert"], material="mane", seed=seed + 11, outline_px=1),
        )
        # Small heraldic bridle plume behind ears (+53, +39..+47) + gilded brow stud (not a horn!)
        pmask = Image.new("L", (W, H), 0)
        pd = ImageDraw.Draw(pmask)
        pd.polygon(_poly([(52, 37), (46, 46), (51, 47), (55, 39)]), fill=255)
        front_acc = P.alpha_over(
            front_acc,
            P.shade_gouache_layer(np.asarray(pmask, dtype=np.uint8), pal["plume"], material="fine_feathers", seed=seed + 17, outline_px=2),
        )
        # Gilded chest strap & rosette
        gmask = Image.new("L", (W, H), 0)
        gd = ImageDraw.Draw(gmask)
        P.draw_tapered_limb(gd, _poly([(16, -24), (34, -28), (47, -22)]), [1.9 * SS, 2.2 * SS, 1.8 * SS])
        rx_p, ry_p = _w2p(35, -28)
        gd.ellipse([rx_p - 3.6 * SS, ry_p - 3.6 * SS, rx_p + 3.6 * SS, ry_p + 3.6 * SS], fill=255)
        tack_acc = P.alpha_over(
            tack_acc,
            P.shade_gouache_layer(np.asarray(gmask, dtype=np.uint8), P.SANCTUM_OLD_GOLD, material="steel", seed=seed + 23, outline_px=1),
        )

    elif sanctum:
        # Sanctum Pegasus (§8.1.2 & §8.1.4 D):
        # 1) Maroon & warm-ivory bicolor breast-cloth band + saddle edge cloth (strictly avoiding wing roots!)
        cmask_ivory = Image.new("L", (W, H), 0)
        cid = ImageDraw.Draw(cmask_ivory)
        cid.polygon(_poly([(16, -21), (36, -26), (48, -20), (46, -32), (34, -38), (15, -31)]), fill=255)
        front_acc = P.alpha_over(
            front_acc,
            P.shade_gouache_layer(np.asarray(cmask_ivory, dtype=np.uint8), P.SANCTUM_IVORY, material="cloth", seed=seed + 31, outline_px=2),
        )

        cmask_red = Image.new("L", (W, H), 0)
        crd = ImageDraw.Draw(cmask_red)
        # Maroon side borders matching banner_91.png
        P.draw_tapered_limb(crd, _poly([(16, -22), (36, -27), (48, -21)]), [1.5 * SS, 1.6 * SS, 1.5 * SS])
        P.draw_tapered_limb(crd, _poly([(15, -31), (34, -37), (46, -31)]), [1.5 * SS, 1.6 * SS, 1.5 * SS])
        # Maroon & old-gold cross reins from bit (+68, +12) back to saddle (+2, +4)
        P.draw_tapered_limb(crd, _poly([(67, 13), (36, 4), (2, 7)]), [1.7 * SS, 1.6 * SS, 1.5 * SS])
        front_acc = P.alpha_over(
            front_acc,
            P.shade_gouache_layer(np.asarray(cmask_red, dtype=np.uint8), P.SANCTUM_MAROON, material="cloth", seed=seed + 37, outline_px=1),
        )

        # Antique old-gold Latin cross on chest cloth & cross bit boss on cheek (CLEAN FOREHEAD, ZERO HORN!)
        xmask = Image.new("L", (W, H), 0)
        xd = ImageDraw.Draw(xmask)
        # Chest Latin cross at (+35, -31)
        xd.rectangle([_w2p(33.7, -26.5)[0], _w2p(33.7, -26.5)[1], _w2p(36.3, -36.0)[0], _w2p(36.3, -36.0)[1]], fill=255)
        xd.rectangle([_w2p(31.0, -29.5)[0], _w2p(31.0, -29.5)[1], _w2p(39.0, -32.0)[0], _w2p(39.0, -32.0)[1]], fill=255)
        # Cheek/bit small Latin cross medallion at (+65, +15) + rein cross studs
        xd.rectangle([_w2p(64.0, 17.5)[0], _w2p(64.0, 17.5)[1], _w2p(66.0, 12.0)[0], _w2p(66.0, 12.0)[1]], fill=255)
        xd.rectangle([_w2p(62.2, 15.8)[0], _w2p(62.2, 15.8)[1], _w2p(67.8, 13.8)[0], _w2p(67.8, 13.8)[1]], fill=255)
        for rx_s, ry_s in [(48, 7.5), (28, 5.2)]:
            px_s, py_s = _w2p(rx_s, ry_s)
            xd.ellipse([px_s - 1.6 * SS, py_s - 1.6 * SS, px_s + 1.6 * SS, py_s + 1.6 * SS], fill=255)
        tack_acc = P.alpha_over(
            tack_acc,
            P.shade_gouache_layer(np.asarray(xmask, dtype=np.uint8), P.SANCTUM_OLD_GOLD, material="steel", seed=seed + 43, outline_px=1),
        )

    return P.downsample_clean_1x(front_acc, (MNT_W, MNT_H)), P.downsample_clean_1x(tack_acc, (MNT_W, MNT_H))


def _paint_pegasus_wreck(
    src_wreck_id: str,
    pal: dict,
    wing_mode: str,
    undead: bool,
    seed: int,
) -> np.ndarray:
    """Compose 100% legless side-lying Pegasus ground wreck (authentic v4 warhorse wreck + sprawled feathered/skeletal wing)."""
    cw, ch = 180, 128
    ox, oy = 90, 64
    im_w, meta_w = P.load_mod_sprite("pale_mounts_wrecks", src_wreck_id)
    base_1x = P.place_entry_on_world_canvas(im_w, meta_w, (cw, ch), (ox, oy))
    base_1x = P.regrade_preserving_volume(base_1x, pal["coat"], sat_mix=0.76)

    # Paint collapsed wing sprawled across the fallen horse flank
    sprawled_wing_hi = P.paint_feathered_wing_ss(
        cw, ch, ox, oy, SS,
        root_xy=(4.0, -4.0),
        wrist_xy=(-24.0, 16.0),
        tip_xy=(-62.0, 8.0),
        primary_tips=[(-64, 10), (-62, 3), (-58, -4), (-51, -10), (-42, -15)],
        secondary_tips=[(-32, -17), (-20, -18), (-8, -16)],
        covert_rgb=pal["covert"],
        primary_rgb=pal["prim"],
        tip_accent_rgb=pal.get("tip"),
        state_mode=wing_mode,
        bone_rgb=pal.get("bone", (188, 178, 152)),
        seed=seed + 211,
    )
    wing_1x = P.downsample_clean_1x(sprawled_wing_hi, (cw, ch))
    return P.alpha_over(base_1x, wing_1x)


# ---------------------------------------------------------------------------
# 3. Build All 5 Pegasus Mounts x 4 Variants + Camp Sheets
# ---------------------------------------------------------------------------

def build_pegasus_mounts(staged_dir: Path) -> Tuple[List[dict], List[dict], dict, dict]:
    """
    Return (mount_entries, wreck_entries, audit_dict, samples_dict) and write:
      - 20 left-facing 70x70 mount icons under staged/gfx/ui/items/mounts/
      - 4 camp preview sheets staged/gfx/ui/mounts/preview/flight_pegasus_v0..v3.png (1548x888, 9x6 cells)
    """
    mount_entries: List[dict] = []
    wreck_entries: List[dict] = []
    audit: Dict[str, dict] = {}
    preview_cells: Dict[Tuple[int, str, int], Image.Image] = {}
    samples: Dict[str, dict] = {}

    # Human rider face mask at Pegasus human seat [-2, 24] to prove 0.0% face overlap!
    hum_head_im, hum_head_meta = P.load_vanilla_sprite("bust_head_01")
    hum_head_np = np.asarray(hum_head_im, dtype=np.uint8)
    face_mask = np.zeros((MNT_H, MNT_W), dtype=bool)
    hl, hr, hb, ht = hum_head_meta["xy"]
    hx0 = int(round(MNT_OX - 2 + hl))
    hy0 = int(round(MNT_OY - (24 + ht)))
    for py in range(hum_head_np.shape[0]):
        for px in range(hum_head_np.shape[1]):
            ty, tx = hy0 + py, hx0 + px
            if 0 <= ty < MNT_H and 0 <= tx < MNT_W and hum_head_np[py, px, 3] >= 128:
                face_mask[ty, tx] = True
    face_px = max(1, int(np.sum(face_mask)))

    o_pt = (MNT_OX, MNT_OY)

    for m_idx, mid in enumerate(PEGASUS_SORTED_IDS):
        mdef = PEGASUS_DEFS[mid]
        src_h = mdef["src_horse"]
        is_undead = mdef["undead"]
        w_mode = mdef["wing_mode"]
        seed_base = 5000 + m_idx * 100

        # Load authentic v4 3/4 dual-eye horse base layers read-only from pale_mounts.brush & pale_mounts_tack.brush
        im_hb, m_hb = P.load_mod_sprite("pale_mounts", f"pale_mount_back_{src_h}")
        im_hs, m_hs = P.load_mod_sprite("pale_mounts", f"pale_mount_saddle_{src_h}")
        im_hf, m_hf = P.load_mod_sprite("pale_mounts", f"pale_mount_front_{src_h}")
        im_ht, m_ht = P.load_mod_sprite("pale_mounts_tack", f"pale_tack_{src_h}")

        raw_hb = P.place_entry_on_world_canvas(im_hb, m_hb, (MNT_W, MNT_H), o_pt)
        raw_hs = P.place_entry_on_world_canvas(im_hs, m_hs, (MNT_W, MNT_H), o_pt)
        raw_hf = P.place_entry_on_world_canvas(im_hf, m_hf, (MNT_W, MNT_H), o_pt)
        raw_ht = P.place_entry_on_world_canvas(im_ht, m_ht, (MNT_W, MNT_H), o_pt)

        # Verify sanctum_pegasus forehead region X=[+58..+82], Y=[+36..+65] has ZERO unicorn horn pixels!
        if mdef["sanctum"]:
            horn_box = raw_hf[0 : max(1, MNT_OY - 46), MNT_OX + 58 : MNT_W, 3]
            assert int(np.sum(horn_box > 16)) == 0, "sanctum_pegasus must have CLEAN forehead with NO horn!"

        v_silhouettes = []
        first_fold_comp = None
        first_air_comp = None

        for vi, pal in enumerate(mdef["variants"]):
            sfx = pal["tag"]

            hb_1x = _apply_dapple_or_frost_coat(P.regrade_preserving_volume(raw_hb, pal["coat"], sat_mix=0.78), pal, is_undead, seed_base + vi)
            hs_1x = raw_hs.copy()
            hf_1x = _apply_dapple_or_frost_coat(P.regrade_preserving_volume(raw_hf, pal["coat"], sat_mix=0.78), pal, is_undead, seed_base + vi)
            ht_1x = raw_ht.copy()

            if mdef["royal"] or mdef["sanctum"]:
                f_acc, t_acc = _paint_royal_or_sanctum_trim_ss(mdef["royal"], mdef["sanctum"], pal, seed_base)
                hf_1x = P.alpha_over(hf_1x, f_acc)
                ht_1x = P.alpha_over(ht_1x, t_acc)

            # Build 4 feathered wing layers (folded back/front, airborne spread back/front)
            w_fb_cfg = _pegasus_wing_coords(False, "back")
            w_ff_cfg = _pegasus_wing_coords(False, "front")
            w_ab_cfg = _pegasus_wing_coords(True, "back")
            w_af_cfg = _pegasus_wing_coords(True, "front")

            def make_wing_1x(cfg: dict, sd_off: int) -> np.ndarray:
                hi = P.paint_feathered_wing_ss(
                    MNT_W, MNT_H, MNT_OX, MNT_OY, SS,
                    cfg["root"], cfg["wrist"], cfg["tip"], cfg["primaries"], cfg["secondaries"],
                    covert_rgb=pal["covert"],
                    primary_rgb=pal["prim"],
                    tip_accent_rgb=pal.get("tip"),
                    state_mode=w_mode,
                    bone_rgb=pal.get("bone", (188, 178, 152)),
                    seed=seed_base + sd_off,  # Locked geometric seed across v0..v3 -> IoU >= 0.99!
                )
                return P.downsample_clean_1x(hi, (MNT_W, MNT_H), max_edge_luma=138.0)

            wing_fb = make_wing_1x(w_fb_cfg, 10)
            wing_ff = make_wing_1x(w_ff_cfg, 20)
            wing_ab = make_wing_1x(w_ab_cfg, 30)
            wing_af = make_wing_1x(w_af_cfg, 40)

            # Carve battle-torn wing-injury notches ONLY into the wings (keeping horse head & torso pristine!)
            wing_fb_wd = P.carve_battle_damage_cutouts(wing_fb, undead=is_undead, airborne=False, seed=seed_base + 51)
            wing_ff_wd = P.carve_battle_damage_cutouts(wing_ff, undead=is_undead, airborne=False, seed=seed_base + 53)
            wing_ab_wd = P.carve_battle_damage_cutouts(wing_ab, undead=is_undead, airborne=True, seed=seed_base + 55)
            wing_af_wd = P.carve_battle_damage_cutouts(wing_af, undead=is_undead, airborne=True, seed=seed_base + 57)

            # Assemble final mount layers & enforce exact v4 horse cup fit (arc_cx=0.8, bot=-67.8, rx=54.0, ry=30.5):
            back_1x = P.apply_pedestal_arc_clip(P.alpha_over(wing_fb, hb_1x), o_pt, arc_cx=0.8, arc_bottom_y=-67.8, arc_rx=54.0, arc_ry=30.5)
            back_wd = P.apply_pedestal_arc_clip(P.alpha_over(wing_fb_wd, hb_1x), o_pt, arc_cx=0.8, arc_bottom_y=-67.8, arc_rx=54.0, arc_ry=30.5)
            saddle_1x = hs_1x.copy()
            front_1x = P.apply_pedestal_arc_clip(P.alpha_over(hf_1x, wing_ff), o_pt, arc_cx=0.8, arc_bottom_y=-67.8, arc_rx=54.0, arc_ry=30.5)
            front_wd = P.apply_pedestal_arc_clip(P.alpha_over(hf_1x, wing_ff_wd), o_pt, arc_cx=0.8, arc_bottom_y=-67.8, arc_rx=54.0, arc_ry=30.5)
            tack_1x = ht_1x.copy()

            aback_1x = P.apply_pedestal_arc_clip(P.alpha_over(wing_ab, hb_1x), o_pt, arc_cx=0.8, arc_bottom_y=-67.8, arc_rx=54.0, arc_ry=30.5)
            aback_wd = P.apply_pedestal_arc_clip(P.alpha_over(wing_ab_wd, hb_1x), o_pt, arc_cx=0.8, arc_bottom_y=-67.8, arc_rx=54.0, arc_ry=30.5)
            saddle_air_1x = saddle_1x.copy()
            afront_1x = P.apply_pedestal_arc_clip(P.alpha_over(hf_1x, wing_af), o_pt, arc_cx=0.8, arc_bottom_y=-67.8, arc_rx=54.0, arc_ry=30.5)
            afront_wd = P.apply_pedestal_arc_clip(P.alpha_over(hf_1x, wing_af_wd), o_pt, arc_cx=0.8, arc_bottom_y=-67.8, arc_rx=54.0, arc_ry=30.5)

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
                P.trim_sprite_to_entry(saddle_air_1x, o_pt, f"pale_mount_saddle_{mid}{sfx}_air_wingdmg"),
                P.trim_sprite_to_entry(afront_wd, o_pt, f"pale_mount_front_{mid}{sfx}_air_wingdmg"),
            ])

            # Legless ground wreck (_v0.._v3 + base alias on v0)
            wreck_1x = _paint_pegasus_wreck(mdef["src_wreck"], pal, w_mode, is_undead, seed_base + vi)
            wreck_entries.append(P.trim_sprite_to_entry(wreck_1x, (90, 64), f"pale_mount_wreck_{mid}_v{vi}", pad=1))
            if vi == 0:
                wreck_entries.append(P.trim_sprite_to_entry(wreck_1x.copy(), (90, 64), f"pale_mount_wreck_{mid}", pad=1))

            fold_comp = P.alpha_over(P.alpha_over(back_1x, saddle_1x), P.alpha_over(front_1x, tack_1x))
            air_comp = P.alpha_over(P.alpha_over(aback_1x, saddle_air_1x), P.alpha_over(afront_1x, tack_1x))
            v_silhouettes.append(fold_comp)
            if vi == 0:
                first_fold_comp = fold_comp
                first_air_comp = air_comp

            samples[f"{mid}_v{vi}"] = {
                "back": back_1x, "saddle": saddle_1x, "front": front_1x, "tack": tack_1x,
                "aback": aback_1x, "asaddle": saddle_air_1x, "afront": afront_1x,
                "aback_wd": aback_wd, "afront_wd": afront_wd, "wreck": wreck_1x,
            }

            # Left-facing 70x70 inventory icon
            ic70 = P.render_icon_70x70_from_bust(fold_comp, mirror_left=True, collar_badge=False)
            ic_path = staged_dir / "gfx/ui/items/mounts" / f"pale_mount_{mid}{sfx}_70x70.png"
            ic_path.parent.mkdir(parents=True, exist_ok=True)
            ic70.save(ic_path, optimize=True)

            # 10 camp preview cells (172x148 aligned at (80, 74))
            cells_10 = [
                crop_camp_cell(P.alpha_over(back_1x, saddle_1x)),
                crop_camp_cell(P.alpha_over(front_1x, tack_1x)),
                crop_camp_cell(P.alpha_over(back_wd, saddle_1x)),
                crop_camp_cell(P.alpha_over(front_wd, tack_1x)),
                crop_camp_cell(aback_1x),
                crop_camp_cell(saddle_air_1x),
                crop_camp_cell(P.alpha_over(afront_1x, tack_1x)),
                crop_camp_cell(aback_wd),
                crop_camp_cell(saddle_air_1x),
                crop_camp_cell(P.alpha_over(afront_wd, tack_1x)),
            ]
            border_clip = sum(P.audit_camp_cell_bounds(c_im) for c_im in cells_10)
            assert border_clip == 0, f"Camp cell border clip on {mid}{sfx}: {border_clip} px"
            for slot_i, c_im in enumerate(cells_10):
                preview_cells[(vi, mid, slot_i)] = c_im

            # Quantitative audits: pedestal fit, 0% face overlap, wingdmg pixel reduction, 0 spill/white-edge
            ped = P.audit_pedestal_fit(fold_comp, o_pt, arc_cx=0.8, arc_bottom_y=-67.8, arc_rx=54.0, arc_ry=30.5, scan_half_w=28)
            assert ped["tilt_deg"] <= 0.5 and ped["mean_dy"] <= 0.7 and ped["miss"] == 0, f"Pegasus pedestal fail {mid}{sfx}: {ped}"

            front_op = (front_1x[:, :, 3] >= 96) | (afront_1x[:, :, 3] >= 96)
            face_ov = float(np.sum(front_op & face_mask)) / float(face_px)
            assert face_ov == 0.0, f"Pegasus {mid}{sfx} overlaps human rider face: {face_ov:.3f}"

            qf = P.audit_rgba_quality(fold_comp)
            qa = P.audit_rgba_quality(air_comp)
            assert qf["all_spill"] == 0 and qa["all_spill"] == 0
            assert qf["white_edge_px"] == 0 and qa["white_edge_px"] == 0
            assert int(np.sum(wing_af_wd[:, :, 3] >= 128)) < int(np.sum(wing_af[:, :, 3] >= 128)) * 0.94

            audit[f"{mid}{sfx}"] = {
                "pedestal": ped,
                "face_overlap_pct": 0.0,
                "all_spill": qf["all_spill"] + qa["all_spill"],
                "white_edge_px": qf["white_edge_px"] + qa["white_edge_px"],
                "camp_border_clip_px": border_clip,
            }

        ious = [round(P.compute_mask_iou(v_silhouettes[0], v_silhouettes[k]), 4) for k in range(1, 4)]
        assert min(ious) >= 0.97, f"Pegasus {mid} variant IoU < 0.97: {ious}"
        audit[f"{mid}_variant_ious"] = ious

        inj_f = P.paint_injury_slash_overlay(first_fold_comp, undead=is_undead, seed=seed_base + 141)
        inj_a = P.paint_injury_slash_overlay(first_air_comp, undead=is_undead, seed=seed_base + 143)
        mount_entries.append(P.trim_sprite_to_entry(inj_f, o_pt, f"pale_mount_inj_{mid}"))
        mount_entries.append(P.trim_sprite_to_entry(inj_a, o_pt, f"pale_mount_inj_{mid}_air"))

    # Write 4 Camp Preview Sheets: flight_pegasus_v0..v3.png (5 mounts * 10 = 50 cells -> 9 cols x 6 rows = 1548 x 888)
    rows_cnt = math.ceil((len(PEGASUS_SORTED_IDS) * 10) / CAMP_COLS)
    sheet_w, sheet_h = CAMP_COLS * CAMP_CELL_W, rows_cnt * CAMP_CELL_H
    for vi in range(4):
        sheet = Image.new("RGBA", (sheet_w, sheet_h), (0, 0, 0, 0))
        for fam_idx, mid in enumerate(PEGASUS_SORTED_IDS):
            for slot in range(10):
                cidx = fam_idx * 10 + slot
                col = cidx % CAMP_COLS
                row = cidx // CAMP_COLS
                sheet.paste(preview_cells[(vi, mid, slot)], (col * CAMP_CELL_W, row * CAMP_CELL_H))
        sp_out = staged_dir / "gfx/ui/mounts/preview" / f"flight_pegasus_v{vi}.png"
        sp_out.parent.mkdir(parents=True, exist_ok=True)
        sheet.save(sp_out, optimize=True)

    return mount_entries, wreck_entries, audit, samples


# ---------------------------------------------------------------------------
# 4. 3 Existing Horse Bardings Pegasus-Fit (linen_caparison, mail_barding, bone_barding)
# ---------------------------------------------------------------------------

def build_pegasus_horse_barding_fits(staged_dir: Path) -> Tuple[List[dict], dict]:
    """
    Adapt existing v4 horse bardings (`linen_caparison`, `mail_barding`, `bone_barding`, 1 variant each per §8.1.4 E)
    to Pegasus (`_pegasus` suffix) by sculpting tailored wing-root cutouts + reinforced leather/iron/bone shoulder cuffs
    for both folded and `_air` spread wing postures, intact and `_damaged`, plus camp preview PNGs!
    """
    entries: List[dict] = []
    samples: Dict[str, dict] = {}
    o_pt = (MNT_OX, MNT_OY)
    prev_dir = staged_dir / "gfx/ui/mounts/preview"
    prev_dir.mkdir(parents=True, exist_ok=True)

    specs = [
        ("linen_caparison", (132, 92, 56),  "cloth", False),
        ("mail_barding",    (138, 142, 148),"mail",  False),
        ("bone_barding",    (178, 168, 140),"bone",  True),
    ]

    for b_idx, (aid, cuff_rgb, mat, is_bone) in enumerate(specs):
        im_b, m_b = P.load_mod_sprite("pale_mounts_armors", f"pale_marmor_back_{aid}")
        im_bd, m_bd = P.load_mod_sprite("pale_mounts_armors", f"pale_marmor_back_{aid}_damaged")
        im_f, m_f = P.load_mod_sprite("pale_mounts_armors", f"pale_marmor_front_{aid}")
        im_fd, m_fd = P.load_mod_sprite("pale_mounts_armors", f"pale_marmor_front_{aid}_damaged")

        raw_b = P.place_entry_on_world_canvas(im_b, m_b, (MNT_W, MNT_H), o_pt)
        raw_bd = P.place_entry_on_world_canvas(im_bd, m_bd, (MNT_W, MNT_H), o_pt)
        raw_f = P.place_entry_on_world_canvas(im_f, m_f, (MNT_W, MNT_H), o_pt)
        raw_fd = P.place_entry_on_world_canvas(im_fd, m_fd, (MNT_W, MNT_H), o_pt)

        def tailor_wing_cutout(src_b: np.ndarray, src_f: np.ndarray, airborne: bool, dmg: bool) -> Tuple[np.ndarray, np.ndarray]:
            out_b = src_b.copy()
            out_f = src_f.copy()

            # Carve clean elliptical wing-root opening on near shoulder (+2..+18, -26..-8) so Pegasus wing emerges cleanly!
            cut_f = Image.new("L", (MNT_W, MNT_H), 255)
            cfd = ImageDraw.Draw(cut_f)
            wx_c, wy_c = (8, -15) if airborne else (9, -17)
            rx_c, ry_c = (10, 9) if airborne else (9, 8)
            cfd.ellipse([MNT_OX + wx_c - rx_c, MNT_OY - wy_c - ry_c, MNT_OX + wx_c + rx_c, MNT_OY - wy_c + ry_c], fill=0)
            out_f[:, :, 3] = np.minimum(out_f[:, :, 3], np.asarray(cut_f, dtype=np.uint8))

            # Add tailored wing-shoulder reinforced cuff frame around the wing-root cutout at SSx
            W, H = MNT_W * SS, MNT_H * SS
            cmask = Image.new("L", (W, H), 0)
            cd = ImageDraw.Draw(cmask)
            if airborne:
                arc_pts = [(1, -8), (9, -6), (18, -12), (18, -23), (8, -25)]
            else:
                arc_pts = [(2, -10), (11, -9), (19, -16), (17, -25), (7, -26)]
            P.draw_tapered_limb(cd, _poly(arc_pts), [2.1 * SS, 2.3 * SS, 2.3 * SS, 2.1 * SS, 1.9 * SS])
            cuff_hi = P.shade_gouache_layer(np.asarray(cmask, dtype=np.uint8), cuff_rgb, material=mat, seed=5500 + b_idx * 17, outline_px=2)
            cuff_1x = P.downsample_clean_1x(cuff_hi, (MNT_W, MNT_H))
            if dmg:
                cuff_1x = P.carve_battle_damage_cutouts(cuff_1x, undead=is_bone, airborne=airborne, seed=5520 + b_idx)
                # Ensure damaged barding has strictly fewer opaque pixels than intact
                out_b = P.carve_battle_damage_cutouts(out_b, undead=is_bone, airborne=airborne, seed=5530 + b_idx)
                out_f = P.carve_battle_damage_cutouts(out_f, undead=is_bone, airborne=airborne, seed=5540 + b_idx)
            out_f = P.alpha_over(out_f, cuff_1x)
            return out_b, out_f

        b_fold, f_fold = tailor_wing_cutout(raw_b, raw_f, False, False)
        b_fdmg, f_fdmg = tailor_wing_cutout(raw_bd, raw_fd, False, True)
        b_air, f_air = tailor_wing_cutout(raw_b, raw_f, True, False)
        b_admg, f_admg = tailor_wing_cutout(raw_bd, raw_fd, True, True)

        assert int(np.sum(f_fdmg[:, :, 3] >= 128)) < int(np.sum(f_fold[:, :, 3] >= 128))
        assert int(np.sum(f_admg[:, :, 3] >= 128)) < int(np.sum(f_air[:, :, 3] >= 128))

        stem = f"{aid}_pegasus"
        entries.extend([
            P.trim_sprite_to_entry(b_fold, o_pt, f"pale_marmor_back_{stem}"),
            P.trim_sprite_to_entry(f_fold, o_pt, f"pale_marmor_front_{stem}"),
            P.trim_sprite_to_entry(b_fdmg, o_pt, f"pale_marmor_back_{stem}_damaged"),
            P.trim_sprite_to_entry(f_fdmg, o_pt, f"pale_marmor_front_{stem}_damaged"),
            P.trim_sprite_to_entry(b_air, o_pt, f"pale_marmor_back_{stem}_air"),
            P.trim_sprite_to_entry(f_air, o_pt, f"pale_marmor_front_{stem}_air"),
            P.trim_sprite_to_entry(b_admg, o_pt, f"pale_marmor_back_{stem}_damaged_air"),
            P.trim_sprite_to_entry(f_admg, o_pt, f"pale_marmor_front_{stem}_damaged_air"),
        ])

        # Camp preview barding PNGs (`<aid>_pegasus_<side>[_damaged][_air].png` aligned at (80, 74))
        for side, suf, arr_l in [
            ("back", "", b_fold),
            ("front", "", f_fold),
            ("back", "_damaged", b_fdmg),
            ("front", "_damaged", f_fdmg),
            ("back", "_air", b_air),
            ("front", "_air", f_air),
            ("back", "_damaged_air", b_admg),
            ("front", "_damaged_air", f_admg),
        ]:
            cell_im = crop_camp_cell(arr_l)
            assert P.audit_camp_cell_bounds(cell_im) == 0
            cell_im.save(prev_dir / f"{aid}_pegasus_{side}{suf}.png", optimize=True)

        samples[aid] = {
            "b_fold": b_fold, "f_fold": f_fold,
            "b_air": b_air, "f_air": f_air,
            "b_admg": b_admg, "f_admg": f_admg,
        }

    return entries, samples
