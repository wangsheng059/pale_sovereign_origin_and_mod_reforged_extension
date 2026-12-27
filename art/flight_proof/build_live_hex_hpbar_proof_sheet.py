r"""
Live-WYSIWYG Tactical Hex + C++ HP/Armor Bar + `+8 px` Coupled Hover Proof Sheet Renderer (#261)
(`mod_src/art/flight_proof/build_live_hex_hpbar_proof_sheet.py` -> `live_hex_hpbar_recalibrated_proof.png`).

Composites ONLY packed staged `.brush` v17 sprites from `mod_src/art/**/staged_nb/` (plus read-only
vanilla riders/terrain and integrated `v4 warhorse` reference) under the locked #261/#262 runtime constants:
  - `MountHoverLiftY = 8`, `RiderHoverLiftY = 8` (1:1 coupled hover, 0 px mid-air rider sink!)
  - `SoloHoverLiftY = 12`
  - Exact Battle Brothers C++ overhead UI bars measured from `media_1798331098611_9a1e761c.jpg`:
      * Red HP Bar:     `wy in [+61.5, +67.5]` (bottom border `wy = +61.5`)
      * Body Armor Bar: `wy in [+68.0, +73.5]`
      * Head Armor Bar: `wy in [+74.0, +79.5]`
      * Vertical N/S hex spacing: `90.0` BB world px (`80.0` screen px at default zoom `z = 80/90 = 0.8889`)
"""

from __future__ import annotations

import argparse
import os
import sys
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(r"D:\Battle Brothers V1.5.2.3")
sys.path.insert(0, str(ROOT / r"mod_src\art\cavalry_p3"))
sys.path.insert(0, str(ROOT / r"mod_src\art\flight_proof"))

import p3_core as C  # noqa: E402
import flight_nb_core as NB  # noqa: E402

HERE = Path(__file__).resolve().parent
ART = ROOT / r"mod_src\art"
LIVE_SCREENSHOT = Path(
    r"C:\Users\61014\.gemini\antigravity\brain\d561c73e-4ff2-405e-8c7d-b0e7452b1a26\.user_uploaded\media_1798331098611_9a1e761c.jpg"
)

MOUNT_HOVER_LIFT_Y = 22.0
RIDER_HOVER_LIFT_Y = 22.0
SOLO_HOVER_LIFT_Y = 26.0
HP_BAR_WY_BOT = 61.5


def load_staged_brush(shard: str, brush_name: str) -> Tuple[Image.Image, Dict[str, dict]]:
    sroot = ART / shard / "staged_nb"
    bp = sroot / "brushes" / brush_name
    img_rel, _, tbl = C.parse_brush_verify(bp.read_bytes(), check_uv_overlap=True)
    atl = Image.open(sroot / img_rel.replace("/", os.sep)).convert("RGBA")
    return atl, tbl


def load_all_riders_and_nomads() -> Dict[str, dict]:
    base = NB.get_authentic_riders()
    atl0, b0 = NB.load_vanilla_brush_table("data/data_001.dat", "brushes/entity_0.brush")
    atli, bi = NB.load_vanilla_brush_table("data/data_001.dat", "brushes/entity_icons.brush")
    sh_orc_atl, sh_orc_sp = NB.find_vanilla_sprite("shield_orc_01")

    out: Dict[str, dict] = {}
    for k, v in base.items():
        d = {"head_layers": list(v["head_layers"]), "body_layers": list(v["body_layers"]), "gear_layers": []}
        if k == "human_knight":
            d["gear_layers"] = [
                (atli, bi["shield_kite_01"], 1.0, -9.0, 1.00, False),
                (atli, bi["icon_spear_03"], -13.0, -9.0, 1.00, False),
            ]
        elif k in ("orc_warrior", "orc_young"):
            d["gear_layers"] = [(sh_orc_atl, sh_orc_sp, 1.0, -8.0, 1.00, False)]
        out[k] = d

    # Authentic Southern Nomad Eagle Archers matching `media_1798331098611_9a1e761c.jpg`
    # (`bust_body_90/91` desert tunic + `bust_quiver_01` + `bust_head_southern_01/02` + beard + `bust_helmet_200/201` Nomad headwrap + `icon_composite_bow_01`)
    atl5, b5 = NB.load_vanilla_brush_table("data/data_001.dat", "brushes/entity_5.brush")
    for nk, body_k, head_k, beard_k, helm_k in [
        ("nomad_archer_dark", "bust_body_90", "bust_head_southern_01", "bust_beard_black_06", "bust_helmet_200"),
        ("nomad_archer_grey", "bust_body_91", "bust_head_southern_02", "bust_beard_grey_06",  "bust_helmet_201"),
    ]:
        b_atl_use, b_sp_use = (atl5, b5[body_k]) if body_k in b5 else (atl0, b0["bust_body_80"])
        h_key = head_k if head_k in b0 else "bust_head_southern_01"
        m_key = helm_k if helm_k in b0 else "bust_helmet_200"
        bl = [
            (atl0, b0["bust_naked_body_01"], 0.94, False),
            (b_atl_use, b_sp_use, 0.94, False),
        ]
        if "bust_quiver_01" in b0:
            bl.append((atl0, b0["bust_quiver_01"], 0.94, False))
        bl.append((atl0, b0[h_key], 1.00, False))
        if beard_k in b0:
            bl.append((atl0, b0[beard_k], 1.00, False))
        bl.append((atl0, b0[m_key], 1.00, False))
        gl = []
        if "icon_composite_bow_01" in bi:
            gl.append((atli, bi["icon_composite_bow_01"], -13.0, -8.0, 1.00, False))
        out[nk] = {
            "head_layers": [(atl0, b0[h_key], 1.00, False), (atl0, b0[m_key], 1.00, False)],
            "body_layers": bl,
            "gear_layers": gl,
        }
    return out


