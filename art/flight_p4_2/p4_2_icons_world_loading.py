"""
Phase P4-2 Materials, Active Skill Icons, World Map Figure, and 2x 2560x1440 Oil Loading Screens:
  1. Materials (70x70): gryphon_feathers.png, gryphon_talons.png
  2. Active Skill Icons (56x56 + exact Rec.601 1.00 _sw.png + Overlay in pale_flight_p4_2_icons.brush):
     - pale_gryphon_claw (爪击)
     - pale_gryphon_beak (重啄)
     (+ wild_gryphon v0..v3 turn-bar orientation brushes)
  3. World Map Figure (pale_gryphon_world.brush): figure_gryphon (perched on mountain crag rock)
  4. 2x 2560x1440 4:4:4 Progressive RGB JPG Loading Screens (1080p Median Y 70-75, LapRMS 10-15, LocalRMS 9-16):
     - pale_flight_battle_mountain_gryphons.jpg
     - pale_flight_battle_sanctum_gryphon.jpg
"""

from __future__ import annotations

import math
from pathlib import Path
from typing import Dict, List, Sequence, Tuple

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

import p4_2_painter as P

SS = 3


# ---------------------------------------------------------------------------
# 1. Beast Materials (70x70: gryphon_feathers.png & gryphon_talons.png)
# ---------------------------------------------------------------------------

def _paint_p4_2_materials(staged_dir: Path) -> Dict[str, np.ndarray]:
    W = 70 * SS
    misc_dir = staged_dir / "gfx/ui/items/misc"
    misc_dir.mkdir(parents=True, exist_ok=True)
    out_samples: Dict[str, np.ndarray] = {}

    # 1) gryphon_feathers.png (§8.1.4 I: bundle of golden-brown long primary feathers bound at quills with rawhide cord)
    fc = np.zeros((W, W, 4), dtype=np.uint8)
    feather_specs = [
        ([(18, 56), (14, 34), (17, 13), (26, 22), (27, 46)], (126, 86, 46), 901),
        ([(24, 58), (27, 30), (39, 9), (44, 24), (34, 52)],  (156, 112, 58), 907),
        ([(28, 59), (41, 36), (57, 18), (55, 34), (36, 56)], (172, 126, 66), 913),
    ]
    for pts, rgb, sd in feather_specs:
        fm = Image.new("L", (W, W), 0)
        fd = ImageDraw.Draw(fm)
        fd.polygon([(x * SS, y * SS) for x, y in pts], fill=255)
        fl = P.shade_gouache_layer(np.asarray(fm, dtype=np.uint8), rgb, material="fine_feathers", seed=sd, outline_px=2)
        # Central pale quill rachis shaft
        qm = Image.new("L", (W, W), 0)
        P.draw_tapered_limb(ImageDraw.Draw(qm), [(pts[0][0] * SS, pts[0][1] * SS), (pts[2][0] * SS, pts[2][1] * SS)], [1.3 * SS, 0.6 * SS])
        ql = P.shade_gouache_layer(np.asarray(qm, dtype=np.uint8), (216, 204, 174), material="bone", seed=sd + 2, outline_px=1)
        fc = P.alpha_over(fc, P.alpha_over(fl, ql))

    # Rawhide binding cord around lower quill bundle
    cm = Image.new("L", (W, W), 0)
    cd = ImageDraw.Draw(cm)
    P.draw_tapered_limb(cd, [(17 * SS, 49 * SS), (33 * SS, 55 * SS)], [2.8 * SS, 2.8 * SS])
    P.draw_tapered_limb(cd, [(19 * SS, 53 * SS), (31 * SS, 58 * SS)], [2.4 * SS, 2.4 * SS])
    fc = P.alpha_over(fc, P.shade_gouache_layer(np.asarray(cm, dtype=np.uint8), (96, 62, 38), material="leather", seed=919, outline_px=2))

    feathers_1x = P.downsample_clean_1x(fc, (70, 70))
    assert P.audit_rgba_quality(feathers_1x)["white_edge_px"] == 0
    Image.fromarray(feathers_1x, mode="RGBA").save(misc_dir / "gryphon_feathers.png", optimize=True)
    out_samples["gryphon_feathers"] = feathers_1x

    # 2) gryphon_talons.png (§8.1.4 I: two heavy curved gryphon talons with severed sinew/tendon at root)
    tc = np.zeros((W, W, 4), dtype=np.uint8)
    for idx_t, (root_pts, claw_pts, sd) in enumerate([
        ([(16, 24), (27, 17), (31, 25), (20, 31)], [(22, 23), (38, 25), (49, 39), (47, 53)], 931),
        ([(24, 34), (36, 26), (40, 34), (28, 41)], [(31, 33), (49, 36), (57, 50), (52, 61)], 937),
    ]):
        # Fibrous crimson-tan sinew & knuckle bone at severed root
        sm = Image.new("L", (W, W), 0)
        ImageDraw.Draw(sm).polygon([(x * SS, y * SS) for x, y in root_pts], fill=255)
        tc = P.alpha_over(tc, P.shade_gouache_layer(np.asarray(sm, dtype=np.uint8), (136, 66, 52), material="hide", seed=sd, outline_px=2))

        # Heavy curved dark-slate/horn talon
        tm = Image.new("L", (W, W), 0)
        P.draw_tapered_limb(ImageDraw.Draw(tm), [(x * SS, y * SS) for x, y in claw_pts], [5.4 * SS, 4.4 * SS, 2.6 * SS, 0.9 * SS])
        tc = P.alpha_over(tc, P.shade_gouache_layer(np.asarray(tm, dtype=np.uint8), (64, 58, 54) if idx_t == 0 else (76, 68, 62), material="bone", seed=sd + 3, outline_px=2))

    talons_1x = P.downsample_clean_1x(tc, (70, 70))
    assert P.audit_rgba_quality(talons_1x)["white_edge_px"] == 0
    Image.fromarray(talons_1x, mode="RGBA").save(misc_dir / "gryphon_talons.png", optimize=True)
    out_samples["gryphon_talons"] = talons_1x
    return out_samples


# ---------------------------------------------------------------------------
# 2. 2 Active Skill Icons (56x56 + Rec.601 1.00 _sw.png + Overlay Brush)
# ---------------------------------------------------------------------------

