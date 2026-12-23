"""
Pale Sovereign Cavalry System v4 (3/4 Dual-Eye Overhaul) - High-Res (1024x1024) Variant, Wreck & 3D Armor Extractor.
Generates:
  - All 37 distinct mount variants across 8 families (including upright coiled Serpents) from genuine
    repainted 45-degree 3/4 dual-eye 1024x1024 masters (zero 2D head stretching!).
  - All 15 legless fallen ground wreck decals (7 living + 8 undead; unicorn excluded per spec).
  - All 16 mount armors (including 3 cross-family beast armors individually conformed to wolf, hyena,
    and hellhound contours + 2 serpent armors) extracted directly from pixel-locked hand-painted 3/4
    armored masters with genuine dual eye-openings and asymmetric Alpha-breached battle damage!
"""

import math
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
import p3_core as C

H, W = 1024, 1024


# ───────────────────────── Gouache Sculpting & Grading Helpers ─────────────────────────

def _composite_over(dst_u8, ov_img):
    im = Image.fromarray(dst_u8, "RGBA")
    im.alpha_composite(ov_img)
    return np.array(im, dtype=np.uint8)


def color_grade(rgba_u8, mask_f=None, r_m=1.0, g_m=1.0, b_m=1.0, sat_m=1.0, gamma=1.0, contrast=1.0, add_rgb=(0, 0, 0), spill_mode="green"):
    out = rgba_u8.astype(np.float32).copy()
    rgb = out[:, :, :3]
    luma = 0.299 * rgb[:, :, 0] + 0.587 * rgb[:, :, 1] + 0.114 * rgb[:, :, 2]
    graded = luma[:, :, None] + (rgb - luma[:, :, None]) * sat_m
    graded = np.clip(graded / 255.0, 0.0, 1.0) ** gamma * 255.0
    graded = (graded - 115.0) * contrast + 115.0
    graded[:, :, 0] = graded[:, :, 0] * r_m + add_rgb[0]
    graded[:, :, 1] = graded[:, :, 1] * g_m + add_rgb[1]
    graded[:, :, 2] = graded[:, :, 2] * b_m + add_rgb[2]
    graded = np.clip(graded, 0.0, 255.0)

    if mask_f is not None:
        m = np.clip(mask_f, 0.0, 1.0)[:, :, None]
        out[:, :, :3] = rgb * (1.0 - m) + graded * m
    else:
        out[:, :, :3] = graded
    out = C.enforce_zero_spill(out, spill_mode)
    return np.clip(np.round(out), 0, 255).astype(np.uint8)


def _saddle_mask_v4(family="horse"):
    if family == "serpent":
        pts = [
            (228, 608), (275, 492), (355, 480), (450, 510), (528, 472),
            (548, 575), (512, 745), (365, 790), (228, 745),
        ]
    elif family == "spider":
        pts = [
            (258, 465), (310, 345), (415, 340), (495, 385), (558, 338),
            (582, 460), (542, 695), (370, 718), (255, 665),
        ]
    else:
        # Shared golden v4 saddle envelope across horse, camel, wolf, hyena, boar, hellhound!
        pts = [
            (220, 520), (295, 385), (375, 365), (460, 388), (528, 348),
            (548, 455), (518, 665), (365, 700), (222, 655),
        ]
    return C.soft_mask(C.poly_mask((H, W), pts), blur_r=4.0)


def paint_glowing_eye(rgba_u8, cx, cy, rx, ry, core_rgb, glow_rgb, dark_socket=False):
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    if dark_socket:
        d.ellipse([cx - rx * 1.35, cy - ry * 1.35, cx + rx * 1.35, cy + ry * 1.35], fill=(16, 12, 10, 245))
        d.ellipse([cx - rx * 0.85, cy - ry * 0.85, cx + rx * 0.85, cy + ry * 0.85], fill=(8, 6, 5, 255))
        return _composite_over(rgba_u8, ov.filter(ImageFilter.GaussianBlur(radius=1.0)))
    d.ellipse([cx - rx * 1.65, cy - ry * 1.55, cx + rx * 1.65, cy + ry * 1.55], fill=(18, 14, 12, 205))
    halo = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    hd = ImageDraw.Draw(halo)
    hd.ellipse([cx - rx * 2.0, cy - ry * 1.85, cx + rx * 2.0, cy + ry * 1.85], fill=(*glow_rgb, 135))
    halo = halo.filter(ImageFilter.GaussianBlur(radius=5.0))
    d.ellipse([cx - rx * 1.1, cy - ry * 1.05, cx + rx * 1.1, cy + ry * 1.05], fill=(*glow_rgb, 242))
    d.ellipse([cx - rx * 0.62, cy - ry * 0.62, cx + rx * 0.62, cy + ry * 0.62], fill=(*core_rgb, 255))
    res = _composite_over(rgba_u8, halo)
    return _composite_over(res, ov)


def paint_dual_eyes(rgba_u8, near_xy, far_xy, rx, ry, core_rgb, glow_rgb, dark_socket=False, far_scale=(0.65, 0.88)):
    """Paint both near and far eyes in 3/4 perspective cleanly clipped inside the head silhouette."""
    res = paint_glowing_eye(rgba_u8, near_xy[0], near_xy[1], rx, ry, core_rgb, glow_rgb, dark_socket=dark_socket)
    res = paint_glowing_eye(res, far_xy[0], far_xy[1], max(4.5, rx * far_scale[0]), max(4.5, ry * far_scale[1]), core_rgb, glow_rgb, dark_socket=dark_socket)
    # Clip gently to original head silhouette so far eye never bleeds into green background!
    a_orig = rgba_u8[:, :, 3].astype(np.float32) / 255.0
    out = res.astype(np.float32)
    out[:, :, 3] *= np.clip(a_orig * 1.05, 0.0, 1.0)
    return np.clip(np.round(out), 0, 255).astype(np.uint8)