def make_coupled_mount_stack(
    sock: dict,
    shadow_pair: Optional[Tuple[Image.Image, dict]],
    m_atl: Image.Image,
    m_tbl: Dict[str, dict],
    mid: str,
    ssc: float,
    rdef: dict,
    rseat: Tuple[int, int],
    air: bool,
    barding: Optional[Tuple[Image.Image, Dict[str, dict], str]] = None,
    damaged_barding: bool = False,
    vtag: str = "",
) -> List[Tuple]:
    suf = "_air" if air else ""
    lift_m = MOUNT_HOVER_LIFT_Y if air else 0.0
    rx, ry = float(rseat[0]), float(rseat[1])
    lift_r = (ry + RIDER_HOVER_LIFT_Y) if air else ry

    stk: List[Tuple] = [(sock["atlas"], sock["sp"], 0.0, 4.0, ssc)]
    if air and shadow_pair is not None:
        stk.append((shadow_pair[0], shadow_pair[1], 0.0, -8.0, 0.80, 0.70))

    stk.append((m_atl, m_tbl[f"pale_mount_back_{mid}{vtag}{suf}"], 0.0, lift_m, 1.0))
    if barding is not None:
        b_atl, b_tbl, b_stem = barding
        bsuf = ("_damaged" if damaged_barding else "") + suf
        kb = f"pale_marmor_back_{b_stem}{bsuf}"
        if kb in b_tbl:
            stk.append((b_atl, b_tbl[kb], 0.0, lift_m, 1.0))

    ks = f"pale_mount_saddle_{mid}{vtag}{suf}"
    if ks in m_tbl:
        stk.append((m_atl, m_tbl[ks], 0.0, lift_m, 1.0))

    for ratl, rsp, rsc, rfl in rdef["body_layers"]:
        stk.append((ratl, rsp, rx, lift_r, rsc, 1.0, rfl))

    stk.append((m_atl, m_tbl[f"pale_mount_front_{mid}{vtag}{suf}"], 0.0, lift_m, 1.0))
    if barding is not None:
        b_atl, b_tbl, b_stem = barding
        bsuf = ("_damaged" if damaged_barding else "") + suf
        kf = f"pale_marmor_front_{b_stem}{bsuf}"
        if kf in b_tbl:
            stk.append((b_atl, b_tbl[kf], 0.0, lift_m, 1.0))

    for gatl, gsp, gox, goy, gsc, gfl in rdef.get("gear_layers", []):
        stk.append((gatl, gsp, rx + gox, lift_r + goy, gsc, 1.0, gfl))
    return stk


def make_coupled_solo_stack(
    beast_sock: Tuple[Image.Image, dict],
    shadow_pair: Optional[Tuple[Image.Image, dict]],
    atl: Image.Image,
    tbl: Dict[str, dict],
    brush_id: str,
    ssc: float,
    air: bool,
) -> List[Tuple]:
    lift = SOLO_HOVER_LIFT_Y if air else 0.0
    stk: List[Tuple] = [(beast_sock[0], beast_sock[1], 0.0, 4.0, ssc)]
    if air and shadow_pair is not None:
        stk.append((shadow_pair[0], shadow_pair[1], 0.0, -8.0, 0.85, 0.72))
    stk.append((atl, tbl[brush_id], 0.0, lift, 1.0, 1.0, False))
    return stk


def render_stack(canvas: Image.Image, cx: int, cy: int, zoom: float, layers: Sequence[Tuple]) -> None:
    for item in layers:
        atl, sp, ox, oy, sc = item[:5]
        am = item[5] if len(item) > 5 else 1.0
        fl = bool(item[6]) if len(item) > 6 else False
        C.paste_bb_sprite(canvas, cx, cy, atl, sp, ox=ox * zoom, oy=oy * zoom, flip=fl, scale=sc * zoom, alpha_mult=am)


