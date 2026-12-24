"""
Build all Pale Sovereign Cavalry Lance artwork:
  - 6 lances (T2 War, T3 Heavy, T3 Consecrated, T3 Nether-Iron, Named Heavy, Named Consecrated):
      * gfx/ui/items/pale/<key>_140.png  (70x140 inventory icon, soft BB drop shadow)
      * gfx/ui/items/pale/<key>_70.png   (70x70 zoomed head/pennant icon, soft BB drop shadow)
      * brushes/pale_lance_icons.brush + gfx/pale_lance_icons.png (2 pop-up icons; alone with --overlay-only)
      * brushes/pale_lances.brush + gfx/pale_lances_atlas.png (12 battle sprites: 6 normal + 6 _bloodied)
  - 2 active skill icons (56x56 vanilla square steel frame + exact Rec.601 _sw.png):
      * gfx/skills/pale_lance_thrust.png (+ _sw.png)
      * gfx/skills/pale_lance_poke.png   (+ _sw.png)
  - Visual dual-BG review sheet, only with --preview <png>

2026-12-24: the lances are rebuilt part by part from the masters (`reshape_lance`). A plain resize left them as long as a
fighting spear (100 px) with half its shaft (2.4-3.6 px against 5.2-5.9 px).
"""

import math
import os
import sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageOps

ROOT = r"d:\Battle Brothers V1.5.2.3"
ART_DIR = os.path.join(ROOT, r"mod_src\art\cavalry_lances")
MASTER_DIR = os.path.join(ART_DIR, "masters")
MOD_ROOT = os.path.join(ROOT, r"mod_src\integration\pale_sovereign")
GFX_DIR = os.path.join(MOD_ROOT, "gfx")
ITEMS_DIR = os.path.join(GFX_DIR, "ui", "items", "pale")
SKILLS_DIR = os.path.join(GFX_DIR, "skills")
BRUSH_DIR = os.path.join(MOD_ROOT, "brushes")

sys.path.insert(0, os.path.join(ROOT, r"mod_src\art\cavalry_p3"))
sys.path.insert(0, os.path.join(ROOT, r"mod_src\art\cavalry_p3_icons"))

import p3_core as C
import build_p3_icons as B1


def archive_masters():
    os.makedirs(MASTER_DIR, exist_ok=True)
    os.makedirs(ITEMS_DIR, exist_ok=True)
    os.makedirs(SKILLS_DIR, exist_ok=True)

    for name in ("lances_noble_t2_t3.jpg", "lances_crusader_and_named.jpg", "lance_nether_t3.jpg", "lance_skill_icons.jpg"):
        assert os.path.exists(os.path.join(MASTER_DIR, name)), f"Missing master image: {name}"


def key_green(img: Image.Image) -> np.ndarray:
    """Clean global neon-green (#00FF00) chroma-keyer with despill and RGB bleed."""
    arr = np.array(img.convert("RGBA"), dtype=np.float32)
    r, g, b = arr[:, :, 0], arr[:, :, 1], arr[:, :, 2]
    mx_rb = np.maximum(r, b)
    g_exc = g - mx_rb
    hue, sat, val = C.rgb_to_hsv_np(arr[:, :, :3])

    lo, hi = 18.0, 68.0
    alpha = np.clip((hi - g_exc) / (hi - lo), 0.0, 1.0) * 255.0
    hsv_green = (hue >= 75.0) & (hue <= 165.0) & (sat > 0.30) & (val > 0.22) & (g_exc > 16.0)
    alpha[hsv_green] = 0.0
    alpha[alpha < 12.0] = 0.0
    alpha[alpha > 245.0] = 255.0

    # Despill green channel aggressively near edges and moderately inside
    g_d = g.copy()
    spill = (g > mx_rb) & (hue >= 68.0) & (hue <= 170.0) & (sat > 0.10)
    if np.any(spill):
        g_d[spill] = np.minimum(g_d[spill], mx_rb[spill])

    out = np.stack([r, g_d, b, alpha], axis=2)
    diff = C.rgb_pre_diffuse(out, alpha_thresh=200, iterations=14)
    semi = (alpha > 0) & (alpha < 230)
    bt = np.clip((230.0 - alpha) / 230.0, 0.0, 1.0)
    out[semi, :3] = out[semi, :3] * (1.0 - bt[semi, None]) + diff[semi, :3] * bt[semi, None]
    out[alpha == 0, :3] = diff[alpha == 0, :3]
    out = C.enforce_zero_spill(out, "green")
    u8 = np.clip(np.round(out), 0, 255).astype(np.uint8)
    return C.remove_small_components(u8, min_area=300)


