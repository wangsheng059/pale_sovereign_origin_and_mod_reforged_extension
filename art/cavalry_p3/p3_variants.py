"""
Pale Sovereign Cavalry System P3 - Phase 2 High-Res (1024x1024) Variant, Wreck & Armor Sculptor.
Generates:
  - All 34 distinct mount variants across 7 families (zero flat color-tinting: sculpted ribs, stitches,
    flames, frost, bristled manes, bone spines, iron tusks, glowing eyes, gilded/iron tack).
  - All 13 legless fallen ground wreck decals (6 living + 7 undead; unicorn excluded per spec).
  - All 14 mount armors (including 3 cross-family beast armors individually conformed to wolf, hyena,
    and hellhound contours!) in intact + genuinely Alpha-breached _damaged states.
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


def _saddle_mask_v3(is_wolf=False):
    if is_wolf:
        pts = [
            (258, 388), (324, 282), (408, 282), (468, 332), (542, 315),
            (545, 455), (495, 555), (360, 560), (262, 500),
        ]
    else:
        pts = [
            (238, 462), (294, 388), (330, 340), (402, 340), (446, 392),
            (494, 340), (558, 330), (556, 488), (522, 628), (362, 642),
            (242, 616),
        ]
    return C.soft_mask(C.poly_mask((H, W), pts), blur_r=4.0)


def paint_glowing_eye(rgba_u8, cx, cy, rx, ry, core_rgb, glow_rgb, dark_socket=False):
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    if dark_socket:
        d.ellipse([cx - rx * 1.4, cy - ry * 1.4, cx + rx * 1.4, cy + ry * 1.4], fill=(16, 12, 10, 245))
        d.ellipse([cx - rx * 0.9, cy - ry * 0.9, cx + rx * 0.9, cy + ry * 0.9], fill=(8, 6, 5, 255))
        return _composite_over(rgba_u8, ov.filter(ImageFilter.GaussianBlur(radius=1.0)))
    # Outer dark socket ring for crisp readability
    d.ellipse([cx - rx * 1.8, cy - ry * 1.7, cx + rx * 1.8, cy + ry * 1.7], fill=(18, 14, 12, 210))
    # Soft glow halo
    halo = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    hd = ImageDraw.Draw(halo)
    hd.ellipse([cx - rx * 2.2, cy - ry * 2.0, cx + rx * 2.2, cy + ry * 2.0], fill=(*glow_rgb, 145))
    halo = halo.filter(ImageFilter.GaussianBlur(radius=6.0))
    # Crisp mid & bright eye core
    d.ellipse([cx - rx * 1.15, cy - ry * 1.1, cx + rx * 1.15, cy + ry * 1.1], fill=(*glow_rgb, 245))
    d.ellipse([cx - rx * 0.65, cy - ry * 0.65, cx + rx * 0.65, cy + ry * 0.65], fill=(*core_rgb, 255))
    res = _composite_over(rgba_u8, halo)
    return _composite_over(res, ov)


def paint_necrotic_stitches(rgba_u8, lines, thread_rgb=(26, 20, 17), scar_rgb=(64, 52, 46)):
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    for pts in lines:
        d.line(pts, fill=(*scar_rgb, 175), width=11, joint="curve")
        d.line(pts, fill=(18, 13, 11, 235), width=5, joint="curve")
        # Draw cross-stitch ticks along each segment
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
    # Clip strictly inside mount alpha
    arr = np.array(ov, dtype=np.float32)
    inside = C.erode_bool(rgba_u8[:, :, 3] > 160, radius=4).astype(np.float32)
    arr[:, :, 3] *= C.soft_mask(inside, blur_r=1.5)
    return _composite_over(rgba_u8, Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA"))


def paint_exposed_ribs(rgba_u8, cx, cy, rx, ry, n_ribs=5, tilt_deg=14.0, bone_rgb=(204, 192, 162), cavity_rgb=(24, 18, 16), glow_rgb=None):
    """Paint anatomically curved thoracic ribs nested inside soft bruised necrotic flesh cavity."""
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    ang = math.radians(tilt_deg)
    ca, sa = math.cos(ang), math.sin(ang)

    # Organic irregular torn flesh cavity polygon (softened shadow edge, no hard stamp!)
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

    # Anatomically arched curved pale ribs with organic taper & weathered bone shading
    d = ImageDraw.Draw(ov)
    for i in range(n_ribs):
        u = -0.66 + 1.32 * (i / max(1.0, n_ribs - 1.0))
        # Slight natural rib-spacing & length jitter (not robotic picket fence!)
        u_jit = u + 0.04 * math.sin(i * 2.7 + 1.1)
        rb_pts = []
        for s in range(9):
            v = -0.82 + 1.64 * (s / 8.0)
            # Strong thoracic arch sweeping backward in the middle of the ribcage
            arch = -0.26 * rx * (1.0 - v * v) + 0.12 * rx * v
            lx = u_jit * rx + arch
            ly = v * ry * math.sqrt(max(0.14, 1.0 - (u_jit * 0.82) ** 2))
            rb_pts.append((cx + lx * ca - ly * sa, cy + lx * sa + ly * ca))
        # Subtle shadow rib outline, shaded bone core, warm off-white ridge highlight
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
    """Paint sharp hand-inked curved bone or iron spines along spine/neck ridge (extends silhouette!)."""
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    for (bx, by, tx, ty, hw) in spines:
        dx, dy = tx - bx, ty - by
        ln = math.hypot(dx, dy) + 1e-6
        nx, ny = -dy / ln, dx / ln
        # Curved spine polygon (base left -> mid curve -> tip -> base right)
        mx, my = (bx + tx) * 0.52 - nx * hw * 0.25, (by + ty) * 0.52 - ny * hw * 0.25
        poly = [
            (bx - nx * hw, by - ny * hw),
            (mx - nx * hw * 0.42, my - ny * hw * 0.42),
            (tx, ty),
            (mx + nx * hw * 0.35, my + ny * hw * 0.35),
            (bx + nx * hw, by + ny * hw),
        ]
        # Thick dark ink border
        d.polygon(poly, fill=(*base_rgb, 255), outline=(*outline_rgb, 255))
        d.line(poly + [poly[0]], fill=(*outline_rgb, 255), width=5, joint="curve")
        # Bright sunlit leading edge highlight
        d.line([(bx - nx * hw * 0.4, by - ny * hw * 0.4), (mx - nx * hw * 0.15, my - ny * hw * 0.15), (tx, ty)], fill=(*tip_rgb, 235), width=4)
    if behind:
        base_im = ov.copy()
        base_im.alpha_composite(Image.fromarray(rgba_u8, "RGBA"))
        return np.array(base_im, dtype=np.uint8)
    return _composite_over(rgba_u8, ov)


def paint_flames(rgba_u8, tongues, palette="hellfire", clip_inside=False):
    """Paint stylized gouache multi-layered fire tongues (hellfire orange or spectral cyan-violet)."""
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

    ov = ov.filter(ImageFilter.GaussianBlur(radius=1.2))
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


def paint_saddle_accent(rgba_u8, style="knight_gold", is_wolf=False):
    """Apply bespoke visual trim/emblem on the saddle blanket & cantle to distinguish tiers clearly."""
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    if style == "knight_gold":
        # Rich royal crimson quilted saddlecloth tint + burnished gold studs & trim
        cloth_m = C.soft_mask(C.poly_mask((H, W), [(248, 488), (360, 488), (370, 622), (244, 608)]), blur_r=3.0)
        rgba_u8 = color_grade(rgba_u8, cloth_m, r_m=1.42, g_m=0.68, b_m=0.64, sat_m=1.45, contrast=1.08)
        trim = [(250, 598), (312, 610), (366, 614)]
        d.line(trim, fill=(28, 20, 12, 240), width=13)
        d.line(trim, fill=(214, 174, 72, 245), width=7)
        for (rx, ry) in [(328, 398), (355, 428), (508, 392), (528, 355), (275, 588), (332, 598)]:
            d.ellipse([rx - 7, ry - 7, rx + 7, ry + 7], fill=(24, 18, 12, 245))
            d.ellipse([rx - 4, ry - 4, rx + 4, ry + 4], fill=(230, 192, 86, 255))
    elif style == "sanctum_gold":
        # Golden Sanctum cross emblem on quilted ivory saddlecloth + gilded border
        cx, cy = 308, 548
        d.rectangle([cx - 8, cy - 34, cx + 8, cy + 34], fill=(32, 24, 14, 235))
        d.rectangle([cx - 26, cy - 10, cx + 26, cy + 8], fill=(32, 24, 14, 235))
        d.rectangle([cx - 5, cy - 30, cx + 5, cy + 30], fill=(235, 198, 94, 250))
        d.rectangle([cx - 22, cy - 7, cx + 22, cy + 5], fill=(235, 198, 94, 250))
        d.line([(248, 598), (365, 615)], fill=(232, 196, 92, 235), width=6)
    elif style == "southern_crimson":
        # Crimson-and-gold trimmed desert officer blanket + brass studs
        cloth_m = C.soft_mask(C.poly_mask((H, W), [(244, 488), (365, 492), (370, 622), (242, 606)]), blur_r=3.0)
        rgba_u8 = color_grade(rgba_u8, cloth_m, r_m=1.45, g_m=0.58, b_m=0.52, sat_m=1.55, contrast=1.12)
        d.line([(246, 592), (365, 612)], fill=(30, 20, 12, 245), width=12)
        d.line([(246, 592), (365, 612)], fill=(224, 180, 68, 250), width=6)
        for (rx, ry) in [(272, 540), (308, 550), (344, 560), (505, 420), (528, 360)]:
            d.ellipse([rx - 6, ry - 6, rx + 6, ry + 6], fill=(24, 16, 10, 240))
            d.ellipse([rx - 3.5, ry - 3.5, rx + 3.5, ry + 3.5], fill=(236, 194, 82, 255))
    elif style == "heavy_iron":
        # Cold forged iron saddle rivets & dark steel rim
        pts = [(332, 355), (365, 392), (495, 360)] if is_wolf else [(328, 390), (360, 425), (508, 390), (525, 355)]
        for (rx, ry) in pts:
            d.ellipse([rx - 8, ry - 8, rx + 8, ry + 8], fill=(18, 20, 24, 245))
            d.ellipse([rx - 5, ry - 5, rx + 5, ry + 5], fill=(155, 164, 174, 255))
    return _composite_over(rgba_u8, ov)


def remove_unicorn_horn(unicorn_u8):
    """Cleanly erase unicorn spiral gold horn to obtain pure white consecrated Sanctum Warhorse."""
    out = unicorn_u8.copy()
    # In master_unicorn_bare.png (warped), spiral horn rises cleanly from forehead (865, 290) to (990, 185)
    horn_poly = [
        (882, 255), (998, 172), (1012, 205), (912, 310), (878, 288),
    ]
    hm = C.soft_mask(C.poly_mask((H, W), horn_poly), blur_r=2.0)
    out[:, :, 3] = np.clip(out[:, :, 3].astype(np.float32) * (1.0 - hm), 0, 255).astype(np.uint8)
    # Paint smooth pearl-white forehead forelock closing the small gap where horn met forehead
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    d.polygon([(856, 285), (892, 272), (912, 304), (885, 318), (855, 306)], fill=(214, 208, 198, 245), outline=(36, 30, 26, 235))
    d.line([(865, 285), (894, 280), (906, 298)], fill=(42, 35, 30, 240), width=4)
    return _composite_over(out, ov)


# ───────────────────────── All 34 Distinct Mount Generators ─────────────────────────

def generate_all_34_mounts(bases, wfs):
    """
    bases: dict of warped 1024x1024 base masters (ALREADY warped onto exact horizontal bust_base_player cup,
           with rim painted ONLY at the end or preserved cleanly):
      warhorse, bone_warhorse, unicorn, nightmare, wolf, hyena, boar, camel, spider, hellhound, spectral_warhorse
    Returns dict[mount_id] -> {rgba_1024, family, wf, blood_style, spill_mode, outline_rgb, scale_mult}
    """
    out = {}
    wh = bases["warhorse"]
    bwh = bases["bone_warhorse"]
    uni = bases["unicorn"]
    nm = bases["nightmare"]
    wf = bases["wolf"]
    hy = bases["hyena"]
    br = bases["boar"]
    cm = bases["camel"]
    sp = bases["spider"]
    hh = bases["hellhound"]

    coat_wh = 1.0 - _saddle_mask_v3(False)
    coat_wf = 1.0 - _saddle_mask_v3(True)

    # ── HORSE FAMILY (10) ──
    # 1. nag: dusty pale ash-dun lean peasant nag with worn muted saddle
    m_nag = color_grade(wh, coat_wh, r_m=1.18, g_m=1.14, b_m=1.06, sat_m=0.48, gamma=0.90, contrast=0.92, add_rgb=(12, 10, 8))
    m_nag = color_grade(m_nag, _saddle_mask_v3(False), r_m=0.94, g_m=0.90, b_m=0.84, sat_m=0.62, gamma=1.02)
    out["nag"] = {"rgba": m_nag, "family": "horse", "wf": wfs["horse"], "blood": "crimson", "spill": "green", "rim": (28, 21, 16)}

    # 2. warhorse: canonical v3 dark bay warhorse
    out["warhorse"] = {"rgba": wh.copy(), "family": "horse", "wf": wfs["horse"], "blood": "crimson", "spill": "green", "rim": (28, 21, 16)}

    # 3. knight_warhorse: obsidian-charcoal destrier + royal crimson/gold gilded knight tack
    m_kwh = color_grade(wh, coat_wh, r_m=0.58, g_m=0.62, b_m=0.70, sat_m=0.35, gamma=1.16, contrast=1.24, add_rgb=(2, 3, 6))
    m_kwh = paint_saddle_accent(m_kwh, "knight_gold")
    out["knight_warhorse"] = {"rgba": m_kwh, "family": "horse", "wf": wfs["horse"], "blood": "crimson", "spill": "green", "rim": (20, 18, 18)}

    # 4. sanctum_warhorse: pearl-white consecrated destrier (unicorn base sans horn + golden Sanctum cross emblem!)
    m_swh = remove_unicorn_horn(uni)
    m_swh = color_grade(m_swh, coat_wh, r_m=1.04, g_m=1.03, b_m=1.00, sat_m=0.75, gamma=0.95, contrast=1.04)
    m_swh = paint_saddle_accent(m_swh, "sanctum_gold")
    out["sanctum_warhorse"] = {"rgba": m_swh, "family": "horse", "wf": wfs["horse"], "blood": "crimson", "spill": "green", "rim": (32, 26, 20)}

    # 5. unicorn: legendary pearl-white spiral-gold horned unicorn
    m_uni = color_grade(uni, coat_wh, r_m=1.06, g_m=1.05, b_m=1.04, sat_m=0.90, gamma=0.94, contrast=1.06)
    out["unicorn"] = {"rgba": m_uni, "family": "horse", "wf": wfs["horse"], "blood": "crimson", "spill": "green", "rim": (30, 24, 18)}

    # 6. bone_nag: sun-yellowed dry ancient skeleton nag, hollow dark eye socket, worn peasant tack
    m_bnag = color_grade(bwh, coat_wh, r_m=1.12, g_m=1.04, b_m=0.80, sat_m=0.82, gamma=0.98, contrast=1.05, add_rgb=(6, 4, -6))
    m_bnag = color_grade(m_bnag, _saddle_mask_v3(False), r_m=0.90, g_m=0.85, b_m=0.78, sat_m=0.55)
    m_bnag = paint_glowing_eye(m_bnag, 822, 355, 19, 17, (10, 8, 6), (18, 14, 12), dark_socket=True)
    out["bone_nag"] = {"rgba": m_bnag, "family": "horse", "wf": wfs["horse"], "blood": "bone_crack", "spill": "green", "rim": (28, 22, 16)}

    # 7. bone_warhorse: master_bone_warhorse with crisp spectral-blue eye fire & riveted war saddle
    m_bwh = paint_glowing_eye(bwh.copy(), 822, 355, 17, 15, (218, 250, 255), (86, 198, 242))
    out["bone_warhorse"] = {"rgba": m_bwh, "family": "horse", "wf": wfs["horse"], "blood": "bone_crack", "spill": "green", "rim": (24, 20, 16)}

    # 8. rotten_warhorse: decaying olive-grey stitched corpse horse + real spliced ribs from bone_warhorse!
    m_rwh = color_grade(wh, coat_wh, r_m=0.76, g_m=0.84, b_m=0.72, sat_m=0.45, gamma=1.08, contrast=1.14)
    # Splice real ribcage & neck bone windows from pixel-locked bone_warhorse!
    rib_win = C.soft_mask(C.poly_mask((H, W), [(280, 622), (495, 632), (512, 742), (288, 730)]), blur_r=4.0)
    neck_win = C.soft_mask(C.poly_mask((H, W), [(638, 415), (710, 395), (715, 495), (642, 505)]), blur_r=4.0)
    splice_m = np.clip(np.maximum(rib_win, neck_win), 0.0, 1.0)[:, :, None] * (bwh[:, :, 3:4].astype(np.float32) / 255.0)
    m_rwh_f = m_rwh.astype(np.float32)
    m_rwh_f[:, :, :3] = m_rwh_f[:, :, :3] * (1.0 - splice_m) + bwh[:, :, :3].astype(np.float32) * splice_m
    m_rwh = np.clip(np.round(m_rwh_f), 0, 255).astype(np.uint8)
    m_rwh = paint_necrotic_stitches(m_rwh, [
        [(165, 505), (218, 560), (255, 622)],
        [(565, 558), (620, 608), (670, 648)],
        [(775, 415), (835, 445), (885, 472)],
    ])
    m_rwh = paint_glowing_eye(m_rwh, 824, 358, 13, 11, (205, 212, 194), (138, 146, 128))
    out["rotten_warhorse"] = {"rgba": m_rwh, "family": "horse", "wf": wfs["horse"], "blood": "ichor", "spill": "green", "rim": (24, 22, 18)}

    # 9. hellfire_destrier: charred obsidian skeleton + blazing orange-crimson hellfire in ribcage, mane & eye!
    m_hfd = color_grade(bwh, coat_wh, r_m=0.64, g_m=0.52, b_m=0.46, sat_m=0.65, gamma=1.22, contrast=1.32)
    m_hfd = paint_flames(m_hfd, [
        (335, 725, 315, 635, 18), (385, 735, 378, 630, 20), (440, 738, 445, 642, 19),
        (565, 650, 588, 565, 18), (620, 635, 658, 545, 19), (668, 565, 700, 485, 16),
    ], palette="hellfire", clip_inside=True)
    m_hfd = paint_flames(m_hfd, [
        (595, 385, 535, 325, 22), (645, 338, 575, 268, 24), (695, 298, 628, 228, 22),
        (745, 275, 690, 208, 19), (125, 490, 68, 448, 18), (95, 548, 42, 515, 16),
    ], palette="hellfire", clip_inside=False)
    m_hfd = paint_glowing_eye(m_hfd, 822, 355, 18, 16, (255, 240, 145), (242, 92, 22))
    out["hellfire_destrier"] = {"rgba": m_hfd, "family": "horse", "wf": wfs["horse"], "blood": "hellfire", "spill": "green", "rim": (24, 14, 12)}

    # 10. nightmare: canonical master_nightmare_bare (violet-cyan spectral flame mane & skull)
    out["nightmare"] = {"rgba": nm.copy(), "family": "horse", "wf": wfs["horse"], "blood": "spectral", "spill": "green", "rim": (18, 16, 24)}

    # ── WOLF FAMILY (7) ──
    # 11. dire_mount_wolf: canonical v3 wolf
    out["dire_mount_wolf"] = {"rgba": wf.copy(), "family": "wolf", "wf": wfs["wolf"], "blood": "crimson", "spill": "green", "rim": (28, 21, 16)}

    # 12. tamed_direwolf: dark-slate northern direwolf + iron-studded heavy saddle
    m_tdw = color_grade(wf, coat_wf, r_m=0.72, g_m=0.76, b_m=0.84, sat_m=0.38, gamma=1.10, contrast=1.22)
    m_tdw = paint_saddle_accent(m_tdw, "heavy_iron", is_wolf=True)
    m_tdw = paint_glowing_eye(m_tdw, 816, 404, 11, 8, (245, 208, 72), (195, 138, 28))
    out["tamed_direwolf"] = {"rgba": m_tdw, "family": "wolf", "wf": wfs["wolf"], "blood": "crimson", "spill": "green", "rim": (22, 20, 20)}

    # 13. frenzied_direwolf: russet-brindle bristled hackles, blazing red eyes, blood-drenched jaws & scars!
    m_fdw = color_grade(wf, coat_wf, r_m=1.08, g_m=0.84, b_m=0.72, sat_m=1.15, gamma=1.08, contrast=1.24)
    m_fdw = paint_dorsal_spines(m_fdw, [
        (560, 342, 535, 290, 14), (602, 336, 580, 278, 15), (645, 336, 632, 280, 14),
        (685, 342, 678, 294, 13), (205, 345, 175, 305, 13), (255, 332, 232, 288, 13),
    ], base_rgb=(66, 44, 34), tip_rgb=(112, 72, 54), outline_rgb=(22, 14, 12), behind=True)
    m_fdw = paint_blood_muzzle_and_scars(
        m_fdw,
        [(855, 488, 36, 26), (892, 466, 26, 20), (655, 578, 28, 18)],
        [([(575, 530), (632, 578), (682, 608)], 12), ([(190, 485), (242, 540)], 11)],
    )
    m_fdw = paint_glowing_eye(m_fdw, 816, 404, 13, 10, (255, 195, 160), (225, 28, 20))
    out["frenzied_direwolf"] = {"rgba": m_fdw, "family": "wolf", "wf": wfs["wolf"], "blood": "crimson", "spill": "green", "rim": (26, 16, 14)}

    # 14. rotten_wolf: sunken olive-grey decaying pelt, exposed ribcage & black necrotic stitching!
    m_rwf = color_grade(wf, coat_wf, r_m=0.78, g_m=0.86, b_m=0.74, sat_m=0.45, gamma=1.04, contrast=1.14)
    m_rwf = paint_exposed_ribs(m_rwf, 595, 592, 74, 52, n_ribs=5, tilt_deg=14.0)
    m_rwf = paint_exposed_ribs(m_rwf, 225, 525, 52, 36, n_ribs=3, tilt_deg=-10.0)
    m_rwf = paint_necrotic_stitches(m_rwf, [
        [(162, 442), (218, 488), (275, 535)],
        [(540, 472), (602, 515), (665, 540)],
        [(745, 455), (802, 475)],
    ])
    m_rwf = paint_glowing_eye(m_rwf, 816, 404, 11, 9, (198, 208, 186), (132, 142, 120))
    out["rotten_wolf"] = {"rgba": m_rwf, "family": "wolf", "wf": wfs["wolf"], "blood": "ichor", "spill": "green", "rim": (24, 22, 18)}

    # 15. undead_direwolf: frost-rimed icy-cyan pelt, frozen pale mane, glowing glacial blue eyes & frost fangs!
    m_udw = color_grade(wf, coat_wf, r_m=0.74, g_m=1.02, b_m=1.22, sat_m=0.85, gamma=0.92, contrast=1.18, add_rgb=(-6, 8, 22))
    m_udw = paint_dorsal_spines(m_udw, [
        (568, 342, 548, 294, 12), (612, 336, 598, 284, 13), (656, 336, 650, 290, 12),
    ], base_rgb=(142, 198, 218), tip_rgb=(220, 246, 255), outline_rgb=(20, 38, 48), behind=True)
    m_udw = paint_glowing_eye(m_udw, 816, 404, 13, 10, (225, 252, 255), (84, 212, 250))
    out["undead_direwolf"] = {"rgba": m_udw, "family": "wolf", "wf": wfs["wolf"], "blood": "spectral", "spill": "green", "rim": (16, 28, 34)}

    # 16. frenzied_hellwolf: charred volcanic obsidian fur, blazing orange eyes & glowing ember chest fissures!
    m_fhw = color_grade(wf, coat_wf, r_m=0.52, g_m=0.46, b_m=0.48, sat_m=0.42, gamma=1.22, contrast=1.34)
    m_fhw = paint_exposed_ribs(m_fhw, 600, 588, 72, 48, n_ribs=4, tilt_deg=15.0, bone_rgb=(128, 104, 92), cavity_rgb=(42, 12, 8), glow_rgb=(238, 86, 22))
    m_fhw = paint_flames(m_fhw, [
        (565, 348, 520, 280, 20), (618, 338, 578, 262, 22), (672, 342, 642, 276, 19),
    ], palette="hellfire", clip_inside=False)
    m_fhw = paint_glowing_eye(m_fhw, 816, 404, 14, 11, (255, 238, 130), (242, 78, 18))
    out["frenzied_hellwolf"] = {"rgba": m_fhw, "family": "wolf", "wf": wfs["wolf"], "blood": "hellfire", "spill": "green", "rim": (24, 14, 12)}

    # 17. hellwolf_king: alpha giant silhouette, curved dorsal bone spines, blazing soulfire cyan mane & jaws!
    m_hwk = color_grade(wf, coat_wf, r_m=0.48, g_m=0.58, b_m=0.72, sat_m=0.55, gamma=1.18, contrast=1.35)
    m_hwk = paint_saddle_accent(m_hwk, "heavy_iron", is_wolf=True)
    m_hwk = paint_dorsal_spines(m_hwk, [
        (165, 368, 118, 298, 16), (225, 340, 186, 260, 18), (288, 326, 262, 248, 17),
        (555, 342, 520, 258, 19), (608, 334, 582, 244, 21), (662, 338, 648, 258, 19),
        (710, 346, 704, 278, 16),
    ], base_rgb=(162, 194, 202), tip_rgb=(228, 246, 252), outline_rgb=(12, 24, 30), behind=True)
    m_hwk = paint_flames(m_hwk, [
        (542, 355, 492, 275, 22), (595, 345, 550, 255, 24), (650, 348, 616, 266, 22),
        (835, 476, 895, 468, 16), (860, 498, 916, 495, 14),
    ], palette="soulblue", clip_inside=False)
    m_hwk = paint_glowing_eye(m_hwk, 816, 404, 15, 12, (230, 255, 255), (72, 214, 255))
    out["hellwolf_king"] = {"rgba": m_hwk, "family": "wolf", "wf": wfs["wolf"], "blood": "spectral", "spill": "green", "rim": (12, 24, 30)}

    # ── HYENA FAMILY (4) ──
    # 18. tamed_hyena: canonical v3 spotted desert hyena
    out["tamed_hyena"] = {"rgba": hy.copy(), "family": "hyena", "wf": wfs["hyena"], "blood": "crimson", "spill": "green", "rim": (28, 21, 16)}

    # 19. frenzied_hyena: high-contrast dark stripes, tall spiked neck hackles, red eyes, bloody jaws!
    m_fhy = color_grade(hy, coat_wh, r_m=1.06, g_m=0.80, b_m=0.66, sat_m=1.22, gamma=1.10, contrast=1.30)
    m_fhy = paint_dorsal_spines(m_fhy, [
        (565, 382, 538, 312, 16), (612, 362, 594, 286, 17), (662, 350, 650, 276, 17),
        (712, 346, 706, 280, 15), (755, 356, 756, 298, 14),
    ], base_rgb=(64, 42, 28), tip_rgb=(112, 68, 44), outline_rgb=(24, 14, 10), behind=True)
    m_fhy = paint_blood_muzzle_and_scars(
        m_fhy,
        [(858, 530, 40, 28), (898, 505, 26, 20), (630, 615, 26, 18)],
        [([(575, 560), (635, 608), (682, 636)], 12), ([(182, 515), (234, 570)], 11)],
    )
    m_fhy = paint_glowing_eye(m_fhy, 812, 438, 14, 11, (255, 198, 155), (228, 28, 18))
    out["frenzied_hyena"] = {"rgba": m_fhy, "family": "hyena", "wf": wfs["hyena"], "blood": "crimson", "spill": "green", "rim": (26, 16, 14)}

    # 20. rotten_hyena: pale necrotic olive-grey rotting hyena with exposed ribs & black stitches!
    m_rhy = color_grade(hy, coat_wh, r_m=0.76, g_m=0.84, b_m=0.70, sat_m=0.45, gamma=1.06, contrast=1.16)
    m_rhy = paint_exposed_ribs(m_rhy, 608, 618, 72, 48, n_ribs=5, tilt_deg=12.0)
    m_rhy = paint_exposed_ribs(m_rhy, 192, 562, 48, 34, n_ribs=3, tilt_deg=-8.0)
    m_rhy = paint_necrotic_stitches(m_rhy, [
        [(150, 482), (204, 530), (255, 588)],
        [(550, 500), (612, 545), (675, 578)],
        [(758, 485), (812, 508)],
    ])
    m_rhy = paint_glowing_eye(m_rhy, 812, 438, 12, 10, (198, 206, 184), (132, 140, 120))
    out["rotten_hyena"] = {"rgba": m_rhy, "family": "hyena", "wf": wfs["hyena"], "blood": "ichor", "spill": "green", "rim": (24, 22, 18)}

    # 21. frenzied_rotten_hyena: hulking toxic-emerald soulfire rotten hyena + bone ridge spines!
    m_frh = color_grade(hy, coat_wh, r_m=0.60, g_m=0.72, b_m=0.58, sat_m=0.62, gamma=1.14, contrast=1.28)
    m_frh = paint_dorsal_spines(m_frh, [
        (170, 425, 132, 360, 15), (228, 398, 198, 326, 16),
        (585, 372, 558, 294, 17), (642, 354, 625, 272, 18), (698, 348, 690, 274, 17),
    ], base_rgb=(176, 184, 152), tip_rgb=(218, 232, 196), outline_rgb=(18, 24, 16), behind=True)
    m_frh = paint_exposed_ribs(m_frh, 608, 618, 76, 52, n_ribs=5, tilt_deg=12.0, bone_rgb=(186, 196, 166), cavity_rgb=(16, 30, 16), glow_rgb=(98, 220, 62))
    m_frh = paint_flames(m_frh, [
        (595, 368, 560, 295, 18), (652, 350, 625, 278, 19), (868, 515, 916, 518, 14),
    ], palette="toxic", clip_inside=False)
    m_frh = paint_glowing_eye(m_frh, 812, 438, 14, 11, (225, 255, 175), (96, 225, 62))
    out["frenzied_rotten_hyena"] = {"rgba": m_frh, "family": "hyena", "wf": wfs["hyena"], "blood": "ichor", "spill": "none", "rim": (18, 24, 16)}

    # ── BOAR FAMILY (4) ──
    # 22. war_boar: canonical v3 orc war boar
    out["war_boar"] = {"rgba": br.copy(), "family": "boar", "wf": wfs["boar"], "blood": "crimson", "spill": "green", "rim": (28, 21, 16)}

    # 23. ironmane_boar: steel-grey bristling iron-mane ridge + iron-capped bolted giant tusks + riveted saddle!
    m_imb = color_grade(br, coat_wh, r_m=0.78, g_m=0.84, b_m=0.92, sat_m=0.35, gamma=1.06, contrast=1.24)
    m_imb = paint_saddle_accent(m_imb, "heavy_iron")
    m_imb = paint_dorsal_spines(m_imb, [
        (162, 412, 128, 355, 15), (218, 392, 192, 326, 16),
        (572, 378, 548, 306, 17), (618, 360, 602, 282, 19), (668, 344, 658, 266, 20),
        (718, 338, 718, 266, 19), (768, 348, 774, 282, 16),
    ], base_rgb=(112, 122, 132), tip_rgb=(196, 206, 216), outline_rgb=(20, 22, 26), behind=True)
    # Iron-shod bolted sheaths on lower/upper tusks!
    ov_tusk = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    dt = ImageDraw.Draw(ov_tusk)
    dt.polygon([(798, 515), (826, 488), (842, 540), (812, 568)], fill=(124, 132, 140, 245), outline=(22, 22, 26, 250))
    dt.polygon([(924, 492), (948, 456), (956, 506), (930, 535)], fill=(124, 132, 140, 245), outline=(22, 22, 26, 250))
    m_imb = _composite_over(m_imb, ov_tusk)
    out["ironmane_boar"] = {"rgba": m_imb, "family": "boar", "wf": wfs["boar"], "blood": "crimson", "spill": "green", "rim": (22, 22, 24)}

    # 24. rotten_boar: decaying greyish-green carcass, exposed ribs & necrotic stitches, dead eye!
    m_rbr = color_grade(br, coat_wh, r_m=0.76, g_m=0.86, b_m=0.72, sat_m=0.45, gamma=1.06, contrast=1.18)
    m_rbr = paint_exposed_ribs(m_rbr, 604, 622, 74, 48, n_ribs=5, tilt_deg=12.0)
    m_rbr = paint_exposed_ribs(m_rbr, 195, 560, 50, 35, n_ribs=3, tilt_deg=-10.0)
    m_rbr = paint_necrotic_stitches(m_rbr, [
        [(155, 482), (208, 535), (255, 595)],
        [(548, 498), (610, 542), (668, 578)],
        [(745, 465), (808, 488)],
    ])
    m_rbr = paint_glowing_eye(m_rbr, 772, 442, 12, 10, (196, 206, 184), (132, 140, 120))
    out["rotten_boar"] = {"rgba": m_rbr, "family": "boar", "wf": wfs["boar"], "blood": "ichor", "spill": "green", "rim": (24, 22, 18)}

    # 25. ironmane_rotten_boar: rotting dark carcass impaled with jagged iron ridge spikes + glowing ice eyes + blood tusks!
    m_irb = color_grade(br, coat_wh, r_m=0.62, g_m=0.72, b_m=0.66, sat_m=0.45, gamma=1.16, contrast=1.30)
    m_irb = paint_dorsal_spines(m_irb, [
        (165, 412, 122, 344, 16), (222, 392, 190, 314, 18),
        (572, 378, 542, 294, 19), (622, 358, 602, 268, 21), (674, 344, 662, 254, 21),
        (724, 340, 724, 258, 19), (772, 350, 782, 278, 16),
    ], base_rgb=(98, 108, 118), tip_rgb=(190, 204, 218), outline_rgb=(18, 20, 24), behind=True)
    m_irb = paint_exposed_ribs(m_irb, 604, 622, 74, 48, n_ribs=5, tilt_deg=12.0, bone_rgb=(190, 186, 168), cavity_rgb=(20, 24, 22), glow_rgb=(72, 188, 215))
    m_irb = paint_necrotic_stitches(m_irb, [[(155, 482), (208, 535), (255, 595)], [(548, 498), (610, 542)]])
    m_irb = paint_blood_muzzle_and_scars(m_irb, [(825, 535, 32, 22), (935, 495, 24, 20)], [])
    m_irb = paint_glowing_eye(m_irb, 772, 442, 14, 11, (220, 252, 255), (76, 204, 246))
    out["ironmane_rotten_boar"] = {"rgba": m_irb, "family": "boar", "wf": wfs["boar"], "blood": "ichor", "spill": "green", "rim": (18, 22, 22)}

    # ── CAMEL FAMILY (4) ──
    # 26. camel: canonical v3 sandy-ochre southern dromedary
    out["camel"] = {"rgba": cm.copy(), "family": "camel", "wf": wfs["camel"], "blood": "crimson", "spill": "green", "rim": (28, 21, 16)}

    # 27. war_camel: rich dark chestnut muscular war camel + crimson/gold southern officer tack!
    m_wcm = color_grade(cm, coat_wh, r_m=0.84, g_m=0.68, b_m=0.56, sat_m=1.18, gamma=1.14, contrast=1.20)
    m_wcm = paint_saddle_accent(m_wcm, "southern_crimson")
    out["war_camel"] = {"rgba": m_wcm, "family": "camel", "wf": wfs["camel"], "blood": "crimson", "spill": "green", "rim": (26, 18, 14)}

    # 28. bone_camel: sun-bleached desert-ivory skeletal camel (sculpted ribs, curved neck vertebrae, camel skull!)
    m_bcm = color_grade(cm, coat_wh, r_m=1.16, g_m=1.10, b_m=0.92, sat_m=0.32, gamma=0.86, contrast=1.22, add_rgb=(18, 15, 6))
    m_bcm = paint_exposed_ribs(m_bcm, 588, 632, 74, 52, n_ribs=5, tilt_deg=14.0, bone_rgb=(218, 206, 174), cavity_rgb=(28, 22, 18))
    m_bcm = paint_exposed_ribs(m_bcm, 192, 565, 58, 42, n_ribs=4, tilt_deg=-10.0, bone_rgb=(214, 202, 170), cavity_rgb=(28, 22, 18))
    # Sculpt curved neck vertebrae along camel's distinctive U-shaped neck with warm bone occlusion
    ov_vn_sh = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    dsh = ImageDraw.Draw(ov_vn_sh)
    neck_pts = [(664, 590), (702, 572), (735, 535), (758, 488), (772, 435), (788, 388)]
    dsh.line(neck_pts, fill=(44, 34, 24, 195), width=32, joint="curve")
    ov_vn_sh = ov_vn_sh.filter(ImageFilter.GaussianBlur(radius=3.5))
    ov_vn = ov_vn_sh.copy()
    dvn = ImageDraw.Draw(ov_vn)
    for (vx, vy) in neck_pts:
        dvn.ellipse([vx - 15, vy - 11, vx + 15, vy + 11], fill=(214, 200, 168, 245), outline=(42, 32, 22, 235), width=3)
        dvn.ellipse([vx - 8, vy - 5, vx + 6, vy + 4], fill=(236, 226, 198, 230))
    # Hollow nasal cavity & skeletal jaw teeth on camel skull
    dvn.ellipse([895, 372, 922, 395], fill=(32, 24, 18, 225))
    dvn.line([(872, 424), (924, 424)], fill=(34, 26, 20, 230), width=5)
    m_bcm = _composite_over(m_bcm, ov_vn)
    m_bcm = paint_glowing_eye(m_bcm, 796, 358, 17, 15, (10, 8, 6), (20, 16, 12), dark_socket=True)
    out["bone_camel"] = {"rgba": m_bcm, "family": "camel", "wf": wfs["camel"], "blood": "bone_crack", "spill": "green", "rim": (28, 22, 16)}

    # 29. bone_war_camel: antique-bronze banded skeletal war camel with glowing spectral-blue eye fire!
    m_bwc = color_grade(m_bcm, coat_wh, r_m=0.92, g_m=0.88, b_m=0.82, sat_m=0.95, gamma=1.08, contrast=1.14)
    m_bwc = paint_saddle_accent(m_bwc, "southern_crimson")
    # Riveted antique bronze reinforcing bands on neck & chest!
    ov_brz = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    db = ImageDraw.Draw(ov_brz)
    for (p0, p1) in [((730, 495), (795, 472)), ((742, 435), (806, 422)), ((550, 610), (668, 668))]:
        db.line([p0, p1], fill=(28, 20, 14, 250), width=18)
        db.line([p0, p1], fill=(168, 130, 68, 250), width=10)
        db.line([p0, p1], fill=(224, 186, 108, 220), width=3)
    m_bwc = _composite_over(m_bwc, ov_brz)
    m_bwc = paint_glowing_eye(m_bwc, 796, 358, 16, 14, (220, 252, 255), (76, 204, 248))
    out["bone_war_camel"] = {"rgba": m_bwc, "family": "camel", "wf": wfs["camel"], "blood": "bone_crack", "spill": "green", "rim": (24, 18, 14)}

    # ── SPIDER FAMILY (4 — 100% LEGLESS!) ──
    # 30. spider: canonical v3 dark forest-brown webknecht
    out["spider"] = {"rgba": sp.copy(), "family": "spider", "wf": wfs["spider"], "blood": "ichor", "spill": "green", "rim": (26, 20, 16)}

    # 31. venomfang_spider: dark chitin + vivid emerald venom markings, toxic-green eyes & dripping emerald fangs!
    m_vsp = color_grade(sp, coat_wh, r_m=0.72, g_m=0.84, b_m=0.72, sat_m=0.75, gamma=1.12, contrast=1.22)
    ov_ven = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    dv = ImageDraw.Draw(ov_ven)
    # Vivid emerald-green venomous chevrons/spots on abdomen & carapace hood
    for (vx, vy, rx, ry) in [(168, 490, 26, 14), (212, 465, 22, 12), (142, 545, 20, 11), (632, 395, 26, 13), (685, 385, 20, 11)]:
        dv.ellipse([vx - rx, vy - ry, vx + rx, vy + ry], fill=(22, 44, 18, 230))
        dv.ellipse([vx - rx * 0.78, vy - ry * 0.78, vx + rx * 0.78, vy + ry * 0.78], fill=(78, 208, 62, 235))
        dv.ellipse([vx - rx * 0.38, vy - ry * 0.38, vx + rx * 0.38, vy + ry * 0.38], fill=(168, 246, 118, 240))
    # Dripping neon-emerald venom coating chelicerae fangs!
    for (fx, fy) in [(855, 515), (892, 505), (924, 510)]:
        dv.polygon([(fx - 8, fy - 24), (fx + 8, fy - 24), (fx + 5, fy + 16), (fx, fy + 26), (fx - 5, fy + 16)], fill=(68, 214, 58, 235), outline=(20, 48, 16, 235))
        dv.ellipse([fx - 4, fy + 12, fx + 4, fy + 22], fill=(182, 255, 132, 250))
    ov_ven = ov_ven.filter(ImageFilter.GaussianBlur(radius=0.8))
    m_vsp = _composite_over(m_vsp, ov_ven)
    for (ex, ey, er) in [(788, 392, 12), (806, 412, 14), (846, 422, 17), (892, 424, 11)]:
        m_vsp = paint_glowing_eye(m_vsp, ex, ey, er, er, (215, 255, 165), (72, 224, 56))
    out["venomfang_spider"] = {"rgba": m_vsp, "family": "spider", "wf": wfs["spider"], "blood": "ichor", "spill": "none", "rim": (18, 24, 16)}

    # 32. rotten_spider: parched mottled cracked chitin + necrotic black stitches & milky dead eyes!
    m_rsp = color_grade(sp, coat_wh, r_m=0.88, g_m=0.92, b_m=0.76, sat_m=0.42, gamma=0.96, contrast=1.14)
    m_rsp = paint_necrotic_stitches(m_rsp, [
        [(128, 490), (195, 535), (252, 588)],
        [(580, 412), (655, 442), (725, 468)],
        [(568, 590), (645, 628), (710, 646)],
    ])
    for (ex, ey, er) in [(788, 392, 11), (806, 412, 13), (846, 422, 16)]:
        m_rsp = paint_glowing_eye(m_rsp, ex, ey, er, er, (206, 212, 192), (138, 144, 126))
    out["rotten_spider"] = {"rgba": m_rsp, "family": "spider", "wf": wfs["spider"], "blood": "ichor", "spill": "green", "rim": (26, 24, 20)}

    # 33. undead_spider: calcified bleached bone-white carapace + piercing cyan-fire compound eyes!
    m_usp = color_grade(sp, coat_wh, r_m=1.42, g_m=1.40, b_m=1.34, sat_m=0.18, gamma=0.76, contrast=1.32, add_rgb=(22, 22, 20))
    for (ex, ey, er) in [(788, 392, 12), (806, 412, 14), (846, 422, 18), (892, 424, 12)]:
        m_usp = paint_glowing_eye(m_usp, ex, ey, er, er, (228, 255, 255), (68, 214, 252))
    out["undead_spider"] = {"rgba": m_usp, "family": "spider", "wf": wfs["spider"], "blood": "spectral", "spill": "green", "rim": (22, 26, 30)}

    # ── HELLHOUND FAMILY (1) ──
    # 34. hellhound: master_hellhound_bare (bottom notch smoothed to 0 deg horizontal ellipse + crisp cyan maw glow!)
    m_hh = paint_glowing_eye(hh.copy(), 824, 444, 16, 13, (232, 255, 255), (78, 214, 255))
    m_hh = paint_glowing_eye(m_hh, 902, 440, 12, 10, (232, 255, 255), (78, 214, 255))
    out["hellhound"] = {"rgba": m_hh, "family": "hellhound", "wf": wfs["hellhound"], "blood": "spectral", "spill": "green", "rim": (16, 22, 26)}

    # ── SERPENT FAMILY (3) ──
    # 35. serpent_mount: living giant desert hooded cobra (sandy ochre & umber bands, desert leather saddle)
    out["serpent_mount"] = {
        "rgba": bases["serpent_mount"].copy(), "family": "serpent",
        "wf": wfs["serpent_living"], "blood": "crimson", "spill": "green", "rim": (28, 21, 16),
    }
    # 36. necroserpent: T2 Tomb Kings undead necroserpent (obsidian ribbed hood, crimson bone spine, golden skull emblem)
    out["necroserpent"] = {
        "rgba": bases["necroserpent"].copy(), "family": "serpent",
        "wf": wfs["serpent"], "blood": "bone_crack", "spill": "green", "rim": (24, 18, 16),
    }
    # 37. gilded_necroserpent: T3 royal gilded Tomb Kings necroserpent (antique gold/lapis hood, twin-horned crest)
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


# ───────────────────────── All 13 Legless Fallen Ground Wrecks ─────────────────────────

def make_fallen_wreck_from_mount(mount_u8, is_undead=False, spill_mode="green", flip_angle=-13.0):
    """Transform a 1024x1024 legless mount into a naturally slumped side-fallen tabletop corpse decal (100% legless)."""
    from scipy import ndimage
    # Gently droop right-side head/neck downward so the beast reads as genuinely collapsed on the ground!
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

    # Side-lying foreshortening + heavier ground slump roll
    im = im.resize((W, int(round(H * 0.78))), Image.Resampling.LANCZOS)
    pad_im = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    pad_im.paste(im, (0, int(round(H * 0.11))))
    rot = pad_im.rotate(flip_angle, resample=Image.Resampling.BICUBIC, expand=False, center=(W // 2, H // 2))
    arr = np.array(rot, dtype=np.float32)

    # Desaturate & slightly darken fallen corpse for natural earthy battlefield integration
    luma = 0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2]
    arr[:, :, :3] = (luma[:, :, None] + (arr[:, :, :3] - luma[:, :, None]) * (0.64 if is_undead else 0.74)) * 0.85
    arr[arr[:, :, 3] < 12.0, 3] = 0.0
    out_u8 = np.clip(np.round(arr), 0, 255).astype(np.uint8)

    # Ground contact shadow & dirty mud contact blending UNDER fallen corpse
    ys, xs = np.where(out_u8[:, :, 3] > 60)
    cx, cy = float((xs.min() + xs.max()) * 0.5), float((ys.min() + ys.max()) * 0.5)
    rw, rh = float(xs.max() - xs.min()), float(ys.max() - ys.min())

    sh = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    dsh = ImageDraw.Draw(sh)
    # Soft wide ground shadow + tighter dark contact occlusion along belly-to-earth edge
    dsh.ellipse([cx - rw * 0.50, cy + rh * 0.14, cx + rw * 0.50, cy + rh * 0.54], fill=(16, 14, 10, 155))
    dsh.ellipse([cx - rw * 0.42, cy + rh * 0.22, cx + rw * 0.44, cy + rh * 0.48], fill=(12, 10, 8, 130))
    if not is_undead:
        # Subtle dark dried blood pool under living fallen mount
        dsh.ellipse([cx - rw * 0.28, cy + rh * 0.20, cx + rw * 0.22, cy + rh * 0.46], fill=(58, 12, 10, 120))
    sh = sh.filter(ImageFilter.GaussianBlur(radius=14.0))
    sh.alpha_composite(Image.fromarray(out_u8, "RGBA"))
    out_u8 = np.array(sh, dtype=np.uint8)

    # Battle wounds over fallen torso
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


# ───────────────────────── All 14 Mount Armors (Cross-Family + Genuine Alpha Damage!) ─────────────────────────

def _shell_coordinates(x, y):
    """Local coordinates on the croup, shoulder and cheek, in master pixels."""
    fore = x > 380
    cheek = C.quintic_smoothstep(754, 865, x) * C.quintic_smoothstep(535, 430, y)
    neck = C.quintic_smoothstep(550, 290, y)
    cx = np.where(fore, 604 + neck * 122, 190)
    rx = np.where(fore, 152 - 74 * neck, 111)
    u = (x - cx) / rx
    v = (y - 533) / 200
    # Compress the far side of each row and bow the overlapping lames.
    arc = np.clip(u, -1.15, 1.15)
    s = x + rx * 0.20 * arc**3
    t = y + np.where(fore, 31, 23) * arc**2 - np.where(fore, 9, -12) * arc
    t += 19 * np.clip(v, -1, 1)**3
    mask_u = (x - 862 - 0.39 * (y - 352)) / 69
    return (s, t, u * (1 - cheek) + mask_u * cheek, v, cheek)


def _render_material_texture(shape_hw, style):
    """Generate 3D barrel-curved 1024x1024 Battle Brothers matte-gouache material sheet (RGB float32)."""
    h, w = shape_hw
    Y, X = np.mgrid[0:h, 0:w].astype(np.float32)
    Xc, Yc, _, _, cheek = _shell_coordinates(X, Y)

    # Multi-scale organic painterly gouache grain (coarse brushwork + fine pigment tooth)
    rng = np.random.default_rng(C.sdbm64(style))
    g_coarse = rng.normal(0.0, 1.0, (h // 10, w // 10)).astype(np.float32)
    g_fine = rng.normal(0.0, 1.0, (h // 3, w // 3)).astype(np.float32)
    gc = (np.array(Image.fromarray(np.clip(g_coarse * 32 + 128, 0, 255).astype(np.uint8), "L").resize((w, h), Image.Resampling.BILINEAR), dtype=np.float32) - 128.0) / 32.0
    gf = (np.array(Image.fromarray(np.clip(g_fine * 32 + 128, 0, 255).astype(np.uint8), "L").resize((w, h), Image.Resampling.BILINEAR), dtype=np.float32) - 128.0) / 32.0
    g_val = 0.65 * gc + 0.35 * gf
    # Subtle organic warp wobble so no geometric seam looks mechanically straight!
    Yc_w = Yc + gc * 1.85
    Xc_w = Xc + gc * 2.25

    rgb = np.zeros((h, w, 3), dtype=np.float32)

    if style == "linen":
        # Diamond quilted warm weathered flax-linen with subtle cloth folds
        u = (Xc_w + Yc_w) % 44.0
        v = (Xc_w - Yc_w) % 44.0
        seam = (np.abs(u - 22.0) < 2.5) | (np.abs(v - 22.0) < 2.5)
        puff = np.sin(u / 44.0 * math.pi) * np.sin(v / 44.0 * math.pi)
        fold = 0.92 + 0.14 * np.sin(Xc_w / 34.0 + Yc_w / 85.0)
        base = np.array([148.0, 130.0, 98.0])
        rgb[:] = base[None, None, :] * (0.82 + 0.28 * puff[:, :, None]) * fold[:, :, None] + g_val[:, :, None] * 10.0
        rgb[seam] *= 0.50
    elif style in ("knight_plate", "blessed_plate", "nether_iron"):
        # Thin lit bevel above the seam, a wider cast shadow below it.
        metal, pitch, slope = {
            "knight_plate": ((125, 134, 145), 82, 0.06),
            "blessed_plate": ((175, 175, 173), 86, 0.09),
            "nether_iron": ((60, 76, 91), 72, 0.31),
        }[style]
        seam = (Yc_w + (Xc_w - 590) * slope + pitch / 2) % pitch - pitch / 2
        lip = 1 + .36 * np.exp(-((seam + 7) / 4)**2) - .64 * np.exp(-((seam - 2) / 5)**2)
        lip -= .19 * np.exp(-((seam - 8) / 10)**2)
        value = (1 - cheek) * lip + cheek
        rgb[:] = np.array(metal) * value[:, :, None] + g_val[:, :, None] * 10
    elif style == "bone_plate":
        # Curved anatomically-overlapped weathered rib & scapula plates bound with dark leather thongs!
        u_bone = Yc_w * 0.92
        lame_pos = (u_bone % 42.0) / 42.0
        bevel = np.sin(lame_pos * math.pi)
        gap = (lame_pos < 0.09) | (lame_pos > 0.94)
        # Vertical dark leather lashing cord binding bone plates together
        lash = np.abs(((Xc_w - 30.0) % 92.0) - 46.0) < 5.5
        base = np.array([176.0, 162.0, 134.0])
        rgb[:] = base[None, None, :] * (0.70 + 0.38 * bevel[:, :, None]) + g_val[:, :, None] * 11.0
        rgb[gap] *= 0.34
        rgb[lash] = np.array([62.0, 40.0, 26.0])[None, :] + g_val[lash, None] * 6.0
    elif style == "leather_beast":
        # Overlapping curved boiled-leather scales & heavy stitched saddle-leather shoulder guards!
        row = np.floor(Yc_w / 34.0)
        sx = (Xc_w + (row % 2.0) * 24.0) % 48.0 - 24.0
        sy = (Yc_w % 34.0) - 14.0
        r2 = (sx / 24.0) ** 2 + (sy / 22.0) ** 2
        seam = (r2 > 0.78) & (r2 < 1.18)
        puff = np.clip(1.0 - r2 * 0.75, 0.25, 1.0)
        strap = np.abs(((Xc_w - Yc_w * 0.45) % 128.0) - 64.0) < 9.0
        base = np.array([104.0, 66.0, 40.0])
        rgb[:] = base[None, None, :] * (0.68 + 0.44 * puff[:, :, None]) + g_val[:, :, None] * 11.0
        rgb[seam] *= 0.42
        rgb[strap] = np.array([72.0, 44.0, 26.0])[None, :] + g_val[strap, None] * 7.0
    elif style == "spiked_beast":
        # Curved oiled dark-leather scale armor reinforced with hammered diagonal dark-iron ribs!
        u_band = (Yc_w + Xc_w * 0.28) % 54.0
        iron_band = (u_band >= 8.0) & (u_band < 24.0)
        band_edge = (np.abs(u_band - 8.0) < 2.6) | (np.abs(u_band - 24.0) < 2.6)
        bevel = 0.78 + 0.32 * np.sin((u_band / 54.0) * math.pi)
        base_l = np.array([68.0, 48.0, 36.0])
        base_i = np.array([104.0, 110.0, 118.0])
        rgb[:] = np.where(iron_band[:, :, None], base_i[None, None, :], base_l[None, None, :]) * bevel[:, :, None] + g_val[:, :, None] * 10.0
        rgb[band_edge] *= 0.36
    elif style == "crude_boar":
        # Overlapping hammered dark orc-forged iron shoulder lames with rust wear & crude bevels!
        u_lame = (Yc_w - Xc_w * 0.32) % 58.0
        bevel = 0.68 + 0.42 * np.sin((u_lame / 58.0) * math.pi)
        seam = (u_lame < 4.5) | (u_lame > 54.5)
        dimple = 0.90 + 0.14 * np.sin(Xc_w / 11.0) * np.sin(Yc_w / 11.0)
        rust = np.clip(gc - 0.35, 0.0, 1.0)
        base = np.array([86.0, 84.0, 84.0])
        rgb[:] = base[None, None, :] * bevel[:, :, None] * dimple[:, :, None] + g_val[:, :, None] * 11.0
        rgb[:, :, 0] += rust * 46.0
        rgb[:, :, 1] += rust * 18.0
        rgb[seam] *= 0.36
    elif style == "ironmane_boar":
        # Curved heavy blackened steel war-lames with crisp diagonal overlaps & cold steel sheen
        u_lame = (Yc_w + Xc_w * 0.36) % 50.0
        bevel = 0.65 + 0.48 * np.sin((u_lame / 50.0) * math.pi)
        seam = (u_lame < 4.0) | (u_lame > 47.0)
        base = np.array([76.0, 82.0, 90.0])
        rgb[:] = base[None, None, :] * bevel[:, :, None] + g_val[:, :, None] * 10.0
        rgb[seam] *= 0.34
    elif style == "carpet":
        # Rich crimson-red & antique-gold geometric diamond southern woven carpet following barrel fold!
        u = ((Xc_w + Yc_w) % 48.0) / 48.0
        v = ((Xc_w - Yc_w) % 48.0) / 48.0
        diag = np.abs(u - 0.5) + np.abs(v - 0.5)
        gold_diamond = (diag > 0.30) & (diag < 0.44)
        navy_center = diag <= 0.20
        base = np.array([148.0, 38.0, 34.0])
        gold = np.array([212.0, 168.0, 66.0])
        navy = np.array([44.0, 48.0, 74.0])
        rgb[:] = base[None, None, :]
        rgb[gold_diamond] = gold
        rgb[navy_center] = navy
        rgb += g_val[:, :, None] * 9.0
    elif style == "bronze_scale":
        # Overlapping southern antique-bronze fish-scale mail curving around barrel chest!
        row = np.floor(Yc_w / 29)
        sx = (Xc_w + (row % 2) * 19) % 38 - 19
        sy = (Yc_w % 29) - 8
        r2 = (sx / 19)**2 + (sy / 21)**2
        hi = np.exp(-((sx + 6) / 8)**2 - ((sy - 2) / 12)**2)
        val = .92 - .36 * (sx / 19)**2 + .48 * hi - .45 * np.exp(-((r2 - .89) / .22)**2)
        rgb[:] = np.array([177, 132, 66]) * val[:, :, None] + g_val[:, :, None] * 8
    elif style == "spider_carapace":
        # Dark olive-charcoal & weathered-bone interlocking curved chitin dome plates (ZERO wooden fence look!)
        u_plate = (Yc_w * 0.85 - Xc_w * 0.42) % 52.0
        bevel = 0.62 + 0.52 * np.sin((u_plate / 52.0) * math.pi)
        crevice = (u_plate < 5.0) | (u_plate > 48.0)
        # Diagonal dark sinew-leather straps cinching carapace plates
        strap = np.abs(((Xc_w + Yc_w * 0.55) % 130.0) - 65.0) < 8.5
        base = np.array([104.0, 96.0, 78.0])
        rgb[:] = base[None, None, :] * bevel[:, :, None] + g_val[:, :, None] * 10.0
        rgb[crevice] *= 0.34
        rgb[strap] = np.array([56.0, 42.0, 30.0])[None, :] + g_val[strap, None] * 6.0
    elif style == "bone_scale_serpent":
        # Overlapping carved warm-ivory desert bone scales cinched with dark leather & antique-bronze straps
        row = np.floor(Yc_w / 30.0)
        sx = (Xc_w + (row % 2.0) * 20.0) % 40.0 - 20.0
        sy = (Yc_w % 30.0) - 10.0
        r2 = (sx / 20.0) ** 2 + (sy / 22.0) ** 2
        hi = np.exp(-((sx + 5.0) / 8.0) ** 2 - ((sy - 2.0) / 11.0) ** 2)
        val = 0.90 - 0.34 * (sx / 20.0) ** 2 + 0.38 * hi - 0.52 * np.exp(-((r2 - 0.88) / 0.20) ** 2)
        strap = np.abs(((Yc_w + Xc_w * 0.28) % 126.0) - 63.0) < 7.5
        rgb[:] = np.array([172.0, 156.0, 124.0]) * val[:, :, None] + g_val[:, :, None] * 9.0
        rgb[strap] = np.array([78.0, 52.0, 32.0])[None, :] + g_val[strap, None] * 6.0
    elif style == "nether_gold_serpent":
        # Blackened obsidian-iron sarcophagus ribs alternating with burnished antique-gold Tomb Kings inlays
        u_rib = (Yc_w + (Xc_w - 590.0) * 0.22) % 58.0
        gold_band = (u_rib >= 6.0) & (u_rib < 17.0)
        seam = (u_rib < 4.5) | (np.abs(u_rib - 17.0) < 3.0)
        bevel = 0.72 + 0.42 * np.sin((u_rib / 58.0) * math.pi)
        base_obs = np.array([54.0, 58.0, 66.0])
        base_gold = np.array([194.0, 154.0, 70.0])
        rgb[:] = np.where(gold_band[:, :, None], base_gold[None, None, :], base_obs[None, None, :]) * bevel[:, :, None] + g_val[:, :, None] * 9.0
        rgb[seam] *= 0.34
    else:
        rgb[:] = 110.0

    return np.clip(rgb, 0.0, 255.0)


def _sculpt_armor_piece(mount_u8, region_poly_list, style, wf, trim_rgb=None, studs=None, spikes=None, emblem=None, outline_rgb=(26, 20, 16)):
    """
    Conform an armor plate tightly to mount_u8's exact silhouette inside region_poly_list,
    with true 3D cylindrical volume shading + host lighting + beveled edges + crisp ink outline!
    """
    reg = np.zeros((H, W), dtype=np.float32)
    for poly in region_poly_list:
        reg = np.maximum(reg, C.poly_mask((H, W), poly))
    mount_sil = C.dilate_bool(mount_u8[:, :, 3] > 80, radius=3).astype(np.float32)
    mask_f = C.soft_mask(reg * mount_sil, blur_r=1.6) * wf["cup_mask"]
    mask_b = mask_f > 0.35

    tex = _render_material_texture((H, W), style)
    # 3D lighting = mount's local luminance + top-front key light + underside belly AO + edge bevel!
    m_luma = 0.299 * mount_u8[:, :, 0] + 0.587 * mount_u8[:, :, 1] + 0.114 * mount_u8[:, :, 2]
    m_luma_s = np.array(Image.fromarray(np.clip(m_luma, 0, 255).astype(np.uint8), "L").filter(ImageFilter.GaussianBlur(radius=9.0)), dtype=np.float32)
    mean_l = max(38.0, float(np.mean(m_luma_s[mask_b]))) if np.any(mask_b) else 85.0
    host_shade = np.clip(0.56 + 0.52 * (m_luma_s / mean_l), 0.48, 1.32)

    Y, X = np.mgrid[0:H, 0:W].astype(np.float32)
    _, _, u, v, cheek = _shell_coordinates(X, Y)
    metal = style in ("knight_plate", "blessed_plate", "nether_iron", "ironmane_boar")
    diffuse = 1.08 - .39 * np.minimum(1, (u + .04)**2) - .43 * np.clip(v, 0, 1)**1.4
    reflection = np.exp(-((u + .25 + .23 * v) / (.29 if metal else .51))**2)
    bounce = .13 * np.exp(-((u - .89) / .10)**2)
    contact = 1 - .27 * np.exp(-((X - 375) / 151)**2)
    shade = (diffuse + reflection * (.38 if metal else .19) + bounce) * contact
    shade *= .72 + .28 * host_shade
    shade = np.clip(shade, .38, 1.42 if style != "blessed_plate" else 1.29)
    rgb = np.clip(tex * shade[:, :, None], 0.0, 255.0)

    # Thick hand-inked Battle Brothers dark outline + beveled dark inner crease + optional bright metal/gold trim!
    inner_1 = C.erode_bool(mask_b, radius=5)
    inner_2 = C.erode_bool(mask_b, radius=13)
    inner_3 = C.erode_bool(mask_b, radius=18)
    border_ink = mask_b & (~inner_1)
    border_trim = inner_1 & (~inner_2)
    border_bevel = inner_2 & (~inner_3)

    rgb[border_bevel] *= 0.60
    if trim_rgb is not None:
        tc = np.array(trim_rgb, dtype=np.float32)
        rgb[border_trim] = rgb[border_trim] * 0.22 + tc[None, :] * 0.78 * shade[border_trim, None]
    else:
        rgb[border_trim] *= 0.86
    rgb[border_ink] = np.array(outline_rgb, dtype=np.float32)[None, :]

    alpha = np.clip(mask_f * 255.0, 0.0, 255.0)
    alpha[alpha < 10.0] = 0.0
    out = np.concatenate([rgb, alpha[:, :, None]], axis=2)
    out = C.enforce_zero_spill(out, "green")
    out_u8 = np.clip(np.round(out), 0, 255).astype(np.uint8)

    # Optional studs, leather straps, embossed emblems, or forged spikes!
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    if studs:
        s_rgb = trim_rgb if trim_rgb is not None else (178, 184, 192)
        for (sx, sy, sr) in studs:
            if 0 <= int(sy) < H and 0 <= int(sx) < W and mask_b[int(sy), int(sx)]:
                d.ellipse([sx - sr - 2, sy - sr - 2, sx + sr + 2, sy + sr + 2], fill=(*outline_rgb, 248))
                d.ellipse([sx - sr, sy - sr, sx + sr, sy + sr], fill=(*s_rgb, 255))
    if emblem == "sanctum_cross":
        for (ex, ey, sc) in [(632, 616, 1.0), (195, 555, 0.75), (868, 355, 0.55)]:
            if 0 <= int(ey) < H and 0 <= int(ex) < W and mask_b[int(ey), int(ex)]:
                w1, h1 = int(7 * sc), int(34 * sc)
                w2, h2 = int(24 * sc), int(7 * sc)
                d.rectangle([ex - w1 - 2, ey - h1 - 2, ex + w1 + 2, ey + h1 + 2], fill=(28, 20, 12, 240))
                d.rectangle([ex - w2 - 2, ey - h2 - 2, ex + w2 + 2, ey + h2 + 2], fill=(28, 20, 12, 240))
                d.rectangle([ex - w1, ey - h1, ex + w1, ey + h1], fill=(238, 198, 86, 255))
                d.rectangle([ex - w2, ey - h2, ex + w2, ey + h2], fill=(238, 198, 86, 255))
    elif emblem == "nether_runes":
        for (ex, ey) in [(618, 608), (656, 535), (196, 550)]:
            if 0 <= int(ey) < H and 0 <= int(ex) < W and mask_b[int(ey), int(ex)]:
                pts = [(ex, ey - 24), (ex + 12, ey - 6), (ex - 10, ey + 8), (ex + 4, ey + 24)]
                d.line(pts, fill=(14, 34, 44, 235), width=9)
                d.line(pts, fill=(84, 214, 244, 248), width=4)
    out_u8 = _composite_over(out_u8, ov)

    if spikes:
        sp_base, sp_tip = spikes["colors"]
        out_u8 = paint_dorsal_spines(out_u8, spikes["list"], base_rgb=sp_base, tip_rgb=sp_tip, outline_rgb=outline_rgb, behind=False)

    out_u8 = C.paint_cup_rim(out_u8, wf, outline_rgb=outline_rgb, ink_px=13.5, ao_px=26.0, spill_mode="green")
    out_u8 = C.remove_small_components(out_u8, min_area=1000, alpha_thresh=16)
    return out_u8


def apply_armor_battle_damage(intact_u8, seed_id, wf, outline_rgb=(26, 20, 16)):
    """
    Create genuine battle-damaged armor state (zero 'cow-spot' round holes!):
      1) Hacks jagged angular V-notches right out of armor borders & seams!
      2) Carves sharp elongated diagonal battle-axe cleaves & splintered Alpha=0 tears through plates!
      3) Paints bent dark-ink curled rims, soot wear, and bright chipped steel sword scratches!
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
    base_len = max(38.0, math.sqrt(orig_area) * 0.25)

    # Identify armor boundary pixels so we can hack rugged edge cleaves right out of plate borders!
    edge_b = a_orig & (~C.erode_bool(a_orig, radius=10))
    eys, exs = np.where(edge_b)
    placed = []

    def draw_jagged_rent(hx, hy, length, width, ang):
        ca, sa = math.cos(ang), math.sin(ang)
        # Elongated sharp-tipped sawtooth weapon cleave / torn plate rip (never a round oval!)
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

    # 1) Carve 2-3 dramatic battle-hacked notches along plate edges (breaks up intact silhouette!)
    n_edge = 3 if orig_area >= 24000 else 2
    if len(exs) > 40:
        for _ in range(120):
            if len(placed) >= n_edge:
                break
            idx = int(rng.integers(0, len(exs)))
            hx, hy = float(exs[idx]), float(eys[idx])
            if all(math.hypot(hx - px, hy - py) > max(55.0, span * 0.24) for (px, py) in placed):
                placed.append((hx, hy))
                draw_jagged_rent(hx, hy, base_len * float(rng.uniform(1.05, 1.45)), base_len * float(rng.uniform(0.42, 0.62)), float(rng.uniform(-1.1, 1.1)))

    # 2) Carve 2 sharp angular diagonal sword/lance rips inside the plates!
    for _ in range(120):
        if len(placed) >= n_edge + 2:
            break
        idx = int(rng.integers(0, len(xs)))
        hx, hy = float(xs[idx]), float(ys[idx])
        if all(math.hypot(hx - px, hy - py) > max(55.0, span * 0.22) for (px, py) in placed):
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
    # Punch genuine Alpha=0 rips!
    out[:, :, 3] *= (1.0 - hm_f)
    out[out[:, :, 3] < 12.0, 3] = 0.0

    # Paint bent dark-metal / torn-leather lip + bruised battle-soot rim around newly hacked edges!
    a_new = out[:, :, 3] > 90.0
    hole_lip = a_new & C.dilate_bool(hm_f > 0.35, radius=6)
    hole_soot = a_new & C.dilate_bool(hm_f > 0.35, radius=14) & (~hole_lip)
    col = np.array(outline_rgb, dtype=np.float32)
    out[hole_lip, :3] = out[hole_lip, :3] * 0.24 + col[None, :] * 0.76
    out[hole_soot, :3] *= 0.78
    # A torn lip catches light only on its upward-facing return edge.
    catch = hole_lip & (np.roll(hm_f, 6, axis=0) > 0.55)
    out[catch, :3] = intact_u8[catch, :3] * .82 + (44, 36, 24)

    # Add sharp diagonal sword gouges & bare-steel edge scratches across surviving plates
    ov = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ds = ImageDraw.Draw(ov)
    for (px, py) in placed:
        dx = float(rng.uniform(42.0, 78.0))
        dy = float(rng.uniform(-42.0, 48.0))
        pts = [(px - dx * 0.65, py - dy * 0.65), (px + dx * 0.65, py + dy * 0.65)]
        ds.polygon(C.tapered_slash_poly(pts, 7.0), fill=(*outline_rgb, 240))
        ds.line([(p[0] + 2, p[1] + 2) for p in pts], fill=(182, 178, 168, 165), width=3)

    ov_a = np.array(ov, dtype=np.float32)
    ov_a[:, :, 3] *= a_new.astype(np.float32)
    res = _composite_over(np.clip(np.round(out), 0, 255).astype(np.uint8), Image.fromarray(np.clip(ov_a, 0, 255).astype(np.uint8), "RGBA"))
    res = C.paint_cup_rim(res, wf, outline_rgb=outline_rgb, ink_px=13.5, ao_px=26.0, spill_mode="green")
    res = C.remove_small_components(res, min_area=900, alpha_thresh=16)
    return res