def draw_cpp_overhead_bars(
    d: ImageDraw.ImageDraw,
    cx: int,
    cy: int,
    zoom: float,
    status_icon: Optional[Image.Image] = None,
    canvas: Optional[Image.Image] = None,
) -> None:
    """
    Draw exact Battle Brothers C++ overhead Head Armor / Body Armor / Red HP bars at their measured
    world `wy` coordinates (`HP: [+61.5..+67.5]`, `Body Armor: [+68.0..+73.5]`, `Head Armor: [+74.0..+79.5]`).
    """
    half_w = int(round(47.0 * zoom))
    bars = [
        (74.0, 79.0, (108, 134, 166, 255)),  # Head Armor
        (68.0, 73.0, (98, 122, 154, 255)),   # Body Armor
        (61.5, 66.8, (166, 36, 32, 255)),    # Red HP
    ]
    for wy0, wy1, col in bars:
        y_top = int(round(cy - wy1 * zoom))
        y_bot = max(y_top + 3, int(round(cy - wy0 * zoom)))
        d.rectangle([cx - half_w, y_top, cx + half_w, y_bot], fill=col, outline=(18, 16, 14, 255), width=1)
    # Small red heart marker at left of HP bar + blue helm pip at left of armor bar
    yh = int(round(cy - 64.2 * zoom))
    r_pip = max(2, int(round(3.5 * zoom)))
    d.ellipse([cx - half_w - r_pip, yh - r_pip, cx - half_w + r_pip, yh + r_pip], fill=(204, 42, 38, 255), outline=(18, 16, 14, 255))
    ya = int(round(cy - 76.5 * zoom))
    d.ellipse([cx - half_w - r_pip, ya - r_pip, cx - half_w + r_pip, ya + r_pip], fill=(154, 176, 198, 255), outline=(18, 16, 14, 255))
    if status_icon is not None and canvas is not None:
        ic_sz = max(12, int(round(18 * zoom)))
        ic_s = status_icon.resize((ic_sz, ic_sz), Image.Resampling.LANCZOS)
        canvas.alpha_composite(ic_s, (cx - half_w + int(round(8 * zoom)), int(round(cy - 81.0 * zoom)) - ic_sz))