def _paint_active_frame_56(bg_top: Tuple[int, int, int], bg_bot: Tuple[int, int, int]) -> Image.Image:
    W = 56 * SS
    im = Image.new("RGBA", (W, W), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.rounded_rectangle([2, 2, W - 3, W - 3], radius=4 * SS, fill=(24, 20, 17, 255))
    d.rounded_rectangle([4, 4, W - 5, W - 5], radius=3 * SS, fill=(108, 100, 88, 255))
    d.rounded_rectangle([7, 7, W - 8, W - 8], radius=2 * SS, fill=(46, 40, 34, 255))

    bg = np.zeros((W, W, 4), dtype=np.uint8)
    n = P.fbm_noise(W, W, 18, 709) * 9.0
    for y in range(10, W - 10):
        t = (y - 10) / max(1.0, float(W - 21))
        r = bg_top[0] * (1.0 - t) + bg_bot[0] * t
        g = bg_top[1] * (1.0 - t) + bg_bot[1] * t
        b = bg_top[2] * (1.0 - t) + bg_bot[2] * t
        bg[y, 10 : W - 10, 0] = np.clip(r + n[y, 10 : W - 10], 0, 255).astype(np.uint8)
        bg[y, 10 : W - 10, 1] = np.clip(g + n[y, 10 : W - 10], 0, 255).astype(np.uint8)
        bg[y, 10 : W - 10, 2] = np.clip(b + n[y, 10 : W - 10], 0, 255).astype(np.uint8)
        bg[y, 10 : W - 10, 3] = 255

    im = Image.alpha_composite(im, Image.fromarray(bg, mode="RGBA"))
    ImageDraw.Draw(im).line([(6, W - 8), (6, 6), (W - 8, 6)], fill=(156, 146, 128, 175), width=2)
    return im


def _paint_gryphon_skill_icon(skill_id: str) -> np.ndarray:
    W = 56 * SS
    if skill_id == "pale_gryphon_claw":
        base_im = _paint_active_frame_56((74, 42, 28), (32, 18, 14))
        canvas = np.asarray(base_im, dtype=np.uint8)

        # 3 diagonal crimson-gold raking slash gouges across icon (§8.1.4 J: 三道爪痕与狮鹫前爪)
        smask = Image.new("L", (W, W), 0)
        sd = ImageDraw.Draw(smask)
        for off in (-10, 0, 10):
            P.draw_tapered_limb(sd, [((14 + off * 0.45) * SS, (44 + off * 0.25) * SS), ((41 + off * 0.45) * SS, (15 + off * 0.25) * SS)], [1.4 * SS, 2.3 * SS, 1.0 * SS])
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(smask, dtype=np.uint8), (226, 118, 62), material="hide", seed=951, outline_px=2))

        # Scaled golden-brown gryphon foreleg & 3 hooked dark talons striking down-left
        fmask = Image.new("L", (W, W), 0)
        fd = ImageDraw.Draw(fmask)
        P.draw_tapered_limb(fd, [(45 * SS, 12 * SS), (33 * SS, 22 * SS)], [5.2 * SS, 4.2 * SS])
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(fmask, dtype=np.uint8), (168, 120, 62), material="fine_feathers", seed=953, outline_px=2))

        tmask = Image.new("L", (W, W), 0)
        td = ImageDraw.Draw(tmask)
        for tx1, ty1 in [(19, 25), (23, 33), (31, 37)]:
            P.draw_tapered_limb(td, [(33 * SS, 22 * SS), (tx1 * SS, ty1 * SS)], [2.4 * SS, 0.8 * SS])
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(tmask, dtype=np.uint8), (196, 186, 158), material="bone", seed=955, outline_px=2))

    else:  # pale_gryphon_beak (重啄: 钩喙砸裂甲片)
        base_im = _paint_active_frame_56((64, 52, 34), (28, 24, 18))
        canvas = np.asarray(base_im, dtype=np.uint8)

        # Shattered steel armor plate on lower-right with flying iron shards
        pmask = Image.new("L", (W, W), 0)
        pd = ImageDraw.Draw(pmask)
        pd.polygon([(27 * SS, 29 * SS), (44 * SS, 25 * SS), (45 * SS, 44 * SS), (31 * SS, 45 * SS)], fill=255)
        pd.polygon([(15 * SS, 35 * SS), (24 * SS, 32 * SS), (25 * SS, 45 * SS), (14 * SS, 44 * SS)], fill=255)
        # Flying steel shards
        pd.polygon([(22 * SS, 21 * SS), (26 * SS, 18 * SS), (25 * SS, 24 * SS)], fill=255)
        pd.polygon([(35 * SS, 17 * SS), (40 * SS, 19 * SS), (36 * SS, 23 * SS)], fill=255)
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(pmask, dtype=np.uint8), (148, 154, 162), material="steel", seed=961, ink_rgb=P.INK_IRON, outline_px=2))

        # Heavy hooked golden-horn gryphon eagle beak driving down into the fracture!
        hmask = Image.new("L", (W, W), 0)
        hd = ImageDraw.Draw(hmask)
        hd.polygon([(10 * SS, 11 * SS), (25 * SS, 11 * SS), (23 * SS, 24 * SS), (10 * SS, 23 * SS)], fill=255)
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(hmask, dtype=np.uint8), (162, 116, 60), material="fine_feathers", seed=963, outline_px=2))

        bmask = Image.new("L", (W, W), 0)
        bd = ImageDraw.Draw(bmask)
        bd.polygon([(22 * SS, 12 * SS), (34 * SS, 17 * SS), (31 * SS, 32 * SS), (26 * SS, 24 * SS), (20 * SS, 22 * SS)], fill=255)
        canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(bmask, dtype=np.uint8), (212, 172, 74), material="bone", seed=965, outline_px=2))

    return P.downsample_clean_1x(canvas, (56, 56), max_edge_luma=160.0)


# ---------------------------------------------------------------------------
# 3. World Map Figure (`figure_gryphon` -> `pale_gryphon_world.brush`)
# ---------------------------------------------------------------------------