def key_magenta(img: Image.Image) -> np.ndarray:
    """Clean global magenta (#FF00FF) chroma-keyer preserving cyan/teal runes and burial cloth."""
    arr = np.array(img.convert("RGBA"), dtype=np.float32)
    r, g, b = arr[:, :, 0], arr[:, :, 1], arr[:, :, 2]
    mn_rb = np.minimum(r, b)
    m_exc = mn_rb - g
    hue, sat, val = C.rgb_to_hsv_np(arr[:, :, :3])

    lo, hi = 18.0, 68.0
    alpha = np.clip((hi - m_exc) / (hi - lo), 0.0, 1.0) * 255.0
    hsv_mag = (hue >= 272.0) & (hue <= 332.0) & (sat > 0.28) & (val > 0.20) & (m_exc > 16.0)
    alpha[hsv_mag] = 0.0
    alpha[alpha < 12.0] = 0.0
    alpha[alpha > 245.0] = 255.0

    r_d, b_d = r.copy(), b.copy()
    spill = (mn_rb > g) & (hue >= 260.0) & (hue <= 345.0) & (sat > 0.10)
    if np.any(spill):
        r_d[spill] = np.minimum(r_d[spill], g[spill])
        edge_mag = spill & (alpha < 235.0)
        b_d[edge_mag] = np.minimum(b_d[edge_mag], g[edge_mag] * 1.12 + 8.0)

    out = np.stack([r_d, g, b_d, alpha], axis=2)
    diff = C.rgb_pre_diffuse(out, alpha_thresh=200, iterations=14)
    semi = (alpha > 0) & (alpha < 230)
    bt = np.clip((230.0 - alpha) / 230.0, 0.0, 1.0)
    out[semi, :3] = out[semi, :3] * (1.0 - bt[semi, None]) + diff[semi, :3] * bt[semi, None]
    out[alpha == 0, :3] = diff[alpha == 0, :3]
    out = C.enforce_zero_spill(out, "magenta")
    u8 = np.clip(np.round(out), 0, 255).astype(np.uint8)
    return C.remove_small_components(u8, min_area=300)


def tight_crop(rgba: np.ndarray, pad: int = 4) -> np.ndarray:
    ys, xs = np.where(rgba[:, :, 3] >= 24)
    y0, y1 = max(0, int(ys.min()) - pad), min(rgba.shape[0], int(ys.max()) + pad + 1)
    x0, x1 = max(0, int(xs.min()) - pad), min(rgba.shape[1], int(xs.max()) + pad + 1)
    return rgba[y0:y1, x0:x1].copy()


def rotate_rgba_clean(rgba: np.ndarray, deg_ccw: float) -> np.ndarray:
    """Premultiplied-safe rotation without dark halos."""
    f = rgba.astype(np.float32)
    diff = B1.rgb_pre_diffuse(f, alpha_thresh=32, iterations=14)
    a = np.clip(diff[:, :, 3:4] / 255.0, 0.0, 1.0)
    premul = diff[:, :, :3] * a
    chs = []
    for c in range(3):
        im = Image.fromarray(premul[:, :, c].astype(np.float32), mode="F")
        chs.append(np.array(im.rotate(deg_ccw, resample=Image.Resampling.BICUBIC, expand=True), dtype=np.float32))
    im_a = Image.fromarray(diff[:, :, 3].astype(np.float32), mode="F")
    a_out = np.clip(np.array(im_a.rotate(deg_ccw, resample=Image.Resampling.BICUBIC, expand=True), dtype=np.float32), 0.0, 255.0)
    rgb = np.stack(chs, axis=-1)
    an = a_out / 255.0
    nz = an > (1.0 / 255.0)
    out_rgb = np.zeros_like(rgb)
    out_rgb[nz] = np.clip(rgb[nz] / an[nz, None], 0.0, 255.0)
    res = np.concatenate([out_rgb, a_out[:, :, None]], axis=-1)
    res = B1.rgb_pre_diffuse(res, alpha_thresh=18, iterations=8)
    res[:, :, 3] = np.where(res[:, :, 3] < 8.0, 0.0, res[:, :, 3])
    return np.clip(np.round(res), 0, 255).astype(np.uint8)


