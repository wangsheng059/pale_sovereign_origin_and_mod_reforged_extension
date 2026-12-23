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
            (238, 520), (295, 378), (390, 368), (468, 388), (528, 362),
            (552, 465), (518, 665), (365, 700), (235, 645),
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
        "crimson":  ((44, 10, 12, 225), (168, 20, 18, 240), (228, 52, 28, 248), (255, 196, 128, 250)),
        "amber":    ((44, 26, 8, 220),  (178, 104, 18, 235), (238, 178, 42, 245), (255, 244, 176, 250)),
        "soulblue": ((12, 34, 48, 215), (36, 128, 178, 235), (92, 215, 245, 245), (205, 250, 255, 250)),
        "icewhite": ((22, 34, 44, 215), (112, 152, 176, 235), (192, 224, 240, 245), (244, 252, 255, 250)),
        "violet":   ((32, 14, 48, 220), (108, 42, 168, 238), (176, 98, 238, 246), (238, 208, 255, 250)),
        "emerald":  ((12, 40, 32, 218), (26, 138, 106, 236), (72, 212, 164, 245), (204, 255, 232, 250)),
        "toxic":    ((18, 42, 16, 215), (56, 152, 42, 235), (124, 224, 68, 245), (218, 255, 160, 250)),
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
    if palette not in ("toxic", "emerald"):
        res = np.clip(C.enforce_zero_spill(res.astype(np.float32), "green"), 0, 255).astype(np.uint8)
    return res