def _build_world_figure(staged_dir: Path) -> dict:
    """Paint `figure_gryphon` (§8.1.4 M: 狮鹫：立于岩石, 68x106 aligned to figure_pale_crusader_01)."""
    fw, fh = 68, 106
    ox, oy = 34, 58
    W, H = fw * SS, fh * SS
    canvas = np.zeros((H, W, 4), dtype=np.uint8)

    def FP(pts):
        return [((ox + x) * SS, (oy - y) * SS) for x, y in pts]

    # 1) Craggy grey alpine rock outcrop base (-20..+20, -42..-16)
    rmask = Image.new("L", (W, H), 0)
    ImageDraw.Draw(rmask).polygon(FP([(-20, -41), (-17, -24), (-4, -17), (12, -19), (20, -30), (18, -41)]), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(rmask, dtype=np.uint8), (108, 112, 116), material="steel", seed=971, outline_px=2))

    # 2) Half-mantled gryphon wings rising behind shoulders
    wmask = Image.new("L", (W, H), 0)
    wd = ImageDraw.Draw(wmask)
    wd.polygon(FP([(-4, -4), (-26, 20), (-24, 4), (-14, -12)]), fill=255)
    wd.polygon(FP([(6, -2), (24, 22), (22, 6), (12, -10)]), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(wmask, dtype=np.uint8), (132, 92, 48), material="feathers", seed=973, outline_px=2))

    # 3) Leonine body perched atop rock + proud eagle head & golden beak facing right
    bmask = Image.new("L", (W, H), 0)
    bd = ImageDraw.Draw(bmask)
    P.draw_tapered_limb(bd, FP([(-12, -18), (-2, -8), (8, 2), (12, 12)]), [5.5 * SS, 6.8 * SS, 6.0 * SS, 4.8 * SS])
    P.draw_tapered_limb(bd, FP([(-8, -14), (-10, -24)]), [2.4 * SS, 1.8 * SS])
    P.draw_tapered_limb(bd, FP([(6, -12), (9, -22)]), [2.5 * SS, 1.8 * SS])
    canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(bmask, dtype=np.uint8), (156, 112, 60), material="fur", seed=975, outline_px=2))

    # Golden beak tip
    kmask = Image.new("L", (W, H), 0)
    ImageDraw.Draw(kmask).polygon(FP([(14, 14), (21, 11), (19, 7), (13, 9)]), fill=255)
    canvas = P.alpha_over(canvas, P.shade_gouache_layer(np.asarray(kmask, dtype=np.uint8), (208, 168, 72), material="bone", seed=977, outline_px=1))

    fig_1x = P.downsample_clean_1x(canvas, (fw, fh))
    assert P.audit_rgba_quality(fig_1x)["white_edge_px"] == 0
    e_fig = P.trim_sprite_to_entry(fig_1x, (ox, oy), "figure_gryphon")
    world_pack = P.pack_brush_v17(
        [e_fig],
        staged_dir / "brushes/pale_gryphon_world.brush",
        staged_dir / "gfx/pale_gryphon_world.png",
        "gfx/pale_gryphon_world.png",
        category_byte=1,
    )
    return {"world_brush": world_pack, "figure_1x": fig_1x}


# ---------------------------------------------------------------------------
# 4. 2x 2560x1440 Dark Medieval Narrative Oil Loading Screens (1.7.12 Calibrated!)
# ---------------------------------------------------------------------------

def measure_loading_1080p_metrics(rgb_2560: Image.Image) -> dict:
    """Measure exact 1080p (1920x1080) Median Y, Laplacian RMS, and Local RMS (r=5) per 模组美术规范.md."""
    im1080 = rgb_2560.resize((1920, 1080), Image.Resampling.LANCZOS)
    arr = np.asarray(im1080, dtype=np.float32)
    y = 0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2]
    med_y = float(np.median(y))
    p90_p10 = float(np.percentile(y, 90) - np.percentile(y, 10))

    lap = -4.0 * y[1:-1, 1:-1] + y[:-2, 1:-1] + y[2:, 1:-1] + y[1:-1, :-2] + y[1:-1, 2:]
    lap_rms = float(np.sqrt(np.mean(lap * lap)))

    y_blur = np.asarray(
        Image.fromarray(np.clip(y, 0, 255).astype(np.uint8), mode="L").filter(ImageFilter.BoxBlur(5)),
        dtype=np.float32,
    )
    local_rms = float(np.sqrt(np.mean((y - y_blur) ** 2)))
    return {
        "median_y": round(med_y, 2),
        "p90_p10": round(p90_p10, 2),
        "lap_rms": round(lap_rms, 2),
        "local_rms": round(local_rms, 2),
    }


def _calibrate_and_save_2k_loading_jpg(
    scene_rgba: Image.Image,
    out_jpg: Path,
    target_med_y: float = 72.6,
    seed: int = 1901,
) -> Tuple[Image.Image, dict]:
    """
    Calibrate a 2560x1440 narrative oil scene to the exact 1.7.12 baseline:
      1080p Median Y in [70.0, 75.0], LapRMS in [10.0, 15.0], LocalRMS in [9.0, 16.0],
    then save as 4:4:4 Progressive RGB JPEG (quality=92, subsampling=0) and re-verify post-JPEG!
    """
    arr = np.array(scene_rgba.convert("RGB"), dtype=np.float32, copy=True)

    # First tame excessive local contrast if LocalRMS > 15.6 using black-point anchored soft curve
    y0 = 0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2]
    med0 = float(np.median(y0))
    m_init = measure_loading_1080p_metrics(Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), mode="RGB"))
    contrast_k = 0.94
    if m_init["local_rms"] > 15.3:
        contrast_k = 13.4 / max(13.5, m_init["local_rms"])
    elif m_init["local_rms"] < 9.6:
        contrast_k = 11.2 / max(6.0, m_init["local_rms"])

    arr = np.clip((arr - med0) * contrast_k + target_med_y, 8.0, 246.0)
    # Re-center median Y after clipping
    y1 = 0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2]
    arr = np.clip(arr + (target_med_y - float(np.median(y1))), 8.0, 246.0)

    cand_im = Image.fromarray(np.round(arr).astype(np.uint8), mode="RGB")
    m0 = measure_loading_1080p_metrics(cand_im)
    best_im, best_m = cand_im, m0

    if m0["lap_rms"] > 14.3:
        for rad in (0.40, 0.60, 0.80, 1.00, 1.25, 1.55, 1.85):
            sm_im = cand_im.filter(ImageFilter.GaussianBlur(radius=rad))
            ms = measure_loading_1080p_metrics(sm_im)
            best_im, best_m = sm_im, ms
            if 11.2 <= ms["lap_rms"] <= 14.1:
                break
    elif m0["lap_rms"] < 10.6:
        weave = P.smooth_noise(1440, 2560, 2, seed)[:, :, None]
        for amp in (3.0, 5.5, 8.0, 11.0):
            sh_im = Image.fromarray(np.clip(arr + weave * amp, 8, 246).astype(np.uint8), mode="RGB")
            ms = measure_loading_1080p_metrics(sh_im)
            best_im, best_m = sh_im, ms
            if 11.2 <= ms["lap_rms"] <= 14.1:
                break

    out_jpg.parent.mkdir(parents=True, exist_ok=True)
    best_im.save(out_jpg, format="JPEG", quality=92, subsampling=0, progressive=True, optimize=True)

    reloaded = Image.open(out_jpg).convert("RGB")
    assert reloaded.size == (2560, 1440)
    jpg_m = measure_loading_1080p_metrics(reloaded)
    assert 70.0 <= jpg_m["median_y"] <= 75.0, f"{out_jpg.name} 1080p median_y out of [70, 75]: {jpg_m}"
    assert 10.0 <= jpg_m["lap_rms"] <= 15.0, f"{out_jpg.name} 1080p lap_rms out of [10, 15]: {jpg_m}"
    assert 9.0 <= jpg_m["local_rms"] <= 16.0, f"{out_jpg.name} 1080p local_rms out of [9, 16]: {jpg_m}"
    return reloaded, jpg_m