def measure_angle_deg(rgba: np.ndarray) -> float:
    """Measure primary shaft angle (degrees from horizontal, bottom-left to top-right)."""
    ys, xs = np.where(rgba[:, :, 3] >= 128)
    # Invert y so up is positive
    x = xs.astype(np.float64) - xs.mean()
    y = -(ys.astype(np.float64) - ys.mean())
    cov = np.cov(x, y)
    vals, vecs = np.linalg.eigh(cov)
    vx, vy = vecs[:, np.argmax(vals)]
    if vx < 0:
        vx, vy = -vx, -vy
    return math.degrees(math.atan2(vy, vx))


def add_inventory_shadow(rgba: np.ndarray, radius: float = 1.6, alpha_mult: float = 0.48, offset=(1, 1)) -> np.ndarray:
    """Subtle Battle Brothers inventory icon drop shadow (matches fighting_spear & pc_sword)."""
    h, w = rgba.shape[:2]
    a_im = Image.fromarray(rgba[:, :, 3], mode="L")
    sh = Image.new("L", (w, h), 0)
    sh.paste(a_im, offset)
    sh = sh.filter(ImageFilter.GaussianBlur(radius=radius))
    sh_a = np.clip(np.array(sh, dtype=np.float32) * alpha_mult, 0.0, 255.0) / 255.0

    fg = rgba.astype(np.float32)
    fa = fg[:, :, 3:4] / 255.0
    # Over operator: fg over black shadow
    out_a = fa[:, :, 0] + sh_a * (1.0 - fa[:, :, 0])
    out_rgb = np.zeros((h, w, 3), dtype=np.float32)
    nz = out_a > 1e-4
    # Shadow RGB is dark charcoal (8, 8, 10)
    sh_rgb = np.array([8.0, 8.0, 10.0], dtype=np.float32)
    out_rgb[nz] = (fg[nz, :3] * fa[nz] + sh_rgb * (sh_a[nz, None] * (1.0 - fa[nz]))) / out_a[nz, None]
    out = np.concatenate([out_rgb, (out_a * 255.0)[:, :, None]], axis=-1)
    out = B1.rgb_pre_diffuse(out, alpha_thresh=10, iterations=6)
    return np.clip(np.round(out), 0, 255).astype(np.uint8)


def fit_centered(rgba: np.ndarray, out_wh: tuple[int, int], max_wh: tuple[int, int], shift_xy=(0, 0), shadow=False) -> np.ndarray:
    ch, cw = rgba.shape[:2]
    scale = min(max_wh[0] / float(cw), max_wh[1] / float(ch))
    tw = max(2, int(round(cw * scale)))
    th = max(2, int(round(ch * scale)))
    resized = B1.premultiplied_lanczos_resize(rgba, (tw, th))
    ow, oh = out_wh
    canvas = np.zeros((oh, ow, 4), dtype=np.uint8)
    ox = (ow - tw) // 2 + shift_xy[0]
    oy = (oh - th) // 2 + shift_xy[1]
    dx0, dy0 = max(0, ox), max(0, oy)
    sx0, sy0 = max(0, -ox), max(0, -oy)
    cw_c = min(tw - sx0, ow - dx0)
    ch_c = min(th - sy0, oh - dy0)
    canvas[dy0:dy0 + ch_c, dx0:dx0 + cw_c] = resized[sy0:sy0 + ch_c, sx0:sx0 + cw_c]
    if shadow:
        canvas = add_inventory_shadow(canvas)
    return canvas


# ------------------------------------------------------------------ part-by-part reshaping
SS = 4  # working scale: the upright lance is kept at 4x the battle size
# Along the lance, 0 = tip, 1 = butt: end of the head, flag ties (upper, lower), vamplate (upper, lower), butt cap;
# side of the flag (1 right, -1 left) and its lowest point.
PARTS = {
    "pale_war_lance":            (.215, .215, .300, .688, .770, .945, 1, .385),
    "pale_heavy_lance":          (.258, .258, .342, .688, .785, .928, 1, .480),
    "pale_crusader_lance":       (.262, .262, .362, .480, .650, .890, -1, .530),
    "pale_nether_lance":         (.325, .325, .428, .532, .703, .915, 1, .530),
    "named_pale_heavy_lance":    (.268, .268, .368, .508, .662, .905, -1, .540),
    "named_pale_crusader_lance": (.270, .270, .374, .520, .662, .910, -1, .560),
}
INK = (30, 22, 17)
TAIL = 21.0  # from the vamplate to the butt, in battle pixels
SADDLE_SHIFT = 17.0  # riders hold the lance this much further forward (V.LanceSaddleShift in mounts_visuals.nut)