def paint_bone_cracks(rgba_u8, seed_key, crack_rgb=(20, 15, 12), hi_rgb=(224, 214, 192), glow_rgb=None, count=11, mask_f=None):
    """Paint crisp hand-inked branching bone/chitin fracture lines clipped strictly inside opaque regions."""
    a_in = C.erode_bool(rgba_u8[:, :, 3] > 180, radius=8)
    if mask_f is not None:
        a_in = a_in & (mask_f > 0.55)
    ys, xs = np.where(a_in)
    if len(xs) < 400:
        return rgba_u8
    rng = np.random.default_rng(C.sdbm64("crack_" + seed_key))
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    for _ in range(count):
        idx = int(rng.integers(0, len(xs)))
        cx, cy = float(xs[idx]), float(ys[idx])
        ang = float(rng.uniform(-math.pi, math.pi))
        pts = [(cx, cy)]
        segs = int(rng.integers(3, 6))
        for _s in range(segs):
            step = float(rng.uniform(14.0, 30.0))
            ang += float(rng.uniform(-0.68, 0.68))
            cx += math.cos(ang) * step
            cy += math.sin(ang) * step
            pts.append((cx, cy))
        if glow_rgb is not None:
            d.line(pts, fill=(*glow_rgb, 150), width=9, joint="curve")
        d.line([(p[0] + 2, p[1] + 2) for p in pts], fill=(*hi_rgb, 140), width=4, joint="curve")
        d.line(pts, fill=(*crack_rgb, 238), width=5, joint="curve")
        if glow_rgb is not None:
            d.line(pts, fill=(*glow_rgb, 225), width=2, joint="curve")
        if len(pts) >= 3:
            bx, by = pts[len(pts) // 2]
            bang = ang + float(rng.choice([-0.85, 0.85]))
            bpts = [(bx, by), (bx + math.cos(bang) * 20.0, by + math.sin(bang) * 20.0)]
            d.line(bpts, fill=(*crack_rgb, 220), width=3)
            if glow_rgb is not None:
                d.line(bpts, fill=(*glow_rgb, 195), width=1)
    arr = np.array(ov, dtype=np.float32)
    clip_m = C.soft_mask(a_in.astype(np.float32), blur_r=2.0)
    arr[:, :, 3] *= clip_m
    return _composite_over(rgba_u8, Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA"))


def paint_decay_mottling(rgba_u8, seed_key, blotch_rgb=(54, 34, 48), count=22, radius_range=(18, 46), alpha=105, mask_f=None):
    """Paint organic necrotic bruising, crypt moss, blood-rot, or salt-crust mottling inside the coat."""
    a_in = C.erode_bool(rgba_u8[:, :, 3] > 180, radius=10)
    if mask_f is not None:
        a_in = a_in & (mask_f > 0.55)
    ys, xs = np.where(a_in)
    if len(xs) < 400:
        return rgba_u8
    rng = np.random.default_rng(C.sdbm64("rot_" + seed_key))
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    for _ in range(count):
        idx = int(rng.integers(0, len(xs)))
        cx, cy = float(xs[idx]), float(ys[idx])
        rx = float(rng.uniform(radius_range[0], radius_range[1]))
        ry = rx * float(rng.uniform(0.55, 1.15))
        d.ellipse([cx - rx, cy - ry, cx + rx, cy + ry], fill=(*blotch_rgb, alpha))
    ov = ov.filter(ImageFilter.GaussianBlur(radius=6.0))
    arr = np.array(ov, dtype=np.float32)
    arr[:, :, 3] *= C.soft_mask(a_in.astype(np.float32), blur_r=2.5)
    return _composite_over(rgba_u8, Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA"))


def paint_dapple_spots(rgba_u8, seed_key, spot_rgb=(236, 240, 244), ring_rgb=(138, 146, 156), count=34, mask_f=None):
    """Paint soft Battle Brothers painterly dapple rosettes onto pale/silver horse coats."""
    a_in = C.erode_bool(rgba_u8[:, :, 3] > 180, radius=12)
    if mask_f is not None:
        a_in = a_in & (mask_f > 0.60)
    body_zone = C.poly_mask((H, W), [(90, 400), (745, 295), (760, 795), (90, 810)]) > 0.5
    a_in = a_in & body_zone
    ys, xs = np.where(a_in)
    if len(xs) < 400:
        return rgba_u8
    rng = np.random.default_rng(C.sdbm64("dap_" + seed_key))
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    for _ in range(count):
        idx = int(rng.integers(0, len(xs)))
        cx, cy = float(xs[idx]), float(ys[idx])
        rx = float(rng.uniform(11.0, 22.0))
        ry = rx * float(rng.uniform(0.70, 1.05))
        d.ellipse([cx - rx, cy - ry, cx + rx, cy + ry], fill=(*ring_rgb, 82))
        d.ellipse([cx - rx * 0.62, cy - ry * 0.62, cx + rx * 0.62, cy + ry * 0.62], fill=(*spot_rgb, 96))
    ov = ov.filter(ImageFilter.GaussianBlur(radius=3.5))
    arr = np.array(ov, dtype=np.float32)
    arr[:, :, 3] *= C.soft_mask(a_in.astype(np.float32), blur_r=2.5)
    return _composite_over(rgba_u8, Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA"))


def recolor_glow_regions(rgba_u8, src_hue_range, target_rgb, sat_min=0.34, val_min=0.36, mask_f=None, spill_mode="green"):
    """Recolor glowing eyes/flames/runes within a source HSV hue band while keeping neutral bone/leather untouched."""
    out = rgba_u8.astype(np.float32).copy()
    h, s, v = C.rgb_to_hsv_np(out[:, :, :3])
    lo, hi = src_hue_range
    if lo <= hi:
        in_h = (h >= lo) & (h <= hi)
    else:
        in_h = (h >= lo) | (h <= hi)
    w = np.clip((s - sat_min) / 0.22, 0.0, 1.0) * np.clip((v - val_min) / 0.22, 0.0, 1.0) * in_h.astype(np.float32)
    if mask_f is not None:
        w *= np.clip(mask_f, 0.0, 1.0)
    w = w * (out[:, :, 3] > 20).astype(np.float32)
    if np.max(w) < 0.02:
        return rgba_u8
    tgt = np.array(target_rgb, dtype=np.float32)
    hot = np.clip((v - 0.72) / 0.28, 0.0, 1.0)[:, :, None]
    mapped = tgt[None, None, :] * (0.28 + 0.92 * v[:, :, None]) * (1.0 - 0.55 * hot) + np.array([255.0, 255.0, 255.0]) * (0.55 * hot)
    mapped = np.clip(mapped, 0.0, 255.0)
    wm = w[:, :, None]
    out[:, :, :3] = out[:, :, :3] * (1.0 - wm) + mapped * wm
    if spill_mode != "none":
        out = C.enforce_zero_spill(out, spill_mode)
    return np.clip(np.round(out), 0, 255).astype(np.uint8)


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
        # Iron-trimmed saddlecloth border + forged steel studs so T2 direwolves/ironmane boars pop clearly vs T1!
        trim = [(222, 622), (295, 638), (365, 646)]
        d.line(trim, fill=(16, 18, 22, 245), width=13)
        d.line(trim, fill=(138, 148, 160, 245), width=7)
        d.line([(222, 620), (295, 636), (365, 644)], fill=(208, 218, 228, 210), width=2)
        for (rx, ry) in [(328, 412), (355, 444), (508, 398), (522, 362), (255, 616), (322, 628), (566, 542), (618, 578)]:
            d.ellipse([rx - 8, ry - 8, rx + 8, ry + 8], fill=(16, 18, 22, 248))
            d.ellipse([rx - 5, ry - 5, rx + 5, ry + 5], fill=(172, 182, 194, 255))
    return _composite_over(rgba_u8, ov)


def extract_unicorn_horn_v4(unicorn_u8):
    """Extract ONLY the bold pivoted golden spiral horn from master_unicorn_v4 so it can composite cleanly
    onto pale_tack_unicorn (above blessed_barding / knight_barding chanfrons) in battle and Camp UI."""
    horn_poly = [
        (806, 236), (812, 214), (848, 178), (890, 128), (932, 82), (968, 52),
        (976, 74), (934, 134), (898, 190), (874, 240), (862, 276), (836, 286), (810, 270),
    ]
    hp = C.poly_mask((H, W), horn_poly)
    rgb = unicorn_u8[:, :, :3].astype(np.float32)
    ear_zone = C.poly_mask((H, W), [(836, 136), (892, 136), (878, 210), (836, 210)])
    is_white_ear = (ear_zone > 0.3) & ((rgb[:, :, 0] - rgb[:, :, 2]) < 22) & (rgb[:, :, 2] > 110)
    hm = np.clip(C.soft_mask(hp * (1.0 - is_white_ear.astype(np.float32)), blur_r=0.9), 0.0, 1.0)
    horn = C.apply_mask(unicorn_u8, hm)
    horn = C.remove_small_components(horn, min_area=180, alpha_thresh=14)
    return horn


def remove_unicorn_horn_v4(unicorn_u8):
    """Cleanly erase the bold unicorn_v4 spiral gold horn and graft its own painted ear, browband & forelock for Sanctum Warhorse."""
    out = unicorn_u8.copy()
    erase_poly = [
        (806, 232), (835, 130), (976, 48), (990, 96),
        (912, 218), (886, 250), (870, 278), (838, 284), (810, 270),
    ]
    em = C.soft_mask(C.poly_mask((H, W), erase_poly), blur_r=1.5)
    out[:, :, 3] = np.clip(out[:, :, 3].astype(np.float32) * (1.0 - em), 0, 255).astype(np.uint8)

    src_im = Image.fromarray(unicorn_u8, "RGBA")
    l_ear = src_im.crop((722, 136, 780, 242)).transpose(Image.Transpose.FLIP_LEFT_RIGHT).resize((52, 104), Image.Resampling.LANCZOS)
    e_arr = np.array(l_ear, dtype=np.float32)
    ey = np.linspace(0.0, 1.0, e_arr.shape[0], dtype=np.float32)[:, None]
    e_arr[:, :, 3] *= (1.0 - C.quintic_smoothstep(0.84, 1.0, ey))
    ear_layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ear_layer.paste(Image.fromarray(np.clip(np.round(e_arr), 0, 255).astype(np.uint8), "RGBA"), (844, 140))
    d_fill = ImageDraw.Draw(ear_layer)
    d_fill.polygon([(804, 214), (866, 210), (884, 232), (884, 286), (836, 290), (804, 274)], fill=(192, 185, 174, 255))

    base_im = ear_layer.copy()
    base_im.alpha_composite(Image.fromarray(out, "RGBA"))
    pre_strap_a = (np.array(base_im, dtype=np.uint8)[:, :, 3] > 165).astype(np.float32)

    strap_ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ds = ImageDraw.Draw(strap_ov)
    pts_s = [(804, 246), (838, 248), (870, 253), (882, 258)]
    ds.line(pts_s, fill=(32, 20, 14, 250), width=15, joint="curve")
    ds.line(pts_s, fill=(104, 64, 40, 250), width=9, joint="curve")
    ds.line([(p[0], p[1] - 2) for p in pts_s], fill=(148, 100, 68, 210), width=3, joint="curve")
    s_arr = np.array(strap_ov, dtype=np.float32)
    s_arr[:, :, 3] *= C.soft_mask(C.poly_mask((H, W), [(802, 234), (884, 242), (884, 270), (802, 266)]), blur_r=1.5) * pre_strap_a
    base_im.alpha_composite(Image.fromarray(np.clip(np.round(s_arr), 0, 255).astype(np.uint8), "RGBA"))

    def paste_forelock(dst_im, crop_box, size_wh, pos_xy, flip_x=False):
        patch = src_im.crop(crop_box)
        if flip_x:
            patch = patch.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
        patch = patch.resize(size_wh, Image.Resampling.LANCZOS)
        f_arr = np.array(patch, dtype=np.float32)
        fh, fw = f_arr.shape[:2]
        fy, fx = np.mgrid[0:fh, 0:fw].astype(np.float32)
        feath = (
            C.quintic_smoothstep(0.0, 9.0, fx) * (1.0 - C.quintic_smoothstep(fw - 9.0, fw, fx))
            * C.quintic_smoothstep(0.0, 9.0, fy) * (1.0 - C.quintic_smoothstep(fh - 10.0, fh, fy))
        )
        f_arr[:, :, 3] *= feath
        ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        ov.paste(Image.fromarray(np.clip(np.round(f_arr), 0, 255).astype(np.uint8), "RGBA"), pos_xy)
        dst_im.alpha_composite(ov)

    paste_forelock(base_im, (766, 198, 816, 258), (54, 62), (804, 196), flip_x=False)
    paste_forelock(base_im, (768, 200, 814, 256), (48, 58), (840, 200), flip_x=True)
    paste_forelock(base_im, (792, 282, 834, 322), (48, 34), (826, 258), flip_x=False)
    out = C.remove_small_components(np.array(base_im, dtype=np.uint8), min_area=400, alpha_thresh=14)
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


# ───────────────────────── All 151 Mount Variants (37 x 4 + Spectral Warhorse x 3) ─────────────────────────

def generate_spectral_warhorse_variants(spec_wh_warped, wf_horse):
    """
    Generate the 3 distinct spectral_warhorse appearances (v0 cyan-blue, v1 ice-white, v2 spectral-violet)
    while preserving crisp dark ink outlines, 0 magenta spill, and high core opacity (>=245).
    """
    v0 = spec_wh_warped.copy()

    # v1: Ice-White (冰白) — frosty silver-white ethereal steed with cold steel-blue shadows
    v1 = color_grade(v0, None, r_m=1.18, g_m=1.14, b_m=1.14, sat_m=0.14, gamma=0.80, contrast=1.18, add_rgb=(16, 22, 28), spill_mode="magenta")
    v1 = C.paint_cup_rim(v1, wf_horse, outline_rgb=(18, 28, 38), ink_px=14.0, ao_px=34.0, spill_mode="magenta")

    # v2: Spectral Violet (幽紫) — haunting amethyst-violet / indigo ghost horse (zero magenta spill!)
    arr2 = v0.astype(np.float32).copy()
    r, g, b = arr2[:, :, 0], arr2[:, :, 1], arr2[:, :, 2]
    luma = 0.299 * r + 0.587 * g + 0.114 * b
    nr = np.clip(luma * 0.88 + (b - r) * 0.42 + 10.0, 0.0, 232.0)
    ng = np.clip(luma * 0.58 + (g - r) * 0.12, 0.0, 198.0)
    nb = np.clip(luma * 1.18 + (b - r) * 0.52 + 24.0, 0.0, 255.0)
    dark_k = np.clip((luma - 22.0) / 36.0, 0.0, 1.0)
    arr2[:, :, 0] = r * (1.0 - dark_k) + nr * dark_k
    arr2[:, :, 1] = g * (1.0 - dark_k) + ng * dark_k
    arr2[:, :, 2] = b * (1.0 - dark_k) + nb * dark_k
    v2 = np.clip(np.round(arr2), 0, 255).astype(np.uint8)
    v2 = C.paint_cup_rim(v2, wf_horse, outline_rgb=(20, 12, 34), ink_px=14.0, ao_px=34.0, spill_mode="none")
    return {0: v0, 1: v1, 2: v2}


def generate_all_mount_variants(bases, wfs, var_bases):
    """
    Generate ALL 4 appearances (v0..v3) for EVERY ONE of the 37 regular mounts = 148 appearances.
      - v0 is ALWAYS the canonical existing v4 appearance from generate_all_34_mounts().
      - Living mounts follow the 8-family variation matrix using the 24 genuine pixel-locked AI variant masters.
      - High-tier living species preserve unmistakable tier tack, armor trim, crests, horns, venom, and blood cues.
      - Undead mounts NEVER reuse living coat colors: they vary bone patina, decay, fracture cracks & soulfire!
    Returns dict[v_idx][mount_id] -> {rgba, family, wf, blood, spill, rim}
    """
    v0_all = generate_all_34_mounts(bases, wfs)
    out = {0: v0_all, 1: {}, 2: {}, 3: {}}

    coat_wh = 1.0 - _saddle_mask_v4("horse")
    coat_sp = 1.0 - _saddle_mask_v4("spider")
    coat_sr = 1.0 - _saddle_mask_v4("serpent")
    sad_wh = _saddle_mask_v4("horse")

    wh0 = paint_subtle_far_eye_glint(bases["warhorse"].copy(), 885, 332)
    wh1 = paint_subtle_far_eye_glint(var_bases["warhorse_1"].copy(), 885, 332)
    wh2 = paint_subtle_far_eye_glint(var_bases["warhorse_2"].copy(), 885, 332)
    wh3 = paint_subtle_far_eye_glint(var_bases["warhorse_3"].copy(), 885, 332)

    cm0 = bases["camel"]
    cm1, cm2, cm3 = var_bases["camel_1"], var_bases["camel_2"], var_bases["camel_3"]

    wf0 = bases["wolf"]
    wf1, wf2, wf3 = var_bases["wolf_1"], var_bases["wolf_2"], var_bases["wolf_3"]

    hy0 = bases["hyena"]
    hy1, hy2, hy3 = var_bases["hyena_1"], var_bases["hyena_2"], var_bases["hyena_3"]

    br0 = bases["boar"]
    br1, br2, br3 = var_bases["boar_1"], var_bases["boar_2"], var_bases["boar_3"]

    sp0 = bases["spider"]
    sp1, sp2, sp3 = var_bases["spider_1"], var_bases["spider_2"], var_bases["spider_3"]

    hh1, hh2, hh3 = var_bases["hellhound_1"], var_bases["hellhound_2"], var_bases["hellhound_3"]
    sr1, sr2, sr3 = var_bases["serpent_1"], var_bases["serpent_2"], var_bases["serpent_3"]

    skel_horse_shroud = [(105, 585), (275, 625), (320, 815), (155, 795), (96, 710)]
    bwh_f = paint_skeletal_rear_shroud_fill(bases["bone_warhorse"], wfs["horse_skel"], skel_horse_shroud, cloth_rgb=(44, 38, 34))
    hfd_f = paint_skeletal_rear_shroud_fill(bases["hellfire_destrier"], wfs["horse_skel"], skel_horse_shroud, cloth_rgb=(36, 26, 22))
    skel_camel_shroud = [(100, 585), (275, 625), (320, 820), (155, 800), (92, 715)]
    bcm_f = paint_skeletal_rear_shroud_fill(bases["bone_camel"], wfs["camel_skel"], skel_camel_shroud, cloth_rgb=(46, 39, 32))
    uni0 = bases["unicorn"]
    swh0 = remove_unicorn_horn_v4(uni0)
    nm0 = bases["nightmare"]
    ns0 = bases["necroserpent"]
    gns0 = bases["gilded_necroserpent"]

    def put(v_idx, mid, rgba, spill=None, rim=None):
        base_rec = v0_all[mid]
        sp_m = base_rec["spill"] if spill is None else spill
        rm = base_rec["rim"] if rim is None else rim
        out[v_idx][mid] = {
            "rgba": rgba, "family": base_rec["family"], "wf": base_rec["wf"],
            "blood": base_rec["blood"], "spill": sp_m, "rim": rm,
        }

    # ══════════════════ 1. HORSE FAMILY (10) ══════════════════
    for vi, src_w, g_kw in [
        (1, wh1, dict(r_m=1.08, g_m=1.04, b_m=0.98, sat_m=0.62, gamma=0.92, contrast=0.90, add_rgb=(10, 8, 6))),
        (2, wh2, dict(r_m=1.06, g_m=1.05, b_m=1.00, sat_m=0.35, gamma=0.92, contrast=0.88, add_rgb=(8, 8, 6))),
        (3, wh3, dict(r_m=1.16, g_m=1.10, b_m=1.02, sat_m=0.40, gamma=0.86, contrast=0.88, add_rgb=(20, 16, 12))),
    ]:
        m = color_grade(src_w, coat_wh, **g_kw)
        m = color_grade(m, sad_wh, r_m=0.92, g_m=0.88, b_m=0.82, sat_m=0.58, gamma=1.02)
        put(vi, "nag", m)

    put(1, "warhorse", wh1.copy())
    put(2, "warhorse", wh2.copy())
    put(3, "warhorse", wh3.copy())

    for vi, src_w, g_kw, rm in [
        (1, wh1, dict(r_m=0.96, g_m=0.88, b_m=0.86, sat_m=1.08, gamma=1.05, contrast=1.12), (24, 16, 14)),
        (2, wh2, dict(r_m=0.90, g_m=0.93, b_m=0.98, sat_m=0.45, gamma=1.04, contrast=1.16), (22, 22, 24)),
        (3, wh0, dict(r_m=0.96, g_m=0.90, b_m=0.88, sat_m=1.06, gamma=1.06, contrast=1.14), (24, 18, 16)),
    ]:
        m = color_grade(src_w, coat_wh, **g_kw)
        m = paint_saddle_accent(m, "knight_gold")
        m = paint_subtle_far_eye_glint(m, 885, 332)
        put(vi, "knight_warhorse", m, rim=rm)

    for vi, g_kw, dapple in [
        (1, dict(r_m=1.08, g_m=1.02, b_m=0.88, sat_m=1.12, gamma=0.95, contrast=1.02, add_rgb=(8, 4, -4)), False),
        (2, dict(r_m=0.95, g_m=0.97, b_m=1.02, sat_m=0.35, gamma=0.98, contrast=1.06, add_rgb=(0, 2, 6)), True),
        (3, dict(r_m=0.90, g_m=0.96, b_m=1.06, sat_m=0.42, gamma=0.97, contrast=1.08, add_rgb=(-2, 3, 10)), False),
    ]:
        m = color_grade(swh0, coat_wh, **g_kw)
        if dapple:
            m = paint_dapple_spots(m, f"swh_v{vi}", spot_rgb=(242, 244, 248), ring_rgb=(134, 142, 152), count=36, mask_f=coat_wh)
        m = paint_saddle_accent(m, "sanctum_gold")
        put(vi, "sanctum_warhorse", m)

    horn_lock = C.soft_mask(C.poly_mask((H, W), [(802, 286), (806, 210), (968, 48), (984, 88), (874, 286)]), blur_r=2.0)
    uni_coat = np.clip(coat_wh * (1.0 - horn_lock), 0.0, 1.0)
    for vi, g_kw, dapple in [
        (1, dict(r_m=0.94, g_m=0.97, b_m=1.02, sat_m=0.32, gamma=0.98, contrast=1.08, add_rgb=(0, 2, 6)), True),
        (2, dict(r_m=1.08, g_m=1.02, b_m=0.88, sat_m=1.14, gamma=0.94, contrast=1.02, add_rgb=(8, 4, -4)), False),
        (3, dict(r_m=0.88, g_m=0.96, b_m=1.08, sat_m=0.48, gamma=0.95, contrast=1.08, add_rgb=(-2, 4, 12)), False),
    ]:
        m = color_grade(uni0, uni_coat, **g_kw)
        if dapple:
            m = paint_dapple_spots(m, f"uni_v{vi}", spot_rgb=(244, 246, 250), ring_rgb=(132, 140, 154), count=34, mask_f=uni_coat)
        put(vi, "unicorn", m)

    for vi, g_kw, rot_rgb, rm in [
        (1, dict(r_m=0.78, g_m=0.68, b_m=0.56, sat_m=0.86, gamma=1.16, contrast=1.18), (44, 30, 20), (24, 18, 14)),
        (2, dict(r_m=1.16, g_m=1.16, b_m=1.14, sat_m=0.20, gamma=0.84, contrast=1.16, add_rgb=(14, 14, 14)), (178, 174, 166), (26, 24, 22)),
        (3, dict(r_m=0.84, g_m=0.92, b_m=0.82, sat_m=0.45, gamma=1.04, contrast=1.12), (56, 70, 52), (22, 24, 20)),
    ]:
        m = color_grade(bwh_f, coat_wh, **g_kw)
        m = color_grade(m, sad_wh, r_m=0.88, g_m=0.84, b_m=0.78, sat_m=0.55)
        m = paint_decay_mottling(m, f"bnag_v{vi}", blotch_rgb=rot_rgb, count=16, alpha=88, mask_f=coat_wh)
        m = paint_bone_cracks(m, f"bnag_v{vi}", count=13, mask_f=coat_wh)
        m = paint_dual_eyes(m, (768, 336), (882, 332), 20, 18, (10, 8, 6), (18, 14, 12), dark_socket=True)
        put(vi, "bone_nag", m, rim=rm)

    for vi, g_kw, eye_core, eye_glow, crk_glow, rm in [
        (1, dict(r_m=0.80, g_m=0.78, b_m=0.78, sat_m=0.32, gamma=1.10, contrast=1.24), (244, 252, 255), (168, 212, 232), None, (18, 18, 20)),
        (2, dict(r_m=1.06, g_m=0.92, b_m=0.70, sat_m=0.95, gamma=1.08, contrast=1.16), (210, 255, 222), (62, 212, 148), None, (26, 20, 14)),
        (3, dict(r_m=1.12, g_m=1.18, b_m=1.24, sat_m=0.28, gamma=0.82, contrast=1.22, add_rgb=(12, 18, 26)), (220, 244, 255), (56, 132, 248), (112, 188, 242), (18, 24, 32)),
    ]:
        m = color_grade(bwh_f, coat_wh, **g_kw)
        m = paint_bone_cracks(m, f"bwh_v{vi}", glow_rgb=crk_glow, count=12, mask_f=coat_wh)
        m = paint_dual_eyes(m, (768, 336), (882, 332), 18, 16, eye_core, eye_glow)
        put(vi, "bone_warhorse", m, spill="none" if vi == 2 else "green", rim=rm)

    rib_win = C.soft_mask(C.poly_mask((H, W), [(300, 660), (540, 675), (565, 815), (310, 800)]), blur_r=4.0)
    neck_win = C.soft_mask(C.poly_mask((H, W), [(610, 420), (690, 400), (695, 515), (618, 528)]), blur_r=4.0)
    for vi, g_kw, rot_rgb, eye_c, eye_g, extra_st, rm in [
        (1, dict(r_m=0.64, g_m=0.58, b_m=0.70, sat_m=0.52, gamma=1.16, contrast=1.22), (56, 32, 54), (206, 198, 216), (124, 110, 142), True, (22, 18, 24)),
        (2, dict(r_m=1.06, g_m=1.02, b_m=0.88, sat_m=0.34, gamma=0.92, contrast=1.14, add_rgb=(10, 8, 4)), (148, 134, 108), (218, 214, 196), (146, 138, 118), False, (28, 24, 18)),
        (3, dict(r_m=0.80, g_m=0.62, b_m=0.58, sat_m=0.72, gamma=1.10, contrast=1.20), (96, 24, 22), (216, 196, 186), (148, 92, 82), True, (26, 16, 16)),
    ]:
        m = color_grade(bases["warhorse"], coat_wh, **g_kw)
        splice_m = np.clip(np.maximum(rib_win, neck_win), 0.0, 1.0)[:, :, None] * (bwh_f[:, :, 3:4].astype(np.float32) / 255.0)
        mf = m.astype(np.float32)
        mf[:, :, :3] = mf[:, :, :3] * (1.0 - splice_m) + bwh_f[:, :, :3].astype(np.float32) * splice_m
        m = np.clip(np.round(mf), 0, 255).astype(np.uint8)
        m = paint_decay_mottling(m, f"rwh_v{vi}", blotch_rgb=rot_rgb, count=24, alpha=110, mask_f=coat_wh)
        stitches = [
            [(148, 540), (205, 605), (248, 668)],
            [(565, 595), (632, 650), (688, 695)],
            [(775, 420), (835, 452), (882, 478)],
        ]
        if extra_st:
            stitches.append([(170, 495), (245, 540), (295, 595)])
        m = paint_necrotic_stitches(m, stitches)
        if vi == 2:
            m = paint_bone_cracks(m, "rwh_v2", count=10, mask_f=coat_wh)
        if vi == 3:
            m = paint_blood_muzzle_and_scars(m, [(585, 650, 38, 26), (820, 495, 28, 22)], [([(548, 610), (642, 675)], 12)])
        m = paint_dual_eyes(m, (754, 336), (885, 332), 14, 12, eye_c, eye_g)
        put(vi, "rotten_warhorse", m, rim=rm)

    for vi, g_kw, target_glow, eye_c, eye_g, crk_g, rm in [
        (1, dict(r_m=0.88, g_m=0.66, b_m=0.64, sat_m=0.88, gamma=1.12, contrast=1.24), (235, 36, 22), (255, 206, 148), (228, 26, 18), (224, 42, 22), (24, 12, 12)),
        (2, dict(r_m=1.18, g_m=1.14, b_m=1.08, sat_m=0.38, gamma=0.86, contrast=1.18, add_rgb=(16, 14, 12)), (248, 184, 48), (255, 248, 178), (238, 162, 28), (232, 152, 34), (26, 20, 16)),
        (3, dict(r_m=0.78, g_m=0.78, b_m=0.84, sat_m=0.28, gamma=1.10, contrast=1.30), (255, 224, 108), (255, 255, 220), (250, 198, 56), (248, 192, 68), (18, 16, 18)),
    ]:
        m = color_grade(hfd_f, coat_wh, **g_kw)
        m = recolor_glow_regions(m, (345.0, 58.0), target_glow, sat_min=0.36, val_min=0.40, mask_f=coat_wh)
        if vi == 3:
            m = paint_flames(m, [(592, 290, 558, 215, 18), (648, 255, 622, 175, 19), (702, 226, 686, 152, 17)], palette="amber", clip_inside=False)
        m = paint_bone_cracks(m, f"hfd_v{vi}", glow_rgb=crk_g, count=10, mask_f=coat_wh)
        m = paint_dual_eyes(m, (764, 336), (882, 332), 18, 15, eye_c, eye_g)
        put(vi, "hellfire_destrier", m, rim=rm)

    for vi, g_kw, target_glow, eye_c, eye_g, crk_g, rm in [
        (1, dict(r_m=0.72, g_m=0.92, b_m=0.98, sat_m=0.75, gamma=1.08, contrast=1.20), (62, 228, 212), (222, 255, 252), (52, 222, 214), (66, 216, 208), (14, 24, 26)),
        (2, dict(r_m=1.14, g_m=0.72, b_m=1.08, sat_m=1.05, gamma=1.10, contrast=1.24), (196, 68, 228), (252, 218, 255), (186, 48, 218), (182, 58, 214), (24, 14, 28)),
        (3, dict(r_m=0.94, g_m=0.98, b_m=1.08, sat_m=0.22, gamma=0.96, contrast=1.22, add_rgb=(4, 8, 14)), (214, 238, 252), (248, 254, 255), (168, 214, 242), (188, 224, 244), (18, 22, 28)),
    ]:
        m = color_grade(nm0, coat_wh, **g_kw)
        m = recolor_glow_regions(m, (165.0, 290.0), target_glow, sat_min=0.28, val_min=0.35, mask_f=coat_wh)
        m = paint_bone_cracks(m, f"nm_v{vi}", glow_rgb=crk_g, count=8, mask_f=coat_wh)
        m = paint_dual_eyes(m, (754, 336), (885, 332), 16, 13, eye_c, eye_g)
        put(vi, "nightmare", m, rim=rm)

    # ══════════════════ 2. WOLF FAMILY (7) ══════════════════
    put(1, "dire_mount_wolf", wf1.copy())
    put(2, "dire_mount_wolf", wf2.copy())
    put(3, "dire_mount_wolf", wf3.copy())

    for vi, src_w, g_kw, rm in [
        (1, wf1, dict(r_m=0.88, g_m=0.90, b_m=0.96, sat_m=0.72, gamma=1.04, contrast=1.14), (18, 18, 20)),
        (2, wf2, dict(r_m=0.90, g_m=0.94, b_m=1.00, sat_m=0.52, gamma=1.04, contrast=1.16), (22, 22, 26)),
        (3, wf3, dict(r_m=0.92, g_m=0.90, b_m=0.88, sat_m=0.88, gamma=1.06, contrast=1.16), (24, 20, 18)),
    ]:
        m = color_grade(src_w, coat_wh, **g_kw)
        m = paint_saddle_accent(m, "heavy_iron")
        m = paint_dual_eyes(m, (790, 422), (882, 420), 12, 9, (245, 208, 72), (195, 138, 28))
        put(vi, "tamed_direwolf", m, rim=rm)

    for vi, src_w, sp_base, sp_tip, rm in [
        (1, wf1, (32, 30, 34), (72, 68, 76), (20, 14, 16)),
        (2, wf2, (118, 122, 130), (192, 196, 204), (24, 20, 22)),
        (3, wf0, (72, 68, 64), (124, 118, 112), (24, 18, 16)),
    ]:
        m = color_grade(src_w, coat_wh, r_m=1.02, g_m=0.94, b_m=0.92, sat_m=1.05, gamma=1.04, contrast=1.16)
        m = paint_dorsal_spines(m, [
            (560, 392, 535, 336, 14), (602, 368, 580, 308, 15), (645, 344, 632, 286, 14),
            (172, 472, 142, 428, 13), (225, 452, 202, 405, 13),
        ], base_rgb=sp_base, tip_rgb=sp_tip, outline_rgb=(22, 14, 12), behind=True)
        m = paint_blood_muzzle_and_scars(
            m, [(858, 558, 36, 24), (892, 538, 24, 18), (642, 622, 28, 18)],
            [([(568, 585), (628, 635), (678, 662)], 12), ([(168, 560), (225, 612)], 11)],
        )
        m = paint_dual_eyes(m, (790, 422), (882, 420), 14, 10, (255, 195, 160), (225, 28, 20))
        put(vi, "frenzied_direwolf", m, rim=rm)

    for vi, g_kw, rot_rgb, bone_c, eye_c, eye_g, rm in [
        (1, dict(r_m=0.62, g_m=0.58, b_m=0.72, sat_m=0.55, gamma=1.14, contrast=1.22), (54, 30, 56), (176, 166, 154), (204, 194, 214), (122, 108, 138), (22, 18, 24)),
        (2, dict(r_m=1.08, g_m=1.04, b_m=0.88, sat_m=0.32, gamma=0.90, contrast=1.14, add_rgb=(10, 8, 4)), (152, 140, 114), (222, 216, 198), (218, 214, 196), (148, 142, 120), (26, 24, 18)),
        (3, dict(r_m=0.80, g_m=0.62, b_m=0.58, sat_m=0.72, gamma=1.10, contrast=1.22), (98, 22, 20), (196, 174, 154), (214, 192, 182), (144, 88, 78), (26, 16, 16)),
    ]:
        m = color_grade(wf0, coat_wh, **g_kw)
        m = paint_decay_mottling(m, f"rwf_v{vi}", blotch_rgb=rot_rgb, count=20, alpha=105, mask_f=coat_wh)
        m = paint_exposed_ribs(m, 590, 695, 74, 50, n_ribs=5, tilt_deg=12.0, bone_rgb=bone_c)
        m = paint_exposed_ribs(m, 192, 625, 50, 36, n_ribs=3, tilt_deg=-10.0, bone_rgb=bone_c)
        m = paint_necrotic_stitches(m, [
            [(138, 540), (195, 590), (255, 640)],
            [(540, 545), (605, 592), (668, 625)],
            [(748, 490), (805, 512)],
        ])
        if vi == 2:
            m = paint_bone_cracks(m, "rwf_v2", count=10, mask_f=coat_wh)
        m = paint_dual_eyes(m, (790, 422), (882, 420), 12, 9, eye_c, eye_g)
        put(vi, "rotten_wolf", m, rim=rm)

    for vi, g_kw, sp_b, sp_t, eye_c, eye_g, crk_g, sp_m, rm in [
        (1, dict(r_m=1.16, g_m=1.18, b_m=1.20, sat_m=0.14, gamma=0.82, contrast=1.22, add_rgb=(18, 20, 22)), (204, 210, 216), (246, 250, 255), (246, 252, 255), (168, 208, 232), None, "green", (24, 26, 30)),
        (2, dict(r_m=0.58, g_m=0.68, b_m=0.84, sat_m=0.52, gamma=1.16, contrast=1.30), (96, 136, 178), (186, 224, 252), (212, 242, 255), (56, 148, 252), (96, 182, 248), "green", (14, 20, 30)),
        (3, dict(r_m=0.82, g_m=0.96, b_m=0.90, sat_m=0.48, gamma=0.96, contrast=1.20, add_rgb=(-2, 8, 4)), (134, 194, 176), (212, 248, 234), (218, 255, 236), (62, 218, 162), (76, 208, 164), "none", (16, 28, 24)),
    ]:
        m = color_grade(wf0, coat_wh, **g_kw)
        m = paint_bone_cracks(m, f"udw_v{vi}", glow_rgb=crk_g, count=9, mask_f=coat_wh)
        m = paint_dorsal_spines(m, [
            (568, 392, 548, 338, 12), (612, 365, 598, 308, 13), (656, 342, 650, 290, 12),
        ], base_rgb=sp_b, tip_rgb=sp_t, outline_rgb=(20, 32, 40), behind=True)
        m = paint_dual_eyes(m, (790, 422), (882, 420), 14, 10, eye_c, eye_g)
        put(vi, "undead_direwolf", m, spill=sp_m, rim=rm)

    for vi, g_kw, bone_c, cav_c, rib_g, fl_pal, eye_c, eye_g, crk_g, rm in [
        (1, dict(r_m=0.62, g_m=0.40, b_m=0.42, sat_m=0.68, gamma=1.18, contrast=1.34), (138, 92, 84), (48, 10, 10), (228, 36, 22), "crimson", (255, 202, 152), (228, 28, 20), (224, 48, 24), (26, 12, 14)),
        (2, dict(r_m=0.94, g_m=0.92, b_m=0.90, sat_m=0.22, gamma=0.96, contrast=1.24, add_rgb=(8, 8, 6)), (182, 168, 148), (38, 24, 10), (238, 174, 38), "amber", (255, 248, 176), (236, 164, 28), (234, 172, 44), (24, 22, 18)),
        (3, dict(r_m=0.72, g_m=0.64, b_m=0.58, sat_m=0.32, gamma=1.08, contrast=1.32, add_rgb=(4, 2, 0)), (192, 178, 156), (44, 22, 10), (252, 206, 86), "amber", (255, 252, 198), (246, 176, 44), (246, 186, 62), (24, 18, 14)),
    ]:
        m = color_grade(wf0, coat_wh, **g_kw)
        m = paint_bone_cracks(m, f"fhw_v{vi}", glow_rgb=crk_g, count=9, mask_f=coat_wh)
        m = paint_exposed_ribs(m, 592, 692, 72, 48, n_ribs=4, tilt_deg=14.0, bone_rgb=bone_c, cavity_rgb=cav_c, glow_rgb=rib_g)
        m = paint_flames(m, [
            (565, 392, 522, 326, 18), (618, 362, 582, 288, 20), (668, 336, 642, 272, 18),
        ], palette=fl_pal, clip_inside=False)
        m = paint_dual_eyes(m, (790, 422), (882, 420), 15, 11, eye_c, eye_g)
        put(vi, "frenzied_hellwolf", m, rim=rm)

    for vi, g_kw, sp_b, sp_t, fl_pal, eye_c, eye_g, sp_m, rm in [
        (1, dict(r_m=0.62, g_m=0.68, b_m=0.76, sat_m=0.22, gamma=1.10, contrast=1.32, add_rgb=(8, 12, 16)), (204, 212, 222), (248, 252, 255), "icewhite", (248, 254, 255), (178, 216, 240), "green", (18, 22, 28)),
        (2, dict(r_m=0.56, g_m=0.46, b_m=0.74, sat_m=0.68, gamma=1.18, contrast=1.36), (174, 164, 194), (234, 224, 248), "violet", (248, 220, 255), (176, 78, 244), "green", (20, 14, 28)),
        (3, dict(r_m=0.46, g_m=0.62, b_m=0.58, sat_m=0.55, gamma=1.18, contrast=1.34), (156, 192, 178), (222, 248, 236), "emerald", (218, 255, 238), (58, 216, 162), "none", (14, 24, 22)),
    ]:
        m = color_grade(wf0, coat_wh, **g_kw)
        m = paint_saddle_accent(m, "heavy_iron")
        m = paint_dorsal_spines(m, [
            (145, 488, 102, 425, 15), (205, 456, 172, 382, 17), (268, 438, 245, 368, 16),
            (555, 395, 522, 318, 18), (608, 365, 582, 280, 19), (660, 338, 646, 260, 18),
        ], base_rgb=sp_b, tip_rgb=sp_t, outline_rgb=(16, 20, 26), behind=True)
        m = paint_flames(m, [
            (548, 398, 502, 326, 18), (600, 368, 560, 286, 20), (652, 342, 620, 268, 18),
        ], palette=fl_pal, clip_inside=False)
        m = paint_dual_eyes(m, (790, 422), (882, 420), 15, 12, eye_c, eye_g)
        put(vi, "hellwolf_king", m, spill=sp_m, rim=rm)

    # ══════════════════ 3. HYENA FAMILY (4) ══════════════════
    put(1, "tamed_hyena", hy1.copy())
    put(2, "tamed_hyena", hy2.copy())
    put(3, "tamed_hyena", hy3.copy())

    for vi, src_h, sp_b, sp_t, rm in [
        (1, hy1, (54, 34, 24), (96, 58, 38), (24, 16, 14)),
        (2, hy2, (58, 52, 48), (108, 98, 90), (24, 20, 18)),
        (3, hy3, (96, 94, 90), (156, 152, 146), (26, 22, 20)),
    ]:
        m = color_grade(src_h, coat_wh, r_m=1.02, g_m=0.94, b_m=0.90, sat_m=1.06, gamma=1.05, contrast=1.18)
        m = paint_dorsal_spines(m, [
            (555, 405, 528, 338, 15), (602, 376, 582, 302, 16), (652, 348, 638, 278, 16),
        ], base_rgb=sp_b, tip_rgb=sp_t, outline_rgb=(24, 14, 10), behind=True)
        m = paint_blood_muzzle_and_scars(
            m, [(842, 556, 36, 26), (885, 535, 24, 18), (620, 645, 26, 18)],
            [([(568, 595), (628, 642), (678, 672)], 12), ([(168, 565), (222, 620)], 11)],
        )
        m = paint_dual_eyes(m, (788, 424), (885, 420), 14, 11, (255, 198, 155), (228, 28, 18))
        put(vi, "frenzied_hyena", m, rim=rm)

    for vi, g_kw, rot_rgb, bone_c, eye_c, eye_g, rm in [
        (1, dict(r_m=0.62, g_m=0.56, b_m=0.70, sat_m=0.52, gamma=1.16, contrast=1.22), (56, 30, 56), (176, 166, 154), (204, 194, 214), (122, 108, 138), (22, 18, 24)),
        (2, dict(r_m=1.06, g_m=1.02, b_m=0.88, sat_m=0.30, gamma=0.92, contrast=1.16, add_rgb=(8, 8, 4)), (150, 138, 112), (224, 218, 198), (218, 214, 196), (146, 140, 118), (26, 24, 18)),
        (3, dict(r_m=0.78, g_m=0.60, b_m=0.56, sat_m=0.72, gamma=1.12, contrast=1.22), (96, 22, 20), (196, 174, 154), (214, 192, 182), (144, 88, 78), (26, 16, 16)),
    ]:
        m = color_grade(hy0, coat_wh, **g_kw)
        m = paint_decay_mottling(m, f"rhy_v{vi}", blotch_rgb=rot_rgb, count=20, alpha=105, mask_f=coat_wh)
        m = paint_exposed_ribs(m, 596, 692, 72, 48, n_ribs=5, tilt_deg=12.0, bone_rgb=bone_c)
        m = paint_exposed_ribs(m, 188, 625, 48, 34, n_ribs=3, tilt_deg=-8.0, bone_rgb=bone_c)
        m = paint_necrotic_stitches(m, [
            [(136, 545), (195, 595), (252, 648)],
            [(545, 550), (610, 595), (672, 628)],
            [(748, 495), (805, 515)],
        ])
        if vi == 2:
            m = paint_bone_cracks(m, "rhy_v2", count=10, mask_f=coat_wh)
        m = paint_dual_eyes(m, (788, 424), (885, 420), 12, 10, eye_c, eye_g)
        put(vi, "rotten_hyena", m, rim=rm)

    for vi, g_kw, sp_b, sp_t, cav_c, rib_g, fl_pal, eye_c, eye_g, sp_m, rm in [
        (1, dict(r_m=0.56, g_m=0.66, b_m=0.78, sat_m=0.55, gamma=1.14, contrast=1.28), (156, 184, 202), (214, 240, 252), (14, 26, 36), (74, 208, 248), "soulblue", (222, 252, 255), (72, 208, 248), "green", (16, 22, 28)),
        (2, dict(r_m=0.82, g_m=0.76, b_m=0.52, sat_m=0.72, gamma=1.10, contrast=1.26), (196, 184, 138), (242, 232, 178), (32, 26, 12), (228, 178, 42), "amber", (255, 246, 172), (228, 168, 32), "green", (24, 20, 14)),
        (3, dict(r_m=0.92, g_m=0.94, b_m=0.96, sat_m=0.22, gamma=0.94, contrast=1.24, add_rgb=(8, 10, 12)), (198, 206, 212), (244, 248, 252), (22, 28, 32), (186, 224, 242), "icewhite", (246, 252, 255), (172, 214, 238), "green", (22, 24, 26)),
    ]:
        m = color_grade(hy0, coat_wh, **g_kw)
        m = paint_bone_cracks(m, f"frh_v{vi}", glow_rgb=rib_g if vi == 2 else None, count=8, mask_f=coat_wh)
        m = paint_dorsal_spines(m, [
            (158, 478, 120, 415, 14), (218, 452, 188, 385, 15),
            (572, 392, 544, 318, 16), (626, 362, 608, 286, 17),
        ], base_rgb=sp_b, tip_rgb=sp_t, outline_rgb=(18, 22, 22), behind=True)
        m = paint_exposed_ribs(m, 596, 692, 74, 50, n_ribs=5, tilt_deg=12.0, bone_rgb=sp_b, cavity_rgb=cav_c, glow_rgb=rib_g)
        m = paint_flames(m, [(582, 388, 548, 318, 16), (636, 358, 610, 286, 17)], palette=fl_pal, clip_inside=False)
        m = paint_dual_eyes(m, (788, 424), (885, 420), 14, 11, eye_c, eye_g)
        put(vi, "frenzied_rotten_hyena", m, spill=sp_m, rim=rm)

    # ══════════════════ 4. BOAR FAMILY (4) ══════════════════
    put(1, "war_boar", br1.copy())
    put(2, "war_boar", br2.copy())
    put(3, "war_boar", br3.copy())

    for vi, src_b, g_kw, sp_b, sp_t, rm in [
        (1, br1, dict(r_m=0.86, g_m=0.88, b_m=0.94, sat_m=0.58, gamma=1.06, contrast=1.18), (94, 104, 116), (186, 198, 210), (18, 20, 24)),
        (2, br2, dict(r_m=0.92, g_m=0.94, b_m=0.98, sat_m=0.42, gamma=1.02, contrast=1.18), (124, 134, 146), (212, 220, 228), (22, 24, 26)),
        (3, br3, dict(r_m=0.96, g_m=0.90, b_m=0.86, sat_m=0.95, gamma=1.04, contrast=1.18), (126, 112, 98), (206, 188, 162), (24, 20, 18)),
    ]:
        m = color_grade(src_b, coat_wh, **g_kw)
        m = paint_saddle_accent(m, "heavy_iron")
        m = paint_dorsal_spines(m, [
            (165, 462, 132, 405, 14), (225, 444, 200, 382, 15),
            (572, 380, 548, 308, 16), (625, 355, 608, 276, 18), (682, 336, 674, 258, 19),
            (738, 338, 742, 266, 18), (792, 354, 804, 290, 15),
        ], base_rgb=sp_b, tip_rgb=sp_t, outline_rgb=(20, 22, 26), behind=True)
        ov_tusk = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        dt = ImageDraw.Draw(ov_tusk)
        dt.polygon([(748, 575), (784, 558), (796, 594), (758, 610)], fill=(*sp_b, 245), outline=(22, 22, 26, 250))
        dt.polygon([(906, 552), (944, 535), (948, 568), (912, 584)], fill=(*sp_b, 245), outline=(22, 22, 26, 250))
        m = _composite_over(m, ov_tusk)
        put(vi, "ironmane_boar", m, rim=rm)

    for vi, g_kw, rot_rgb, bone_c, eye_c, eye_g, rm in [
        (1, dict(r_m=0.62, g_m=0.58, b_m=0.70, sat_m=0.50, gamma=1.16, contrast=1.24), (54, 30, 56), (176, 166, 154), (204, 194, 214), (122, 108, 138), (22, 18, 24)),
        (2, dict(r_m=1.08, g_m=1.04, b_m=0.88, sat_m=0.30, gamma=0.90, contrast=1.16, add_rgb=(10, 8, 4)), (152, 138, 114), (224, 218, 198), (218, 214, 196), (146, 140, 118), (26, 24, 18)),
        (3, dict(r_m=0.80, g_m=0.62, b_m=0.58, sat_m=0.72, gamma=1.12, contrast=1.24), (98, 22, 20), (196, 174, 154), (214, 192, 182), (144, 88, 78), (26, 16, 16)),
    ]:
        m = color_grade(br0, coat_wh, **g_kw)
        m = paint_decay_mottling(m, f"rbr_v{vi}", blotch_rgb=rot_rgb, count=22, alpha=105, mask_f=coat_wh)
        m = paint_exposed_ribs(m, 595, 692, 74, 48, n_ribs=5, tilt_deg=12.0, bone_rgb=bone_c)
        m = paint_exposed_ribs(m, 192, 615, 50, 35, n_ribs=3, tilt_deg=-10.0, bone_rgb=bone_c)
        m = paint_necrotic_stitches(m, [
            [(142, 540), (198, 592), (250, 648)],
            [(545, 552), (608, 598), (668, 632)],
            [(715, 510), (765, 530)],
        ])
        if vi == 2:
            m = paint_bone_cracks(m, "rbr_v2", count=10, mask_f=coat_wh)
        m = paint_dual_eyes(m, (755, 474), (862, 474), 12, 10, eye_c, eye_g)
        put(vi, "rotten_boar", m, rim=rm)

    for vi, g_kw, sp_b, sp_t, cav_c, rib_g, eye_c, eye_g, sp_m, rm in [
        (1, dict(r_m=0.62, g_m=0.74, b_m=0.58, sat_m=0.60, gamma=1.14, contrast=1.28), (112, 92, 76), (178, 146, 114), (16, 30, 16), (86, 222, 66), (222, 255, 174), (86, 224, 62), "none", (18, 24, 16)),
        (2, dict(r_m=0.62, g_m=0.52, b_m=0.50, sat_m=0.45, gamma=1.20, contrast=1.34), (82, 78, 82), (162, 148, 136), (38, 14, 10), (238, 92, 26), (255, 224, 134), (238, 84, 22), "green", (24, 16, 14)),
        (3, dict(r_m=0.90, g_m=0.94, b_m=1.00, sat_m=0.22, gamma=0.94, contrast=1.26, add_rgb=(10, 12, 16)), (132, 144, 158), (226, 236, 246), (18, 26, 32), (188, 228, 248), (246, 252, 255), (174, 218, 242), "green", (20, 24, 28)),
    ]:
        m = color_grade(br0, coat_wh, **g_kw)
        m = paint_bone_cracks(m, f"irb_v{vi}", glow_rgb=rib_g if vi == 2 else None, count=9, mask_f=coat_wh)
        m = paint_dorsal_spines(m, [
            (165, 462, 125, 396, 15), (225, 444, 195, 370, 17),
            (572, 380, 542, 296, 18), (625, 355, 606, 266, 20), (682, 336, 672, 248, 20),
            (738, 338, 742, 256, 18), (792, 354, 806, 282, 15),
        ], base_rgb=sp_b, tip_rgb=sp_t, outline_rgb=(18, 20, 24), behind=True)
        m = paint_exposed_ribs(m, 595, 692, 74, 48, n_ribs=5, tilt_deg=12.0, bone_rgb=(190, 186, 168), cavity_rgb=cav_c, glow_rgb=rib_g)
        m = paint_necrotic_stitches(m, [[(142, 540), (198, 592), (250, 648)], [(545, 552), (608, 598)]])
        m = paint_blood_muzzle_and_scars(m, [(768, 548, 26, 20), (932, 515, 22, 18)], [])
        m = paint_dual_eyes(m, (755, 474), (862, 474), 14, 11, eye_c, eye_g)
        put(vi, "ironmane_rotten_boar", m, spill=sp_m, rim=rm)

    # ══════════════════ 5. CAMEL FAMILY (4) ══════════════════
    put(1, "camel", cm1.copy())
    put(2, "camel", cm2.copy())
    put(3, "camel", cm3.copy())

    for vi, src_c, g_kw, rm in [
        (1, cm0, dict(r_m=0.98, g_m=0.92, b_m=0.80, sat_m=1.14, gamma=1.06, contrast=1.16), (28, 20, 14)),
        (2, cm2, dict(r_m=0.90, g_m=0.84, b_m=0.80, sat_m=1.08, gamma=1.08, contrast=1.18), (22, 16, 14)),
        (3, cm3, dict(r_m=0.94, g_m=0.94, b_m=0.96, sat_m=0.45, gamma=1.04, contrast=1.16), (26, 24, 22)),
    ]:
        m = color_grade(src_c, coat_wh, **g_kw)
        m = paint_saddle_accent(m, "southern_crimson")
        put(vi, "war_camel", m, rim=rm)

    for vi, g_kw, rot_rgb, rm in [
        (1, dict(r_m=1.16, g_m=1.16, b_m=1.14, sat_m=0.18, gamma=0.82, contrast=1.18, add_rgb=(16, 16, 16)), (182, 178, 170), (26, 24, 22)),
        (2, dict(r_m=0.76, g_m=0.66, b_m=0.54, sat_m=0.84, gamma=1.18, contrast=1.22), (48, 32, 22), (24, 18, 14)),
        (3, dict(r_m=0.86, g_m=0.94, b_m=0.98, sat_m=0.35, gamma=1.02, contrast=1.16), (76, 88, 92), (20, 24, 26)),
    ]:
        m = color_grade(bcm_f, coat_wh, **g_kw)
        m = paint_decay_mottling(m, f"bcm_v{vi}", blotch_rgb=rot_rgb, count=14, alpha=82, mask_f=coat_wh)
        m = paint_bone_cracks(m, f"bcm_v{vi}", count=13, mask_f=coat_wh)
        put(vi, "bone_camel", m, rim=rm)

    for vi, g_kw, band_c, eye_c, eye_g, sp_m, rm in [
        (1, dict(r_m=0.74, g_m=0.68, b_m=0.62, sat_m=0.72, gamma=1.18, contrast=1.22), (176, 128, 58), (255, 240, 152), (236, 152, 28), "green", (24, 18, 14)),
        (2, dict(r_m=1.12, g_m=1.12, b_m=1.08, sat_m=0.22, gamma=0.86, contrast=1.18, add_rgb=(12, 12, 10)), (168, 130, 68), (214, 255, 176), (74, 218, 62), "none", (24, 22, 18)),
        (3, dict(r_m=0.82, g_m=0.92, b_m=0.96, sat_m=0.45, gamma=1.04, contrast=1.20), (118, 156, 138), (246, 252, 255), (174, 218, 242), "green", (18, 24, 26)),
    ]:
        m = color_grade(bcm_f, coat_wh, **g_kw)
        m = paint_bone_cracks(m, f"bwc_v{vi}", count=11, mask_f=coat_wh)
        m = paint_saddle_accent(m, "southern_crimson")
        ov_brz = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        db = ImageDraw.Draw(ov_brz)
        for (p0, p1) in [((685, 495), (748, 478)), ((692, 428), (754, 415)), ((535, 650), (655, 712))]:
            db.line([p0, p1], fill=(28, 20, 14, 250), width=18)
            db.line([p0, p1], fill=(*band_c, 250), width=10)
            db.line([p0, p1], fill=(min(255, band_c[0] + 48), min(255, band_c[1] + 48), min(255, band_c[2] + 36), 220), width=3)
        m = _composite_over(m, ov_brz)
        m = paint_dual_eyes(m, (780, 296), (878, 286), 16, 14, eye_c, eye_g)
        put(vi, "bone_war_camel", m, spill=sp_m, rim=rm)

    # ══════════════════ 6. SPIDER FAMILY (4) ══════════════════
    sp_eyes = [(771, 422, 10), (791, 444, 14), (829, 462, 18), (857, 482, 9), (880, 456, 14), (872, 426, 8)]

    put(1, "spider", sp1.copy())
    put(2, "spider", sp2.copy())
    put(3, "spider", sp3.copy())

    for vi, src_s, rm in [(1, sp1, (18, 22, 22)), (2, sp2, (24, 16, 16)), (3, sp3, (22, 20, 14))]:
        m = color_grade(src_s, coat_sp, r_m=0.88, g_m=0.92, b_m=0.88, sat_m=0.92, gamma=1.06, contrast=1.14)
        ov_ven = Image.new("RGBA", (W, H), (0, 0, 0, 0))
        dv = ImageDraw.Draw(ov_ven)
        for (vx, vy, rx, ry) in [(170, 456, 26, 15), (226, 444, 22, 13), (142, 535, 20, 12), (644, 386, 26, 14), (694, 384, 20, 11)]:
            dv.ellipse([vx - rx, vy - ry, vx + rx, vy + ry], fill=(22, 44, 18, 230))
            dv.ellipse([vx - rx * 0.78, vy - ry * 0.78, vx + rx * 0.78, vy + ry * 0.78], fill=(78, 208, 62, 235))
            dv.ellipse([vx - rx * 0.38, vy - ry * 0.38, vx + rx * 0.38, vy + ry * 0.38], fill=(168, 246, 118, 240))
        for (fx, fy) in [(841, 608), (886, 594), (922, 582)]:
            dv.polygon([(fx - 7, fy - 24), (fx + 7, fy - 24), (fx + 4, fy + 16), (fx, fy + 26), (fx - 4, fy + 16)], fill=(68, 214, 58, 235), outline=(20, 48, 16, 235))
            dv.ellipse([fx - 4, fy + 12, fx + 4, fy + 22], fill=(182, 255, 132, 250))
        m = _composite_over(m, ov_ven.filter(ImageFilter.GaussianBlur(radius=0.8)))
        for (ex, ey, er) in sp_eyes:
            m = paint_glowing_eye(m, ex, ey, er, er, (215, 255, 165), (72, 224, 56))
        put(vi, "venomfang_spider", m, spill="none", rim=rm)

    for vi, g_kw, rot_rgb, eye_c, eye_g, rm in [
        (1, dict(r_m=0.86, g_m=0.92, b_m=0.96, sat_m=0.22, gamma=0.94, contrast=1.16, add_rgb=(8, 10, 12)), (116, 124, 122), (216, 222, 224), (144, 152, 154), (24, 26, 28)),
        (2, dict(r_m=0.68, g_m=0.60, b_m=0.76, sat_m=0.48, gamma=1.12, contrast=1.22), (56, 34, 60), (204, 194, 214), (124, 110, 140), (22, 18, 24)),
        (3, dict(r_m=1.08, g_m=1.00, b_m=0.76, sat_m=0.58, gamma=0.92, contrast=1.18, add_rgb=(10, 6, -2)), (148, 126, 78), (222, 216, 184), (154, 144, 106), (26, 22, 16)),
    ]:
        m = color_grade(sp0, coat_sp, **g_kw)
        m = paint_decay_mottling(m, f"rsp_v{vi}", blotch_rgb=rot_rgb, count=20, alpha=100, mask_f=coat_sp)
        m = paint_bone_cracks(m, f"rsp_v{vi}", count=13, mask_f=coat_sp)
        m = paint_necrotic_stitches(m, [
            [(128, 495), (195, 550), (252, 622)],
            [(576, 422), (648, 452), (714, 482)],
            [(565, 650), (642, 696), (705, 718)],
        ])
        for (ex, ey, er) in sp_eyes[:5]:
            m = paint_glowing_eye(m, ex, ey, er, er, eye_c, eye_g)
        put(vi, "rotten_spider", m, rim=rm)

    for vi, g_kw, eye_c, eye_g, crk_g, sp_m, rm in [
        (1, dict(r_m=1.28, g_m=1.32, b_m=1.38, sat_m=0.14, gamma=0.80, contrast=1.30, add_rgb=(18, 20, 24)), (246, 252, 255), (176, 218, 240), (142, 188, 216), "green", (22, 24, 28)),
        (2, dict(r_m=1.38, g_m=1.28, b_m=1.04, sat_m=0.45, gamma=0.80, contrast=1.28, add_rgb=(18, 12, 4)), (218, 255, 168), (74, 224, 58), (82, 212, 66), "none", (24, 22, 16)),
        (3, dict(r_m=1.18, g_m=1.22, b_m=1.34, sat_m=0.28, gamma=0.84, contrast=1.32, add_rgb=(10, 12, 22)), (248, 218, 255), (176, 78, 242), (168, 84, 232), "green", (20, 18, 28)),
    ]:
        m = color_grade(sp0, coat_sp, **g_kw)
        m = paint_bone_cracks(m, f"usp_v{vi}", glow_rgb=crk_g, count=12, mask_f=coat_sp)
        for (ex, ey, er) in sp_eyes:
            m = paint_glowing_eye(m, ex, ey, er, er, eye_c, eye_g)
        put(vi, "undead_spider", m, spill=sp_m, rim=rm)

    # ══════════════════ 7. HELLHOUND FAMILY (1) ══════════════════
    put(1, "hellhound", hh1.copy(), rim=(22, 16, 14))
    put(2, "hellhound", hh2.copy(), rim=(26, 14, 14))
    put(3, "hellhound", hh3.copy(), rim=(24, 24, 26))

    # ══════════════════ 8. SERPENT FAMILY (3) ══════════════════
    put(1, "serpent_mount", sr1.copy(), rim=(26, 18, 14))
    put(2, "serpent_mount", sr2.copy(), rim=(20, 18, 14))
    put(3, "serpent_mount", sr3.copy(), rim=(22, 24, 20))

    for vi, g_kw, target_glow, crk_g, sp_m, rm in [
        (1, dict(r_m=0.84, g_m=0.78, b_m=0.72, sat_m=0.42, gamma=1.08, contrast=1.22), (226, 244, 255), (176, 212, 232), "green", (20, 18, 16)),
        (2, dict(r_m=1.18, g_m=1.18, b_m=1.14, sat_m=0.18, gamma=0.80, contrast=1.18, add_rgb=(16, 16, 14)), (78, 224, 152), None, "none", (26, 24, 20)),
        (3, dict(r_m=0.82, g_m=0.94, b_m=0.96, sat_m=0.45, gamma=1.02, contrast=1.18), (156, 118, 248), (138, 108, 226), "green", (18, 22, 26)),
    ]:
        m = color_grade(ns0, coat_sr, **g_kw)
        m = recolor_glow_regions(m, (160.0, 230.0), target_glow, sat_min=0.30, val_min=0.36, mask_f=coat_sr, spill_mode=sp_m)
        m = paint_bone_cracks(m, f"ns_v{vi}", glow_rgb=crk_g, count=12, mask_f=coat_sr)
        put(vi, "necroserpent", m, spill=sp_m, rim=rm)

    for vi, g_kw, target_glow, crk_g, sp_m, rm in [
        (1, dict(r_m=1.06, g_m=0.86, b_m=0.76, sat_m=1.08, gamma=1.08, contrast=1.18), (68, 226, 152), (68, 218, 148), "none", (24, 18, 14)),
        (2, dict(r_m=0.94, g_m=0.98, b_m=1.06, sat_m=0.38, gamma=0.92, contrast=1.18, add_rgb=(8, 10, 14)), (226, 246, 255), None, "green", (22, 24, 28)),
        (3, dict(r_m=0.84, g_m=0.76, b_m=0.88, sat_m=0.78, gamma=1.14, contrast=1.24), (186, 84, 244), (174, 82, 232), "green", (22, 16, 26)),
    ]:
        m = color_grade(gns0, coat_sr, **g_kw)
        m = recolor_glow_regions(m, (165.0, 225.0), target_glow, sat_min=0.34, val_min=0.40, mask_f=coat_sr, spill_mode=sp_m)
        m = paint_bone_cracks(m, f"gns_v{vi}", glow_rgb=crk_g, count=10, mask_f=coat_sr)
        put(vi, "gilded_necroserpent", m, spill=sp_m, rim=rm)

    for vi in (1, 2, 3):
        assert len(out[vi]) == 37, f"Expected 37 mounts for v{vi}, got {len(out[vi])}"
        for mid, rec in out[vi].items():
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

    # ── SERPENT ARMORS (15, 16) — pixel-locked to forward-gliding single-trunk necroserpent_v4 master, leaving 3/4 skull/eyes/fangs clear! ──
    serp_back_reg = [[(68, 410), (245, 405), (305, 445), (268, 630), (390, 680), (405, 855), (150, 845), (68, 725)]]
    serp_front_bone = [
        [(445, 495), (510, 355), (505, 175), (640, 96), (805, 96), (788, 365), (845, 445), (845, 765), (710, 855), (445, 855)],
    ]
    serp_front_gold = [
        # Full runed hood crest + stepped pharaoh brow crown + gold-rune throat gorget + sweeping front chest plates!
        [(445, 495), (510, 355), (505, 175), (640, 96), (980, 96), (980, 240), (775, 240), (788, 385), (845, 445), (845, 765), (710, 855), (445, 855)],
    ]
    serp_skull_excl = [[(755, 228), (972, 232), (972, 452), (762, 452)]]

    # 15. bone_scale_serpent_armor
    bi = extract_painted_armor_piece(ns, armor_masters["bone_scale_serpent_armor"], serp_back_reg, wfs["serpent"], mode="diff", diff_thresh=16.0)
    fi = extract_painted_armor_piece(ns, armor_masters["bone_scale_serpent_armor"], serp_front_bone, wfs["serpent"], mode="diff", diff_thresh=16.0, exclude_polys=serp_skull_excl)
    results["bone_scale_serpent_armor"] = {
        "family": "serpent", "back": bi, "front": fi,
        "back_dmg": apply_armor_battle_damage(bi, "bone_scale_serp_v4_b", wfs["serpent"]),
        "front_dmg": apply_armor_battle_damage(fi, "bone_scale_serp_v4_f", wfs["serpent"]),
    }

    # 16. nether_gold_serpent_armor (gold-rimmed forged steel hood/collar/rear bands + restrained cyan runes!)
    bi = extract_painted_armor_piece(ns, armor_masters["nether_gold_serpent_armor"], serp_back_reg, wfs["serpent"], mode="diff", diff_thresh=14.0, outline_rgb=(16, 20, 24))
    fi = extract_painted_armor_piece(ns, armor_masters["nether_gold_serpent_armor"], serp_front_gold, wfs["serpent"], mode="diff", diff_thresh=14.0, exclude_polys=serp_skull_excl, outline_rgb=(16, 20, 24))
    results["nether_gold_serpent_armor"] = {
        "family": "serpent", "back": bi, "front": fi,
        "back_dmg": apply_armor_battle_damage(bi, "nether_gold_serp_v4_b", wfs["serpent"], outline_rgb=(16, 20, 24), soul_glow=(92, 216, 246)),
        "front_dmg": apply_armor_battle_damage(fi, "nether_gold_serp_v4_f", wfs["serpent"], outline_rgb=(16, 20, 24), soul_glow=(92, 216, 246)),
    }

    return results