def paint_subtle_far_eye_glint(rgba_u8, fx, fy):
    """Add a restrained natural catchlight & brow definition on the far eye for crisp 1x readability."""
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    d.ellipse([fx - 9, fy - 11, fx + 7, fy + 11], fill=(24, 16, 12, 165))
    d.ellipse([fx - 4, fy - 5, fx + 4, fy + 5], fill=(66, 44, 30, 180))
    d.ellipse([fx - 3, fy - 4, fx + 1, fy + 0], fill=(212, 198, 178, 175))
    arr = np.array(ov, dtype=np.float32)
    inside = (rgba_u8[:, :, 3] > 140).astype(np.float32)
    arr[:, :, 3] *= inside
    return _composite_over(rgba_u8, Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA"))


def paint_skeletal_rear_shroud_fill(rgba_u8, wf, fill_poly, cloth_rgb=(46, 39, 34), outline_rgb=(22, 17, 14)):
    """Fill the natural pelvic underside cavity on skeletal horses/camels with a tattered dark saddle-shroud drape
    strictly inside the pedestal cup so standing bases achieve 100% continuous rim contact."""
    a_orig = rgba_u8[:, :, 3]
    reg = C.poly_mask((H, W), fill_poly) * wf["cup_mask"]
    gap = (reg > 0.35) & (a_orig < 220)
    if not np.any(gap):
        return rgba_u8
    shroud = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(shroud)
    d.polygon(fill_poly, fill=(*cloth_rgb, 255), outline=(*outline_rgb, 255))
    # Subtle tattered vertical cloth fold shading
    for k in range(5):
        fx = fill_poly[0][0] + 22 + k * 28
        d.line([(fx, fill_poly[0][1] + 10), (fx - 8, fill_poly[3][1] - 10)], fill=(26, 21, 18, 190), width=6)
    s_arr = np.array(shroud, dtype=np.float32)
    s_arr[:, :, 3] *= wf["cup_mask"]
    # Composite shroud BEHIND the existing skeleton bones!
    base = Image.fromarray(np.clip(np.round(s_arr), 0, 255).astype(np.uint8), "RGBA")
    base.alpha_composite(Image.fromarray(rgba_u8, "RGBA"))
    return np.array(base, dtype=np.uint8)


def paint_necrotic_stitches(rgba_u8, lines, thread_rgb=(26, 20, 17), scar_rgb=(64, 52, 46)):
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    for pts in lines:
        d.line(pts, fill=(*scar_rgb, 175), width=11, joint="curve")
        d.line(pts, fill=(18, 13, 11, 235), width=5, joint="curve")
        for i in range(len(pts) - 1):
            x0, y0 = pts[i]
            x1, y1 = pts[i + 1]
            dist = math.hypot(x1 - x0, y1 - y0)
            steps = max(2, int(dist / 22.0))
            nx, ny = -(y1 - y0) / (dist + 1e-6), (x1 - x0) / (dist + 1e-6)
            for s in range(1, steps):
                t = s / float(steps)
                mx, my = x0 + (x1 - x0) * t, y0 + (y1 - y0) * t
                hw = 10.0
                d.line([(mx - nx * hw, my - ny * hw), (mx + nx * hw, my + ny * hw)], fill=(16, 12, 10, 245), width=6)
                d.line([(mx - nx * hw * 0.85, my - ny * hw * 0.85), (mx + nx * hw * 0.85, my + ny * hw * 0.85)], fill=(*thread_rgb, 245), width=3)
    arr = np.array(ov, dtype=np.float32)
    inside = C.erode_bool(rgba_u8[:, :, 3] > 160, radius=4).astype(np.float32)
    arr[:, :, 3] *= C.soft_mask(inside, blur_r=1.5)
    return _composite_over(rgba_u8, Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA"))


def paint_exposed_ribs(rgba_u8, cx, cy, rx, ry, n_ribs=5, tilt_deg=14.0, bone_rgb=(204, 192, 162), cavity_rgb=(24, 18, 16), glow_rgb=None):
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ang = math.radians(tilt_deg)
    ca, sa = math.cos(ang), math.sin(ang)

    cav_layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    dc = ImageDraw.Draw(cav_layer)
    cavity_pts = []
    for k in range(20):
        th = 2.0 * math.pi * k / 20.0
        jit = 1.0 + 0.16 * math.sin(k * 3.1 + 0.6) + 0.08 * math.cos(k * 5.3)
        lx, ly = rx * jit * math.cos(th), ry * jit * math.sin(th)
        cavity_pts.append((cx + lx * ca - ly * sa, cy + lx * sa + ly * ca))
    dc.polygon(cavity_pts, fill=(48, 28, 24, 215))
    inner_pts = [(cx + (px - cx) * 0.80, cy + (py - cy) * 0.78) for px, py in cavity_pts]
    dc.polygon(inner_pts, fill=(*cavity_rgb, 240))
    cav_layer = cav_layer.filter(ImageFilter.GaussianBlur(radius=3.8))
    ov.alpha_composite(cav_layer)

    if glow_rgb is not None:
        gl = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        ImageDraw.Draw(gl).polygon(inner_pts, fill=(*glow_rgb, 185))
        gl = gl.filter(ImageFilter.GaussianBlur(radius=8.0))
        ov.alpha_composite(gl)

    d = ImageDraw.Draw(ov)
    for i in range(n_ribs):
        u = -0.66 + 1.32 * (i / max(1.0, n_ribs - 1.0))
        u_jit = u + 0.04 * math.sin(i * 2.7 + 1.1)
        rb_pts = []
        for s in range(9):
            v = -0.82 + 1.64 * (s / 8.0)
            arch = -0.26 * rx * (1.0 - v * v) + 0.12 * rx * v
            lx = u_jit * rx + arch
            ly = v * ry * math.sqrt(max(0.14, 1.0 - (u_jit * 0.82) ** 2))
            rb_pts.append((cx + lx * ca - ly * sa, cy + lx * sa + ly * ca))
        d.line(rb_pts, fill=(26, 20, 16, 235), width=13, joint="curve")
        shade_k = 0.86 + 0.14 * math.cos(u * 1.4)
        b_col = (int(bone_rgb[0] * shade_k), int(bone_rgb[1] * shade_k), int(bone_rgb[2] * shade_k))
        d.line(rb_pts, fill=(*b_col, 246), width=8, joint="curve")
        hi_rgb = (min(242, b_col[0] + 24), min(236, b_col[1] + 22), min(220, b_col[2] + 18))
        d.line([(px - 1.5, py - 1.5) for px, py in rb_pts[:-1]], fill=(*hi_rgb, 215), width=3, joint="curve")

    arr = np.array(ov, dtype=np.float32)
    inside = C.erode_bool(rgba_u8[:, :, 3] > 170, radius=6).astype(np.float32)
    arr[:, :, 3] *= C.soft_mask(inside, blur_r=1.8)
    return _composite_over(rgba_u8, Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA"))


def paint_dorsal_spines(rgba_u8, spines, base_rgb=(188, 178, 152), tip_rgb=(228, 222, 202), outline_rgb=(24, 18, 14), behind=False):
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    for (bx, by, tx, ty, hw) in spines:
        dx, dy = tx - bx, ty - by
        ln = math.hypot(dx, dy) + 1e-6
        nx, ny = -dy / ln, dx / ln
        mx, my = (bx + tx) * 0.52 - nx * hw * 0.25, (by + ty) * 0.52 - ny * hw * 0.25
        poly = [
            (bx - nx * hw, by - ny * hw),
            (mx - nx * hw * 0.42, my - ny * hw * 0.42),
            (tx, ty),
            (mx + nx * hw * 0.35, my + ny * hw * 0.35),
            (bx + nx * hw, by + ny * hw),
        ]
        d.polygon(poly, fill=(*base_rgb, 255), outline=(*outline_rgb, 255))
        d.line(poly + [poly[0]], fill=(*outline_rgb, 255), width=5, joint="curve")
        d.line([(bx - nx * hw * 0.4, by - ny * hw * 0.4), (mx - nx * hw * 0.15, my - ny * hw * 0.15), (tx, ty)], fill=(*tip_rgb, 235), width=4)
    if behind:
        base_im = ov.copy()
        base_im.alpha_composite(Image.fromarray(rgba_u8, "RGBA"))
        return np.array(base_im, dtype=np.uint8)
    return _composite_over(rgba_u8, ov)


def paint_flames(rgba_u8, tongues, palette="hellfire", clip_inside=False):
    pals = {
        "hellfire": ((48, 14, 10, 220), (195, 42, 16, 235), (242, 128, 24, 245), (255, 224, 118, 250)),
        "soulblue": ((12, 34, 48, 215), (36, 128, 178, 235), (92, 215, 245, 245), (205, 250, 255, 250)),
        "toxic": ((18, 42, 16, 215), (56, 152, 42, 235), (124, 224, 68, 245), (218, 255, 160, 250)),
    }
    c_out, c_mid, c_hi, c_core = pals[palette]
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    for (bx, by, tx, ty, hw) in tongues:
        dx, dy = tx - bx, ty - by
        ln = math.hypot(dx, dy) + 1e-6
        nx, ny = -dy / ln, dx / ln
        def mk_poly(scale_w, scale_l):
            ttx, tty = bx + dx * scale_l, by + dy * scale_l
            mx = bx + dx * scale_l * 0.48 + nx * hw * 0.22
            my = by + dy * scale_l * 0.48 + ny * hw * 0.22
            w0 = hw * scale_w
            return [
                (bx - nx * w0, by - ny * w0),
                (mx - nx * w0 * 0.55, my - ny * w0 * 0.55),
                (ttx, tty),
                (mx + nx * w0 * 0.45, my + ny * w0 * 0.45),
                (bx + nx * w0, by + ny * w0),
            ]
        d.polygon(mk_poly(1.15, 1.04), fill=c_out)
        d.polygon(mk_poly(0.92, 0.98), fill=c_mid)
        d.polygon(mk_poly(0.62, 0.78), fill=c_hi)
        d.polygon(mk_poly(0.32, 0.52), fill=c_core)

    ov = ov.filter(ImageFilter.GaussianBlur(radius=1.1))
    if clip_inside:
        arr = np.array(ov, dtype=np.float32)
        inside = C.erode_bool(rgba_u8[:, :, 3] > 140, radius=3).astype(np.float32)
        arr[:, :, 3] *= C.soft_mask(inside, blur_r=1.5)
        ov = Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA")
    res = _composite_over(rgba_u8, ov)
    if palette != "toxic":
        res = np.clip(C.enforce_zero_spill(res.astype(np.float32), "green"), 0, 255).astype(np.uint8)
    return res


def paint_blood_muzzle_and_scars(rgba_u8, splatters, slashes):
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    for (cx, cy, rx, ry) in splatters:
        d.ellipse([cx - rx, cy - ry, cx + rx, cy + ry], fill=(122, 18, 15, 185))
        d.ellipse([cx - rx * 0.55, cy - ry * 0.55, cx + rx * 0.55, cy + ry * 0.55], fill=(82, 12, 10, 215))
    for (pts, wid) in slashes:
        d.polygon(C.tapered_slash_poly(pts, wid), fill=(118, 22, 18, 220))
        d.polygon(C.tapered_slash_poly(pts, max(2.0, wid * 0.42)), fill=(44, 10, 8, 240))
    ov = ov.filter(ImageFilter.GaussianBlur(radius=1.0))
    arr = np.array(ov, dtype=np.float32)
    inside = (rgba_u8[:, :, 3] > 120).astype(np.float32)
    arr[:, :, 3] *= C.soft_mask(inside, blur_r=1.5)
    return _composite_over(rgba_u8, Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA"))


def paint_saddle_accent(rgba_u8, style="knight_gold"):
    """Apply bespoke visual trim/emblem on the shared v4 saddlecloth & cantle to distinguish tiers cleanly."""
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    if style == "knight_gold":
        cloth_m = C.soft_mask(C.poly_mask((H, W), [(222, 488), (362, 495), (368, 655), (218, 635)]), blur_r=3.0)
        rgba_u8 = color_grade(rgba_u8, cloth_m, r_m=1.45, g_m=0.66, b_m=0.62, sat_m=1.48, contrast=1.08)
        trim = [(222, 622), (295, 638), (365, 646)]
        d.line(trim, fill=(28, 20, 12, 240), width=13)
        d.line(trim, fill=(214, 174, 72, 245), width=7)
        for (rx, ry) in [(328, 412), (355, 444), (508, 398), (522, 362), (255, 616), (322, 628)]:
            d.ellipse([rx - 7, ry - 7, rx + 7, ry + 7], fill=(24, 18, 12, 245))
            d.ellipse([rx - 4, ry - 4, rx + 4, ry + 4], fill=(230, 192, 86, 255))
    elif style == "sanctum_gold":
        cx, cy = 294, 578
        d.rectangle([cx - 8, cy - 32, cx + 8, cy + 32], fill=(32, 24, 14, 235))
        d.rectangle([cx - 24, cy - 9, cx + 24, cy + 8], fill=(32, 24, 14, 235))
        d.rectangle([cx - 5, cy - 28, cx + 5, cy + 28], fill=(235, 198, 94, 250))
        d.rectangle([cx - 20, cy - 6, cx + 20, cy + 5], fill=(235, 198, 94, 250))
        d.line([(222, 622), (364, 645)], fill=(232, 196, 92, 235), width=6)
    elif style == "southern_crimson":
        cloth_m = C.soft_mask(C.poly_mask((H, W), [(222, 490), (364, 495), (368, 655), (218, 635)]), blur_r=3.0)
        rgba_u8 = color_grade(rgba_u8, cloth_m, r_m=1.45, g_m=0.58, b_m=0.52, sat_m=1.55, contrast=1.12)
        d.line([(222, 620), (364, 644)], fill=(30, 20, 12, 245), width=12)
        d.line([(222, 620), (364, 644)], fill=(224, 180, 68, 250), width=6)
        for (rx, ry) in [(258, 565), (296, 576), (334, 588), (506, 425), (522, 362)]:
            d.ellipse([rx - 6, ry - 6, rx + 6, ry + 6], fill=(24, 16, 10, 240))
            d.ellipse([rx - 3.5, ry - 3.5, rx + 3.5, ry + 3.5], fill=(236, 194, 82, 255))
    elif style == "heavy_iron":
        for (rx, ry) in [(328, 412), (355, 444), (508, 398), (522, 362)]:
            d.ellipse([rx - 8, ry - 8, rx + 8, ry + 8], fill=(18, 20, 24, 245))
            d.ellipse([rx - 5, ry - 5, rx + 5, ry + 5], fill=(155, 164, 174, 255))
    return _composite_over(rgba_u8, ov)


def remove_unicorn_horn_v4(unicorn_u8):
    """Cleanly erase front-turned unicorn_v4 spiral gold horn and graft its own painted ear/forelock for Sanctum Warhorse."""
    out = unicorn_u8.copy()
    # 1) Erase entire spiral horn + outer sky tip completely (0 residual pixels)
    horn_poly = [
        (802, 232), (866, 152), (940, 72), (985, 112), (892, 224), (854, 272), (804, 270),
    ]
    hm = C.soft_mask(C.poly_mask((H, W), horn_poly), blur_r=2.0)
    out[:, :, 3] = np.clip(out[:, :, 3].astype(np.float32) * (1.0 - hm), 0, 255).astype(np.uint8)

    # 2) Mirror unicorn's own hand-painted pearl-white left ear (x=722..778, y=132..236) cleanly into right ear slot
    src_im = Image.fromarray(unicorn_u8, "RGBA")
    l_ear = src_im.crop((722, 132, 778, 236)).transpose(Image.Transpose.FLIP_LEFT_RIGHT).resize((50, 106), Image.Resampling.LANCZOS)
    e_arr = np.array(l_ear, dtype=np.float32)
    ey = np.linspace(0.0, 1.0, e_arr.shape[0], dtype=np.float32)[:, None]
    e_arr[:, :, 3] *= (1.0 - C.quintic_smoothstep(0.86, 1.0, ey))
    ear_layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ear_layer.paste(Image.fromarray(np.clip(np.round(e_arr), 0, 255).astype(np.uint8), "RGBA"), (844, 136))
    # Fill inner poll under ear/forelock with soft pearl-white undercoat so zero transparent gaps remain
    d_fill = ImageDraw.Draw(ear_layer)
    d_fill.polygon([(804, 224), (848, 218), (876, 228), (874, 266), (850, 276), (806, 274)], fill=(208, 202, 192, 255))
    # Place grafted right ear + poll undercoat BEHIND existing intact forehead hair so seam is completely hidden
    base_im = ear_layer.copy()
    base_im.alpha_composite(Image.fromarray(out, "RGBA"))
    out = np.array(base_im, dtype=np.uint8)

    # 3) Clone unicorn's own soft pearl-white forelock locks cleanly across the horn root & ear base
    def paste_forelock(dst, crop_box, size_wh, pos_xy, flip_x=False):
        patch = src_im.crop(crop_box)
        if flip_x:
            patch = patch.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
        patch = patch.resize(size_wh, Image.Resampling.LANCZOS)
        f_arr = np.array(patch, dtype=np.float32)
        fh, fw = f_arr.shape[:2]
        fy, fx = np.mgrid[0:fh, 0:fw].astype(np.float32)
        feath = (
            C.quintic_smoothstep(0.0, 12.0, fx) * (1.0 - C.quintic_smoothstep(fw - 12.0, fw, fx))
            * C.quintic_smoothstep(0.0, 12.0, fy) * (1.0 - C.quintic_smoothstep(fh - 12.0, fh, fy))
        )
        f_arr[:, :, 3] *= feath
        ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        ov.paste(Image.fromarray(np.clip(np.round(f_arr), 0, 255).astype(np.uint8), "RGBA"), pos_xy)
        return _composite_over(dst, ov)

    out = paste_forelock(out, (766, 208, 818, 272), (56, 62), (798, 206), flip_x=False)
    out = paste_forelock(out, (766, 208, 818, 272), (52, 56), (834, 208), flip_x=True)
    out = C.remove_small_components(out, min_area=400, alpha_thresh=14)
    return out


# ───────────────────────── All 37 Distinct v4 3/4 Mount Generators ─────────────────────────

def generate_all_34_mounts(bases, wfs):
    """
    bases: dict of warped 1024x1024 v4 3/4 dual-eye masters (already warped onto each family's new pedestal cup):
      warhorse, bone_warhorse, hellfire_destrier, unicorn, nightmare,
      wolf, hyena, boar, camel, bone_camel, spider, hellhound,
      serpent_mount, necroserpent, gilded_necroserpent
    Returns dict[mount_id] -> {rgba, family, wf, blood, spill, rim}
    """
    out = {}
    wh = bases["warhorse"]
    bwh = bases["bone_warhorse"]
    hfd = bases["hellfire_destrier"]
    uni = bases["unicorn"]
    nm = bases["nightmare"]
    wf = bases["wolf"]
    hy = bases["hyena"]
    br = bases["boar"]
    cm = bases["camel"]
    bcm = bases["bone_camel"]
    sp = bases["spider"]
    hh = bases["hellhound"]

    coat_wh = 1.0 - _saddle_mask_v4("horse")
    coat_sp = 1.0 - _saddle_mask_v4("spider")

    # Add natural tattered dark saddle-shroud fill under skeletal horse/camel pelvis cavity for 100% continuous base rim!
    skel_horse_shroud = [(105, 585), (275, 625), (320, 815), (155, 795), (96, 710)]
    bwh_filled = paint_skeletal_rear_shroud_fill(bwh, wfs["horse_skel"], skel_horse_shroud, cloth_rgb=(44, 38, 34))
    hfd_filled = paint_skeletal_rear_shroud_fill(hfd, wfs["horse_skel"], skel_horse_shroud, cloth_rgb=(36, 26, 22))
    skel_camel_shroud = [(100, 585), (275, 625), (320, 820), (155, 800), (92, 715)]
    bcm_filled = paint_skeletal_rear_shroud_fill(bcm, wfs["camel_skel"], skel_camel_shroud, cloth_rgb=(46, 39, 32))

    # Enhance far-eye subtle catchlight on front-turned living bay/dark horses so both eyes pop cleanly at 1x scale!
    wh_eye = paint_subtle_far_eye_glint(wh.copy(), 885, 332)

    # ── HORSE FAMILY (10) ──
    # 1. nag: dusty pale ash-dun lean peasant nag with worn muted saddle
    m_nag = color_grade(wh_eye, coat_wh, r_m=1.18, g_m=1.14, b_m=1.06, sat_m=0.48, gamma=0.90, contrast=0.92, add_rgb=(12, 10, 8))
    m_nag = color_grade(m_nag, _saddle_mask_v4("horse"), r_m=0.94, g_m=0.90, b_m=0.84, sat_m=0.62, gamma=1.02)
    out["nag"] = {"rgba": m_nag, "family": "horse", "wf": wfs["horse"], "blood": "crimson", "spill": "green", "rim": (28, 21, 16)}

    # 2. warhorse: canonical v4 3/4 dark bay warhorse
    out["warhorse"] = {"rgba": wh_eye, "family": "horse", "wf": wfs["horse"], "blood": "crimson", "spill": "green", "rim": (28, 21, 16)}

    # 3. knight_warhorse: obsidian-charcoal destrier + royal crimson/gold gilded knight tack
    m_kwh = color_grade(wh_eye, coat_wh, r_m=0.58, g_m=0.62, b_m=0.70, sat_m=0.35, gamma=1.16, contrast=1.24, add_rgb=(2, 3, 6))
    m_kwh = paint_saddle_accent(m_kwh, "knight_gold")
    m_kwh = paint_subtle_far_eye_glint(m_kwh, 885, 332)
    out["knight_warhorse"] = {"rgba": m_kwh, "family": "horse", "wf": wfs["horse"], "blood": "crimson", "spill": "green", "rim": (20, 18, 18)}

    # 4. sanctum_warhorse: pearl-white consecrated destrier (unicorn_v4 sans horn + golden Sanctum cross!)
    m_swh = remove_unicorn_horn_v4(uni)
    m_swh = color_grade(m_swh, coat_wh, r_m=1.02, g_m=1.02, b_m=1.00, sat_m=0.78, gamma=0.96, contrast=1.03)
    m_swh = paint_saddle_accent(m_swh, "sanctum_gold")
    out["sanctum_warhorse"] = {"rgba": m_swh, "family": "horse", "wf": wfs["horse"], "blood": "crimson", "spill": "green", "rim": (32, 26, 20)}

    # 5. unicorn: legendary pearl-white spiral-gold horned 3/4 unicorn
    out["unicorn"] = {"rgba": uni.copy(), "family": "horse", "wf": wfs["horse"], "blood": "crimson", "spill": "green", "rim": (30, 24, 18)}

    # 6. bone_nag: weathered ancient parchment skeleton nag, BOTH hollow dark eye sockets, worn tack
    m_bnag = color_grade(bwh_filled, coat_wh, r_m=1.02, g_m=0.97, b_m=0.84, sat_m=0.72, gamma=1.02, contrast=1.04, add_rgb=(2, 1, -2))
    m_bnag = color_grade(m_bnag, _saddle_mask_v4("horse"), r_m=0.90, g_m=0.85, b_m=0.78, sat_m=0.55)
    m_bnag = paint_dual_eyes(m_bnag, (768, 336), (882, 332), 20, 18, (10, 8, 6), (18, 14, 12), dark_socket=True)
    out["bone_nag"] = {"rgba": m_bnag, "family": "horse", "wf": wfs["horse_skel"], "blood": "bone_crack", "spill": "green", "rim": (28, 22, 16)}

    # 7. bone_warhorse: bespoke v4 3/4 skeletal warhorse with dual icy-cyan eye sockets
    out["bone_warhorse"] = {"rgba": bwh_filled.copy(), "family": "horse", "wf": wfs["horse_skel"], "blood": "bone_crack", "spill": "green", "rim": (24, 20, 16)}

    # 8. rotten_warhorse: decaying olive-grey stitched corpse horse + spliced real v4 ribs + dual pale dead eyes!
    m_rwh = color_grade(wh, coat_wh, r_m=0.76, g_m=0.84, b_m=0.72, sat_m=0.45, gamma=1.08, contrast=1.14)
    rib_win = C.soft_mask(C.poly_mask((H, W), [(300, 660), (540, 675), (565, 815), (310, 800)]), blur_r=4.0)
    neck_win = C.soft_mask(C.poly_mask((H, W), [(610, 420), (690, 400), (695, 515), (618, 528)]), blur_r=4.0)
    splice_m = np.clip(np.maximum(rib_win, neck_win), 0.0, 1.0)[:, :, None] * (bwh_filled[:, :, 3:4].astype(np.float32) / 255.0)
    m_rwh_f = m_rwh.astype(np.float32)
    m_rwh_f[:, :, :3] = m_rwh_f[:, :, :3] * (1.0 - splice_m) + bwh_filled[:, :, :3].astype(np.float32) * splice_m
    m_rwh = np.clip(np.round(m_rwh_f), 0, 255).astype(np.uint8)
    m_rwh = paint_necrotic_stitches(m_rwh, [
        [(148, 540), (205, 605), (248, 668)],
        [(565, 595), (632, 650), (688, 695)],
        [(775, 420), (835, 452), (882, 478)],
    ])
    m_rwh = paint_dual_eyes(m_rwh, (754, 336), (885, 332), 14, 12, (205, 212, 194), (138, 146, 128))
    out["rotten_warhorse"] = {"rgba": m_rwh, "family": "horse", "wf": wfs["horse"], "blood": "ichor", "spill": "green", "rim": (24, 22, 18)}

    # 9. hellfire_destrier: bespoke v4 3/4 charred skeleton destrier with dual blazing orange eyes & restrained flames!
    out["hellfire_destrier"] = {"rgba": hfd_filled.copy(), "family": "horse", "wf": wfs["horse_skel"], "blood": "hellfire", "spill": "green", "rim": (24, 14, 12)}

    # 10. nightmare: bespoke v4 3/4 dread nightmare destrier with dual cyan-violet eyes & flames!
    out["nightmare"] = {"rgba": nm.copy(), "family": "horse", "wf": wfs["horse"], "blood": "spectral", "spill": "green", "rim": (18, 16, 24)}

    # ── WOLF FAMILY (7) — v4 3/4 eye coords: near (790, 422), far (882, 420) ──
    # 11. dire_mount_wolf: canonical v4 3/4 wolf
    out["dire_mount_wolf"] = {"rgba": wf.copy(), "family": "wolf", "wf": wfs["wolf"], "blood": "crimson", "spill": "green", "rim": (28, 21, 16)}

    # 12. tamed_direwolf: dark-slate northern direwolf + iron-studded heavy saddle + golden dual eyes
    m_tdw = color_grade(wf, coat_wh, r_m=0.72, g_m=0.76, b_m=0.84, sat_m=0.38, gamma=1.10, contrast=1.22)
    m_tdw = paint_saddle_accent(m_tdw, "heavy_iron")
    m_tdw = paint_dual_eyes(m_tdw, (790, 422), (882, 420), 12, 9, (245, 208, 72), (195, 138, 28))
    out["tamed_direwolf"] = {"rgba": m_tdw, "family": "wolf", "wf": wfs["wolf"], "blood": "crimson", "spill": "green", "rim": (22, 20, 20)}

    # 13. frenzied_direwolf: russet-brindle bristled hackles, dual blazing red eyes, blood-drenched jaws & scars!
    m_fdw = color_grade(wf, coat_wh, r_m=1.08, g_m=0.84, b_m=0.72, sat_m=1.15, gamma=1.08, contrast=1.24)
    m_fdw = paint_dorsal_spines(m_fdw, [
        (560, 392, 535, 336, 14), (602, 368, 580, 308, 15), (645, 344, 632, 286, 14),
        (172, 472, 142, 428, 13), (225, 452, 202, 405, 13),
    ], base_rgb=(66, 44, 34), tip_rgb=(112, 72, 54), outline_rgb=(22, 14, 12), behind=True)
    m_fdw = paint_blood_muzzle_and_scars(
        m_fdw,
        [(858, 558, 36, 24), (892, 538, 24, 18), (642, 622, 28, 18)],
        [([(568, 585), (628, 635), (678, 662)], 12), ([(168, 560), (225, 612)], 11)],
    )
    m_fdw = paint_dual_eyes(m_fdw, (790, 422), (882, 420), 14, 10, (255, 195, 160), (225, 28, 20))
    out["frenzied_direwolf"] = {"rgba": m_fdw, "family": "wolf", "wf": wfs["wolf"], "blood": "crimson", "spill": "green", "rim": (26, 16, 14)}

    # 14. rotten_wolf: sunken olive-grey decaying pelt, exposed ribcage, stitches & dual pale dead eyes!
    m_rwf = color_grade(wf, coat_wh, r_m=0.78, g_m=0.86, b_m=0.74, sat_m=0.45, gamma=1.04, contrast=1.14)
    m_rwf = paint_exposed_ribs(m_rwf, 590, 695, 74, 50, n_ribs=5, tilt_deg=12.0)
    m_rwf = paint_exposed_ribs(m_rwf, 192, 625, 50, 36, n_ribs=3, tilt_deg=-10.0)
    m_rwf = paint_necrotic_stitches(m_rwf, [
        [(138, 540), (195, 590), (255, 640)],
        [(540, 545), (605, 592), (668, 625)],
        [(748, 490), (805, 512)],
    ])
    m_rwf = paint_dual_eyes(m_rwf, (790, 422), (882, 420), 12, 9, (198, 208, 186), (132, 142, 120))
    out["rotten_wolf"] = {"rgba": m_rwf, "family": "wolf", "wf": wfs["wolf"], "blood": "ichor", "spill": "green", "rim": (24, 22, 18)}

    # 15. undead_direwolf: dusty frost-rimed pale corpse grey-blue pelt, frozen dorsal spines & dual glacial-blue eyes!
    m_udw = color_grade(wf, coat_wh, r_m=0.82, g_m=0.94, b_m=1.06, sat_m=0.58, gamma=0.98, contrast=1.18, add_rgb=(-2, 4, 10))
    m_udw = paint_dorsal_spines(m_udw, [
        (568, 392, 548, 338, 12), (612, 365, 598, 308, 13), (656, 342, 650, 290, 12),
    ], base_rgb=(142, 198, 218), tip_rgb=(220, 246, 255), outline_rgb=(20, 38, 48), behind=True)
    m_udw = paint_dual_eyes(m_udw, (790, 422), (882, 420), 14, 10, (225, 252, 255), (84, 212, 250))
    out["undead_direwolf"] = {"rgba": m_udw, "family": "wolf", "wf": wfs["wolf"], "blood": "spectral", "spill": "green", "rim": (16, 28, 34)}

    # 16. frenzied_hellwolf: charred obsidian fur, glowing ember ribs, restrained mane flames & dual orange eyes!
    m_fhw = color_grade(wf, coat_wh, r_m=0.52, g_m=0.46, b_m=0.48, sat_m=0.42, gamma=1.22, contrast=1.34)
    m_fhw = paint_exposed_ribs(m_fhw, 592, 692, 72, 48, n_ribs=4, tilt_deg=14.0, bone_rgb=(128, 104, 92), cavity_rgb=(42, 12, 8), glow_rgb=(238, 86, 22))
    m_fhw = paint_flames(m_fhw, [
        (565, 392, 522, 326, 18), (618, 362, 582, 288, 20), (668, 336, 642, 272, 18),
    ], palette="hellfire", clip_inside=False)
    m_fhw = paint_dual_eyes(m_fhw, (790, 422), (882, 420), 15, 11, (255, 238, 130), (242, 78, 18))
    out["frenzied_hellwolf"] = {"rgba": m_fhw, "family": "wolf", "wf": wfs["wolf"], "blood": "hellfire", "spill": "green", "rim": (24, 14, 12)}

    # 17. hellwolf_king: alpha giant dark-blue silhouette, dorsal bone spines, restrained cyan soulfire & dual ice-cyan eyes!
    m_hwk = color_grade(wf, coat_wh, r_m=0.48, g_m=0.58, b_m=0.72, sat_m=0.55, gamma=1.18, contrast=1.35)
    m_hwk = paint_saddle_accent(m_hwk, "heavy_iron")
    m_hwk = paint_dorsal_spines(m_hwk, [
        (145, 488, 102, 425, 15), (205, 456, 172, 382, 17), (268, 438, 245, 368, 16),
        (555, 395, 522, 318, 18), (608, 365, 582, 280, 19), (660, 338, 646, 260, 18),
    ], base_rgb=(162, 194, 202), tip_rgb=(228, 246, 252), outline_rgb=(12, 24, 30), behind=True)
    m_hwk = paint_flames(m_hwk, [
        (548, 398, 502, 326, 18), (600, 368, 560, 286, 20), (652, 342, 620, 268, 18),
    ], palette="soulblue", clip_inside=False)
    m_hwk = paint_dual_eyes(m_hwk, (790, 422), (882, 420), 15, 12, (230, 255, 255), (72, 214, 255))
    out["hellwolf_king"] = {"rgba": m_hwk, "family": "wolf", "wf": wfs["wolf"], "blood": "spectral", "spill": "green", "rim": (12, 24, 30)}

    # ── HYENA FAMILY (4) — v4 3/4 eye coords: near (788, 424), far (885, 420) ──
    # 18. tamed_hyena: canonical v4 3/4 spotted desert hyena
    out["tamed_hyena"] = {"rgba": hy.copy(), "family": "hyena", "wf": wfs["hyena"], "blood": "crimson", "spill": "green", "rim": (28, 21, 16)}

    # 19. frenzied_hyena: gritty dark-ochre striped hackles, dual blazing red eyes, bloody crushing jaws & scars!
    m_fhy = color_grade(hy, coat_wh, r_m=1.02, g_m=0.84, b_m=0.70, sat_m=1.05, gamma=1.08, contrast=1.24)
    m_fhy = paint_dorsal_spines(m_fhy, [
        (555, 405, 528, 338, 15), (602, 376, 582, 302, 16), (652, 348, 638, 278, 16),
    ], base_rgb=(64, 42, 28), tip_rgb=(112, 68, 44), outline_rgb=(24, 14, 10), behind=True)
    m_fhy = paint_blood_muzzle_and_scars(
        m_fhy,
        [(842, 556, 36, 26), (885, 535, 24, 18), (620, 645, 26, 18)],
        [([(568, 595), (628, 642), (678, 672)], 12), ([(168, 565), (222, 620)], 11)],
    )
    m_fhy = paint_dual_eyes(m_fhy, (788, 424), (885, 420), 14, 11, (255, 198, 155), (228, 28, 18))
    out["frenzied_hyena"] = {"rgba": m_fhy, "family": "hyena", "wf": wfs["hyena"], "blood": "crimson", "spill": "green", "rim": (26, 16, 14)}

    # 20. rotten_hyena: decaying olive-grey hyena + exposed ribs + stitches + dual dead eyes!
    m_rhy = color_grade(hy, coat_wh, r_m=0.76, g_m=0.84, b_m=0.70, sat_m=0.45, gamma=1.06, contrast=1.16)
    m_rhy = paint_exposed_ribs(m_rhy, 596, 692, 72, 48, n_ribs=5, tilt_deg=12.0)
    m_rhy = paint_exposed_ribs(m_rhy, 188, 625, 48, 34, n_ribs=3, tilt_deg=-8.0)
    m_rhy = paint_necrotic_stitches(m_rhy, [
        [(136, 545), (195, 595), (252, 648)],
        [(545, 550), (610, 595), (672, 628)],
        [(748, 495), (805, 515)],
    ])
    m_rhy = paint_dual_eyes(m_rhy, (788, 424), (885, 420), 12, 10, (198, 206, 184), (132, 140, 120))
    out["rotten_hyena"] = {"rgba": m_rhy, "family": "hyena", "wf": wfs["hyena"], "blood": "ichor", "spill": "green", "rim": (24, 22, 18)}

    # 21. frenzied_rotten_hyena: toxic-emerald soulfire rotten hyena + bone ridge spines + dual toxic eyes!
    m_frh = color_grade(hy, coat_wh, r_m=0.60, g_m=0.72, b_m=0.58, sat_m=0.62, gamma=1.14, contrast=1.28)
    m_frh = paint_dorsal_spines(m_frh, [
        (158, 478, 120, 415, 14), (218, 452, 188, 385, 15),
        (572, 392, 544, 318, 16), (626, 362, 608, 286, 17),
    ], base_rgb=(176, 184, 152), tip_rgb=(218, 232, 196), outline_rgb=(18, 24, 16), behind=True)
    m_frh = paint_exposed_ribs(m_frh, 596, 692, 74, 50, n_ribs=5, tilt_deg=12.0, bone_rgb=(186, 196, 166), cavity_rgb=(16, 30, 16), glow_rgb=(98, 220, 62))
    m_frh = paint_flames(m_frh, [
        (582, 388, 548, 318, 16), (636, 358, 610, 286, 17),
    ], palette="toxic", clip_inside=False)
    m_frh = paint_dual_eyes(m_frh, (788, 424), (885, 420), 14, 11, (225, 255, 175), (96, 225, 62))
    out["frenzied_rotten_hyena"] = {"rgba": m_frh, "family": "hyena", "wf": wfs["hyena"], "blood": "ichor", "spill": "none", "rim": (18, 24, 16)}

    # ── BOAR FAMILY (4) — v4 3/4 eye coords: near (755, 474), far (862, 474); tusks (768, 560) & (930, 520) ──
    # 22. war_boar: canonical v4 3/4 war boar
    out["war_boar"] = {"rgba": br.copy(), "family": "boar", "wf": wfs["boar"], "blood": "crimson", "spill": "green", "rim": (28, 21, 16)}

    # 23. ironmane_boar: steel-grey bristling iron-mane spines + bolted iron tusk bands + heavy iron saddle!
    m_imb = color_grade(br, coat_wh, r_m=0.78, g_m=0.84, b_m=0.92, sat_m=0.35, gamma=1.06, contrast=1.24)
    m_imb = paint_saddle_accent(m_imb, "heavy_iron")
    m_imb = paint_dorsal_spines(m_imb, [
        (165, 462, 132, 405, 14), (225, 444, 200, 382, 15),
        (572, 380, 548, 308, 16), (625, 355, 608, 276, 18), (682, 336, 674, 258, 19),
        (738, 338, 742, 266, 18), (792, 354, 804, 290, 15),
    ], base_rgb=(112, 122, 132), tip_rgb=(196, 206, 216), outline_rgb=(20, 22, 26), behind=True)
    ov_tusk = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    dt = ImageDraw.Draw(ov_tusk)
    dt.polygon([(748, 575), (784, 558), (796, 594), (758, 610)], fill=(124, 132, 140, 245), outline=(22, 22, 26, 250))
    dt.polygon([(906, 552), (944, 535), (948, 568), (912, 584)], fill=(124, 132, 140, 245), outline=(22, 22, 26, 250))
    m_imb = _composite_over(m_imb, ov_tusk)
    out["ironmane_boar"] = {"rgba": m_imb, "family": "boar", "wf": wfs["boar"], "blood": "crimson", "spill": "green", "rim": (22, 22, 24)}

    # 24. rotten_boar: decaying olive-grey boar + exposed ribs + stitches + dual dead eyes!
    m_rbr = color_grade(br, coat_wh, r_m=0.76, g_m=0.86, b_m=0.72, sat_m=0.45, gamma=1.06, contrast=1.18)
    m_rbr = paint_exposed_ribs(m_rbr, 595, 692, 74, 48, n_ribs=5, tilt_deg=12.0)
    m_rbr = paint_exposed_ribs(m_rbr, 192, 615, 50, 35, n_ribs=3, tilt_deg=-10.0)
    m_rbr = paint_necrotic_stitches(m_rbr, [
        [(142, 540), (198, 592), (250, 648)],
        [(545, 552), (608, 598), (668, 632)],
        [(715, 510), (765, 530)],
    ])
    m_rbr = paint_dual_eyes(m_rbr, (755, 474), (862, 474), 12, 10, (196, 206, 184), (132, 140, 120))
    out["rotten_boar"] = {"rgba": m_rbr, "family": "boar", "wf": wfs["boar"], "blood": "ichor", "spill": "green", "rim": (24, 22, 18)}

    # 25. ironmane_rotten_boar: rotting dark carcass + jagged iron ridge spikes + dual ice eyes + blood tusks!
    m_irb = color_grade(br, coat_wh, r_m=0.62, g_m=0.72, b_m=0.66, sat_m=0.45, gamma=1.16, contrast=1.30)
    m_irb = paint_dorsal_spines(m_irb, [
        (165, 462, 125, 396, 15), (225, 444, 195, 370, 17),
        (572, 380, 542, 296, 18), (625, 355, 606, 266, 20), (682, 336, 672, 248, 20),
        (738, 338, 742, 256, 18), (792, 354, 806, 282, 15),
    ], base_rgb=(98, 108, 118), tip_rgb=(190, 204, 218), outline_rgb=(18, 20, 24), behind=True)
    m_irb = paint_exposed_ribs(m_irb, 595, 692, 74, 48, n_ribs=5, tilt_deg=12.0, bone_rgb=(190, 186, 168), cavity_rgb=(20, 24, 22), glow_rgb=(72, 188, 215))
    m_irb = paint_necrotic_stitches(m_irb, [[(142, 540), (198, 592), (250, 648)], [(545, 552), (608, 598)]])
    m_irb = paint_blood_muzzle_and_scars(m_irb, [(768, 548, 26, 20), (932, 515, 22, 18)], [])
    m_irb = paint_dual_eyes(m_irb, (755, 474), (862, 474), 14, 11, (220, 252, 255), (76, 204, 246))
    out["ironmane_rotten_boar"] = {"rgba": m_irb, "family": "boar", "wf": wfs["boar"], "blood": "ichor", "spill": "green", "rim": (18, 22, 22)}

    # ── CAMEL FAMILY (4) — v4 3/4 eye coords: near (782, 294), far (895, 290) ──
    # 26. camel: canonical v4 3/4 desert dromedary
    out["camel"] = {"rgba": cm.copy(), "family": "camel", "wf": wfs["camel"], "blood": "crimson", "spill": "green", "rim": (28, 21, 16)}

    # 27. war_camel: rich dark chestnut muscular war camel + crimson/gold southern officer tack!
    m_wcm = color_grade(cm, coat_wh, r_m=0.84, g_m=0.68, b_m=0.56, sat_m=1.18, gamma=1.14, contrast=1.20)
    m_wcm = paint_saddle_accent(m_wcm, "southern_crimson")
    out["war_camel"] = {"rgba": m_wcm, "family": "camel", "wf": wfs["camel"], "blood": "crimson", "spill": "green", "rim": (26, 18, 14)}

    # 28. bone_camel: bespoke v4 3/4 skeletal desert camel!
    out["bone_camel"] = {"rgba": bcm_filled.copy(), "family": "camel", "wf": wfs["camel_skel"], "blood": "bone_crack", "spill": "green", "rim": (28, 22, 16)}

    # 29. bone_war_camel: antique-bronze banded skeletal war camel + crimson tack + dual icy-cyan eye sockets!
    m_bwc = color_grade(bcm_filled, coat_wh, r_m=0.92, g_m=0.88, b_m=0.82, sat_m=0.95, gamma=1.08, contrast=1.14)
    m_bwc = paint_saddle_accent(m_bwc, "southern_crimson")
    ov_brz = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    db = ImageDraw.Draw(ov_brz)
    for (p0, p1) in [((685, 495), (748, 478)), ((692, 428), (754, 415)), ((535, 650), (655, 712))]:
        db.line([p0, p1], fill=(28, 20, 14, 250), width=18)
        db.line([p0, p1], fill=(168, 130, 68, 250), width=10)
        db.line([p0, p1], fill=(224, 186, 108, 220), width=3)
    m_bwc = _composite_over(m_bwc, ov_brz)
    m_bwc = paint_dual_eyes(m_bwc, (780, 296), (878, 286), 16, 14, (220, 252, 255), (76, 204, 248))
    out["bone_war_camel"] = {"rgba": m_bwc, "family": "camel", "wf": wfs["camel_skel"], "blood": "bone_crack", "spill": "green", "rim": (24, 18, 14)}

    # ── SPIDER FAMILY (4 — 100% LEGLESS, thickened v4 multi-eye cluster coords!) ──
    sp_eyes = [(771, 422, 10), (791, 444, 14), (829, 462, 18), (857, 482, 9), (880, 456, 14), (872, 426, 8)]

    # 30. spider: canonical v4 3/4 wide-flattened dark webknecht
    out["spider"] = {"rgba": sp.copy(), "family": "spider", "wf": wfs["spider"], "blood": "ichor", "spill": "green", "rim": (26, 20, 16)}

    # 31. venomfang_spider: dark chitin + vivid emerald venom markings, all 6 toxic-green cluster eyes & dripping emerald fangs!
    m_vsp = color_grade(sp, coat_sp, r_m=0.72, g_m=0.84, b_m=0.72, sat_m=0.75, gamma=1.12, contrast=1.22)
    ov_ven = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    dv = ImageDraw.Draw(ov_ven)
    for (vx, vy, rx, ry) in [(170, 456, 26, 15), (226, 444, 22, 13), (142, 535, 20, 12), (644, 386, 26, 14), (694, 384, 20, 11)]:
        dv.ellipse([vx - rx, vy - ry, vx + rx, vy + ry], fill=(22, 44, 18, 230))
        dv.ellipse([vx - rx * 0.78, vy - ry * 0.78, vx + rx * 0.78, vy + ry * 0.78], fill=(78, 208, 62, 235))
        dv.ellipse([vx - rx * 0.38, vy - ry * 0.38, vx + rx * 0.38, vy + ry * 0.38], fill=(168, 246, 118, 240))
    for (fx, fy) in [(841, 608), (886, 594), (922, 582)]:
        dv.polygon([(fx - 7, fy - 24), (fx + 7, fy - 24), (fx + 4, fy + 16), (fx, fy + 26), (fx - 4, fy + 16)], fill=(68, 214, 58, 235), outline=(20, 48, 16, 235))
        dv.ellipse([fx - 4, fy + 12, fx + 4, fy + 22], fill=(182, 255, 132, 250))
    ov_ven = ov_ven.filter(ImageFilter.GaussianBlur(radius=0.8))
    m_vsp = _composite_over(m_vsp, ov_ven)
    for (ex, ey, er) in sp_eyes:
        m_vsp = paint_glowing_eye(m_vsp, ex, ey, er, er, (215, 255, 165), (72, 224, 56))
    out["venomfang_spider"] = {"rgba": m_vsp, "family": "spider", "wf": wfs["spider"], "blood": "ichor", "spill": "none", "rim": (18, 24, 16)}

    # 32. rotten_spider: parched mottled cracked chitin + necrotic stitches & milky dead eye cluster!
    m_rsp = color_grade(sp, coat_sp, r_m=0.88, g_m=0.92, b_m=0.76, sat_m=0.42, gamma=0.96, contrast=1.14)
    m_rsp = paint_necrotic_stitches(m_rsp, [
        [(128, 495), (195, 550), (252, 622)],
        [(576, 422), (648, 452), (714, 482)],
        [(565, 650), (642, 696), (705, 718)],
    ])
    for (ex, ey, er) in sp_eyes[:5]:
        m_rsp = paint_glowing_eye(m_rsp, ex, ey, er, er, (206, 212, 192), (138, 144, 126))
    out["rotten_spider"] = {"rgba": m_rsp, "family": "spider", "wf": wfs["spider"], "blood": "ichor", "spill": "green", "rim": (26, 24, 20)}

    # 33. undead_spider: calcified bleached bone-white carapace + piercing cyan-fire multi-eye cluster!
    m_usp = color_grade(sp, coat_sp, r_m=1.42, g_m=1.40, b_m=1.34, sat_m=0.18, gamma=0.76, contrast=1.32, add_rgb=(22, 22, 20))
    for (ex, ey, er) in sp_eyes:
        m_usp = paint_glowing_eye(m_usp, ex, ey, er, er, (228, 255, 255), (68, 214, 252))
    out["undead_spider"] = {"rgba": m_usp, "family": "spider", "wf": wfs["spider"], "blood": "spectral", "spill": "green", "rim": (22, 26, 30)}

    # ── HELLHOUND FAMILY (1) — bespoke v4 3/4 demonic hound with dual cyan eyes & glowing maw! ──
    out["hellhound"] = {"rgba": hh.copy(), "family": "hellhound", "wf": wfs["hellhound"], "blood": "spectral", "spill": "green", "rim": (16, 22, 26)}

    # ── SERPENT FAMILY (3) — bespoke v4 3/4 rearing coiled serpents with dual eyes & dual fangs! ──
    out["serpent_mount"] = {
        "rgba": bases["serpent_mount"].copy(), "family": "serpent",
        "wf": wfs["serpent_living"], "blood": "crimson", "spill": "green", "rim": (28, 21, 16),
    }
    out["necroserpent"] = {
        "rgba": bases["necroserpent"].copy(), "family": "serpent",
        "wf": wfs["serpent"], "blood": "bone_crack", "spill": "green", "rim": (24, 18, 16),
    }
    out["gilded_necroserpent"] = {
        "rgba": bases["gilded_necroserpent"].copy(), "family": "serpent",
        "wf": wfs["serpent_gilded"], "blood": "spectral", "spill": "green", "rim": (26, 20, 14),
    }

    # Repaint crisp uniform cup rim onto every single generated variant so all 37 share exact 0.0 deg base!
    for mid, rec in out.items():
        rec["rgba"] = C.paint_cup_rim(
            rec["rgba"], rec["wf"], outline_rgb=rec["rim"], ink_px=13.5, ao_px=30.0, spill_mode=rec["spill"],
        )

    return out


# ───────────────────────── All 15 Legless Fallen Ground Wrecks ─────────────────────────

def make_fallen_wreck_from_mount(mount_u8, is_undead=False, spill_mode="green", flip_angle=-13.0, squash_y=0.78):
    """Transform a 1024x1024 v4 3/4 legless mount into a naturally slumped side-fallen tabletop corpse decal."""
    from scipy import ndimage
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    t_droop = C.quintic_smoothstep(540.0, 920.0, xx)
    y_src = yy - 46.0 * t_droop * t_droop
    src_f = mount_u8.astype(np.float32)
    af = src_f[:, :, 3:4] / 255.0
    pm = src_f[:, :, :3] * af
    drooped_pm = np.zeros_like(src_f)
    for ch in range(3):
        drooped_pm[:, :, ch] = ndimage.map_coordinates(pm[:, :, ch], [y_src, xx], order=1, mode="constant", cval=0.0)
    drooped_pm[:, :, 3] = ndimage.map_coordinates(src_f[:, :, 3], [y_src, xx], order=1, mode="constant", cval=0.0)
    drooped = np.zeros_like(src_f)
    nz = drooped_pm[:, :, 3] > 2.0
    drooped[nz, :3] = np.clip(drooped_pm[nz, :3] / (drooped_pm[nz, 3:4] / 255.0), 0.0, 255.0)
    drooped[:, :, 3] = np.where(drooped_pm[:, :, 3] < 4.0, 0.0, drooped_pm[:, :, 3])
    im = Image.fromarray(np.clip(drooped, 0, 255).astype(np.uint8), "RGBA")

    rot = im.rotate(flip_angle, resample=Image.Resampling.BICUBIC, expand=False, center=(W // 2, H // 2))
    sh_h = int(round(H * squash_y))
    rot = rot.resize((W, sh_h), Image.Resampling.LANCZOS)
    pad_im = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    pad_im.paste(rot, (0, (H - sh_h) // 2))
    arr = np.array(pad_im, dtype=np.float32)

    luma = 0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2]
    arr[:, :, :3] = (luma[:, :, None] + (arr[:, :, :3] - luma[:, :, None]) * (0.64 if is_undead else 0.74)) * 0.85
    arr[arr[:, :, 3] < 12.0, 3] = 0.0
    out_u8 = np.clip(np.round(arr), 0, 255).astype(np.uint8)

    ys, xs = np.where(out_u8[:, :, 3] > 60)
    cx, cy = float((xs.min() + xs.max()) * 0.5), float((ys.min() + ys.max()) * 0.5)
    rw, rh = float(xs.max() - xs.min()), float(ys.max() - ys.min())

    sh = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    dsh = ImageDraw.Draw(sh)
    dsh.ellipse([cx - rw * 0.50, cy + rh * 0.14, cx + rw * 0.50, cy + rh * 0.54], fill=(16, 14, 10, 155))
    dsh.ellipse([cx - rw * 0.42, cy + rh * 0.22, cx + rw * 0.44, cy + rh * 0.48], fill=(12, 10, 8, 130))
    if not is_undead:
        dsh.ellipse([cx - rw * 0.28, cy + rh * 0.20, cx + rw * 0.22, cy + rh * 0.46], fill=(58, 12, 10, 120))
    sh = sh.filter(ImageFilter.GaussianBlur(radius=14.0))
    sh.alpha_composite(Image.fromarray(out_u8, "RGBA"))
    out_u8 = np.array(sh, dtype=np.uint8)

    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    c1 = (54, 48, 38, 210) if is_undead else (126, 22, 18, 225)
    c2 = (22, 18, 16, 240) if is_undead else (46, 10, 8, 245)
    for (p0, p1, w0) in [
        ((cx - rw * 0.18, cy - rh * 0.08), (cx + rw * 0.10, cy + rh * 0.14), 15),
        ((cx + rw * 0.05, cy - rh * 0.12), (cx + rw * 0.24, cy + rh * 0.08), 12),
        ((cx - rw * 0.30, cy + rh * 0.02), (cx - rw * 0.12, cy + rh * 0.16), 10),
    ]:
        d.polygon(C.tapered_slash_poly([p0, p1], w0), fill=c1)
        d.polygon(C.tapered_slash_poly([p0, p1], max(3.0, w0 * 0.42)), fill=c2)
    ov_a = np.array(ov, dtype=np.float32)
    inside = (out_u8[:, :, 3] > 140).astype(np.float32)
    ov_a[:, :, 3] *= C.soft_mask(inside, blur_r=1.5)
    out_u8 = _composite_over(out_u8, Image.fromarray(np.clip(ov_a, 0, 255).astype(np.uint8), "RGBA"))
    out_u8 = C.remove_small_components(out_u8, min_area=3000, alpha_thresh=18)
    out_u8 = np.clip(C.enforce_zero_spill(out_u8.astype(np.float32), spill_mode), 0, 255).astype(np.uint8)
    return out_u8


# ───────────────────────── All 16 Hand-Painted 3/4 Mount Armors (Extracted from Pixel-Locked v4 Masters!) ─────────────────────────

def extract_painted_armor_piece(
    bare_u8,
    armor_u8,
    region_polys,
    wf,
    mode="diff",
    diff_thresh=24.0,
    eye_holes=None,
    exclude_polys=None,
    host_clip_u8=None,
    outline_rgb=(26, 20, 16),
    min_area=700,
):
    """
    Extract genuine hand-painted 3D armor plates from pixel-locked bare vs armored v4 masters.
      mode="diff": isolates strictly pixels changed from bare_u8 inside region_polys (perfect when coat unchanged!)
      mode="poly": extracts the sculpted armor plates cleanly bounded by region_polys (used when coat color changed
                   on knight/blessed/nether_iron masters so metal plates transplant cleanly onto ALL horses!).
    """
    reg = np.zeros((H, W), dtype=np.float32)
    for poly in region_polys:
        reg = np.maximum(reg, C.poly_mask((H, W), poly))

    a_alpha = armor_u8[:, :, 3].astype(np.float32) / 255.0
    a_rgb = armor_u8[:, :, :3].astype(np.float32)

    if mode == "diff":
        b_rgb = bare_u8[:, :, :3].astype(np.float32)
        diff = np.linalg.norm(a_rgb - b_rgb, axis=2)
        b_luma = 0.299 * b_rgb[:, :, 0] + 0.587 * b_rgb[:, :, 1] + 0.114 * b_rgb[:, :, 2]
        a_luma = 0.299 * a_rgb[:, :, 0] + 0.587 * a_rgb[:, :, 1] + 0.114 * a_rgb[:, :, 2]
        outside_bare = (bare_u8[:, :, 3] < 80) & (armor_u8[:, :, 3] > 110)
        raw = ((diff > diff_thresh) | (np.abs(a_luma - b_luma) > diff_thresh * 0.72) | outside_bare) & (reg > 0.30) & (a_alpha > 0.25)
        closed = C.erode_bool(C.dilate_bool(raw, radius=4), radius=3)
        ink_border = C.dilate_bool(closed, radius=4) & (a_luma < 66.0) & (a_alpha > 0.30)
        mask_b = (closed | ink_border) & (reg > 0.20) & (a_alpha > 0.15)
        mask_f = C.soft_mask(mask_b.astype(np.float32), blur_r=1.2) * C.soft_mask(reg, blur_r=1.4)
    else:
        mask_b = (reg > 0.35) & (a_alpha > 0.22)
        mask_f = C.soft_mask(mask_b.astype(np.float32), blur_r=1.3)

    if exclude_polys:
        ex = np.zeros((H, W), dtype=np.float32)
        for poly in exclude_polys:
            ex = np.maximum(ex, C.poly_mask((H, W), poly))
        mask_f *= (1.0 - C.soft_mask(ex, blur_r=1.3))

    if eye_holes:
        hole_im = Image.new("L", (W, H), 0)
        hd = ImageDraw.Draw(hole_im)
        for (ex, ey, rx, ry) in eye_holes:
            hd.ellipse([ex - rx, ey - ry, ex + rx, ey + ry], fill=255)
        hm = C.soft_mask(np.array(hole_im, dtype=np.float32) / 255.0, blur_r=1.2)
        mask_f *= (1.0 - hm)

    if host_clip_u8 is not None:
        # Conform cross-family armor strictly to the target host (e.g., hyena/hellhound) contour + small spike margin!
        host_sil = C.dilate_bool(host_clip_u8[:, :, 3] > 60, radius=18).astype(np.float32)
        mask_f *= C.soft_mask(host_sil, blur_r=1.8)

    mask_f *= wf["cup_mask"]
    out = C.apply_mask(armor_u8, mask_f)
    out = C.remove_small_components(out, min_area=min_area, alpha_thresh=16)

    # Crisp dark ink edge around extracted outer cut borders so transplanted armor sits naturally over any coat!
    a_bin = out[:, :, 3] > 110
    if np.any(a_bin):
        edge = a_bin & (~C.erode_bool(a_bin, radius=2))
        col = np.array(outline_rgb, dtype=np.float32)
        out_f = out.astype(np.float32)
        out_f[edge, :3] = out_f[edge, :3] * 0.45 + col[None, :] * 0.55
        out = np.clip(np.round(out_f), 0, 255).astype(np.uint8)

    out = C.paint_cup_rim(out, wf, outline_rgb=outline_rgb, ink_px=13.5, ao_px=24.0, spill_mode="green")
    return out


def apply_armor_battle_damage(intact_u8, seed_id, wf, outline_rgb=(26, 20, 16), face_fracture=None, soul_glow=None):
    """
    Create genuine battle-damaged armor state matching identical anchor & silhouette:
      1) Optional asymmetric face/chanfron fracture (breaks one cheek/brow plate while leaving the other side intact!)
      2) Hacks jagged angular V-notches right out of armor borders & seams!
      3) Carves sharp elongated diagonal sword/axe cleaves & splintered Alpha=0 tears through plates!
      4) Paints bent dark-ink curled rims, soot wear, chipped steel scratches, and optional restrained cyan soulfire cracks!
    """
    out = intact_u8.astype(np.float32).copy()
    a_orig = out[:, :, 3] > 90.0
    ys, xs = np.where(a_orig)
    if len(xs) < 400:
        return intact_u8.copy()

    rng = np.random.default_rng(C.sdbm64(seed_id))
    hole_mask = Image.new("L", (W, H), 0)
    dh = ImageDraw.Draw(hole_mask)
    x0, x1, y0, y1 = int(xs.min()), int(xs.max()), int(ys.min()), int(ys.max())
    span = math.hypot(x1 - x0, y1 - y0)
    orig_area = float(len(xs))
    base_len = max(36.0, math.sqrt(orig_area) * 0.24)

    edge_b = a_orig & (~C.erode_bool(a_orig, radius=10))
    eys, exs = np.where(edge_b)
    placed = []

    def draw_jagged_rent(hx, hy, length, width, ang):
        ca, sa = math.cos(ang), math.sin(ang)
        pts_local = [
            (-length * 0.55, 0.0),
            (-length * 0.30, -width * float(rng.uniform(0.55, 1.05))),
            (-length * 0.08, -width * float(rng.uniform(0.25, 0.65))),
            (length * 0.14, -width * float(rng.uniform(0.65, 1.15))),
            (length * 0.42, -width * float(rng.uniform(0.20, 0.55))),
            (length * 0.58, 0.0),
            (length * 0.32, width * float(rng.uniform(0.40, 0.90))),
            (length * 0.06, width * float(rng.uniform(0.18, 0.55))),
            (-length * 0.20, width * float(rng.uniform(0.55, 1.05))),
            (-length * 0.42, width * float(rng.uniform(0.20, 0.50))),
        ]
        poly = [(hx + lx * ca - ly * sa, hy + lx * sa + ly * ca) for (lx, ly) in pts_local]
        dh.polygon(poly, fill=255)

    # 0) Asymmetric face-plate fracture (e.g., shatter one cheek/brow corner of chanfron while keeping opposite side intact!)
    if face_fracture is not None:
        fx, fy, flen, fwid, fang = face_fracture
        placed.append((fx, fy))
        draw_jagged_rent(fx, fy, flen, fwid, fang)

    # 1) Carve 2-3 battle-hacked notches along plate edges
    n_edge = 3 if orig_area >= 22000 else 2
    if len(exs) > 40:
        for _ in range(120):
            if len(placed) >= n_edge + (1 if face_fracture else 0):
                break
            idx = int(rng.integers(0, len(exs)))
            hx, hy = float(exs[idx]), float(eys[idx])
            if all(math.hypot(hx - px, hy - py) > max(55.0, span * 0.22) for (px, py) in placed):
                placed.append((hx, hy))
                draw_jagged_rent(hx, hy, base_len * float(rng.uniform(1.05, 1.45)), base_len * float(rng.uniform(0.42, 0.62)), float(rng.uniform(-1.1, 1.1)))

    # 2) Carve 2 sharp angular diagonal sword/lance rips inside the plates
    target_total = len(placed) + 2
    for _ in range(120):
        if len(placed) >= target_total:
            break
        idx = int(rng.integers(0, len(xs)))
        hx, hy = float(xs[idx]), float(ys[idx])
        if all(math.hypot(hx - px, hy - py) > max(55.0, span * 0.21) for (px, py) in placed):
            placed.append((hx, hy))
            draw_jagged_rent(hx, hy, base_len * float(rng.uniform(0.95, 1.35)), base_len * float(rng.uniform(0.30, 0.48)), float(rng.uniform(-0.85, 0.85)))

    # Guarantee >= 10% genuine missing armor breach on every piece
    for _ in range(6):
        hm_arr = np.array(hole_mask, dtype=np.float32) / 255.0
        rem_area = float(np.sum(a_orig & (hm_arr < 0.5)))
        if rem_area <= orig_area * 0.89:
            break
        rem_ys, rem_xs = np.where(a_orig & (hm_arr < 0.5))
        if len(rem_xs) < 200:
            break
        idx = int(rng.integers(0, len(rem_xs)))
        hx, hy = float(rem_xs[idx]), float(rem_ys[idx])
        placed.append((hx, hy))
        draw_jagged_rent(hx, hy, base_len * 1.25, base_len * 0.44, float(rng.uniform(-0.9, 0.9)))

    hm_f = C.soft_mask(np.array(hole_mask, dtype=np.float32) / 255.0, blur_r=1.1)
    out[:, :, 3] *= (1.0 - hm_f)
    out[out[:, :, 3] < 12.0, 3] = 0.0

    a_new = out[:, :, 3] > 90.0
    hole_lip = a_new & C.dilate_bool(hm_f > 0.35, radius=6)
    hole_soot = a_new & C.dilate_bool(hm_f > 0.35, radius=14) & (~hole_lip)
    col = np.array(outline_rgb, dtype=np.float32)
    out[hole_lip, :3] = out[hole_lip, :3] * 0.24 + col[None, :] * 0.76
    out[hole_soot, :3] *= 0.78

    if soul_glow is not None:
        # Subtle restrained soulfire seep right along the fractured crack lip (nether iron / nether gold!)
        crack_glow = a_new & C.dilate_bool(hm_f > 0.45, radius=3) & (np.roll(hm_f, 4, axis=0) > 0.50)
        sg = np.array(soul_glow, dtype=np.float32)
        out[crack_glow, :3] = out[crack_glow, :3] * 0.35 + sg[None, :] * 0.65
    else:
        catch = hole_lip & (np.roll(hm_f, 6, axis=0) > 0.55)
        out[catch, :3] = intact_u8[catch, :3] * 0.82 + np.array([44.0, 36.0, 24.0])

    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ds = ImageDraw.Draw(ov)
    for (px, py) in placed:
        dx = float(rng.uniform(42.0, 78.0))
        dy = float(rng.uniform(-42.0, 48.0))
        pts = [(px - dx * 0.65, py - dy * 0.65), (px + dx * 0.65, py + dy * 0.65)]
        ds.polygon(C.tapered_slash_poly(pts, 7.0), fill=(*outline_rgb, 240))
        if soul_glow is not None:
            ds.line([(p[0] + 1, p[1] + 1) for p in pts], fill=(*soul_glow, 185), width=3)
        else:
            ds.line([(p[0] + 2, p[1] + 2) for p in pts], fill=(182, 178, 168, 165), width=3)

    ov_a = np.array(ov, dtype=np.float32)
    ov_a[:, :, 3] *= a_new.astype(np.float32)
    res = _composite_over(np.clip(np.round(out), 0, 255).astype(np.uint8), Image.fromarray(np.clip(ov_a, 0, 255).astype(np.uint8), "RGBA"))
    res = C.paint_cup_rim(res, wf, outline_rgb=outline_rgb, ink_px=13.5, ao_px=24.0, spill_mode="green")
    res = C.remove_small_components(res, min_area=700, alpha_thresh=16)
    return res


def build_all_14_armors(bases, wfs, armor_masters):
    """
    Extract all 16 mount armors (+ 3 cross-family beast armors conformed to wolf, hyena, and hellhound = 22 variants)
    from our pixel-locked hand-painted 3/4 v4 armor masters, generating intact + genuinely breached damaged pairs!
    """
    wh = bases["warhorse"]
    wf = bases["wolf"]
    hy = bases["hyena"]
    hh = bases["hellhound"]
    br = bases["boar"]
    cm = bases["camel"]
    sp = bases["spider"]
    ns = bases["necroserpent"]

    results = {}

    # ── HORSE ARMORS (1..6) — pixel-locked to master_warhorse_bare_v4.png ──
    # Shared rear crupper & front neck/chest/chanfron regions tuned on v4 1024x1024 grid!
    h_back_cloth = [[(76, 430), (225, 420), (320, 445), (305, 550), (355, 650), (380, 815), (165, 800), (76, 700)]]
    h_front_cloth = [[(425, 630), (508, 465), (562, 475), (675, 535), (785, 540), (805, 680), (768, 835), (540, 845), (425, 795)]]

    h_back_mail = [[(80, 435), (230, 422), (312, 452), (275, 585), (375, 660), (382, 775), (165, 748), (80, 680)]]
    h_front_mail = [[(435, 620), (512, 435), (578, 305), (668, 222), (735, 220), (725, 365), (765, 495), (795, 645), (770, 795), (555, 810), (435, 755)]]

    h_back_plate = [[(78, 430), (222, 418), (306, 448), (272, 540), (238, 645), (218, 728), (112, 718), (76, 655)]]
    h_front_plate_body = [
        # Articulated crinet + lower throat/chest peytral
        (515, 445), (595, 322), (685, 228), (748, 212), (758, 348),
        (752, 492), (775, 635), (750, 775), (680, 800), (572, 752),
        (492, 635), (508, 520),
    ]
    h_front_chanfron = [
        (715, 248), (798, 194), (866, 228), (906, 315), (924, 465),
        (890, 488), (838, 472), (768, 412), (710, 355),
    ]

    # 1. linen_caparison (diff extraction — preserves every quilted diamond fold & blue hem, bare face!)
    bi = extract_painted_armor_piece(wh, armor_masters["linen_caparison"], h_back_cloth, wfs["horse"], mode="diff", diff_thresh=20.0)
    fi = extract_painted_armor_piece(wh, armor_masters["linen_caparison"], h_front_cloth, wfs["horse"], mode="diff", diff_thresh=20.0)
    results["linen_caparison"] = {
        "family": "horse", "back": bi, "front": fi,
        "back_dmg": apply_armor_battle_damage(bi, "linen_v4_b", wfs["horse"]),
        "front_dmg": apply_armor_battle_damage(fi, "linen_v4_f", wfs["horse"]),
    }

    # 2. mail_barding (diff extraction — crisp individual chainmail links, bare nose & eyes!)
    bi = extract_painted_armor_piece(wh, armor_masters["mail_barding"], h_back_mail, wfs["horse"], mode="diff", diff_thresh=18.0)
    fi = extract_painted_armor_piece(wh, armor_masters["mail_barding"], h_front_mail, wfs["horse"], mode="diff", diff_thresh=18.0)
    results["mail_barding"] = {
        "family": "horse", "back": bi, "front": fi,
        "back_dmg": apply_armor_battle_damage(bi, "mail_v4_b", wfs["horse"]),
        "front_dmg": apply_armor_battle_damage(fi, "mail_v4_f", wfs["horse"]),
    }

    # 3. knight_barding (front-turned fluted 3/4 steel plate + dual riveted eye openings!)
    kn_u8 = armor_masters["knight_barding"]
    kn_eyes = [(754, 335, 19, 17), (881, 334, 11, 17)]
    kn_back = [[(86, 434), (218, 422), (288, 444), (242, 540), (225, 650), (195, 712), (98, 700), (78, 610)]]
    kn_front = [
        # Neck crinet + throat plates
        [(525, 435), (605, 315), (692, 222), (748, 218), (748, 355), (748, 495), (710, 565), (565, 535), (512, 490)],
        # Broad sculpted chest peytral
        [(495, 615), (568, 532), (698, 565), (776, 635), (752, 745), (705, 805), (582, 745), (508, 675)],
        # Front-turned 3/4 fluted Chanfron (excludes forelock hair above steel brow)
        [(696, 264), (776, 232), (820, 248), (866, 238), (894, 290), (898, 372), (888, 474), (856, 488), (802, 466), (736, 405), (696, 355)],
    ]
    kn_excl = [[(665, 365), (720, 380), (712, 435), (652, 415)]]
    bi = extract_painted_armor_piece(wh, kn_u8, kn_back, wfs["horse"], mode="poly", outline_rgb=(22, 20, 22))
    fi = extract_painted_armor_piece(wh, kn_u8, kn_front, wfs["horse"], mode="poly", eye_holes=kn_eyes, exclude_polys=kn_excl, outline_rgb=(22, 20, 22))
    results["knight_barding"] = {
        "family": "horse", "back": bi, "front": fi,
        "back_dmg": apply_armor_battle_damage(bi, "knight_v4_b", wfs["horse"], outline_rgb=(22, 20, 22)),
        "front_dmg": apply_armor_battle_damage(fi, "knight_v4_f", wfs["horse"], outline_rgb=(22, 20, 22), face_fracture=(784, 412, 78.0, 34.0, 0.35)),
    }

    # 4. blessed_barding (silver-white tempered steel + antique gold trim + Sanctum cross + front-turned dual eye holes!)
    bl_u8 = armor_masters["blessed_barding"]
    bl_eyes = [(754, 336, 19, 17), (881, 335, 11, 16)]
    bl_back = [[(86, 434), (218, 422), (288, 444), (242, 540), (225, 650), (195, 708), (105, 695), (82, 608)]]
    bl_front = [
        # Neck crinet plates
        [(525, 445), (595, 345), (682, 345), (748, 445), (758, 545), (675, 595), (545, 545), (512, 495)],
        # Sculpted chest peytral with Sanctum cross
        [(512, 625), (568, 542), (710, 578), (788, 608), (776, 735), (712, 782), (585, 725), (512, 672)],
        # Front-turned 3/4 Gold-rimmed Chanfron with forehead cross
        [(702, 248), (802, 196), (868, 220), (895, 295), (900, 370), (888, 464), (854, 476), (798, 456), (748, 396), (702, 342)],
    ]
    bi = extract_painted_armor_piece(wh, bl_u8, bl_back, wfs["horse"], mode="poly", outline_rgb=(30, 24, 18))
    fi = extract_painted_armor_piece(wh, bl_u8, bl_front, wfs["horse"], mode="poly", eye_holes=bl_eyes, outline_rgb=(30, 24, 18))
    results["blessed_barding"] = {
        "family": "horse", "back": bi, "front": fi,
        "back_dmg": apply_armor_battle_damage(bi, "blessed_v4_b", wfs["horse"], outline_rgb=(30, 24, 18)),
        "front_dmg": apply_armor_battle_damage(fi, "blessed_v4_f", wfs["horse"], outline_rgb=(30, 24, 18), face_fracture=(792, 412, 76.0, 34.0, 0.30)),
    }

    # 5. bone_barding (diff extraction — front-turned carved bone skull mask + rib/scapula lames + leather thongs!)
    bn_eyes = [(755, 333, 19, 18), (882, 334, 11, 17)]
    bn_back = [[(76, 420), (242, 412), (322, 445), (305, 580), (390, 660), (382, 815), (165, 800), (76, 680)]]
    bn_front = [
        [(448, 580), (508, 435), (585, 285), (685, 195), (758, 195), (780, 480), (788, 665), (755, 835), (555, 835), (448, 765)],
        [(695, 225), (800, 195), (885, 225), (906, 310), (908, 485), (852, 495), (788, 465), (705, 378)],
    ]
    bi = extract_painted_armor_piece(wh, armor_masters["bone_barding"], bn_back, wfs["horse"], mode="diff", diff_thresh=24.0)
    fi = extract_painted_armor_piece(wh, armor_masters["bone_barding"], bn_front, wfs["horse"], mode="diff", diff_thresh=24.0, eye_holes=bn_eyes)
    results["bone_barding"] = {
        "family": "horse", "back": bi, "front": fi,
        "back_dmg": apply_armor_battle_damage(bi, "bone_v4_b", wfs["horse"]),
        "front_dmg": apply_armor_battle_damage(fi, "bone_v4_f", wfs["horse"], face_fracture=(792, 414, 78.0, 34.0, 0.32)),
    }

    # 6. nether_iron_barding (dark blue-black forged steel + front-turned dual transparent eye holes + restrained cyan runes!)
    ni_u8 = armor_masters["nether_iron_barding"]
    ni_eyes = [(758, 334, 21, 20), (881, 332, 11, 19)]
    ni_back = [[(86, 434), (218, 422), (302, 435), (265, 535), (218, 645), (185, 725), (96, 702), (78, 610)]]
    ni_front = [
        [(522, 438), (602, 315), (692, 222), (748, 218), (748, 355), (748, 498), (710, 565), (562, 535), (512, 490)],
        [(508, 615), (578, 535), (705, 578), (776, 635), (748, 755), (706, 785), (585, 735), (515, 672)],
        # Front-turned 3/4 gothic runed Chanfron (cleanly excludes forelock hair above steel brow)
        [(702, 266), (784, 228), (808, 286), (852, 276), (866, 248), (888, 260), (906, 308), (902, 390), (885, 422), (892, 476), (866, 492), (802, 462), (762, 405), (710, 385), (700, 315)],
    ]
    bi = extract_painted_armor_piece(wh, ni_u8, ni_back, wfs["horse"], mode="poly", outline_rgb=(14, 22, 26))
    fi = extract_painted_armor_piece(wh, ni_u8, ni_front, wfs["horse"], mode="poly", eye_holes=ni_eyes, outline_rgb=(14, 22, 26))
    results["nether_iron_barding"] = {
        "family": "horse", "back": bi, "front": fi,
        "back_dmg": apply_armor_battle_damage(bi, "nether_v4_b", wfs["horse"], outline_rgb=(14, 22, 26), soul_glow=(92, 216, 246)),
        "front_dmg": apply_armor_battle_damage(fi, "nether_v4_f", wfs["horse"], outline_rgb=(14, 22, 26), face_fracture=(790, 414, 78.0, 34.0, 0.35), soul_glow=(92, 216, 246)),
    }

    # ── CROSS-FAMILY BEAST ARMORS (7, 8, 9) — extracted from wolf_v4 masters & conformed to wolf, hyena, AND hellhound! ──
    beast_back_reg = [[(62, 425), (225, 405), (320, 428), (280, 560), (240, 695), (225, 760), (98, 725), (58, 600)]]
    beast_front_reg = [[(462, 565), (522, 375), (618, 305), (712, 325), (762, 520), (832, 580), (808, 775), (635, 825), (462, 800)]]
    beast_hosts = [
        ("wolf", wf, wfs["wolf"]),
        ("hyena", hy, wfs["hyena"]),
        ("hellhound", hh, wfs["hellhound"]),
    ]
    for aid, diff_t in [
        ("leather_beast_armor", 13.0),
        ("spiked_beast_armor", 14.0),
        ("bone_plate_beast_armor", 16.0),
    ]:
        arm_u8 = armor_masters[aid]
        for fam, host_u8, fam_wf in beast_hosts:
            # Warp the wolf-locked armor master through this family's exact pedestal warp field!
            arm_warped = C.apply_mount_warp(arm_u8, fam_wf, "green")
            wf_warped_ref = C.apply_mount_warp(armor_masters["_wolf_raw"], fam_wf, "green")
            bi = extract_painted_armor_piece(wf_warped_ref, arm_warped, beast_back_reg, fam_wf, mode="diff", diff_thresh=diff_t, host_clip_u8=host_u8)
            fi = extract_painted_armor_piece(wf_warped_ref, arm_warped, beast_front_reg, fam_wf, mode="diff", diff_thresh=diff_t, host_clip_u8=host_u8)
            bd = apply_armor_battle_damage(bi, f"{aid}_{fam}_v4_b", fam_wf)
            fd = apply_armor_battle_damage(fi, f"{aid}_{fam}_v4_f", fam_wf)
            results[f"{aid}_{fam}"] = {"family": fam, "back": bi, "front": fi, "back_dmg": bd, "front_dmg": fd}
            if fam == "wolf":
                results[aid] = {"family": "wolf", "back": bi, "front": fi, "back_dmg": bd, "front_dmg": fd}

    # ── BOAR ARMORS (10, 11) — extracted from boar_v4 masters, keeping BOTH eyes & BOTH tusks 100% clear! ──
    boar_back_reg = [[(68, 440), (225, 412), (312, 435), (272, 560), (392, 650), (395, 815), (155, 795), (68, 665)]]
    boar_front_crude = [
        # Neck + shoulder + chest iron plates
        [(455, 580), (528, 392), (632, 345), (680, 495), (762, 625), (768, 822), (522, 828), (455, 752)],
        # Forehead brow plate strictly ABOVE eyes & tusks!
        [(702, 345), (812, 330), (882, 405), (868, 456), (824, 488), (772, 456), (710, 456), (695, 402)],
    ]
    boar_front_iron = [
        # Heavy steel spiked neck mane + shoulder + chest lames
        [(458, 565), (525, 335), (618, 250), (745, 240), (812, 300), (748, 540), (788, 635), (775, 822), (522, 828), (455, 752)],
        # Heavy 3/4 battering steel face-guard with dual eye openings!
        [(678, 315), (792, 282), (886, 362), (902, 472), (885, 558), (825, 568), (772, 535), (675, 495)],
    ]
    boar_iron_eyes = [(756, 476, 30, 24), (862, 476, 18, 22)]

    # 10. crude_boar_armor
    bi = extract_painted_armor_piece(br, armor_masters["crude_boar_armor"], boar_back_reg, wfs["boar"], mode="diff", diff_thresh=20.0)
    fi = extract_painted_armor_piece(br, armor_masters["crude_boar_armor"], boar_front_crude, wfs["boar"], mode="diff", diff_thresh=20.0)
    results["crude_boar_armor"] = {
        "family": "boar", "back": bi, "front": fi,
        "back_dmg": apply_armor_battle_damage(bi, "crude_boar_v4_b", wfs["boar"]),
        "front_dmg": apply_armor_battle_damage(fi, "crude_boar_v4_f", wfs["boar"], face_fracture=(795, 405, 68.0, 32.0, 0.25)),
    }

    # 11. ironmane_boar_armor
    bi = extract_painted_armor_piece(br, armor_masters["ironmane_boar_armor"], boar_back_reg, wfs["boar"], mode="diff", diff_thresh=20.0, outline_rgb=(20, 22, 24))
    fi = extract_painted_armor_piece(br, armor_masters["ironmane_boar_armor"], boar_front_iron, wfs["boar"], mode="diff", diff_thresh=20.0, eye_holes=boar_iron_eyes, outline_rgb=(20, 22, 24))
    results["ironmane_boar_armor"] = {
        "family": "boar", "back": bi, "front": fi,
        "back_dmg": apply_armor_battle_damage(bi, "ironmane_boar_v4_b", wfs["boar"], outline_rgb=(20, 22, 24)),
        "front_dmg": apply_armor_battle_damage(fi, "ironmane_boar_v4_f", wfs["boar"], outline_rgb=(20, 22, 24), face_fracture=(812, 430, 74.0, 34.0, 0.30)),
    }

    # ── CAMEL ARMORS (12, 13) — extracted from camel_v4 masters, keeping camel lips/muzzle/eyes clear! ──
    cam_back_reg = [[(86, 445), (242, 425), (322, 445), (305, 580), (415, 650), (420, 815), (165, 800), (86, 700)]]
    cam_front_carpet = [[(450, 565), (515, 425), (632, 435), (768, 565), (805, 725), (755, 835), (535, 835), (450, 765)]]
    cam_front_scale = [[(455, 555), (515, 415), (625, 430), (668, 405), (762, 425), (815, 565), (795, 765), (735, 835), (535, 835), (455, 765)]]

    # 12. carpet_saddle
    bi = extract_painted_armor_piece(cm, armor_masters["carpet_saddle"], cam_back_reg, wfs["camel"], mode="diff", diff_thresh=20.0)
    fi = extract_painted_armor_piece(cm, armor_masters["carpet_saddle"], cam_front_carpet, wfs["camel"], mode="diff", diff_thresh=20.0)
    results["carpet_saddle"] = {
        "family": "camel", "back": bi, "front": fi,
        "back_dmg": apply_armor_battle_damage(bi, "carpet_v4_b", wfs["camel"]),
        "front_dmg": apply_armor_battle_damage(fi, "carpet_v4_f", wfs["camel"]),
    }

    # 13. scale_camel_barding
    bi = extract_painted_armor_piece(cm, armor_masters["scale_camel_barding"], cam_back_reg, wfs["camel"], mode="diff", diff_thresh=20.0)
    fi = extract_painted_armor_piece(cm, armor_masters["scale_camel_barding"], cam_front_scale, wfs["camel"], mode="diff", diff_thresh=20.0)
    results["scale_camel_barding"] = {
        "family": "camel", "back": bi, "front": fi,
        "back_dmg": apply_armor_battle_damage(bi, "scale_cam_v4_b", wfs["camel"]),
        "front_dmg": apply_armor_battle_damage(fi, "scale_cam_v4_f", wfs["camel"]),
    }

    # ── SPIDER ARMOR (14) — thickened segmented bone-chitin dome plates + broad chest plate leaving multi-eye cluster & chelicerae clear! ──
    sp_back_reg = [[(54, 336), (242, 330), (324, 385), (295, 585), (275, 760), (142, 764), (54, 645)]]
    sp_front_reg = [[(505, 405), (595, 305), (802, 320), (782, 555), (795, 680), (775, 855), (530, 855), (505, 680)]]
    sp_eye_excl = [[(756, 388), (935, 388), (935, 560), (768, 560)]]
    bi = extract_painted_armor_piece(sp, armor_masters["spider_carapace"], sp_back_reg, wfs["spider"], mode="diff", diff_thresh=14.0)
    fi = extract_painted_armor_piece(sp, armor_masters["spider_carapace"], sp_front_reg, wfs["spider"], mode="diff", diff_thresh=14.0, exclude_polys=sp_eye_excl)
    results["spider_carapace"] = {
        "family": "spider", "back": bi, "front": fi,
        "back_dmg": apply_armor_battle_damage(bi, "spider_v4_b", wfs["spider"]),
        "front_dmg": apply_armor_battle_damage(fi, "spider_v4_f", wfs["spider"]),
    }

    # ── SERPENT ARMORS (15, 16) — forward-leaned (+64 px upper neck) necroserpent_v4 masters, preserving full pharaoh crown & coiled bands while leaving 3/4 skull/eyes/fangs clear! ──
    serp_back_reg = [[(58, 555), (222, 515), (305, 548), (275, 735), (422, 815), (422, 945), (150, 930), (58, 830)]]
    serp_front_bone = [
        [(448, 340), (495, 165), (630, 86), (810, 86), (795, 425), (850, 480), (960, 625), (960, 925), (448, 938), (448, 665)],
    ]
    serp_front_gold = [
        # Full obsidian/gold pharaoh crown crest + runed hood cap + throat gorget + full riveted right coil!
        [(448, 340), (495, 165), (630, 86), (998, 86), (998, 258), (792, 258), (796, 465), (855, 500), (965, 620), (965, 925), (448, 938), (448, 665)],
    ]
    serp_skull_excl = [[(772, 228), (976, 238), (982, 465), (776, 465)]]

    # 15. bone_scale_serpent_armor
    bi = extract_painted_armor_piece(ns, armor_masters["bone_scale_serpent_armor"], serp_back_reg, wfs["serpent"], mode="diff", diff_thresh=18.0)
    fi = extract_painted_armor_piece(ns, armor_masters["bone_scale_serpent_armor"], serp_front_bone, wfs["serpent"], mode="diff", diff_thresh=18.0, exclude_polys=serp_skull_excl)
    results["bone_scale_serpent_armor"] = {
        "family": "serpent", "back": bi, "front": fi,
        "back_dmg": apply_armor_battle_damage(bi, "bone_scale_serp_v4_b", wfs["serpent"]),
        "front_dmg": apply_armor_battle_damage(fi, "bone_scale_serp_v4_f", wfs["serpent"]),
    }

    # 16. nether_gold_serpent_armor (full pharaoh crown + runed hood rim + riveted gold-banded coils!)
    bi = extract_painted_armor_piece(ns, armor_masters["nether_gold_serpent_armor"], serp_back_reg, wfs["serpent"], mode="diff", diff_thresh=13.0, outline_rgb=(16, 20, 24))
    fi = extract_painted_armor_piece(ns, armor_masters["nether_gold_serpent_armor"], serp_front_gold, wfs["serpent"], mode="diff", diff_thresh=13.0, exclude_polys=serp_skull_excl, outline_rgb=(16, 20, 24))
    results["nether_gold_serpent_armor"] = {
        "family": "serpent", "back": bi, "front": fi,
        "back_dmg": apply_armor_battle_damage(bi, "nether_gold_serp_v4_b", wfs["serpent"], outline_rgb=(16, 20, 24), soul_glow=(92, 216, 246)),
        "front_dmg": apply_armor_battle_damage(fi, "nether_gold_serp_v4_f", wfs["serpent"], outline_rgb=(16, 20, 24), soul_glow=(92, 216, 246)),
    }

    return results