def stand_upright(rgba: np.ndarray) -> np.ndarray:
    """Turn the lance until tip and butt are exactly above each other (the flag would skew a plain axis fit)."""
    def lean(al):
        ys = np.where((al > 128).any(1))[0]
        top, h = ys[0], ys[-1] - ys[0]
        def mid(a, b):
            return np.mean([np.average(np.arange(al.shape[1]), weights=al[y] > 128) for y in range(int(top + h * a), int(top + h * b)) if (al[y] > 128).any()])
        return (mid(.88, .96) - mid(.01, .05)) / (h * .89)

    out = tight_crop(rotate_rgba_clean(tight_crop(rgba, 6), 90 - measure_angle_deg(rgba)), 6)
    for _ in range(4):
        k = lean(out[:, :, 3])
        if abs(k) < 0.002:
            break
        out = tight_crop(rotate_rgba_clean(out, -math.degrees(math.atan(k))), 6)
    return out


def sample_premultiplied(rgba, rows, cols):
    f = rgba.astype(np.float32)
    f[:, :, :3] *= f[:, :, 3:4] / 255.0
    h, w = f.shape[:2]
    inside = (cols >= 0) & (cols <= w - 1)
    y, x = np.clip(rows, 0, h - 1.001), np.clip(cols, 0, w - 1.001)
    y0, x0 = np.floor(y).astype(int), np.floor(x).astype(int)
    fy, fx = (y - y0)[..., None], (x - x0)[..., None]
    out = (f[y0, x0] * (1 - fx) + f[y0, x0 + 1] * fx) * (1 - fy) + (f[y0 + 1, x0] * (1 - fx) + f[y0 + 1, x0 + 1] * fx) * fy
    out[~inside] = 0
    out[..., :3] = np.where(out[..., 3:4] > 1, out[..., :3] / np.maximum(out[..., 3:4] / 255.0, 1e-3), 0)
    return np.clip(out, 0, 255)


def alpha_over(top, bottom):
    ta, ba = top[..., 3:4] / 255.0, bottom[..., 3:4] / 255.0
    a = ta + ba * (1 - ta)
    rgb = (top[..., :3] * ta + bottom[..., :3] * ba * (1 - ta)) / np.maximum(a, 1e-3)
    return np.concatenate([np.where(a > 1e-3, rgb, 0), a * 255.0], -1)