def build_all_14_armors(bases, wfs, mail_barding_v3):
    """
    Build all 14 armors (back & front, intact & damaged), with curved saddle-hugging organic silhouettes
    (zero straight vertical wall cuts!) and cross-family fits for wolf, hyena, and hellhound!
    """
    wh = bases["warhorse"]
    wf = bases["wolf"]
    hy = bases["hyena"]
    hh = bases["hellhound"]
    br = bases["boar"]
    cm = bases["camel"]
    sp = bases["spider"]

    results = {}

    # Curved organic saddle-hugging horse barding silhouettes (curved crupper & swept peytral + strap to chanfron!)
    h_back = [[(92, 428), (155, 396), (222, 392), (288, 412), (255, 485), (235, 578), (268, 665), (252, 742), (165, 735), (92, 688)]]
    h_front_chest = [(518, 476), (592, 416), (675, 342), (722, 272), (768, 278), (776, 468), (748, 592), (728, 755), (655, 772), (552, 765), (496, 712), (484, 622), (496, 540)]
    # Scallop the brow around both living and skeletal eye positions.
    h_front_chanfron = [(766, 278), (848, 258), (918, 315), (964, 456), (952, 495),
                        (890, 478), (856, 405), (878, 380), (871, 345), (842, 325),
                        (804, 328), (783, 350), (760, 337)]
    h_front_strap = [(746, 312), (802, 292), (807, 322), (758, 354)]
    h_front_full = [h_front_chest, h_front_chanfron, h_front_strap]
    h_front_caparison = [[(512, 492), (586, 442), (668, 394), (744, 442), (748, 595), (726, 755), (648, 772), (546, 765), (496, 715), (486, 622), (496, 548)]]

    # Keep the photographed ring pattern of the keyed mail masters and give
    # both states the same rolling light as the articulated plate pieces.
    y, x = np.mgrid[0:H, 0:W].astype(np.float32)
    _, _, u, v, _ = _shell_coordinates(x, y)
    ring_light = np.clip(1.04 + .32 * np.exp(-((u + .29) / .33)**2)
                         - .26 * np.minimum(u * u, 1) - .27 * np.clip(v, 0, 1), .53, 1.36)
    mail_barding_v3 = {key: img.copy() for key, img in mail_barding_v3.items()}
    for img in mail_barding_v3.values():
        img[:, :, :3] = np.clip(img[:, :, :3] * ring_light[:, :, None], 0, 255)
    results["mail_barding"] = {
        "family": "horse",
        "back": mail_barding_v3["back_intact"], "front": mail_barding_v3["front_intact"],
        "back_dmg": mail_barding_v3["back_dmg"], "front_dmg": mail_barding_v3["front_dmg"],
    }

    # 2. linen_caparison (quilted warm flax-linen caparison cloth with slate-blue leather border)
    bi = _sculpt_armor_piece(wh, h_back, "linen", wfs["horse"], trim_rgb=(68, 86, 112), studs=[(148, 540, 6), (212, 535, 6)])
    fi = _sculpt_armor_piece(wh, h_front_caparison, "linen", wfs["horse"], trim_rgb=(68, 86, 112), studs=[(552, 588, 6), (628, 622, 6), (692, 648, 6)])
    results["linen_caparison"] = {
        "family": "horse", "back": bi, "front": fi,
        "back_dmg": apply_armor_battle_damage(bi, "linen_b", wfs["horse"]),
        "front_dmg": apply_armor_battle_damage(fi, "linen_f", wfs["horse"]),
    }

    # 3. knight_barding (fluted dark steel full plate + strapped full-face chanfron + brass rivets!)
    bi = _sculpt_armor_piece(wh, h_back, "knight_plate", wfs["horse"], trim_rgb=(196, 162, 74), studs=[(148, 472, 6), (212, 448, 6), (175, 608, 6), (234, 650, 6)])
    fi = _sculpt_armor_piece(wh, h_front_full, "knight_plate", wfs["horse"], trim_rgb=(196, 162, 74), studs=[(542, 575, 6), (622, 605, 6), (685, 622, 6), (722, 345, 6), (848, 315, 6), (898, 412, 6)])
    results["knight_barding"] = {
        "family": "horse", "back": bi, "front": fi,
        "back_dmg": apply_armor_battle_damage(bi, "knight_b", wfs["horse"]),
        "front_dmg": apply_armor_battle_damage(fi, "knight_f", wfs["horse"]),
    }

    # 4. blessed_barding (silver-white steel plate + burnished gold trim + Sanctum cross emblems!)
    bi = _sculpt_armor_piece(wh, h_back, "blessed_plate", wfs["horse"], trim_rgb=(228, 188, 78), emblem="sanctum_cross", studs=[(144, 475, 6), (216, 444, 6), (235, 668, 6)])
    fi = _sculpt_armor_piece(wh, h_front_full, "blessed_plate", wfs["horse"], trim_rgb=(228, 188, 78), emblem="sanctum_cross", studs=[(546, 562, 6), (688, 578, 6), (724, 340, 6), (838, 300, 6)])
    results["blessed_barding"] = {
        "family": "horse", "back": bi, "front": fi,
        "back_dmg": apply_armor_battle_damage(bi, "blessed_b", wfs["horse"]),
        "front_dmg": apply_armor_battle_damage(fi, "blessed_f", wfs["horse"]),
    }

    # 5. bone_barding (curved ivory ribs & scapula shields + strapped horned bone face mask!)
    bi = _sculpt_armor_piece(wh, h_back, "bone_plate", wfs["horse"], trim_rgb=(98, 68, 44), studs=[(148, 535, 7), (218, 515, 7)], spikes={"colors": ((196, 184, 152), (235, 226, 200)), "list": [(155, 412, 128, 368, 12), (218, 398, 202, 352, 12)]})
    fi = _sculpt_armor_piece(wh, h_front_full, "bone_plate", wfs["horse"], trim_rgb=(98, 68, 44), studs=[(558, 575, 7), (655, 608, 7)], spikes={"colors": ((196, 184, 152), (235, 226, 200)), "list": [(698, 565, 744, 540, 13), (842, 272, 875, 226, 12)]})
    results["bone_barding"] = {
        "family": "horse", "back": bi, "front": fi,
        "back_dmg": apply_armor_battle_damage(bi, "bone_b", wfs["horse"]),
        "front_dmg": apply_armor_battle_damage(fi, "bone_f", wfs["horse"]),
    }

    # 6. nether_iron_barding (blackened soul-forged iron + jagged bone spikes + cold cyan runes!)
    bi = _sculpt_armor_piece(wh, h_back, "nether_iron", wfs["horse"], trim_rgb=(104, 126, 138), emblem="nether_runes", outline_rgb=(14, 22, 26), spikes={"colors": ((184, 178, 158), (226, 222, 205)), "list": [(138, 424, 102, 372, 13), (195, 402, 172, 344, 14), (255, 402, 244, 348, 13)]})
    fi = _sculpt_armor_piece(wh, h_front_full, "nether_iron", wfs["horse"], trim_rgb=(104, 126, 138), emblem="nether_runes", outline_rgb=(14, 22, 26), spikes={"colors": ((184, 178, 158), (226, 222, 205)), "list": [(695, 545, 750, 515, 14), (682, 622, 738, 602, 14), (845, 272, 892, 214, 14)]})
    results["nether_iron_barding"] = {
        "family": "horse", "back": bi, "front": fi,
        "back_dmg": apply_armor_battle_damage(bi, "nether_b", wfs["horse"], outline_rgb=(14, 22, 26)),
        "front_dmg": apply_armor_battle_damage(fi, "nether_f", wfs["horse"], outline_rgb=(14, 22, 26)),
    }

    # ── CROSS-FAMILY BEAST ARMORS (7, 8, 9) fitted organically to wolf, hyena, AND hellhound! ──
    beast_configs = {
        "wolf": {
            "base": wf, "wf": wfs["wolf"],
            "back": [[(92, 392), (168, 344), (242, 346), (292, 368), (262, 462), (248, 558), (276, 658), (185, 655), (92, 620)]],
            "front": [[(512, 438), (576, 358), (666, 352), (722, 426), (724, 588), (668, 706), (558, 718), (496, 668), (484, 578), (496, 496)]],
            "spikes_b": [(155, 355, 125, 310, 12), (218, 344, 198, 296, 12)],
            "spikes_f": [(578, 358, 558, 308, 13), (636, 352, 628, 300, 13), (690, 535, 735, 518, 12)],
            "studs_b": [(152, 485, 6), (218, 478, 6)], "studs_f": [(552, 520, 6), (628, 555, 6), (678, 580, 6)],
        },
        "hyena": {
            "base": hy, "wf": wfs["hyena"],
            "back": [[(92, 428), (168, 396), (238, 395), (294, 412), (260, 492), (242, 585), (262, 712), (175, 708), (92, 675)]],
            "front": [[(515, 475), (588, 398), (688, 382), (744, 456), (734, 622), (678, 742), (562, 756), (498, 702), (488, 610), (498, 532)]],
            "spikes_b": [(152, 405, 125, 360, 12), (218, 396, 202, 348, 12)],
            "spikes_f": [(592, 394, 576, 344, 13), (655, 382, 650, 332, 13), (712, 560, 755, 544, 12)],
            "studs_b": [(155, 530, 6), (218, 522, 6)], "studs_f": [(558, 565, 6), (638, 602, 6), (692, 620, 6)],
        },
        "hellhound": {
            "base": hh, "wf": wfs["hellhound"],
            "back": [[(92, 428), (168, 396), (238, 396), (294, 414), (260, 495), (244, 588), (262, 712), (175, 708), (92, 675)]],
            "front": [[(515, 475), (588, 402), (684, 396), (738, 475), (730, 632), (678, 742), (562, 756), (498, 702), (488, 610), (498, 532)]],
            "spikes_b": [(152, 408, 124, 362, 12), (218, 398, 202, 350, 12)],
            "spikes_f": [(590, 400, 574, 350, 13), (648, 398, 642, 346, 13), (708, 572, 752, 555, 12)],
            "studs_b": [(155, 530, 6), (218, 522, 6)], "studs_f": [(558, 568, 6), (638, 604, 6), (690, 622, 6)],
        },
    }

    beast_styles = [
        ("leather_beast_armor", "leather_beast", (142, 102, 64), False, None),
        ("spiked_beast_armor", "spiked_beast", (142, 148, 158), True, ((124, 132, 142), (212, 220, 228))),
        ("bone_plate_beast_armor", "bone_plate", (102, 72, 48), True, ((194, 182, 152), (234, 226, 202))),
    ]
    for (aid, mat_style, trim_c, has_spikes, sp_cols) in beast_styles:
        for fam, bcfg in beast_configs.items():
            sb = {"colors": sp_cols, "list": bcfg["spikes_b"]} if has_spikes else None
            sf = {"colors": sp_cols, "list": bcfg["spikes_f"]} if has_spikes else None
            bi = _sculpt_armor_piece(bcfg["base"], bcfg["back"], mat_style, bcfg["wf"], trim_rgb=trim_c, studs=bcfg["studs_b"], spikes=sb)
            fi = _sculpt_armor_piece(bcfg["base"], bcfg["front"], mat_style, bcfg["wf"], trim_rgb=trim_c, studs=bcfg["studs_f"], spikes=sf)
            bd = apply_armor_battle_damage(bi, f"{aid}_{fam}_b", bcfg["wf"])
            fd = apply_armor_battle_damage(fi, f"{aid}_{fam}_f", bcfg["wf"])
            results[f"{aid}_{fam}"] = {"family": fam, "back": bi, "front": fi, "back_dmg": bd, "front_dmg": fd}
            if fam == "wolf":
                results[aid] = {"family": "wolf", "back": bi, "front": fi, "back_dmg": bd, "front_dmg": fd}

    # ── BOAR ARMORS (10, 11) ──
    boar_b = [[(92, 428), (168, 396), (242, 396), (294, 412), (260, 495), (244, 592), (262, 725), (175, 718), (92, 682)]]
    boar_f_crude = [[(515, 474), (588, 388), (710, 368), (764, 456), (736, 632), (678, 750), (562, 760), (498, 705), (488, 610), (498, 532)]]
    boar_f_brow = [(726, 382), (836, 382), (885, 454), (854, 504), (758, 472)]

    # 10. crude_boar_armor
    bi = _sculpt_armor_piece(br, boar_b, "crude_boar", wfs["boar"], trim_rgb=(128, 112, 98), studs=[(148, 520, 8), (218, 515, 8), (190, 622, 8)])
    fi = _sculpt_armor_piece(br, boar_f_crude + [boar_f_brow], "crude_boar", wfs["boar"], trim_rgb=(128, 112, 98), studs=[(558, 558, 8), (645, 592, 8), (695, 520, 8), (805, 435, 7)])
    results["crude_boar_armor"] = {
        "family": "boar", "back": bi, "front": fi,
        "back_dmg": apply_armor_battle_damage(bi, "crude_boar_b", wfs["boar"]),
        "front_dmg": apply_armor_battle_damage(fi, "crude_boar_f", wfs["boar"]),
    }

    # 11. ironmane_boar_armor (heavy spiked orc steel + iron ramming brow & spine spikes!)
    bi = _sculpt_armor_piece(br, boar_b, "ironmane_boar", wfs["boar"], trim_rgb=(164, 170, 178), studs=[(148, 520, 8), (218, 515, 8)], spikes={"colors": ((118, 126, 136), (206, 214, 224)), "list": [(148, 412, 112, 354, 15), (218, 396, 194, 332, 16)]})
    fi = _sculpt_armor_piece(br, boar_f_crude + [boar_f_brow], "ironmane_boar", wfs["boar"], trim_rgb=(164, 170, 178), studs=[(558, 558, 8), (645, 592, 8), (802, 435, 7)], spikes={"colors": ((118, 126, 136), (206, 214, 224)), "list": [(595, 380, 578, 314, 16), (665, 366, 658, 298, 17), (735, 368, 742, 306, 16), (868, 438, 926, 408, 15)]})
    results["ironmane_boar_armor"] = {
        "family": "boar", "back": bi, "front": fi,
        "back_dmg": apply_armor_battle_damage(bi, "ironmane_boar_b", wfs["boar"]),
        "front_dmg": apply_armor_battle_damage(fi, "ironmane_boar_f", wfs["boar"]),
    }

    # ── CAMEL ARMORS (12, 13) ──
    cam_b = [[(92, 434), (168, 398), (242, 398), (294, 416), (258, 495), (242, 592), (262, 725), (175, 720), (92, 686)]]
    cam_f_carpet = [[(512, 480), (585, 438), (678, 492), (745, 545), (730, 745), (655, 768), (552, 762), (496, 708), (488, 610), (498, 535)]]
    cam_f_scale = [[(512, 480), (585, 438), (688, 488), (742, 415), (788, 385), (815, 472), (758, 625), (712, 752), (555, 764), (496, 708), (488, 610), (498, 535)]]

    # 12. carpet_saddle (red-gold geometric southern carpet caparison!)
    bi = _sculpt_armor_piece(cm, cam_b, "carpet", wfs["camel"], trim_rgb=(222, 178, 68), studs=[(148, 535, 6), (218, 525, 6)])
    fi = _sculpt_armor_piece(cm, cam_f_carpet, "carpet", wfs["camel"], trim_rgb=(222, 178, 68), studs=[(558, 578, 6), (642, 615, 6)])
    results["carpet_saddle"] = {
        "family": "camel", "back": bi, "front": fi,
        "back_dmg": apply_armor_battle_damage(bi, "carpet_b", wfs["camel"]),
        "front_dmg": apply_armor_battle_damage(fi, "carpet_f", wfs["camel"]),
    }

    # 13. scale_camel_barding (southern gilded bronze scale armor!)
    bi = _sculpt_armor_piece(cm, cam_b, "bronze_scale", wfs["camel"], trim_rgb=(156, 42, 36), studs=[(148, 472, 6), (216, 452, 6)])
    fi = _sculpt_armor_piece(cm, cam_f_scale, "bronze_scale", wfs["camel"], trim_rgb=(156, 42, 36), studs=[(558, 575, 6), (652, 608, 6), (755, 485, 6)])
    results["scale_camel_barding"] = {
        "family": "camel", "back": bi, "front": fi,
        "back_dmg": apply_armor_battle_damage(bi, "scale_cam_b", wfs["camel"]),
        "front_dmg": apply_armor_battle_damage(fi, "scale_cam_f", wfs["camel"]),
    }

    # ── SPIDER ARMOR (14) — curved dark chitinous bone carapace plates leaving eyes/fangs clear! ──
    sp_b = [[(96, 434), (168, 398), (242, 398), (294, 412), (258, 495), (244, 592), (260, 720), (175, 712), (96, 678)]]
    sp_f = [[(515, 470), (588, 364), (712, 352), (762, 412), (736, 612), (674, 738), (560, 752), (498, 698), (488, 608), (498, 532)]]
    bi = _sculpt_armor_piece(sp, sp_b, "spider_carapace", wfs["spider"], trim_rgb=(78, 62, 44), studs=[(152, 520, 7), (218, 512, 7)], spikes={"colors": ((142, 134, 112), (192, 184, 162)), "list": [(155, 408, 128, 368, 11), (218, 398, 202, 354, 11)]})
    fi = _sculpt_armor_piece(sp, sp_f, "spider_carapace", wfs["spider"], trim_rgb=(78, 62, 44), studs=[(565, 545, 7), (652, 585, 7), (648, 418, 7)], spikes={"colors": ((142, 134, 112), (192, 184, 162)), "list": [(618, 358, 606, 314, 11), (688, 352, 688, 308, 11)]})
    results["spider_carapace"] = {
        "family": "spider", "back": bi, "front": fi,
        "back_dmg": apply_armor_battle_damage(bi, "spider_c_b", wfs["spider"]),
        "front_dmg": apply_armor_battle_damage(fi, "spider_c_f", wfs["spider"]),
    }

    # ── SERPENT ARMORS (15, 16) — upright cobra shield-hood & coiled base guards leaving skull, eyes & fangs clear! ──
    ns = bases["necroserpent"]
    serp_b = [[(86, 488), (176, 438), (252, 424), (294, 432), (258, 504), (242, 602), (262, 742), (168, 738), (92, 696)]]
    serp_f_bone = [[(512, 492), (566, 424), (554, 245), (602, 152), (694, 150), (712, 232), (702, 398), (728, 578), (704, 756), (546, 764), (492, 708), (484, 612), (496, 540)]]
    serp_f_nether = [[(508, 488), (562, 418), (548, 236), (598, 138), (706, 136), (722, 224), (712, 405), (736, 588), (710, 758), (542, 766), (488, 710), (482, 612), (494, 536)]]

    # 15. bone_scale_serpent_armor (carved desert bone scales & antique bronze clasps)
    bi = _sculpt_armor_piece(ns, serp_b, "bone_scale_serpent", wfs["serpent"], trim_rgb=(168, 128, 64), studs=[(148, 575, 7), (214, 560, 7), (195, 668, 7)])
    fi = _sculpt_armor_piece(ns, serp_f_bone, "bone_scale_serpent", wfs["serpent"], trim_rgb=(168, 128, 64), studs=[(568, 590, 7), (648, 622, 7), (632, 265, 7), (702, 235, 7), (664, 385, 7)])
    results["bone_scale_serpent_armor"] = {
        "family": "serpent", "back": bi, "front": fi,
        "back_dmg": apply_armor_battle_damage(bi, "bone_scale_serp_b", wfs["serpent"]),
        "front_dmg": apply_armor_battle_damage(fi, "bone_scale_serp_f", wfs["serpent"]),
    }

    # 16. nether_gold_serpent_armor (heavy blackened soul-iron & gilded Tomb Kings sarcophagus armor + turquoise runes + spear-deflecting hood prow!)
    bi = _sculpt_armor_piece(ns, serp_b, "nether_gold_serpent", wfs["serpent"], trim_rgb=(218, 178, 76), emblem="nether_runes", outline_rgb=(16, 20, 24), studs=[(148, 565, 7), (218, 545, 7), (185, 678, 7)], spikes={"colors": ((186, 148, 68), (236, 204, 114)), "list": [(146, 474, 114, 428, 12), (214, 444, 198, 396, 13)]})
    fi = _sculpt_armor_piece(ns, serp_f_nether, "nether_gold_serpent", wfs["serpent"], trim_rgb=(218, 178, 76), emblem="nether_runes", outline_rgb=(16, 20, 24), studs=[(562, 588, 7), (682, 610, 7), (625, 250, 7), (705, 222, 7)], spikes={"colors": ((186, 148, 68), (236, 204, 114)), "list": [(704, 445, 762, 418, 14), (702, 355, 756, 330, 13), (632, 142, 612, 92, 13), (704, 136, 712, 86, 13)]})
    results["nether_gold_serpent_armor"] = {
        "family": "serpent", "back": bi, "front": fi,
        "back_dmg": apply_armor_battle_damage(bi, "nether_gold_serp_b", wfs["serpent"], outline_rgb=(16, 20, 24)),
        "front_dmg": apply_armor_battle_damage(fi, "nether_gold_serp_f", wfs["serpent"], outline_rgb=(16, 20, 24)),
    }

    return results