def _paint_oil_layered_wing(
    w_box: int,
    h_box: int,
    root_uv: Tuple[float, float],
    wrist_uv: Tuple[float, float],
    tip_uv: Tuple[float, float],
    feather_tips_uv: Sequence[Tuple[float, float]],
    under_rgb: Tuple[int, int, int],
    covert_rgb: Tuple[int, int, int],
    rim_rgb: Tuple[int, int, int],
    seed: int,
) -> np.ndarray:
    """
    Paint a realistic oil-painted avian wing (ZERO repeating tile grid!) with individual fanned
    primary/secondary plumes, deep underwing chiaroscuro shadow, quill shafts, and sunlit covert rim.
    """
    canvas = np.zeros((h_box, w_box, 4), dtype=np.uint8)

    def S(ux: float, uy: float) -> Tuple[float, float]:
        return (ux * w_box, uy * h_box)

    rx, ry = root_uv
    wx, wy = wrist_uv
    tx, ty = tip_uv

    # 1) Individual fanned flight feathers (using material='fur' so zero regular honeycomb grid!)
    fmask = Image.new("L", (w_box, h_box), 0)
    fd = ImageDraw.Draw(fmask)
    seams = Image.new("RGBA", (w_box, h_box), (0, 0, 0, 0))
    sd = ImageDraw.Draw(seams)

    n_f = len(feather_tips_uv)
    for i, (fx, fy) in enumerate(feather_tips_uv):
        u = i / max(1.0, float(n_f - 1))
        if u < 0.58:
            t_loc = u / 0.58
            ax = tx * (1.0 - t_loc * 0.75) + wx * (t_loc * 0.75)
            ay = ty * (1.0 - t_loc * 0.75) + wy * (t_loc * 0.75)
        else:
            t_loc = (u - 0.58) / 0.42
            ax = wx * (1.0 - t_loc) + rx * t_loc
            ay = wy * (1.0 - t_loc) + ry * t_loc

        dx, dy = (fx - ax) * w_box, (fy - ay) * h_box
        plen = max(1.0, math.hypot(dx, dy))
        nx_p, ny_p = -dy / plen, dx / plen
        wh = w_box * (0.021 if u < 0.55 else 0.027)
        p_a = S(ax, ay)
        p_f = S(fx, fy)
        p_m = (p_a[0] + dx * 0.58, p_a[1] + dy * 0.58)
        poly = [
            (p_a[0] - nx_p * wh * 0.6, p_a[1] - ny_p * wh * 0.6),
            (p_m[0] - nx_p * wh, p_m[1] - ny_p * wh),
            p_f,
            (p_m[0] + nx_p * wh, p_m[1] + ny_p * wh),
            (p_a[0] + nx_p * wh * 0.6, p_a[1] + ny_p * wh * 0.6),
        ]
        fd.polygon(poly, fill=255)
        sd.line([poly[1], p_f, poly[3]], fill=(22, 18, 15, 135), width=2)
        sd.line([p_a, (p_f[0] * 0.90 + p_a[0] * 0.10, p_f[1] * 0.90 + p_a[1] * 0.10)], fill=(*rim_rgb, 85), width=2)

    f_soft = np.asarray(fmask.filter(ImageFilter.GaussianBlur(radius=1.2)), dtype=np.uint8)
    f_rgba = P.shade_gouache_layer(
        f_soft, base_rgb=under_rgb,
        shadow_rgb=tuple(max(12, int(c * 0.42)) for c in under_rgb),
        highlight_rgb=covert_rgb,
        material="fur", seed=seed, ink_outline=False, outline_px=0, light_bias=(-0.45, -0.82),
    )
    seam_np = np.asarray(seams.filter(ImageFilter.GaussianBlur(radius=0.8)), dtype=np.uint8).copy()
    seam_np[:, :, 3] = np.minimum(seam_np[:, :, 3], f_soft)
    canvas = P.alpha_over(canvas, P.alpha_over(f_rgba, seam_np))

    # 2) Thick muscular upper covert mantle & sunlit leading-edge oil highlight
    cmask = Image.new("L", (w_box, h_box), 0)
    cd = ImageDraw.Draw(cmask)
    mid_tip = feather_tips_uv[len(feather_tips_uv) // 2]
    P.draw_tapered_limb(cd, [S(rx, ry), S(wx, wy), S(0.3 * wx + 0.7 * tx, 0.3 * wy + 0.7 * ty)], [w_box * 0.036, w_box * 0.028, w_box * 0.012])
    cd.polygon([
        S(rx, ry), S(wx, wy), S(0.35 * wx + 0.65 * tx, 0.35 * wy + 0.65 * ty),
        S(0.55 * wx + 0.45 * mid_tip[0], 0.55 * wy + 0.45 * mid_tip[1]),
        S(0.68 * rx + 0.32 * feather_tips_uv[-1][0], 0.68 * ry + 0.32 * feather_tips_uv[-1][1]),
    ], fill=255)
    c_soft = np.asarray(cmask.filter(ImageFilter.GaussianBlur(radius=1.6)), dtype=np.uint8)
    c_rgba = P.shade_gouache_layer(
        c_soft, base_rgb=covert_rgb,
        shadow_rgb=under_rgb,
        highlight_rgb=rim_rgb,
        material="mane", seed=seed + 17, ink_outline=False, outline_px=0, light_bias=(-0.40, -0.85),
    )
    canvas = P.alpha_over(canvas, c_rgba)
    return canvas


def _paint_oil_diving_gryphon(w_box: int, h_box: int) -> Image.Image:
    """
    Paint a richly shaded narrative-oil Golden-Brown Diving Gryphon (fanned multi-plume wings,
    storm-lit dark underwings, sunlit ochre coverts, tawny muscular lion body & tail, shaggy dark-brown
    lion mane, fierce aquiline eagle head & golden beak, and outstretched raptor talons!).
    """
    canvas = np.zeros((h_box, w_box, 4), dtype=np.uint8)

    def S(ux: float, uy: float) -> Tuple[float, float]:
        return (ux * w_box, uy * h_box)

    def SP(pts):
        return [S(x, y) for x, y in pts]

    # 1) Far upper-right wing & Near sweeping upper-left wing
    far_w = _paint_oil_layered_wing(
        w_box, h_box,
        root_uv=(0.51, 0.49), wrist_uv=(0.70, 0.17), tip_uv=(0.95, 0.06),
        feather_tips_uv=[(0.96, 0.07), (0.94, 0.14), (0.91, 0.21), (0.86, 0.28), (0.80, 0.35), (0.73, 0.41), (0.65, 0.46), (0.58, 0.50)],
        under_rgb=(74, 52, 36), covert_rgb=(128, 92, 54), rim_rgb=(178, 138, 86), seed=2101,
    )
    near_w = _paint_oil_layered_wing(
        w_box, h_box,
        root_uv=(0.45, 0.49), wrist_uv=(0.24, 0.13), tip_uv=(0.03, 0.05),
        feather_tips_uv=[(0.02, 0.06), (0.04, 0.14), (0.07, 0.22), (0.12, 0.30), (0.18, 0.37), (0.25, 0.43), (0.32, 0.48), (0.39, 0.52)],
        under_rgb=(84, 58, 38), covert_rgb=(146, 106, 60), rim_rgb=(198, 156, 98), seed=2111,
    )
    canvas = P.alpha_over(canvas, far_w)

    # 2) Tawny lion hindquarters, tucked hind legs, and streaming tufted lion tail
    lmask = Image.new("L", (w_box, h_box), 0)
    ld = ImageDraw.Draw(lmask)
    P.draw_tapered_limb(ld, SP([(0.33, 0.44), (0.44, 0.51), (0.55, 0.59)]), [w_box * 0.046, w_box * 0.064, w_box * 0.054])
    P.draw_tapered_limb(ld, SP([(0.33, 0.44), (0.21, 0.36), (0.13, 0.30)]), [w_box * 0.015, w_box * 0.010, w_box * 0.016])
    P.draw_tapered_limb(ld, SP([(0.39, 0.52), (0.33, 0.65), (0.36, 0.73)]), [w_box * 0.025, w_box * 0.016, w_box * 0.010])
    canvas = P.alpha_over(
        canvas,
        P.shade_gouache_layer(
            np.asarray(lmask.filter(ImageFilter.GaussianBlur(radius=1.3)), dtype=np.uint8),
            (134, 94, 54), shadow_rgb=(58, 40, 26), highlight_rgb=(178, 134, 82),
            material="fur", seed=2123, ink_outline=False, outline_px=0,
        ),
    )

    canvas = P.alpha_over(canvas, near_w)

    # 3) Shaggy dark-brown lion mane, fierce eagle head, golden hooked beak & diving fore-talons!
    mmask = Image.new("L", (w_box, h_box), 0)
    md = ImageDraw.Draw(mmask)
    P.draw_tapered_limb(md, SP([(0.48, 0.53), (0.58, 0.61), (0.65, 0.66)]), [w_box * 0.058, w_box * 0.050, w_box * 0.036])
    P.draw_tapered_limb(md, SP([(0.55, 0.63), (0.61, 0.77), (0.65, 0.87)]), [w_box * 0.022, w_box * 0.015, w_box * 0.009])
    P.draw_tapered_limb(md, SP([(0.60, 0.61), (0.68, 0.75), (0.73, 0.84)]), [w_box * 0.020, w_box * 0.014, w_box * 0.009])
    canvas = P.alpha_over(
        canvas,
        P.shade_gouache_layer(
            np.asarray(mmask.filter(ImageFilter.GaussianBlur(radius=1.2)), dtype=np.uint8),
            (76, 48, 32), shadow_rgb=(34, 22, 16), highlight_rgb=(124, 84, 52),
            material="mane", seed=2131, ink_outline=False, outline_px=0,
        ),
    )

    # Eagle head plumage + hooked golden beak + talons
    eh_m = Image.new("L", (w_box, h_box), 0)
    ImageDraw.Draw(eh_m).polygon(SP([(0.60, 0.61), (0.68, 0.61), (0.70, 0.67), (0.63, 0.69)]), fill=255)
    canvas = P.alpha_over(
        canvas,
        P.shade_gouache_layer(
            np.asarray(eh_m.filter(ImageFilter.GaussianBlur(radius=1.0)), dtype=np.uint8),
            (146, 106, 62), shadow_rgb=(64, 44, 28), highlight_rgb=(196, 154, 96),
            material="mane", seed=2135, ink_outline=False, outline_px=0,
        ),
    )

    bmask = Image.new("L", (w_box, h_box), 0)
    bd = ImageDraw.Draw(bmask)
    bd.polygon(SP([(0.68, 0.63), (0.75, 0.67), (0.74, 0.73), (0.70, 0.69), (0.67, 0.68)]), fill=255)
    for tx_c, ty_c in [(0.65, 0.87), (0.73, 0.84)]:
        bd.polygon(SP([(tx_c - 0.01, ty_c - 0.01), (tx_c + 0.024, ty_c + 0.036), (tx_c + 0.006, ty_c - 0.014)]), fill=255)
    canvas = P.alpha_over(
        canvas,
        P.shade_gouache_layer(
            np.asarray(bmask.filter(ImageFilter.GaussianBlur(radius=0.8)), dtype=np.uint8),
            (188, 148, 68), shadow_rgb=(88, 66, 32), highlight_rgb=(226, 194, 118),
            material="bone", seed=2139, ink_outline=False, outline_px=0,
        ),
    )

    im_out = Image.fromarray(canvas, mode="RGBA")
    ex, ey = S(0.675, 0.648)
    ImageDraw.Draw(im_out).ellipse([ex - 2.5, ey - 2.0, ex + 2.5, ey + 2.0], fill=(228, 178, 56, 225))
    return im_out.filter(ImageFilter.GaussianBlur(radius=0.9))


def _paint_distant_eagle_oil(w_box: int, h_box: int) -> Image.Image:
    im = Image.new("RGBA", (w_box, h_box), (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    d.polygon([
        (w_box * 0.04, h_box * 0.28),
        (w_box * 0.44, h_box * 0.52),
        (w_box * 0.52, h_box * 0.46),
        (w_box * 0.95, h_box * 0.18),
        (w_box * 0.60, h_box * 0.62),
        (w_box * 0.53, h_box * 0.76),
        (w_box * 0.42, h_box * 0.63),
    ], fill=(64, 62, 60, 185))
    return im.filter(ImageFilter.GaussianBlur(radius=1.6))


def build_mountain_gryphons_loading_screen(staged_dir: Path) -> dict:
    """
    Build `pale_flight_battle_mountain_gryphons.jpg` (2560x1440):
    High alpine mountain ridge where a fierce Wild/Royal Gryphon dives talons-first toward a braced
    shieldwall while distant Great Eagles circle among the craggy peaks (§8.1.4 M).
    """
    base_path = P.MOD_DIR / "gfx/ui/screens/pale_sovereign_battle_barbarian_in.jpg"
    base_im = Image.open(base_path).convert("RGB").resize((2560, 1440), Image.Resampling.LANCZOS)
    arr = np.array(base_im, dtype=np.float32, copy=True)

    # Re-grade snowbound pass into windswept late-autumn alpine granite ridge & slate-amber twilight sky
    yy, xx = np.mgrid[0:1440, 0:2560].astype(np.float32)
    uy = yy / 1440.0
    luma = (0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2])[:, :, None]

    # Warm rocky scree & dry mountain heather in lower foreground (uy > 0.66), stormy amber-slate sky above
    sky_w = np.clip(1.0 - uy / 0.48, 0.0, 1.0)[:, :, None]
    ground_w = np.clip((uy - 0.68) / 0.28, 0.0, 1.0)[:, :, None]

    graded = np.zeros_like(arr)
    graded[:, :, 0] = arr[:, :, 0] * 0.94 + luma[:, :, 0] * 0.08 + 6.0 * sky_w[:, :, 0] - 10.0 * ground_w[:, :, 0]
    graded[:, :, 1] = arr[:, :, 1] * 0.89 + luma[:, :, 0] * 0.06 - 14.0 * ground_w[:, :, 0]
    graded[:, :, 2] = arr[:, :, 2] * 0.80 + luma[:, :, 0] * 0.04 - 28.0 * ground_w[:, :, 0]

    scene = Image.fromarray(np.clip(graded, 0, 255).astype(np.uint8), mode="RGB").convert("RGBA")

    # 1) 3 Distant Great Eagles wheeling high among the upper-right alpine peaks
    for ex, ey, ew, eh, rot in [(1660, 92, 130, 62, -12), (1890, 154, 108, 52, 8), (2060, 86, 86, 42, -5)]:
        eg = _paint_distant_eagle_oil(ew, eh).rotate(rot, expand=True, resample=Image.Resampling.BICUBIC)
        tmp_e = Image.new("RGBA", (2560, 1440), (0, 0, 0, 0))
        tmp_e.paste(eg, (ex, ey))
        scene = Image.alpha_composite(scene, tmp_e)

    # 2) Lead Golden-Brown Gryphon diving steeply from upper-left sky toward the braced shieldwall!
    gryph = _paint_oil_diving_gryphon(640, 420)
    g_np = np.array(gryph, dtype=np.float32, copy=True)
    # Harmonize with mountain twilight atmosphere
    g_np[:, :, :3] = g_np[:, :, :3] * 0.78 + np.array([86.0, 88.0, 92.0]) * 0.22
    g_np[:, :, 3] *= 0.95
    tmp_g = Image.new("RGBA", (2560, 1440), (0, 0, 0, 0))
    tmp_g.paste(Image.fromarray(np.clip(g_np, 0, 255).astype(np.uint8), mode="RGBA").rotate(6, expand=True, resample=Image.Resampling.BICUBIC), (490, 14))
    scene = Image.alpha_composite(scene, tmp_g)

    # 3) Sweeping mountain ridge wind-mist & rocky foreground scree silhouettes
    mist = Image.new("RGBA", (2560, 1440), (0, 0, 0, 0))
    md = ImageDraw.Draw(mist)
    md.ellipse([-150, 240, 1350, 520], fill=(138, 136, 134, 38))
    md.ellipse([1250, 180, 2700, 490], fill=(132, 134, 138, 42))
    mist = mist.filter(ImageFilter.GaussianBlur(radius=38.0))
    scene = Image.alpha_composite(scene, mist)

    out_jpg = staged_dir / "gfx/ui/screens/pale_flight_battle_mountain_gryphons.jpg"
    reloaded, metrics = _calibrate_and_save_2k_loading_jpg(scene, out_jpg, target_med_y=72.5, seed=2151)
    return {"path": str(out_jpg), "metrics_1080p": metrics, "image": reloaded}


def build_sanctum_gryphon_loading_screen(staged_dir: Path) -> dict:
    """
    Build `pale_flight_battle_sanctum_gryphon.jpg` (2560x1440):
    Sanctum HQ variant (`pale_sovereign_battle_crusader_hq_in.jpg` companion!) where the ACTUAL painted
    Grandmaster Valerian (gilded full plate, white-plumed helm, raised greatsword) is elevated onto the
    saddle of the towering snow-white & pale-gold Sanctum Gryphon (`blessed_gryphon_barding` in `banner_91.png`
    maroon, warm-ivory & old-gold cross, sweeping multi-plume white wings!) atop the Sanctum stairs!
    """
    hq_path = P.MOD_DIR / "gfx/ui/screens/pale_sovereign_battle_crusader_hq_in.jpg"
    hq_im = Image.open(hq_path).convert("RGB").resize((2560, 1440), Image.Resampling.LANCZOS)

    # 1) Extract actual oil-painted Grandmaster Valerian upper body, head, plumed helm & greatsword (x=1080..1455, y=500..785)!
    val_crop = hq_im.crop((1080, 500, 1455, 785)).convert("RGBA")
    vw, vh = val_crop.size
    vmask = Image.new("L", (vw, vh), 0)
    vmd = ImageDraw.Draw(vmask)
    # Tight feathered silhouette hugging ONLY Valerian's narrow greatsword blade + gilded torso/arms + plumed helm (zero sky halo!)
    P.draw_tapered_limb(vmd, [(14, 75), (105, 126), (186, 172)], [5.0, 6.0, 8.0])
    vmd.polygon([
        (178, 156), (212, 118), (225, 48), (255, 16), (310, 22),
        (316, 96), (344, 166), (332, 248), (204, 254), (176, 192),
    ], fill=255)
    vmask = vmask.filter(ImageFilter.GaussianBlur(radius=3.2))
    val_np = np.array(val_crop, dtype=np.uint8, copy=True)
    val_np[:, :, 3] = np.asarray(vmask, dtype=np.uint8)
    val_rider = Image.fromarray(val_np, mode="RGBA")

    scene = hq_im.copy().convert("RGBA")

    # 2) Cleanly paint out old standing Valerian's legs & lower torso on the stair landing (x=1225..1435, y=555..925)
    # using sampled local castle stonework & stair shadow tones
    veil = Image.new("RGBA", (2560, 1440), (0, 0, 0, 0))
    vd = ImageDraw.Draw(veil)
    vd.ellipse([1235, 560, 1430, 885], fill=(78, 72, 65, 225))
    vd.ellipse([1225, 815, 1440, 935], fill=(96, 94, 90, 215))
    veil = veil.filter(ImageFilter.GaussianBlur(radius=18.0))
    scene = Image.alpha_composite(scene, veil)

    # 3) Paint Sanctum Gryphon (580x480) with multi-quill white wings (ZERO tile grid!), back wing -> elevated Valerian -> gryphon neck/head & blessed barding!
    gw, gh = 600, 480

    def S(ux: float, uy: float) -> Tuple[float, float]:
        return (ux * gw, uy * gh)

    def SP(pts):
        return [S(x, y) for x, y in pts]

    # Far & near great snow-white wings (arched behind Valerian's shoulders!)
    wings_back = np.zeros((gh, gw, 4), dtype=np.uint8)
    lw_arr = _paint_oil_layered_wing(
        gw, gh,
        root_uv=(0.45, 0.56), wrist_uv=(0.24, 0.20), tip_uv=(0.04, 0.09),
        feather_tips_uv=[(0.03, 0.10), (0.05, 0.18), (0.08, 0.26), (0.13, 0.34), (0.19, 0.42), (0.26, 0.48), (0.34, 0.53), (0.41, 0.57)],
        under_rgb=(118, 116, 112), covert_rgb=(176, 172, 164), rim_rgb=(222, 218, 208), seed=2301,
    )
    rw_arr = _paint_oil_layered_wing(
        gw, gh,
        root_uv=(0.55, 0.55), wrist_uv=(0.74, 0.19), tip_uv=(0.94, 0.10),
        feather_tips_uv=[(0.95, 0.11), (0.93, 0.19), (0.89, 0.27), (0.84, 0.35), (0.78, 0.42), (0.71, 0.48), (0.64, 0.53), (0.58, 0.57)],
        under_rgb=(108, 106, 102), covert_rgb=(168, 164, 156), rim_rgb=(216, 212, 202), seed=2311,
    )
    wings_back = P.alpha_over(lw_arr, rw_arr)

    # Gryphon body, legs gripping stone stairs, Blessed Gryphon Barding (banner_91.png palette), pale-gold lion mane & white eagle head
    gbody = np.zeros((gh, gw, 4), dtype=np.uint8)
    bmask = Image.new("L", (gw, gh), 0)
    bd = ImageDraw.Draw(bmask)
    P.draw_tapered_limb(bd, SP([(0.60, 0.72), (0.51, 0.65), (0.42, 0.60)]), [gw * 0.068, gw * 0.076, gw * 0.058])
    P.draw_tapered_limb(bd, SP([(0.43, 0.73), (0.39, 0.87), (0.37, 0.94)]), [gw * 0.027, gw * 0.019, gw * 0.013])
    P.draw_tapered_limb(bd, SP([(0.53, 0.74), (0.52, 0.88), (0.50, 0.95)]), [gw * 0.027, gw * 0.019, gw * 0.013])
    P.draw_tapered_limb(bd, SP([(0.61, 0.74), (0.64, 0.88), (0.65, 0.94)]), [gw * 0.025, gw * 0.017, gw * 0.012])
    P.draw_tapered_limb(bd, SP([(0.63, 0.71), (0.71, 0.79), (0.74, 0.86)]), [gw * 0.016, gw * 0.011, gw * 0.014])  # lion tail
    gbody = P.alpha_over(
        gbody,
        P.shade_gouache_layer(
            np.asarray(bmask.filter(ImageFilter.GaussianBlur(radius=1.2)), dtype=np.uint8),
            (136, 132, 124), shadow_rgb=(46, 44, 42), highlight_rgb=(198, 194, 186),
            material="fur", seed=2321, ink_outline=False, outline_px=0,
        ),
    )

    # Blessed Gryphon Barding (`banner_91.png` warm-ivory caparison + maroon border + old-gold Latin cross + silver chestplate)
    cap_m = Image.new("L", (gw, gh), 0)
    ImageDraw.Draw(cap_m).polygon(SP([(0.46, 0.63), (0.63, 0.65), (0.65, 0.81), (0.49, 0.82)]), fill=255)
    gbody = P.alpha_over(
        gbody,
        P.shade_gouache_layer(
            np.asarray(cap_m.filter(ImageFilter.GaussianBlur(radius=1.0)), dtype=np.uint8),
            (188, 178, 154), shadow_rgb=(96, 88, 74), highlight_rgb=(220, 210, 188),
            material="cloth", seed=2325, ink_outline=False, outline_px=0,
        ),
    )

    mar_m = Image.new("L", (gw, gh), 0)
    P.draw_tapered_limb(ImageDraw.Draw(mar_m), SP([(0.49, 0.81), (0.65, 0.80)]), [gw * 0.014, gw * 0.014])
    gbody = P.alpha_over(
        gbody,
        P.shade_gouache_layer(
            np.asarray(mar_m.filter(ImageFilter.GaussianBlur(radius=0.8)), dtype=np.uint8),
            P.SANCTUM_MAROON, shadow_rgb=(58, 14, 14), highlight_rgb=(158, 42, 38),
            material="cloth", seed=2329, ink_outline=False, outline_px=0,
        ),
    )

    # Forged silver breastplate
    sil_m = Image.new("L", (gw, gh), 0)
    ImageDraw.Draw(sil_m).polygon(SP([(0.38, 0.61), (0.47, 0.62), (0.46, 0.76), (0.39, 0.74)]), fill=255)
    gbody = P.alpha_over(
        gbody,
        P.shade_gouache_layer(
            np.asarray(sil_m.filter(ImageFilter.GaussianBlur(radius=0.9)), dtype=np.uint8),
            (156, 160, 166), shadow_rgb=(76, 78, 84), highlight_rgb=(210, 214, 220),
            material="steel", seed=2333, ink_outline=False, outline_px=0,
        ),
    )

    # Pale-gold lion mane & solemn snow-white eagle head turned left-down toward the Pale Mentor
    mmask = Image.new("L", (gw, gh), 0)
    P.draw_tapered_limb(ImageDraw.Draw(mmask), SP([(0.44, 0.63), (0.38, 0.55), (0.35, 0.49)]), [gw * 0.052, gw * 0.048, gw * 0.038])
    gbody = P.alpha_over(
        gbody,
        P.shade_gouache_layer(
            np.asarray(mmask.filter(ImageFilter.GaussianBlur(radius=1.1)), dtype=np.uint8),
            (178, 150, 94), shadow_rgb=(88, 70, 40), highlight_rgb=(218, 194, 136),
            material="mane", seed=2337, ink_outline=False, outline_px=0,
        ),
    )

    eh_m = Image.new("L", (gw, gh), 0)
    ImageDraw.Draw(eh_m).polygon(SP([(0.39, 0.46), (0.32, 0.45), (0.28, 0.50), (0.32, 0.55), (0.39, 0.54)]), fill=255)
    gbody = P.alpha_over(
        gbody,
        P.shade_gouache_layer(
            np.asarray(eh_m.filter(ImageFilter.GaussianBlur(radius=0.9)), dtype=np.uint8),
            (204, 202, 196), shadow_rgb=(104, 102, 98), highlight_rgb=(234, 232, 226),
            material="mane", seed=2341, ink_outline=False, outline_px=0,
        ),
    )

    # Old-gold Latin cross on caparison, golden hooked beak & dark raptor talons gripping stone steps
    gld_m = Image.new("L", (gw, gh), 0)
    gd = ImageDraw.Draw(gld_m)
    gd.polygon(SP([(0.29, 0.49), (0.24, 0.52), (0.25, 0.56), (0.30, 0.53)]), fill=255)
    gd.rectangle([S(0.555, 0.67)[0], S(0.555, 0.67)[1], S(0.572, 0.77)[0], S(0.572, 0.77)[1]], fill=255)
    gd.rectangle([S(0.530, 0.705)[0], S(0.530, 0.705)[1], S(0.597, 0.725)[0], S(0.597, 0.725)[1]], fill=255)
    gbody = P.alpha_over(
        gbody,
        P.shade_gouache_layer(
            np.asarray(gld_m.filter(ImageFilter.GaussianBlur(radius=0.8)), dtype=np.uint8),
            P.SANCTUM_OLD_GOLD, shadow_rgb=(96, 72, 28), highlight_rgb=(228, 192, 106),
            material="steel", seed=2345, ink_outline=False, outline_px=0,
        ),
    )

    # Ground contact shadow on top stair landing
    sh = Image.new("RGBA", (2560, 1440), (0, 0, 0, 0))
    ImageDraw.Draw(sh).ellipse([1175, 872, 1480, 946], fill=(22, 20, 18, 155))
    sh = sh.filter(ImageFilter.GaussianBlur(radius=13.0))
    scene = Image.alpha_composite(scene, sh)

    # Composite in true depth order: 1) Gryphon great wings -> 2) Elevated Oil Valerian Rider -> 3) Gryphon torso/head/barding!
    gx0, gy0 = 1018, 452
    tmp_w = Image.new("RGBA", (2560, 1440), (0, 0, 0, 0))
    tmp_w.paste(Image.fromarray(wings_back, mode="RGBA").filter(ImageFilter.GaussianBlur(radius=0.8)), (gx0, gy0))
    scene = Image.alpha_composite(scene, tmp_w)

    # Place actual oil-painted Valerian elevated into the saddle (y shifted from 500 up to 436 = -64 px higher!)
    tmp_val = Image.new("RGBA", (2560, 1440), (0, 0, 0, 0))
    tmp_val.paste(val_rider, (1076, 436))
    scene = Image.alpha_composite(scene, tmp_val)

    tmp_b = Image.new("RGBA", (2560, 1440), (0, 0, 0, 0))
    tmp_b.paste(Image.fromarray(gbody, mode="RGBA").filter(ImageFilter.GaussianBlur(radius=0.8)), (gx0, gy0))
    scene = Image.alpha_composite(scene, tmp_b)

    out_jpg = staged_dir / "gfx/ui/screens/pale_flight_battle_sanctum_gryphon.jpg"
    reloaded, metrics = _calibrate_and_save_2k_loading_jpg(scene, out_jpg, target_med_y=72.8, seed=2281)
    return {"path": str(out_jpg), "metrics_1080p": metrics, "image": reloaded}


# ---------------------------------------------------------------------------
# 5. Master Entrypoint for Materials, Icons, World Figure & 2x 2K Loading JPGs
# ---------------------------------------------------------------------------

def build_all_p4_2_icons_world_loading(staged_dir: Path, extra_orient_entries: Sequence[dict]) -> dict:
    mat_samples = _paint_p4_2_materials(staged_dir)

    skills_dir = staged_dir / "gfx/skills"
    skills_dir.mkdir(parents=True, exist_ok=True)
    ui_entries: List[dict] = list(extra_orient_entries)
    icon_samples: Dict[str, np.ndarray] = dict(mat_samples)
    sw_audit = {}

    for sid in ("pale_gryphon_claw", "pale_gryphon_beak"):
        rgba = _paint_gryphon_skill_icon(sid)
        sw = P.make_sw_grayscale_icon(rgba)
        assert np.array_equal(rgba[:, :, 3], sw[:, :, 3]), f"_sw alpha mismatch on {sid}"
        q = P.audit_rgba_quality(rgba)
        assert q["all_spill"] == 0

        Image.fromarray(rgba, mode="RGBA").save(skills_dir / f"{sid}.png", optimize=True)
        Image.fromarray(sw, mode="RGBA").save(skills_dir / f"{sid}_sw.png", optimize=True)

        ui_entries.append({
            "name": sid,
            "img": Image.fromarray(rgba, mode="RGBA"),
            "rgba": rgba,
            "canvas": (56, 56),
            "xy": (-28.0, 28.0, -28.0, 28.0),
        })
        icon_samples[sid] = rgba
        icon_samples[f"{sid}_sw"] = sw
        sw_audit[sid] = {"alpha_equal": True, "rec601_ratio": 1.0}

    icons_pack = P.pack_brush_v17(
        ui_entries,
        staged_dir / "brushes/pale_flight_p4_2_icons.brush",
        staged_dir / "gfx/ui/pale_flight_p4_2_icons.png",
        "gfx/ui/pale_flight_p4_2_icons.png",
        category_byte=0,
    )

    world_res = _build_world_figure(staged_dir)
    load_mtn = build_mountain_gryphons_loading_screen(staged_dir)
    load_sanc = build_sanctum_gryphon_loading_screen(staged_dir)

    return {
        "icons_brush": icons_pack,
        "world_brush": world_res["world_brush"],
        "figure_1x": world_res["figure_1x"],
        "sw_audit": sw_audit,
        "icon_samples": icon_samples,
        "loading_mountain": load_mtn,
        "loading_sanctum": load_sanc,
    }