def reshape_lance(key, up, length=145.0, shaft=6.0, tail=TAIL, head=1.36, guard=1.49, flag=1.4) -> np.ndarray:
    """Rebuild an upright master at SS x battle size: `shaft` px thick, `length` px long, `tail` px behind the vamplate.

    Head, vamplate and flag keep their proportions; only the plain shaft is stretched, so nothing looks pulled.
    """
    h, w = up.shape[:2]
    head_end, tie0, tie1, guard0, guard1, cap, side, flag_end = PARTS[key]
    al, unit = up[:, :, 3], 100.0 / h   # a master pixel used to be `unit` battle pixels
    start = int(np.average(np.arange(w), weights=al[int(.03 * h)] > 128))

    def run(y, x):
        a = b = x
        while a > 0 and al[y, a - 1] > 128:
            a -= 1
        while b + 1 < w and al[y, b + 1] > 128:
            b += 1
        return a, b

    grip = [run(y, start) for y in range(int((guard1 + .03) * h), int((cap - .02) * h))]
    lo, hi = np.median([g[0] for g in grip]), np.median([g[1] for g in grip])
    axis, half = (lo + hi) / 2, (hi - lo + 1) / 2

    # The flag is a layer of its own. The shaft may widen towards the vamplate: its bare side tells how far it reaches.
    yy, xx = np.mgrid[0:h, 0:w]
    off = (xx - axis) * side
    bare = np.array([max(half, abs((run(y, start)[0] if side > 0 else run(y, start)[1]) - axis)) for y in range(h)])[:, None]
    is_flag = (yy >= (tie0 - .004) * h) & (yy <= (flag_end + .02) * h) & (off > bare + 2)
    is_flag &= (yy < (guard0 - .012) * h) | (off > max(half + 14, .058 * h))
    cloth, body = up.copy(), up.copy()
    cloth[:, :, 3] = np.where(is_flag, al, 0)
    body[:, :, 3] = np.where(is_flag, 0, al)

    sizes = [head_end * 100 * head, (tie1 - head_end) * 100 * flag, 0, (guard1 - guard0) * 100 * guard, 0, (1 - cap) * 128]
    sizes[4] = tail - sizes[5]
    sizes[2] = length - sum(sizes)
    assert sizes[2] > 20 and sizes[4] > 6, (key, sizes)
    out = np.cumsum([0] + sizes)
    n, wide = int(round(length * SS)), int(round(74 * SS))
    t = (np.arange(n) + .5) / SS
    rows = np.interp(t, out, np.array([0, head_end, tie1, guard0, guard1, cap, 1]) * h)
    thick = shaft / (2 * half * unit)
    knots = [out[0], out[1] - 1.5, out[1] + 1.5, out[3] - 1.5, out[3] + 1, out[4] - .5, out[4] + .8, out[6]]
    scale = np.interp(t, knots, [max(head, thick * .82)] * 2 + [thick * .94, thick * 1.12, guard, guard, thick, thick * .95]) * unit * SS
    x = (np.arange(wide) + .5 - wide / 2)[None, :]
    img = sample_premultiplied(body, np.repeat(rows[:, None], wide, 1), x / scale[:, None] + axis)

    ks = flag * unit * SS
    edge = half * thick * .94 * unit * SS - SS * .4
    frow = (np.arange(n) + .5 - out[1] * SS) / ks + tie0 * h
    layer = sample_premultiplied(cloth, np.repeat(frow[:, None], wide, 1), np.repeat(((x * side - edge) / ks + half + 2) * side + axis, n, 0))
    layer[np.repeat(x * side < edge - 1, n, 0)] = 0
    return np.clip(np.round(alpha_over(img, layer)), 0, 255).astype(np.uint8)


def ink_outline(rgba, px=0.75, strength=.92) -> np.ndarray:
    """The closed dark contour every vanilla weapon sprite has."""
    r = int(round(px * SS))
    grown = Image.fromarray(rgba[:, :, 3]).filter(ImageFilter.MaxFilter(2 * r + 1)).filter(ImageFilter.GaussianBlur(r * .45))
    under = np.zeros(rgba.shape, np.float32)
    under[:, :, :3] = INK
    under[:, :, 3] = np.array(grown, np.float32) * strength
    return np.clip(np.round(alpha_over(rgba.astype(np.float32), under)), 0, 255).astype(np.uint8)


def tilt(up, deg, pad=12) -> np.ndarray:
    return rotate_rgba_clean(np.pad(up, ((pad, pad), (pad, pad), (0, 0))), deg - 90)


def make_battle_sprite(up, deg=43.0, guard=(26.0 - SADDLE_SHIFT, -30.0)):
    """Battle sprite plus its brush rectangle. The vamplate sits on `guard` (brush units, y grows upwards):
    at the hip, so a rider's butt end stays behind him instead of poking out below the horse."""
    a = math.radians(deg)
    butt = (guard[0] - TAIL * math.cos(a), TAIL * math.sin(a) - guard[1])   # images grow downwards
    turned = tilt(ink_outline(up), deg)
    h2, w2 = turned.shape[:2]
    a, half = math.pi / 2 - a, up.shape[0] / 2
    bx, by = w2 / 2 - half * math.sin(a), h2 / 2 + half * math.cos(a)
    ys, xs = np.where(turned[:, :, 3] > 10)
    x0, x1 = math.floor((xs.min() - bx) / SS + butt[0]) - 1, math.ceil((xs.max() - bx) / SS + butt[0]) + 1
    y0, y1 = math.floor((ys.min() - by) / SS + butt[1]) - 1, math.ceil((ys.max() - by) / SS + butt[1]) + 1
    ox, oy = int(round(bx - (butt[0] - x0) * SS)), int(round(by - (butt[1] - y0) * SS))
    canvas = np.zeros(((y1 - y0) * SS, (x1 - x0) * SS, 4), np.uint8)
    sy0, sx0, sy1, sx1 = max(0, oy), max(0, ox), min(h2, oy + canvas.shape[0]), min(w2, ox + canvas.shape[1])
    canvas[sy0 - oy:sy1 - oy, sx0 - ox:sx1 - ox] = turned[sy0:sy1, sx0:sx1]
    return B1.premultiplied_lanczos_resize(canvas, (x1 - x0, y1 - y0)), (float(x0), float(x1), float(-y1), float(-y0))