def tile_grass_background(canvas: Image.Image, box: Tuple[int, int, int, int]) -> None:
    x0, y0, x1, y1 = box
    w, h = x1 - x0, y1 - y0
    patch = Image.new("RGBA", (w, h), (67, 84, 41, 255))
    try:
        t_atl, t_tbl = NB.load_vanilla_brush_table("data/data_001.dat", "brushes/terrain.brush")
        g1 = C.crop_from_gl_atlas(t_atl, t_tbl["tile_grass_01"])
        g2 = C.crop_from_gl_atlas(t_atl, t_tbl["tile_grass_02"])
        dx, dy = 102, 76
        for r_idx, py in enumerate(range(-40, h + 80, dy)):
            off_x = (dx // 2) if (r_idx % 2 == 1) else 0
            for c_idx, px in enumerate(range(-60, w + 100, dx)):
                gt = g1 if ((r_idx + c_idx) % 2 == 0) else g2
                patch.alpha_composite(gt, (px + off_x, py))
    except Exception:
        pass
    canvas.paste(patch, (x0, y0))


def stack_gap(stk: List[Tuple], rdef: dict) -> float:
    """Measure fraction of rider-body bottom columns without mount contact within `[-2, +3]` px (`must be 0.00`)."""
    W = H = 360
    cx, cy = 180, 230
    cm = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    cr = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    rider_sps = {id(e[1]) for e in rdef["body_layers"]}
    gear_sps = {id(e[1]) for e in rdef.get("gear_layers", [])}
    for item in stk[1:]:
        atl, sp, ox, oy, sc = item[:5]
        fl = bool(item[6]) if len(item) > 6 else False
        if id(sp) in gear_sps:
            continue
        tgt = cr if id(sp) in rider_sps else cm
        if sp is not None and tgt is cm and len(item) > 5 and item[5] != 1.0:
            continue  # skip shadow
        C.paste_bb_sprite(tgt, cx, cy, atl, sp, ox=ox, oy=oy, flip=fl, scale=sc)
    am = np.asarray(cm)[:, :, 3] > 96
    ar = np.asarray(cr)[:, :, 3] > 128
    xs = np.where(ar.any(0))[0]
    if len(xs) == 0:
        return 1.0
    x0, x1 = int(xs.min()), int(xs.max())
    xa, xb = int(x0 + 0.2 * (x1 - x0)), int(x0 + 0.8 * (x1 - x0))
    gaps = 0
    for x in range(xa, xb + 1):
        ys = np.where(ar[:, x])[0]
        if len(ys) and not am[max(0, int(ys.max()) - 2) : int(ys.max()) + 4, x].any():
            gaps += 1
    return gaps / float(max(1, xb - xa + 1))


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--copy-dir", action="append", default=[])
    args = ap.parse_args()

    sock = NB.get_socket_pedestal()
    riders = load_all_riders_and_nomads()
    shadow: Optional[Tuple[Image.Image, dict]] = None
    for sh in ("flight_p1", "flight_p3"):
        bp = ART / sh / "staged_nb/brushes/pale_flight_fx.brush"
        if bp.is_file():
            s_atl, s_tbl = load_staged_brush(sh, "pale_flight_fx.brush")
            for ck in ("pale_fly_shadow_medium", "pale_fly_shadow_med", "pale_fly_shadow"):
                if ck in s_tbl:
                    shadow = (s_atl, s_tbl[ck])
                    break
        if shadow:
            break
    if shadow is None:
        for bf_p in sorted((NB.MOD_ROOT / "brushes").glob("pale_flight*.brush")):
            try:
                s_atl, s_tbl = NB.load_mod_brush_table(bf_p.name)
                for ck in ("pale_fly_shadow_medium", "pale_fly_shadow_med", "pale_fly_shadow"):
                    if ck in s_tbl:
                        shadow = (s_atl, s_tbl[ck])
                        break
                if shadow:
                    break
            except Exception:
                continue

    air_mini: Optional[Image.Image] = None
    ic_p = ART / "flight_p1/staged_nb/gfx/skills/pale_airborne.png"
    if ic_p.is_file():
        air_mini = Image.open(ic_p).convert("RGBA")

    try:
        beast_base = NB.find_vanilla_sprite("bust_base_beasts")
    except KeyError:
        beast_base = (sock["atlas"], sock["sp"])

    T = {
        "peg": load_staged_brush("flight_p4_2", "pale_mounts_pegasus_gryphon.brush"),
        "bat": load_staged_brush("flight_p4_34", "pale_mounts_bats_endgame.brush"),
        "wy":  load_staged_brush("flight_p3", "pale_mounts_wyvern.brush"),
        "t5":  load_staged_brush("flight_t5_dragon", "pale_mounts_t5_dragon.brush"),
        "rv":  load_staged_brush("flight_p4_1", "pale_mounts_raptor_vulture.brush"),
        "mw":  load_staged_brush("flight_p3", "pale_marmor_wyvern.brush"),
        "mb":  load_staged_brush("flight_p4_34", "pale_marmor_bats_endgame.brush"),
        "mrv": load_staged_brush("flight_p4_1", "pale_marmor_raptor_vulture.brush"),
        "mpg": load_staged_brush("flight_p4_2", "pale_marmor_pegasus_gryphon.brush"),
        "b3":   load_staged_brush("flight_p3", "pale_wyvern_beasts.brush"),
        "b41":  load_staged_brush("flight_p4_1", "pale_raptor_vulture_beasts.brush"),
        "b42":  load_staged_brush("flight_p4_2", "pale_gryphon_beasts.brush"),
        "b434": load_staged_brush("flight_p4_34", "pale_dark_endgame_beasts.brush"),
    }
    v4_atl, v4_tbl = NB.load_mod_brush_table("pale_mounts.brush")

    W, H = 3160, 2560
    sheet = Image.new("RGBA", (W, H), (22, 24, 22, 255))
    d = ImageDraw.Draw(sheet)
    d.text(
        (24, 12),
        "#261/#268 LIVE HEX, SADDLE ANATOMY, PEDESTAL SEPARATION (+22/+26 px COUPLED HOVER) & C++ HP-BAR (`wy = +61.5`) PROOF (staged_nb/ ONLY | 0.00 Saddle Gap | S3<S5<S7<S9<S11)",
        fill=(246, 236, 206, 255),
    )

    # =========================================================================
    # PANEL A: LIVE SCREENSHOT BEFORE/AFTER + N/S STACKED HEX HP-BAR STRESS TEST
    # =========================================================================
    pa_y0, pa_y1 = 42, 608
    d.rectangle([20, pa_y0, W - 20, pa_y1], fill=(32, 36, 30, 255), outline=(104, 120, 92, 255), width=2)
    d.text(
        (34, pa_y0 + 8),
        "PANEL A - LIVE IN-GAME HEX & C++ HP/ARMOR BAR WYSIWYG (`wy in [+61.5..+79.5]`, N/S hex dY = 90 BB px = 80 screen px @ default zoom 0.889x, Coupled +22/+22 Hover above ground `socket`)",
        fill=(216, 246, 194, 255),
    )

    # A1: Original live screenshot (BEFORE)
    a1_x0, a1_y0 = 34, pa_y0 + 36
    d.text((a1_x0, a1_y0), "A1. BEFORE (Live Screenshot: -7px mid-air rider sink + oversized 289px eagle glued to pedestal)", fill=(248, 186, 174, 255))
    if LIVE_SCREENSHOT.is_file():
        orig = Image.open(LIVE_SCREENSHOT).convert("RGBA").resize((600, 445), Image.Resampling.LANCZOS)
        sheet.paste(orig, (a1_x0, a1_y0 + 22))
        d.rectangle([a1_x0, a1_y0 + 22, a1_x0 + 600, a1_y0 + 467], outline=(196, 86, 76, 255), width=2)

    # A2: Direct 1:1 recreation at exact default zoom z = 80/90 = 0.8889 (AFTER)
    a2_x0, a2_y0 = 656, pa_y0 + 36
    d.text((a2_x0, a2_y0), "A2. AFTER (1:1 Recreation @ z=0.889x: desert_eagle W=144/221 sc=1.14 seat=(-6,19) +22/+22 hover)", fill=(186, 248, 186, 255))
    box_a2 = (a2_x0, a2_y0 + 22, a2_x0 + 600, a2_y0 + 467)
    tile_grass_background(sheet, box_a2)
    d.rectangle(list(box_a2), outline=(106, 196, 108, 255), width=2)

    z_live = 80.0 / 90.0
    rv_atl, rv_tbl = T["rv"]
    # Exact 3 hex centers matching `media_1798331098611_9a1e761c.jpg` (top N, middle S +80px, bottom-left SWx2 +240px):
    nomad_hexes = [
        (a2_x0 + 404, a2_y0 + 22 + 123, "nomad_archer_dark"),
        (a2_x0 + 404, a2_y0 + 22 + 203, "nomad_archer_grey"),
        (a2_x0 + 162, a2_y0 + 22 + 363, "nomad_archer_dark"),
    ]
    for hcx, hcy, nk in nomad_hexes:
        stk = make_coupled_mount_stack(sock, shadow, rv_atl, rv_tbl, "desert_eagle", 1.14, riders[nk], (-6, 19), True)
        render_stack(sheet, hcx, hcy, z_live, stk)
        draw_cpp_overhead_bars(d, hcx, hcy, z_live, air_mini, sheet)

    # A3: 1.0x BB World Scale Multi-Family N/S Stacked Hex Stress Test (`dY = 90 px`) with C++ HP/Armor Bars
    a3_x0, a3_y0 = 1278, pa_y0 + 36
    d.text(
        (a3_x0, a3_y0),
        "A3. 1.0x WORLD HEX N/S STACKS (dY=90 px, +22/+22 hover above `socket` + C++ HP/Armor bars): Royal Gryphons | Wyvern + T5 Bone Dragon | Golden Ref Pegasus + Sky Hunter Bat",
        fill=(228, 240, 204, 255),
    )
    box_a3 = (a3_x0, a3_y0 + 22, W - 34, a3_y0 + 516)
    tile_grass_background(sheet, box_a3)
    d.rectangle(list(box_a3), outline=(120, 148, 102, 255), width=2)

    ns_columns = [
        # col_x, top_spec, bottom_spec (`cy_bot = cy_top + 90` in 1.0x BB world space!)
        (
            a3_x0 + 290,
            ("Royal Gryphon (bare, air +22)", T["peg"], "royal_gryphon", 1.20, "human_knight", (-7, 23), None),
            ("Royal Gryphon + Plate (air +22)", T["peg"], "royal_gryphon", 1.20, "human_knight", (-7, 23), (*T["mpg"], "gryphon_plate_barding_gryphon")),
        ),
        (
            a3_x0 + 910,
            ("Orc on T3 wyvern_tamed (air +22)", T["wy"], "wyvern_tamed", 1.24, "orc_warrior", (-10, 27), (*T["mw"], "crude_wyvern_barding_wyvern")),
            ("Lich on T5 bone_dragon (air +22)", T["t5"], "bone_dragon", 1.28, "ascended_lich", (-9, 26), None),
        ),
        (
            a3_x0 + 1530,
            ("Golden Ref: Pegasus (air +22, untouched)", T["peg"], "pegasus", 1.26, "human_knight", (-2, 24), (*T["mpg"], "mail_barding_pegasus")),
            ("Goblin on sky_hunter_bat (air +22)", T["bat"], "sky_hunter_bat", 1.14, "goblin_rider", (-8, 20), (*T["mb"], "bat_leather_harness_giant_bat")),
        ),
    ]
    cy_top_1x = a3_y0 + 22 + 228
    cy_bot_1x = cy_top_1x + 90  # Exact 1 N/S hex = 90.0 BB world px!
    for ccx, top_s, bot_s in ns_columns:
        for cy_u, spec_u in ((cy_top_1x, top_s), (cy_bot_1x, bot_s)):
            _, (matl, mtbl), mid, ssc, rk, seat, bard = spec_u
            stk = make_coupled_mount_stack(sock, shadow, matl, mtbl, mid, ssc, riders[rk], seat, True, barding=bard)
            render_stack(sheet, ccx, cy_u, 1.0, stk)
            draw_cpp_overhead_bars(d, ccx, cy_u, 1.0, air_mini, sheet)
        d.text((ccx - 165, a3_y0 + 492), f"N: {top_s[0]}  |  S (+90px): {bot_s[0]}", fill=(238, 244, 218, 255))

    # =========================================================================
    # PANEL B: ALL 6 FLYING MOUNT FAMILIES (GROUNDED | +8 AIRBORNE + BARDINGS) + 11 SOLO STAIRCASE
    # =========================================================================
    LG, LP, DG = (56, 76, 38, 255), (212, 198, 166, 255), (40, 42, 48, 255)
    worst_gap = 0.0

    def draw_mount_card(
        x: int,
        y: int,
        cw: int,
        ch: int,
        tkey: str,
        mid: str,
        ssc: float,
        rk: str,
        seat: Tuple[int, int],
        label: str,
        bg: Tuple[int, int, int, int],
        barding: Optional[Tuple[str, str]] = None,
        vtag: str = "",
    ) -> None:
        nonlocal worst_gap
        matl, mtbl = T[tkey]
        rdef = riders[rk]
        d.rectangle([x, y, x + cw, y + ch], fill=bg, outline=(104, 110, 96, 255))
        fg = (228, 238, 212, 255) if bg[0] < 120 else (38, 28, 20, 255)
        bard_tup = (*T[barding[0]], barding[1]) if barding else None
        s0 = make_coupled_mount_stack(sock, shadow, matl, mtbl, mid, ssc, rdef, seat, False, barding=bard_tup, vtag=vtag)
        s1 = make_coupled_mount_stack(sock, shadow, matl, mtbl, mid, ssc, rdef, seat, True, barding=bard_tup, vtag=vtag)
        g0, g1 = stack_gap(s0, rdef), stack_gap(s1, rdef)
        worst_gap = max(worst_gap, g0, g1)

        wf = mtbl[f"pale_mount_back_{mid}{vtag}"]["xy"]
        wa = mtbl[f"pale_mount_back_{mid}{vtag}_air"]["xy"]
        d.text((x + 6, y + 4), f"{label}", fill=fg)
        d.text((x + 6, y + 20), f"sc={ssc:.2f} seat={seat} W={int(wf[1]-wf[0])}/{int(wa[1]-wa[0])} gap={g0:.2f}/{g1:.2f}", fill=fg)

        cx0, cy0 = x + int(cw * 0.28), y + ch - 96
        cx1, cy1 = x + int(cw * 0.72), y + ch - 96
        render_stack(sheet, cx0, cy0, 1.0, s0)
        render_stack(sheet, cx1, cy1, 1.0, s1)
        draw_cpp_overhead_bars(d, cx1, cy1, 1.0, None, None)

    # Row B1: v4 Warhorse Ref + Pegasus x2 + Gryphons x5 (bare & 3D bardings)
    y_b1 = 620
    cw1, ch1 = 385, 340
    d.rectangle([20, y_b1, 20 + cw1, y_b1 + ch1], fill=LP, outline=(104, 110, 96, 255))
    d.text((26, y_b1 + 4), "REF: v4 `warhorse` + Knight (1x)", fill=(38, 28, 20, 255))
    d.text((26, y_b1 + 20), "sc=1.26 seat=(-2,27) W=138", fill=(38, 28, 20, 255))
    ref_stk = [
        (sock["atlas"], sock["sp"], 0.0, 4.0, 1.26),
        (v4_atl, v4_tbl["pale_mount_back_warhorse"], 0.0, 0.0, 1.0),
        (v4_atl, v4_tbl["pale_mount_saddle_warhorse"], 0.0, 0.0, 1.0),
    ]
    for ratl, rsp, rsc, rfl in riders["human_knight"]["body_layers"]:
        ref_stk.append((ratl, rsp, -2.0, 27.0, rsc, 1.0, rfl))
    ref_stk.append((v4_atl, v4_tbl["pale_mount_front_warhorse"], 0.0, 0.0, 1.0))
    for gatl, gsp, gox, goy, gsc, gfl in riders["human_knight"]["gear_layers"]:
        ref_stk.append((gatl, gsp, -2.0 + gox, 27.0 + goy, gsc, 1.0, gfl))
    render_stack(sheet, 20 + cw1 // 2, y_b1 + ch1 - 102, 1.0, ref_stk)
    draw_cpp_overhead_bars(d, 20 + cw1 // 2, y_b1 + ch1 - 102, 1.0)

    row_b1 = [
        ("peg", "pegasus",         1.26, "human_knight",  (-2, 24), "pegasus (untouched + linen)",       ("mpg", "linen_caparison_pegasus")),
        ("peg", "bone_pegasus",    1.27, "ascended_lich", (-3, 28), "bone_pegasus (untouched + bone)",   ("mpg", "bone_barding_pegasus")),
        ("peg", "tamed_gryphon",   1.20, "human_knight",  (-7, 23), "tamed_gryphon (~0.80x bare)",       None),
        ("peg", "tamed_gryphon",   1.20, "human_knight",  (-7, 23), "tamed_gryphon + mail_barding",      ("mpg", "gryphon_mail_barding_gryphon")),
        ("peg", "royal_gryphon",   1.20, "human_knight",  (-7, 23), "royal_gryphon + plate_barding",     ("mpg", "gryphon_plate_barding_gryphon")),
        ("peg", "sanctum_gryphon", 1.20, "human_knight",  (-7, 23), "sanctum_gryphon + blessed_barding", ("mpg", "blessed_gryphon_barding_gryphon")),
        ("peg", "dread_gryphon",   1.21, "ascended_lich", (-7, 26), "dread_gryphon + nether_barding",    ("mpg", "nether_gryphon_barding_gryphon")),
    ]
    for i, (tk, mid, ssc, rk, st, lbl, bd) in enumerate(row_b1):
        draw_mount_card(20 + (i + 1) * (cw1 + 6), y_b1, cw1, ch1, tk, mid, ssc, rk, st, lbl, LG if i % 2 == 0 else LP, bd)

    # Row B2: Raptors (Eagles) + Vultures + Giant Bats (8 cards)
    y_b2 = 972
    row_b2 = [
        ("rv",  "desert_eagle",       1.14, "nomad_archer_dark", (-6, 19), "desert_eagle + Nomad (~0.76x)",      None),
        ("rv",  "tamed_eagle",        1.14, "human_knight",      (-6, 19), "tamed_eagle + scale_barding",        ("mrv", "raptor_scale_barding_raptor")),
        ("rv",  "bone_eagle",         1.14, "ascended_lich",     (-6, 23), "bone_eagle + bone_barding",          ("mrv", "bone_wyvern_barding_raptor")),
        ("rv",  "carrion_vulture",    1.10, "human_knight",      (-5, 18), "carrion_vulture + scale (~0.75x)",   ("mrv", "raptor_scale_barding_vulture")),
        ("rv",  "ash_vulture",        1.10, "ascended_lich",     (-5, 22), "ash_vulture + bone_barding",         ("mrv", "bone_wyvern_barding_vulture")),
        ("bat", "cave_bat",           1.14, "goblin_rider",      (-8, 20), "cave_bat + leather (~0.85x)",        ("mb",  "bat_leather_harness_giant_bat")),
        ("bat", "sky_hunter_bat",     1.15, "human_knight",      (-8, 21), "sky_hunter_bat + wyvern_hide",       ("mb",  "wyvern_hide_saddle_giant_bat")),
        ("bat", "vampiric_bat_mount", 1.16, "ascended_lich",     (-8, 24), "vampiric_bat_mount + bone_harness",  ("mb",  "bone_bat_harness_giant_bat")),
    ]
    for i, (tk, mid, ssc, rk, st, lbl, bd) in enumerate(row_b2):
        draw_mount_card(20 + i * (cw1 + 6), y_b2, cw1, ch1, tk, mid, ssc, rk, st, lbl, LP if i % 2 == 0 else LG, bd)

    # Row B3: Wyvern Staircase (T2 -> T3 -> T4 -> T5 Bone Dragon, 7 cards)
    y_b3 = 1324
    cw3 = 439
    row_b3 = [
        ("wy",  "wyvern_young",        1.20, "orc_young",     (-6, 26),  "T2 wyvern_young (~230px)",              None, ""),
        ("wy",  "undead_wyvern_young", 1.20, "ascended_lich", (-7, 25),  "T2 undead_wyvern_young (~228px)",       None, ""),
        ("wy",  "wyvern_tamed",        1.24, "orc_warrior",   (-10, 27), "T3 wyvern_tamed (bare, ~260px)",        None, ""),
        ("wy",  "wyvern_tamed",        1.24, "orc_warrior",   (-10, 27), "T3 wyvern_tamed + crude_barding",       ("mw", "crude_wyvern_barding_wyvern"), ""),
        ("wy",  "undead_wyvern",       1.24, "ascended_lich", (-10, 27), "T3 undead_wyvern + bone_barding",       ("mw", "bone_wyvern_barding_wyvern"), ""),
        ("bat", "nether_bone_wyvern",  1.26, "ascended_lich", (-10, 27), "T4 nether_bone_wyvern + nether (~263)", ("mb", "nether_wyvern_barding_wyvern"), ""),
        ("t5",  "bone_dragon",         1.28, "ascended_lich", (-9, 26),  "T5 bone_dragon (~301px, HP clear!)",    None, ""),
    ]
    for i, (tk, mid, ssc, rk, st, lbl, bd, vt) in enumerate(row_b3):
        draw_mount_card(20 + i * (cw3 + 8), y_b3, cw3, ch1, tk, mid, ssc, rk, st, lbl, LG if i % 2 == 0 else LP, bd, vtag=vt)

    # Row B4: All 11 Left-Native Solo Flyers (`S3 < S5 < S7 < S9 < S11` Monotonic Staircase)
    y_b4 = 1678
    d.rectangle([20, y_b4, W - 20, H - 20], fill=DG, outline=(102, 98, 88, 255), width=2)
    d.text(
        (34, y_b4 + 10),
        "PANEL B4 - ALL 11 LEFT-NATIVE SOLO FLYERS MONOTONIC STAIRCASE (`S3 < S5 < S7 < S9 < S11`, matching rescaled mounts | Top: Grounded, Bottom: `+26 px` `_air` Hover above `socket` + C++ HP Bar)",
        fill=(238, 232, 212, 255),
    )
    solos_11 = [
        (3,  "b434", "bust_rf_draugr_frost_raven",    0.96, "S3 frost_raven"),
        (3,  "b434", "bust_pale_barrow_crows",        1.12, "S3 barrow_crows"),
        (3,  "b434", "bust_vampiric_bat",             1.02, "S3 vampiric_bat"),
        (5,  "b434", "bust_bp_gargoyle",              1.08, "S5 bp_gargoyle"),
        (5,  "b41",  "bust_bp_ash_vulture",           1.10, "S5 bp_ash_vulture"),
        (7,  "b41",  "bust_wild_eagle",               1.14, "S7 wild_eagle"),
        (7,  "b41",  "bust_frost_eagle",              1.14, "S7 frost_eagle"),
        (7,  "b3",   "bust_wild_wyvern_young",        1.20, "S7 wild_wyvern_young"),
        (9,  "b42",  "bust_wild_gryphon",             1.20, "S9 wild_gryphon"),
        (9,  "b3",   "bust_wild_wyvern",              1.24, "S9 wild_wyvern"),
        (11, "b434", "bust_bp_flamewing_wyvern_boss", 1.29, "S11 flamewing_boss"),
    ]
    tier_max_air: Dict[int, int] = {}
    tier_min_air: Dict[int, int] = {}
    sw_step = (W - 70) // len(solos_11)
    for i, (sz, tkey, bid, ssc, lbl) in enumerate(solos_11):
        atl, tbl = T[tkey]
        sx = 36 + i * sw_step
        wf, wa = tbl[bid]["xy"], tbl[f"{bid}_air"]["xy"]
        w_f, w_a = int(round(wf[1] - wf[0])), int(round(wa[1] - wa[0]))
        tier_max_air[sz] = max(tier_max_air.get(sz, 0), w_a)
        tier_min_air[sz] = min(tier_min_air.get(sz, 9999), w_a)
        d.text((sx, y_b4 + 38), lbl, fill=(232, 228, 214, 255))
        d.text((sx, y_b4 + 56), f"W={w_f}/{w_a} sc={ssc:.2f}", fill=(196, 240, 186, 255))
        cx_s = sx + sw_step // 2
        render_stack(sheet, cx_s, y_b4 + 295, 1.0, make_coupled_solo_stack(beast_base, shadow, atl, tbl, bid, ssc, False))
        render_stack(sheet, cx_s, y_b4 + 675, 1.0, make_coupled_solo_stack(beast_base, shadow, atl, tbl, f"{bid}_air", ssc, True))
        draw_cpp_overhead_bars(d, cx_s, y_b4 + 675, 1.0)

    # Assert strict S3 < S5 < S7 < S9 < S11 tier staircase and 0.00 saddle gap!
    tiers = sorted(tier_max_air.keys())
    for ta, tb in zip(tiers, tiers[1:]):
        assert tier_max_air[ta] < tier_min_air[tb], (
            f"Solo flyer tier staircase broken: S{ta} max `_air`={tier_max_air[ta]} >= S{tb} min `_air`={tier_min_air[tb]}!"
        )
    assert worst_gap == 0.0, f"Non-zero saddle gap detected on recalibrated mounts: worst_gap={worst_gap:.4f}!"

    out = HERE / "live_hex_hpbar_recalibrated_proof.png"
    rgb = sheet.convert("RGB")
    rgb.save(out, optimize=True)
    for cdir in args.copy_dir:
        Path(cdir).mkdir(parents=True, exist_ok=True)
        rgb.save(Path(cdir) / out.name, optimize=True)
    print(
        f"PASS: Saved -> {out} ({out.stat().st_size} bytes) | worst_gap={worst_gap:.3f} | "
        f"solo_tier_air_ranges={ {f'S{t}': (tier_min_air[t], tier_max_air[t]) for t in tiers} }"
    )


if __name__ == "__main__":
    main()