def make_inv_140(up) -> np.ndarray:
    return fit_centered(tight_crop(tilt(ink_outline(up), 65.0), pad=2), (70, 140), (67, 135), shadow=True)


def make_inv_70(key, up) -> np.ndarray:
    """Head, flag and a piece of shaft, cut square to the shaft like vanilla spear_03_70x70.png."""
    cut = int(round((PARTS[key][0] * 136 + 32) * SS))
    return fit_centered(tight_crop(tilt(ink_outline(up[:cut]), 50.0), pad=2), (70, 70), (66, 66), shadow=True)


def make_bloodied(battle_rgba: np.ndarray) -> np.ndarray:
    """Paint authentic Battle Brothers crimson bloodstains on the lance head."""
    out = battle_rgba.astype(np.float32).copy()
    h, w = out.shape[:2]
    yy, xx = np.mgrid[0:h, 0:w]
    tip_zone = (yy < h * 0.27) & (xx > w * 0.42) & (out[:, :, 3] >= 120)
    # Organic crimson streaks along the tip
    wave = 0.5 + 0.5 * np.sin(xx * 0.55 + yy * 0.35) * np.cos(yy * 0.42 - xx * 0.25)
    grad = np.clip((h * 0.27 - yy) / (h * 0.19), 0.0, 1.0)
    mask = tip_zone & ((wave * 0.55 + grad * 0.65) > 0.52)
    strength = np.clip((wave * 0.45 + grad * 0.55) * 0.78, 0.0, 0.78)
    blood_rgb = np.array([112.0, 14.0, 12.0], dtype=np.float32)
    if np.any(mask):
        s = strength[mask, None]
        out[mask, :3] = out[mask, :3] * (1.0 - s) + blood_rgb * s
    return np.clip(np.round(out), 0, 255).astype(np.uint8)


def build_skill_icons():
    sheet = Image.open(os.path.join(MASTER_DIR, "lance_skill_icons.jpg")).convert("RGB")
    w, h = sheet.size
    # Split left & right square regions cleanly, skipping center divider line
    margin = int(w * 0.012)
    left_im = sheet.crop((0, 0, w // 2 - margin, h))
    right_im = sheet.crop((w // 2 + margin, 0, w, h))

    frame = B1.load_vanilla_square_frame()
    outs = {}
    for key, raw_im in [("pale_lance_thrust", left_im), ("pale_lance_poke", right_im)]:
        rw, rh = raw_im.size
        side = int(round(min(rw, rh) * 0.94))
        x0 = (rw - side) // 2
        y0 = (rh - side) // 2
        sq = raw_im.crop((x0, y0, x0 + side, y0 + side))
        art224 = np.array(sq.resize((224, 224), Image.Resampling.LANCZOS), dtype=np.float32)
        art224 = B1.bilateral_soften_rgb(art224, radius=2, sigma_s=1.3, sigma_r=18.0, blend=0.20)
        art224 = B1.black_point_soft_curve(art224, shadow_lift=0.03, sat_scale=1.02, gamma=0.90, gain=1.05)
        art48 = np.array(
            Image.fromarray(np.clip(np.round(art224), 0, 255).astype(np.uint8), "RGB").resize((48, 48), Image.Resampling.LANCZOS),
            dtype=np.float32,
        )

        out = frame.copy()
        out[3, 3:53, :3] = np.clip(out[3, 3:53, :3] * 1.16, 0, 255)
        out[3:53, 3, :3] = np.clip(out[3:53, 3, :3] * 1.12, 0, 255)
        out[4:52, 4:52, :3] = art48
        out[4:52, 4:52, 3] = 255.0
        inner = np.zeros((56, 56), dtype=bool)
        inner[4, 4:52] = inner[51, 4:52] = inner[4:52, 4] = inner[4:52, 51] = True
        out[inner, :3] = out[inner, :3] * 0.72 + np.array([12.0, 13.0, 15.0]) * 0.28
        out[:, :, 3] = frame[:, :, 3]

        u8 = np.clip(np.round(out), 0, 255).astype(np.uint8)
        sw = B1.make_sw_exact(u8)
        Image.fromarray(u8, "RGBA").save(os.path.join(SKILLS_DIR, f"{key}.png"))
        Image.fromarray(sw, "RGBA").save(os.path.join(SKILLS_DIR, f"{key}_sw.png"))
        outs[key] = (u8, sw)
        print(f"[SKILL] Built {key}.png + _sw.png (56x56, exact alpha & Rec.601)")
    return outs


def build_overlay_brush():
    """The icon floating up on use (`m.Overlay`) is a brush; the PNG of the same name only serves the skill bar."""
    from build_p3_phase2 import pack_ui_brush

    sprites = {
        key: {
            "rgba": np.array(Image.open(os.path.join(SKILLS_DIR, f"{key}.png")).convert("RGBA")),
            "xy": (-28.0, 28.0, -28.0, 28.0),
            "offset": (0, 0),
        }
        for key in ("pale_lance_thrust", "pale_lance_poke")
    }
    pack_ui_brush(sprites, os.path.join(GFX_DIR, "pale_lance_icons.png"), os.path.join(BRUSH_DIR, "pale_lance_icons.brush"),
                  img_ref="gfx/pale_lance_icons.png")
    print("[BRUSH] pale_lance_icons.brush: 2 pop-up icons")


def build_all():
    archive_masters()

    noble_sheet = Image.open(os.path.join(MASTER_DIR, "lances_noble_t2_t3.jpg")).convert("RGBA")
    nw, nh = noble_sheet.size
    crus_sheet = Image.open(os.path.join(MASTER_DIR, "lances_crusader_and_named.jpg")).convert("RGBA")
    cw, ch = crus_sheet.size
    nether_raw = Image.open(os.path.join(MASTER_DIR, "lance_nether_t3.jpg")).convert("RGBA")

    raw_lances = [
        ("pale_war_lance",            "T2 War Lance",            key_green(noble_sheet.crop((0, 0, nw // 2, nh)))),
        ("pale_heavy_lance",          "T3 Heavy Lance",          key_green(noble_sheet.crop((nw // 2, 0, nw, nh)))),
        ("pale_crusader_lance",       "T3 Consecrated Lance",    key_green(crus_sheet.crop((0, 0, cw // 3, ch)))),
        ("pale_nether_lance",         "T3 Nether-Iron Lance",    key_magenta(nether_raw)),
        ("named_pale_heavy_lance",    "Named Heavy Lance",       key_green(crus_sheet.crop((cw // 3, 0, (2 * cw) // 3, ch)))),
        ("named_pale_crusader_lance", "Named Consecrated Lance", key_green(crus_sheet.crop(((2 * cw) // 3, 0, cw, ch)))),
    ]

    brush_sprites = {}
    review_items = []

    for key, label, rgba in raw_lances:
        norm = stand_upright(rgba)
        # Apply gentle Battle Brothers matte gouache tone calibration (preserve alpha)
        norm_f = norm.astype(np.float32)
        norm_f[:, :, :3] = B1.black_point_soft_curve(norm_f[:, :, :3], shadow_lift=0.02, sat_scale=0.95, gamma=0.98, gain=1.02)
        up = reshape_lance(key, np.clip(np.round(norm_f), 0, 255).astype(np.uint8))
        inv140, inv70 = make_inv_140(up), make_inv_70(key, up)
        battle, xy = make_battle_sprite(up)
        bloodied = make_bloodied(battle)

        p140 = os.path.join(ITEMS_DIR, f"{key}_140.png")
        p70 = os.path.join(ITEMS_DIR, f"{key}_70.png")
        Image.fromarray(inv140, "RGBA").save(p140)
        Image.fromarray(inv70, "RGBA").save(p70)

        bname = f"icon_{key}"
        brush_sprites[bname] = {
            "rgba": battle,
            "xy": xy,
            "canvas": (260, 200),
            "is_decal": False,
        }
        brush_sprites[bname + "_bloodied"] = {
            "rgba": bloodied,
            "xy": xy,
            "canvas": (260, 200),
            "is_decal": False,
        }
        review_items.append((key, label, inv140, inv70, battle, bloodied))
        print(f"[LANCE] {key:<26} {battle.shape[1]}x{battle.shape[0]} at {xy} + 2 icons")

    atlas_path = os.path.join(GFX_DIR, "pale_lances_atlas.png")
    brush_path = os.path.join(BRUSH_DIR, "pale_lances.brush")
    asz, _, bsz = C.pack_atlas_and_write_brush(brush_sprites, atlas_path, brush_path, "gfx/pale_lances_atlas.png")
    img_v, sz_v, parsed = C.parse_brush_verify(open(brush_path, "rb").read(), check_uv_overlap=True)
    assert len(parsed) == 12, f"Expected 12 sprites, got {len(parsed)}"
    print(f"[BRUSH] VERIFIED pale_lances.brush: {bsz}B, {len(parsed)} sprites, atlas={img_v} {sz_v}, SDBM64+EOF+UV OK!")

    skill_outs = build_skill_icons()
    build_overlay_brush()

    if "--preview" not in sys.argv:
        return
    # Build dual-BG review sheet
    rw, rh = 1120, 680
    sheet = Image.new("RGBA", (rw, rh), (28, 26, 24, 255))
    d = ImageDraw.Draw(sheet)
    d.text((18, 10), "PALE SOVEREIGN LANCES ART REVIEW (6 Lances x [140 / 70 / Battle / Bloodied] + 2 Skill Icons, Dark & Light BG)", fill=(240, 232, 208, 255))

    col_w = 178
    for idx, (key, label, i140, i70, bat, bld) in enumerate(review_items):
        x = 20 + idx * col_w
        d.text((x, 38), label, fill=(230, 215, 175, 255))
        # Dark BG panel
        d.rectangle([x, 58, x + 164, 330], fill=(34, 32, 30, 255), outline=(72, 66, 58, 255))
        # Light parchment BG panel
        d.rectangle([x, 340, x + 164, 520], fill=(198, 188, 166, 255), outline=(120, 110, 92, 255))

        sheet.alpha_composite(Image.fromarray(i140, "RGBA"), (x + 8, 66))
        sheet.alpha_composite(Image.fromarray(i70, "RGBA"), (x + 86, 66))
        sheet.alpha_composite(Image.fromarray(bat, "RGBA"), (x + 12, 224))
        sheet.alpha_composite(Image.fromarray(bld, "RGBA"), (x + 88, 224))

        # Light BG: 140 + battle
        sheet.alpha_composite(Image.fromarray(i140, "RGBA"), (x + 8, 352))
        sheet.alpha_composite(Image.fromarray(bat, "RGBA"), (x + 88, 376))

    # Skill icons strip at bottom (2x + 1x on dark & light)
    d.text((20, 535), "ACTIVE SKILL ICONS (56x56 native & 2x zoom, normal + _sw):", fill=(230, 215, 175, 255))
    sx = 20
    for key, (ic, sw) in skill_outs.items():
        d.rectangle([sx, 558, sx + 480, 664], fill=(36, 34, 32, 255), outline=(78, 72, 64, 255))
        d.rectangle([sx + 250, 562, sx + 476, 660], fill=(198, 188, 166, 255))
        d.text((sx + 8, 562), key, fill=(225, 220, 200, 255))
        im_ic = Image.fromarray(ic, "RGBA")
        im_sw = Image.fromarray(sw, "RGBA")
        sheet.alpha_composite(im_ic, (sx + 12, 586))
        sheet.alpha_composite(im_sw, (sx + 76, 586))
        sheet.alpha_composite(im_ic.resize((84, 84), Image.Resampling.NEAREST), (sx + 148, 570))
        sheet.alpha_composite(im_ic, (sx + 266, 586))
        sheet.alpha_composite(im_sw, (sx + 332, 586))
        sheet.alpha_composite(im_ic.resize((84, 84), Image.Resampling.NEAREST), (sx + 392, 570))
        sx += 510

    sheet.save(sys.argv[sys.argv.index("--preview") + 1])


if __name__ == "__main__":
    build_overlay_brush() if "--overlay-only" in sys.argv else build_all()
