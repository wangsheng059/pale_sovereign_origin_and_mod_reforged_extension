"""
Reproducible Narrative Oil Event Banner Builder & Quantitative Gate Auditor for
Flight System Phase P5 — Shard 1 (Events #1-#15, Groups A, B & C #13-#15 of §5.4).

Strictly isolated inside mod_src/art/flight_p5_banners/shard1/ by default:
  - Stages 15 640x256 (5:2) progressive 4:4:4 RGB JPG banners under:
      staged/gfx/ui/events/pale/<filename>.jpg
  - Cross-checks and oil-harmonizes finalized in-game sprites from Pale Sovereign & P3/P4:
      #1  evt_flight_eagle_eyrie.jpg       (tamed_eagle_air, desert_eagle, falconer w/ cowhide arm-guard)
      #2  evt_flight_sand_vulture.jpg      (carrion_vulture_air, bp_ash_vulture, veiled nomad tamer)
      #3  evt_flight_wounded_pegasus.jpg   (pegasus_wingdmg, wounded fallen noble knight, Mentor)
      #4  evt_flight_wings_fright.jpg      (tamed_eagle_air, wyvern_young, stitched zombie sentry)
      #5  evt_pet_bone_chewer.jpg          (wild_wyvern_young gnawing bone, skeleton w/ round shield)
      #6  evt_mount_consecrated_refusal.jpg(sanctum_pegasus_air / sanctum_gryphon, skeleton vs knight)
      #7  evt_flight_bone_watch.jpg        (bone_eagle, pale_barrow_crows_air, dozing sentry)
      #8  evt_mount_grooming_bones.jpg     (bone_pegasus + bone_barding_pegasus, campfire groom)
      #9  evt_flight_rain_rotted.jpg       (undead_wyvern_air + bone_wyvern_barding, swamp rain brazier)
      #10 evt_flight_raptor_vulture.jpg    (wild_eagle_air vs bp_ash_vulture_v1_air mid-air clash)
      #11 evt_flight_wyvern_molt.jpg       (wyvern_tamed shedding emerald wyvern_scales against crag)
      #12 evt_flight_night_scavengers.jpg  (cave_bat_air, pale_barrow_crows_air, ravine wagon wreck)
      #13 evt_mount_camel_horse.jpg        (warhorse vs war_camel + carpet_saddle, northern/southern riders)
      #14 evt_mount_stubborn_boar.jpg      (ironmane_boar + ironmane_boar_armor in mud pit, zombies hauling)
      #15 evt_mount_spider_silk.jpg        (venomfang_spider, cobweb-draped saddle rack, archer cutting silk)
  - Enforces 模组美术规范.md §一 & §三 1.7.12 softening calibration gates on every saved JPG
    (verified by re-opening the saved JPG from disk!):
      size == (640, 256), p90 - p10 in [80, 112], Laplacian RMS in [35, 45].
"""

from __future__ import annotations

import argparse
import json
import math
import shutil
import sys
import time
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageOps

ROOT = Path(r"D:\Battle Brothers V1.5.2.3")
sys.path.insert(0, str(ROOT / r"mod_src\art\flight_p3"))

import p3_painter as P  # noqa: E402

HERE = Path(__file__).resolve().parent
STAGED_DIR = HERE / "staged"
MOD_DIR = ROOT / r"mod_src\integration\pale_sovereign"

BW, BH = 640, 256
SS = 2
W2, H2 = BW * SS, BH * SS  # 1280 x 512 supersampled narrative oil canvas

BANNER_SPECS: List[Tuple[int, str, str, str]] = [
    (1, "evt_flight_eagle_eyrie.jpg", "pale_evt_eagle_eyrie", "#1 Cliff Eyrie & Wilderness Falconer"),
    (2, "evt_flight_sand_vulture.jpg", "pale_evt_sand_vulture", "#2 Sand-Sea Vulture Tamer in Ruins"),
    (3, "evt_flight_wounded_pegasus.jpg", "pale_evt_wounded_pegasus", "#3 Fallen Noble & Wing-Injured Pegasus"),
    (4, "evt_flight_wings_fright.jpg", "pale_evt_wings_fright", "#4 Living Wings Startled by Zombie Scent"),
    (5, "evt_pet_bone_chewer.jpg", "pale_evt_bone_chewer", "#5 Young Wyvern Gnawing Skeleton's Shinbone"),
    (6, "evt_mount_consecrated_refusal.jpg", "pale_evt_consecrated_refusal", "#6 Consecrated Pegasus Refusing Undead"),
    (7, "evt_flight_bone_watch.jpg", "pale_evt_bone_wing_watch", "#7 Sleepless Bone-Wing & Crow Night Watch"),
    (8, "evt_mount_grooming_bones.jpg", "pale_evt_grooming_bones", "#8 Groom Oiling Bone Pegasus by Campfire"),
    (9, "evt_flight_rain_rotted.jpg", "pale_evt_rain_rotted_wings", "#9 Rain-Swollen Undead Wyvern Membrane"),
    (10, "evt_flight_raptor_vulture.jpg", "pale_evt_raptor_vs_vulture", "#10 Mid-Air Clash of Eagle & Ash Vulture"),
    (11, "evt_flight_wyvern_molt.jpg", "pale_evt_wyvern_molt", "#11 Tamed Wyvern Shedding Scales on Crag"),
    (12, "evt_flight_night_scavengers.jpg", "pale_evt_night_scavengers", "#12 Cave Bat & Barrow Crows Over Wreck"),
    (13, "evt_mount_camel_horse.jpg", "pale_evt_camel_startles_horse", "#13 War Camel Startling Northern Warhorse"),
    (14, "evt_mount_stubborn_boar.jpg", "pale_evt_stubborn_boar", "#14 Stubborn Ironmane Boar in Swamp Mud"),
    (15, "evt_mount_spider_silk.jpg", "pale_evt_spider_silk_morning", "#15 Cobweb-Wrapped Saddle Rack at Dawn"),
]


# ---------------------------------------------------------------------------
# 1. Read-Only Mod & Vanilla Sprite Loaders
# ---------------------------------------------------------------------------

_MOD_BRUSH_CACHE: Dict[str, Tuple[dict, Image.Image]] = {}


def load_mod_sprite(brush_filename: str, sprite_name: str) -> Tuple[Image.Image, dict]:
    """Load an upright RGBA sprite and its xy metadata from installed mod .brush + .png."""
    if brush_filename not in _MOD_BRUSH_CACHE:
        bbytes = (MOD_DIR / "brushes" / brush_filename).read_bytes()
        table = P.read_brush_any(bbytes)
        any_entry = next(iter(table.values()))
        atlas = Image.open(MOD_DIR / any_entry["sheet"].replace("/", "\\")).convert("RGBA")
        _MOD_BRUSH_CACHE[brush_filename] = (table, atlas)
    table, atlas = _MOD_BRUSH_CACHE[brush_filename]
    entry = table[sprite_name]
    aw, ah = atlas.size
    u0, u1, v0, v1 = entry["uv"]
    crop_fl = atlas.crop((round(u0 * aw), round(v0 * ah), round(u1 * aw), round(v1 * ah)))
    return ImageOps.flip(crop_fl), dict(entry)


def try_vanilla_sprite(cands: Sequence[str]) -> Tuple[Image.Image, dict]:
    for cid in cands:
        try:
            return P.load_vanilla_sprite(cid)
        except KeyError:
            continue
    raise KeyError(f"None of vanilla sprite candidates found: {cands}")


def assemble_entity_bust(
    layers: Sequence[Tuple[Image.Image, dict, int, int]],
    box_wh: Tuple[int, int] = (260, 260),
    origin_xy: Tuple[int, int] = (130, 145),
    trim_pedestal_px: int = 12,
) -> Image.Image:
    """Assemble multi-layer BB entity/mount sprites by world xy=(l,r,b,t) and feather pedestal cut."""
    cw, ch = box_wh
    ox, oy = origin_xy
    canvas = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
    for im, meta, dx, dy in layers:
        l, r, b, t = meta["xy"]
        px = int(round(ox + dx + l))
        py = int(round(oy - dy - t))
        tmp = Image.new("RGBA", (cw, ch), (0, 0, 0, 0))
        tmp.paste(im, (px, py))
        canvas.alpha_composite(tmp)

    arr = np.array(canvas, dtype=np.float32, copy=True)
    ys, xs = np.where(arr[:, :, 3] > 10)
    if len(ys) > 10:
        if trim_pedestal_px > 0:
            y_max = int(ys.max())
            y_fade0 = max(0, y_max - trim_pedestal_px)
            for y in range(y_fade0, y_max + 1):
                tf = (y_max - y) / max(1.0, float(trim_pedestal_px))
                arr[y, :, 3] *= (tf ** 0.85)
        y0, y1 = max(0, int(ys.min()) - 4), min(ch, int(ys.max()) + 4)
        x0, x1 = max(0, int(xs.min()) - 4), min(cw, int(xs.max()) + 4)
        arr = arr[y0:y1, x0:x1]
    return Image.fromarray(np.clip(np.round(arr), 0, 255).astype(np.uint8), mode="RGBA")


def assemble_mount_bust(
    mount_brush: str,
    mount_id: str,
    airborne: bool = False,
    wingdmg: bool = False,
    variant: int = 0,
    armor_brush: Optional[str] = None,
    armor_id: Optional[str] = None,
    trim_pedestal_px: int = 16,
) -> Image.Image:
    """Assemble finalized 2-layer grounded or 3-layer airborne mount (+ optional barding) sprite."""
    vsuf = f"_v{variant}" if variant > 0 else ""
    st = ""
    if airborne and wingdmg:
        st = "_air_wingdmg"
    elif airborne:
        st = "_air"
    elif wingdmg:
        st = "_wingdmg"

    layers: List[Tuple[Image.Image, dict, int, int]] = []
    layers.append((*load_mod_sprite(mount_brush, f"pale_mount_back_{mount_id}{vsuf}{st}"), 0, 0))
    saddle_key = f"pale_mount_saddle_{mount_id}{vsuf}{st}"
    try:
        layers.append((*load_mod_sprite(mount_brush, saddle_key), 0, 0))
    except KeyError:
        pass
    if armor_brush and armor_id:
        ast = "_air" if airborne else ""
        try:
            layers.append((*load_mod_sprite(armor_brush, f"pale_marmor_back_{armor_id}{ast}"), 0, 0))
        except KeyError:
            pass
    layers.append((*load_mod_sprite(mount_brush, f"pale_mount_front_{mount_id}{vsuf}{st}"), 0, 0))
    if armor_brush and armor_id:
        ast = "_air" if airborne else ""
        try:
            layers.append((*load_mod_sprite(armor_brush, f"pale_marmor_front_{armor_id}{ast}"), 0, 0))
        except KeyError:
            pass
    return assemble_entity_bust(layers, box_wh=(320, 290), origin_xy=(160, 165), trim_pedestal_px=trim_pedestal_px)


def load_solo_beast(beast_brush: str, beast_id: str, suffix: str = "", trim_px: int = 12) -> Image.Image:
    im, meta = load_mod_sprite(beast_brush, f"bust_{beast_id}{suffix}")
    return assemble_entity_bust([(im, meta, 0, 0)], box_wh=(320, 290), origin_xy=(160, 165), trim_pedestal_px=trim_px)


def make_human(
    body_id: str,
    head_id: str,
    helmet_id: Optional[str] = None,
    shield_id: Optional[str] = None,
    southern: bool = False,
) -> Image.Image:
    naked = try_vanilla_sprite(["bust_naked_body_southern_01", "bust_naked_body_01"] if southern else ["bust_naked_body_01"])
    layers: List[Tuple[Image.Image, dict, int, int]] = [
        (*naked, 0, 0),
        (*try_vanilla_sprite([body_id, "bust_body_06"]), 0, 0),
        (*try_vanilla_sprite([head_id, "bust_head_04"]), 0, 0),
    ]
    if helmet_id:
        try:
            layers.append((*P.load_vanilla_sprite(helmet_id), 0, 0))
        except KeyError:
            pass
    if shield_id:
        try:
            layers.append((*P.load_vanilla_sprite(shield_id), 14, -4))
        except KeyError:
            pass
    return assemble_entity_bust(layers, trim_pedestal_px=12)


def make_pale_zombie(idx: int = 1) -> Image.Image:
    b = load_mod_sprite("pale_undead_bodies.brush", f"pale_summon_zombie_0_body_0{idx}")
    h = load_mod_sprite("pale_undead_heads.brush", f"pale_summon_zombie_0_head_0{idx}")
    arm = P.load_vanilla_sprite("bust_body_04")
    # Tint zombie skin cool stitched green-grey (#b4c4a5) matching Pale Sovereign runtime tint!
    b_arr = np.array(b[0], dtype=np.float32, copy=True)
    h_arr = np.array(h[0], dtype=np.float32, copy=True)
    for zarr in (b_arr, h_arr):
        zarr[:, :, 0] *= 0.76
        zarr[:, :, 1] *= 0.84
        zarr[:, :, 2] *= 0.71
    b_tinted = (Image.fromarray(np.clip(b_arr, 0, 255).astype(np.uint8), "RGBA"), b[1])
    h_tinted = (Image.fromarray(np.clip(h_arr, 0, 255).astype(np.uint8), "RGBA"), h[1])
    return assemble_entity_bust([(*b_tinted, 0, 0), (*arm, 0, 0), (*h_tinted, 0, 0)], trim_pedestal_px=12)


def make_pale_skeleton(idx: int = 1, armor_id: Optional[str] = "bust_body_08", shield_id: Optional[str] = None) -> Image.Image:
    b = load_mod_sprite("pale_undead_bodies.brush", f"pale_summon_skeleton_0_body_0{idx}")
    h = load_mod_sprite("pale_undead_heads.brush", f"pale_summon_skeleton_0_head_0{idx}")
    layers: List[Tuple[Image.Image, dict, int, int]] = [(*b, 0, 0)]
    if armor_id:
        layers.append((*P.load_vanilla_sprite(armor_id), 0, 0))
    layers.append((*h, 0, 0))
    if shield_id:
        layers.append((*P.load_vanilla_sprite(shield_id), 16, -4))
    return assemble_entity_bust(layers, trim_pedestal_px=12)


def make_mentor_bust() -> Image.Image:
    layers = [
        (*P.load_vanilla_sprite("bust_naked_body_01"), 0, 0),
        (*P.load_vanilla_sprite("bust_body_15"), 0, 0),
        (*P.load_vanilla_sprite("bust_head_necro_01"), 0, 0),
        (*load_mod_sprite("pale_staff.brush", "pale_staff"), -18, 6),
    ]
    return assemble_entity_bust(layers, trim_pedestal_px=12)


# ---------------------------------------------------------------------------
# 2. Painterly Oil Harmonizer & Environment / Prop Compositors
# ---------------------------------------------------------------------------

def harmonize_to_oil(
    fig: Image.Image,
    scale: float = 1.9,
    flip_x: bool = False,
    rotate_deg: float = 0.0,
    ambient_rgb: Tuple[int, int, int] = (54, 58, 66),
    ambient_mix: float = 0.23,
    rim_left_rgb: Optional[Tuple[int, int, int]] = None,
    rim_right_rgb: Optional[Tuple[int, int, int]] = None,
    alpha_mult: float = 1.0,
    seed: int = 401,
) -> Image.Image:
    """Scale, relight with directional oil rim illumination, and brush-soften an assembled sprite."""
    im = ImageOps.mirror(fig) if flip_x else fig.copy()
    if abs(rotate_deg) > 0.1:
        im = im.rotate(rotate_deg, resample=Image.Resampling.BICUBIC, expand=True)
    nw = max(8, int(round(im.width * scale)))
    nh = max(8, int(round(im.height * scale)))
    im = im.resize((nw, nh), Image.Resampling.LANCZOS)

    arr = np.array(im, dtype=np.float32, copy=True)
    a = arr[:, :, 3]
    if not np.any(a > 6):
        return im

    tex = P.fbm_noise(nh, nw, 11, seed) * 8.0
    amb = np.array(ambient_rgb, dtype=np.float32)[None, None, :]
    arr[:, :, :3] = arr[:, :, :3] * (1.0 - ambient_mix) + amb * ambient_mix + tex[:, :, None]

    # Top-down / ground shadow gradient for painterly 3D mass
    yy = np.linspace(1.06, 0.84, nh, dtype=np.float32)[:, None, None]
    arr[:, :, :3] *= yy

    a_blur = np.asarray(
        Image.fromarray(np.clip(a, 0, 255).astype(np.uint8), mode="L").filter(ImageFilter.GaussianBlur(radius=4.2)),
        dtype=np.float32,
    ) / 255.0
    _, gx = np.gradient(a_blur)
    if rim_left_rgb is not None:
        w_l = np.clip(gx * 3.8, 0.0, 0.74)[:, :, None]
        rc = np.array(rim_left_rgb, dtype=np.float32)[None, None, :]
        arr[:, :, :3] = arr[:, :, :3] * (1.0 - w_l * 0.55) + rc * (w_l * 0.78)
    if rim_right_rgb is not None:
        w_r = np.clip(-gx * 3.8, 0.0, 0.74)[:, :, None]
        rc = np.array(rim_right_rgb, dtype=np.float32)[None, None, :]
        arr[:, :, :3] = arr[:, :, :3] * (1.0 - w_r * 0.55) + rc * (w_r * 0.78)

    a_soft = np.asarray(
        Image.fromarray(np.clip(a, 0, 255).astype(np.uint8), mode="L").filter(ImageFilter.GaussianBlur(radius=0.8)),
        dtype=np.float32,
    )
    arr[:, :, 3] = np.clip(a_soft * alpha_mult, 0.0, 255.0)
    arr[:, :, :3] = np.clip(arr[:, :, :3], 0.0, 255.0)
    return Image.fromarray(np.round(arr).astype(np.uint8), mode="RGBA").filter(ImageFilter.GaussianBlur(radius=0.42))


def place_sprite(
    scene: Image.Image,
    fig: Image.Image,
    cx: int,
    bottom_y: int,
    skirt_rgb: Optional[Tuple[int, int, int]] = None,
    skirt_w: int = 105,
    skirt_h: int = 95,
    shadow_alpha: int = 135,
    seed: int = 11,
) -> None:
    """Ground a bust/mount sprite into the oil canvas with contact shadow and optional lower cloak/mound."""
    if shadow_alpha > 0:
        sh = Image.new("RGBA", scene.size, (0, 0, 0, 0))
        ImageDraw.Draw(sh).ellipse(
            [cx - int(skirt_w * 0.9), bottom_y - 24, cx + int(skirt_w * 0.9), bottom_y + 24],
            fill=(10, 9, 9, shadow_alpha),
        )
        scene.alpha_composite(sh.filter(ImageFilter.GaussianBlur(radius=12.0)))

    lift_y = 0
    if skirt_rgb is not None and skirt_h > 10:
        sk_m = Image.new("L", (skirt_w * 2, skirt_h + 30), 0)
        skd = ImageDraw.Draw(sk_m)
        # Organic draped cloak / earth mound with noise-modulated silhouette
        pts = [(int(skirt_w * 0.44), 6), (int(skirt_w * 1.56), 6)]
        rng = np.random.default_rng(seed)
        for i in range(7):
            fx = 1.88 - (1.76 * i / 6.0)
            fy = skirt_h + 12 + int(rng.integers(-6, 8))
            pts.append((int(skirt_w * fx), fy))
        skd.polygon(pts, fill=255)
        sk_m = sk_m.filter(ImageFilter.GaussianBlur(radius=2.6))
        sk_rgba = P.shade_gouache_layer(
            np.asarray(sk_m, dtype=np.uint8), skirt_rgb, material="hide",
            seed=seed, ink_outline=False, outline_px=0,
        )
        sk_im = Image.fromarray(sk_rgba, mode="RGBA").filter(ImageFilter.GaussianBlur(radius=1.1))
        tmp_sk = Image.new("RGBA", scene.size, (0, 0, 0, 0))
        tmp_sk.paste(sk_im, (cx - skirt_w, bottom_y - skirt_h - 6))
        scene.alpha_composite(tmp_sk)
        lift_y = int(skirt_h * 0.68)

    arr = np.asarray(fig, dtype=np.uint8)
    ys, xs = np.where(arr[:, :, 3] > 14)
    vis_bot = int(ys.max()) if len(ys) > 0 else fig.height - 1
    vis_cx = int(round(0.5 * (xs.min() + xs.max()))) if len(xs) > 0 else fig.width // 2

    tmp = Image.new("RGBA", scene.size, (0, 0, 0, 0))
    tmp.paste(fig, (cx - vis_cx, bottom_y - lift_y - vis_bot))
    scene.alpha_composite(tmp)


_ENGAGE_CACHE: Dict[str, Image.Image] = {}


def load_engage_landscape(engage_name: str) -> Optional[Image.Image]:
    if engage_name in _ENGAGE_CACHE:
        return _ENGAGE_CACHE[engage_name].copy()
    import io, zipfile
    rel = f"gfx/ui/engage/{engage_name}.png"
    with zipfile.ZipFile(ROOT / "data/data_001.dat", "r") as zf:
        if rel in zf.namelist():
            im = Image.open(io.BytesIO(zf.read(rel))).convert("RGB")
            _ENGAGE_CACHE[engage_name] = im
            return im.copy()
    return None


def build_oil_backdrop(
    src_rel_path: str,
    crop_box_norm: Tuple[float, float, float, float],
    mirror: bool,
    tint_rgb: Tuple[float, float, float],
    luma_mix: float = 0.22,
    blur_r: float = 2.6,
    vignette: float = 0.26,
    engage_overlay: Optional[str] = None,
    engage_mix: float = 0.42,
) -> Image.Image:
    im = Image.open(ROOT / src_rel_path).convert("RGB")
    if mirror:
        im = ImageOps.mirror(im)
    w, h = im.size
    x0, y0, x1, y1 = crop_box_norm
    crop = im.crop((int(w * x0), int(h * y0), int(w * x1), int(h * y1))).resize((W2, H2), Image.Resampling.LANCZOS)
    if blur_r > 0:
        crop = crop.filter(ImageFilter.GaussianBlur(radius=blur_r))

    arr = np.asarray(crop, dtype=np.float32)
    if engage_overlay:
        eng = load_engage_landscape(engage_overlay)
        if eng is not None:
            if mirror:
                eng = ImageOps.mirror(eng)
            eng_up = eng.resize((W2, H2), Image.Resampling.BICUBIC).filter(ImageFilter.GaussianBlur(radius=2.2))
            eng_np = np.asarray(eng_up, dtype=np.float32)
            # Blend pure Overhype terrain horizon structure with fine 2K oil brushwork detail!
            arr_low = np.asarray(crop.filter(ImageFilter.GaussianBlur(radius=9.0)), dtype=np.float32)
            oil_detail = arr - arr_low
            arr = arr * (1.0 - engage_mix) + (eng_np + oil_detail * 0.65) * engage_mix

    luma = (0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2])[:, :, None]
    tr, tg, tb = tint_rgb
    graded = np.zeros_like(arr)
    graded[:, :, 0] = arr[:, :, 0] * (1.0 - luma_mix) * tr + luma[:, :, 0] * luma_mix * tr
    graded[:, :, 1] = arr[:, :, 1] * (1.0 - luma_mix) * tg + luma[:, :, 0] * luma_mix * tg
    graded[:, :, 2] = arr[:, :, 2] * (1.0 - luma_mix) * tb + luma[:, :, 0] * luma_mix * tb

    yy, xx = np.mgrid[0:H2, 0:W2].astype(np.float32)
    nx = (xx / float(W2) - 0.5) * 2.0
    ny = (yy / float(H2) - 0.5) * 2.0
    vig = 1.0 - vignette * np.clip(0.52 * nx * nx + 0.72 * ny * ny, 0.0, 1.2)
    graded *= vig[:, :, None]
    return Image.fromarray(np.clip(np.round(graded), 0, 255).astype(np.uint8), mode="RGB").convert("RGBA")


def add_light_bloom(
    scene: Image.Image,
    cx: int,
    cy: int,
    rx: int,
    ry: int,
    rgb: Tuple[int, int, int],
    alpha: int = 115,
    blur_r: float = 30.0,
) -> None:
    ov = Image.new("RGBA", scene.size, (0, 0, 0, 0))
    ImageDraw.Draw(ov).ellipse([cx - rx, cy - ry, cx + rx, cy + ry], fill=(*rgb, alpha))
    scene.alpha_composite(ov.filter(ImageFilter.GaussianBlur(radius=blur_r)))


def paint_organic_mass(
    scene: Image.Image,
    poly_pts: Sequence[Tuple[float, float]],
    rgb: Tuple[int, int, int],
    material: str = "hide",
    seed: int = 101,
    blur_r: float = 1.0,
    outline: bool = False,
) -> None:
    """Paint an organic noise-warped rock, timber, mud bank, or nest form with oil brush shading."""
    xs = [p[0] for p in poly_pts]
    ys = [p[1] for p in poly_pts]
    x0, y0 = max(0, int(min(xs)) - 18), max(0, int(min(ys)) - 18)
    x1, y1 = min(W2, int(max(xs)) + 19), min(H2, int(max(ys)) + 19)
    if x1 <= x0 + 4 or y1 <= y0 + 4:
        return
    mw, mh = x1 - x0, y1 - y0
    m = Image.new("L", (mw, mh), 0)
    ImageDraw.Draw(m).polygon([(p[0] - x0, p[1] - y0) for p in poly_pts], fill=255)
    m = m.filter(ImageFilter.GaussianBlur(radius=1.6))
    m_np = np.asarray(m, dtype=np.float32)
    # Organic painterly edge modulation so props never look like vector polygons
    edge_n = P.fbm_noise(mh, mw, 14, seed + 17) * 42.0
    m_warped = np.clip(m_np + np.where((m_np > 8) & (m_np < 248), edge_n, 0.0), 0.0, 255.0).astype(np.uint8)
    rgba = P.shade_gouache_layer(
        m_warped, rgb, material=material, seed=seed,
        ink_outline=outline, outline_px=1 if outline else 0,
    )
    im = Image.fromarray(rgba, mode="RGBA")
    if blur_r > 0:
        im = im.filter(ImageFilter.GaussianBlur(radius=blur_r))
    tmp = Image.new("RGBA", scene.size, (0, 0, 0, 0))
    tmp.paste(im, (x0, y0))
    scene.alpha_composite(tmp)


def paint_campfire(scene: Image.Image, cx: int, cy: int, scale: float = 1.0, smoke_rgb: Optional[Tuple[int, int, int]] = None) -> None:
    for li, (dx0, dy0, dx1, dy1) in enumerate([(-46, 12, 44, -8), (-38, -9, 46, 14), (-20, 15, 22, -12)]):
        paint_organic_mass(
            scene,
            [
                (cx + dx0 * scale, cy + dy0 * scale),
                (cx + dx1 * scale, cy + dy1 * scale),
                (cx + dx1 * scale, cy + (dy1 + 13) * scale),
                (cx + dx0 * scale, cy + (dy0 + 13) * scale),
            ],
            (54, 38, 28), "hide", 320 + li, blur_r=0.9,
        )
    add_light_bloom(scene, cx, int(cy - 30 * scale), int(210 * scale), int(150 * scale), (238, 132, 46), alpha=128, blur_r=34.0)
    if smoke_rgb is not None:
        sm = Image.new("RGBA", scene.size, (0, 0, 0, 0))
        sd = ImageDraw.Draw(sm)
        for si in range(5):
            sy = cy - int((45 + si * 55) * scale)
            sx = cx + int((si * 18 - 14) * scale)
            sr = int((34 + si * 18) * scale)
            sd.ellipse([sx - sr, sy - int(sr * 0.7), sx + sr, sy + int(sr * 0.7)], fill=(*smoke_rgb, max(24, 92 - si * 14)))
        scene.alpha_composite(sm.filter(ImageFilter.GaussianBlur(radius=18.0)))

    fl = Image.new("RGBA", scene.size, (0, 0, 0, 0))
    fd = ImageDraw.Draw(fl)
    for fx_o, fh_o, fw_o in [(-20, 62, 16), (2, 84, 20), (22, 54, 15), (-8, 46, 13)]:
        fd.polygon(
            [(cx + (fx_o - fw_o) * scale, cy), (cx + fx_o * scale, cy - fh_o * scale), (cx + (fx_o + fw_o) * scale, cy)],
            fill=(244, 136, 44, 212),
        )
        fd.polygon(
            [(cx + (fx_o - fw_o * 0.5) * scale, cy), (cx + fx_o * scale, cy - fh_o * 0.68 * scale), (cx + (fx_o + fw_o * 0.5) * scale, cy)],
            fill=(254, 216, 110, 230),
        )
    scene.alpha_composite(fl.filter(ImageFilter.GaussianBlur(radius=2.1)))


def paint_ground_mist(scene: Image.Image, y_top: int, rgb: Tuple[int, int, int], alpha: int = 88) -> None:
    mist = Image.new("RGBA", scene.size, (0, 0, 0, 0))
    md = ImageDraw.Draw(mist)
    rng = np.random.default_rng(y_top + rgb[0])
    for _ in range(14):
        cx = int(rng.integers(-80, W2 + 80))
        cy = int(rng.integers(y_top, H2 + 20))
        rx = int(rng.integers(140, 320))
        ry = int(rng.integers(38, 86))
        md.ellipse([cx - rx, cy - ry, cx + rx, cy + ry], fill=(*rgb, int(rng.integers(alpha // 2, alpha))))
    scene.alpha_composite(mist.filter(ImageFilter.GaussianBlur(radius=24.0)))


def paint_curved_rope(scene: Image.Image, p0: Tuple[int, int], p1: Tuple[int, int], sag: float, rgb: Tuple[int, int, int], width: int = 6) -> None:
    ov = Image.new("RGBA", scene.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    pts = []
    for i in range(25):
        t = i / 24.0
        x = p0[0] * (1.0 - t) + p1[0] * t
        y = p0[1] * (1.0 - t) + p1[1] * t + 4.0 * sag * t * (1.0 - t)
        pts.append((x, y))
    d.line(pts, fill=(24, 18, 14, 210), width=width + 2)
    d.line(pts, fill=(*rgb, 235), width=width)
    scene.alpha_composite(ov.filter(ImageFilter.GaussianBlur(radius=0.6)))


# ---------------------------------------------------------------------------
# 3. Fifteen Narrative Oil Banner Compositions (#1-#15, Groups A, B & C)
# ---------------------------------------------------------------------------

def compose_banner_scene(num: int) -> Tuple[Image.Image, float, float]:
    mentor = make_mentor_bust()

    if num == 1:
        # #1《孤崖鹰巢 / 荒野驯鹰人》: Windswept rocky cliff ledge & twig eyrie nest; wilderness falconer
        # with thick cowhide arm-guard receiving spread-wing tamed_eagle_air + perched desert_eagle!
        sc = build_oil_backdrop(
            "mod_src/integration/pale_sovereign/gfx/ui/screens/pale_sovereign_battle_desert_out.jpg",
            (0.02, 0.02, 0.98, 0.58), False, (0.98, 0.93, 0.86), blur_r=2.4,
            engage_overlay="engage_desert_hills", engage_mix=0.52,
        )
        add_light_bloom(sc, 980, 110, 320, 160, (242, 198, 134), alpha=110, blur_r=40.0)
        # Layered cliffside crag strata & woven twig eyrie nest on left
        paint_organic_mass(sc, [(0, 315), (380, 330), (485, 420), (540, 512), (0, 512)], (78, 62, 48), "stone", 101, blur_r=1.3)
        paint_organic_mass(sc, [(0, 375), (335, 392), (410, 512), (0, 512)], (58, 46, 36), "stone", 102, blur_r=1.2)
        paint_organic_mass(sc, [(85, 294), (245, 282), (370, 296), (392, 346), (225, 356), (68, 344)], (74, 54, 34), "hide", 103, blur_r=1.0)

        des_eagle = assemble_mount_bust("pale_mounts_raptor_vulture.brush", "desert_eagle", airborne=False)
        place_sprite(
            sc,
            harmonize_to_oil(des_eagle, scale=1.72, flip_x=False, ambient_rgb=(88, 72, 56), rim_right_rgb=(244, 202, 138), seed=105),
            225, 338, None, 95, 0, shadow_alpha=110,
        )
        tamed_air = assemble_mount_bust("pale_mounts_raptor_vulture.brush", "tamed_eagle", airborne=True)
        place_sprite(
            sc,
            harmonize_to_oil(tamed_air, scale=2.12, flip_x=True, rotate_deg=-5.0, ambient_rgb=(84, 68, 52), rim_left_rgb=(248, 208, 142), seed=107),
            615, 355, None, 130, 0, shadow_alpha=70,
        )
        falconer = make_human("bust_body_06", "bust_head_05", "bust_helmet_01")
        place_sprite(
            sc,
            harmonize_to_oil(falconer, scale=2.22, flip_x=True, ambient_rgb=(74, 62, 50), rim_left_rgb=(246, 202, 138), seed=109),
            945, 508, (76, 58, 42), 125, 118, seed=111,
        )
        paint_organic_mass(sc, [(768, 332), (866, 348), (860, 382), (760, 360)], (112, 76, 44), "hide", 113, blur_r=0.9)
        return sc, 68.0, 97.0

    elif num == 2:
        # #2《沙海驯鹫人》: Amber sandstorm & eroded southern desert columns; veiled southern nomad tamer
        # offering carrion meat to spread-wing carrion_vulture_air & perched bp_ash_vulture!
        sc = build_oil_backdrop(
            "mod_src/integration/pale_sovereign/gfx/ui/screens/pale_sovereign_battle_desert_out.jpg",
            (0.04, 0.04, 0.96, 0.62), True, (1.02, 0.90, 0.74), blur_r=2.5,
            engage_overlay="engage_desert", engage_mix=0.50,
        )
        # Stepped broken sandstone ruin column & tumbled masonry blocks on right
        paint_organic_mass(sc, [(985, 195), (1045, 178), (1125, 192), (1168, 225), (1185, 512), (960, 512)], (104, 82, 58), "stone", 201, blur_r=1.3)
        paint_organic_mass(sc, [(935, 365), (1065, 350), (1115, 512), (905, 512)], (84, 66, 46), "stone", 202, blur_r=1.2)
        ash_v = load_solo_beast("pale_raptor_vulture_beasts.brush", "bp_ash_vulture", "_v1")
        place_sprite(
            sc,
            harmonize_to_oil(ash_v, scale=1.55, flip_x=True, ambient_rgb=(96, 78, 58), rim_left_rgb=(242, 188, 112), seed=203),
            1065, 220, None, 80, 0, shadow_alpha=95,
        )
        nomad = make_human("bust_body_southern_04", "bust_head_southern_01", "bust_helmet_southern_02", southern=True)
        place_sprite(
            sc,
            harmonize_to_oil(nomad, scale=2.20, flip_x=False, ambient_rgb=(88, 72, 54), rim_right_rgb=(246, 194, 116), seed=205),
            305, 508, (96, 78, 56), 124, 118, seed=207,
        )
        # Dark organic torn carrion meat strip dangling from gloved hand
        paint_organic_mass(sc, [(414, 348), (456, 340), (476, 364), (446, 396), (418, 378)], (108, 38, 32), "hide", 209, blur_r=0.9)

        carrion_air = assemble_mount_bust("pale_mounts_raptor_vulture.brush", "carrion_vulture", airborne=True)
        place_sprite(
            sc,
            harmonize_to_oil(carrion_air, scale=2.24, flip_x=True, ambient_rgb=(82, 66, 52), rim_left_rgb=(244, 190, 114), seed=211),
            715, 475, (108, 86, 62), 135, 45, seed=213,
        )
        paint_ground_mist(sc, 355, (186, 148, 98), alpha=72)
        return sc, 69.0, 96.0

    elif num == 3:
        # #3《落魄贵族的负伤飞马》: Windswept northern plain; wounded exiled noble knight resting beside
        # wing-injured white T2 pegasus_wingdmg while cloth-hooded Mentor approaches on right!
        sc = build_oil_backdrop(
            "mod_src/integration/pale_sovereign/gfx/ui/settlements/pale_castle_bg_01.jpg",
            (0.04, 0.08, 0.96, 0.66), False, (0.90, 0.92, 0.98), blur_r=2.6,
            engage_overlay="engage_grass_hills", engage_mix=0.52,
        )
        peg_wdmg = assemble_mount_bust(
            "pale_mounts_pegasus_gryphon.brush", "pegasus", airborne=False, wingdmg=True,
            armor_brush="pale_marmor_pegasus_gryphon.brush", armor_id="linen_caparison_pegasus_damaged",
        )
        place_sprite(
            sc,
            harmonize_to_oil(peg_wdmg, scale=2.36, flip_x=False, ambient_rgb=(66, 70, 80), rim_right_rgb=(206, 214, 232), seed=301),
            335, 498, (56, 60, 52), 165, 52, seed=303,
        )
        knight = make_human("bust_body_12", "bust_head_09")
        place_sprite(
            sc,
            harmonize_to_oil(knight, scale=2.04, flip_x=False, rotate_deg=-9.0, ambient_rgb=(62, 64, 72), rim_right_rgb=(202, 208, 224), seed=305),
            615, 512, (68, 42, 40), 125, 58, seed=307,
        )
        paint_organic_mass(sc, [(470, 468), (775, 434), (780, 448), (474, 482)], (104, 78, 52), "hide", 309, blur_r=0.7)
        place_sprite(
            sc,
            harmonize_to_oil(mentor, scale=2.18, flip_x=True, ambient_rgb=(50, 54, 64), rim_left_rgb=(188, 202, 226), seed=311),
            1005, 508, (46, 40, 48), 126, 122, seed=313,
        )
        return sc, 64.0, 96.0

    elif num == 4:
        # #4《腐息惊翼》: Night camp picket line; living tamed_eagle_air rearing at tether
        # away from a Pale Sovereign stitched zombie sentry, hunter soothing with smoking pine resin!
        sc = build_oil_backdrop(
            "mod_src/integration/pale_sovereign/gfx/ui/settlements/pale_castle_bg_02_night.jpg",
            (0.04, 0.10, 0.96, 0.68), False, (0.92, 0.90, 0.98), blur_r=2.8,
            engage_overlay="engage_grass_night", engage_mix=0.52,
        )
        zom = make_pale_zombie(1)
        place_sprite(
            sc,
            harmonize_to_oil(zom, scale=2.16, flip_x=False, ambient_rgb=(48, 56, 52), rim_right_rgb=(236, 152, 66), seed=401),
            225, 508, (46, 50, 44), 118, 118, seed=403,
        )
        paint_campfire(sc, 515, 455, scale=0.88, smoke_rgb=(118, 126, 122))
        eagle_air = assemble_mount_bust("pale_mounts_raptor_vulture.brush", "tamed_eagle", airborne=True)
        place_sprite(
            sc,
            harmonize_to_oil(eagle_air, scale=2.15, flip_x=True, rotate_deg=7.0, ambient_rgb=(64, 54, 46), rim_left_rgb=(248, 162, 68), seed=405),
            775, 415, None, 130, 0, shadow_alpha=95,
        )
        paint_organic_mass(sc, [(675, 395), (702, 395), (706, 512), (671, 512)], (74, 52, 36), "hide", 407, blur_r=0.8)
        paint_curved_rope(sc, (688, 412), (772, 362), -14.0, (124, 116, 108), width=5)

        hunter = make_human("bust_body_05", "bust_head_06", "bust_helmet_03")
        place_sprite(
            sc,
            harmonize_to_oil(hunter, scale=2.14, flip_x=True, ambient_rgb=(58, 50, 46), rim_left_rgb=(244, 158, 66), seed=409),
            1055, 508, (64, 50, 38), 120, 118, seed=411,
        )
        return sc, 61.0, 99.0

    elif num == 5:
        # #5《啃骨的猎手》: Night campfire; young wyvern pet (bust_wild_wyvern_young) gnawing a stolen
        # skeleton shinbone while an expressionless Skeleton Veteran with round iron shield hops after it!
        sc = build_oil_backdrop(
            "mod_src/integration/pale_sovereign/gfx/ui/settlements/pale_castle_bg_03_night.jpg",
            (0.04, 0.12, 0.96, 0.70), True, (0.96, 0.90, 0.86), blur_r=2.8,
            engage_overlay="engage_autumn_night", engage_mix=0.52,
        )
        paint_campfire(sc, 615, 468, scale=0.95)
        wyv_y = load_solo_beast("pale_wyvern_beasts.brush", "wild_wyvern_young")
        place_sprite(
            sc,
            harmonize_to_oil(wyv_y, scale=2.18, flip_x=False, ambient_rgb=(56, 62, 50), rim_right_rgb=(248, 166, 68), seed=501),
            305, 496, (48, 52, 42), 140, 44, seed=503,
        )
        # Anatomically-shaped aged ivory shinbone (shaft + dual joint condyles) in wyvern's jaws!
        bone_ov = Image.new("RGBA", sc.size, (0, 0, 0, 0))
        bd = ImageDraw.Draw(bone_ov)
        bd.line([(384, 376), (468, 352)], fill=(30, 22, 18, 230), width=18)
        bd.line([(384, 376), (468, 352)], fill=(196, 178, 144, 245), width=12)
        for bx, by in [(380, 372), (386, 383), (466, 346), (473, 357)]:
            bd.ellipse([bx - 9, by - 8, bx + 9, by + 8], fill=(204, 186, 152, 245), outline=(30, 22, 18, 220))
        sc.alpha_composite(bone_ov.filter(ImageFilter.GaussianBlur(radius=0.65)))

        skel = make_pale_skeleton(1, "bust_body_08", "shield_round_01")
        place_sprite(
            sc,
            harmonize_to_oil(skel, scale=2.16, flip_x=True, rotate_deg=-7.0, ambient_rgb=(62, 56, 52), rim_left_rgb=(248, 168, 72), seed=507),
            795, 504, (52, 46, 44), 115, 110, seed=509,
        )
        laugh_bro = make_human("bust_body_07", "bust_head_01")
        place_sprite(
            sc,
            harmonize_to_oil(laugh_bro, scale=2.12, flip_x=True, ambient_rgb=(58, 50, 46), rim_left_rgb=(240, 158, 66), seed=511),
            1060, 508, (72, 54, 42), 118, 118, seed=513,
        )
        return sc, 62.0, 99.0

    elif num == 6:
        # #6《圣马不肯载枯骨》: Sanctum Pegasus (sanctum_pegasus_air, no horn, red-white trim & gold cross!)
        # rearing away from skeletal undead on left while inclining toward living knight veteran on right!
        sc = build_oil_backdrop(
            "mod_src/integration/pale_sovereign/gfx/ui/settlements/pale_castle_bg_02.jpg",
            (0.04, 0.08, 0.96, 0.66), False, (0.94, 0.92, 0.94), blur_r=2.6,
            engage_overlay="engage_grass", engage_mix=0.50,
        )
        add_light_bloom(sc, 650, 250, 250, 170, (238, 214, 162), alpha=95, blur_r=36.0)
        skel_l = make_pale_skeleton(2, "bust_body_10")
        place_sprite(
            sc,
            harmonize_to_oil(skel_l, scale=2.14, flip_x=False, ambient_rgb=(54, 56, 64), rim_right_rgb=(228, 206, 164), seed=601),
            230, 508, (48, 46, 52), 118, 118, seed=603,
        )
        sanc_peg = assemble_mount_bust("pale_mounts_pegasus_gryphon.brush", "sanctum_pegasus", airborne=True)
        place_sprite(
            sc,
            harmonize_to_oil(sanc_peg, scale=2.30, flip_x=False, ambient_rgb=(78, 76, 82), rim_right_rgb=(246, 224, 178), seed=605),
            635, 472, None, 155, 0, shadow_alpha=120,
        )
        vet = make_human("bust_body_11", "bust_head_03")
        place_sprite(
            sc,
            harmonize_to_oil(vet, scale=2.18, flip_x=True, ambient_rgb=(64, 58, 56), rim_left_rgb=(244, 218, 170), seed=607),
            1015, 508, (88, 42, 40), 124, 120, seed=609,
        )
        return sc, 65.0, 98.0

    elif num == 7:
        # #7《不眠的骨翼守夜》: Dark moonlit forest edge; dozing human sentry by low embers while
        # bone_eagle and pale_barrow_crows_air silently watch the dark treeline on right!
        sc = build_oil_backdrop(
            "mod_src/integration/pale_sovereign/gfx/ui/screens/pale_flight_battle_night_swarms.jpg",
            (0.02, 0.02, 0.98, 0.56), True, (0.86, 0.92, 1.04), blur_r=2.5,
            engage_overlay="engage_forest_night", engage_mix=0.55,
        )
        add_light_bloom(sc, 250, 465, 160, 110, (226, 134, 52), alpha=95, blur_r=28.0)
        sentry = make_human("bust_body_04", "bust_head_02", "bust_helmet_02")
        place_sprite(
            sc,
            harmonize_to_oil(sentry, scale=2.12, flip_x=False, rotate_deg=-6.0, ambient_rgb=(44, 52, 66), rim_left_rgb=(228, 142, 62), seed=701),
            255, 510, (54, 48, 44), 120, 108, seed=703,
        )
        paint_organic_mass(sc, [(460, 425), (785, 440), (800, 512), (445, 512)], (52, 42, 34), "hide", 705, blur_r=1.0)
        bone_eg = assemble_mount_bust("pale_mounts_raptor_vulture.brush", "bone_eagle", airborne=False)
        place_sprite(
            sc,
            harmonize_to_oil(bone_eg, scale=2.18, flip_x=False, ambient_rgb=(54, 64, 78), rim_right_rgb=(156, 188, 224), seed=707),
            615, 452, None, 125, 0, shadow_alpha=115,
        )
        crows = load_solo_beast("pale_dark_endgame_beasts.brush", "pale_barrow_crows", "_air", trim_px=4)
        place_sprite(
            sc,
            harmonize_to_oil(crows, scale=2.05, flip_x=False, ambient_rgb=(46, 56, 70), rim_right_rgb=(154, 186, 222), seed=709),
            955, 320, None, 110, 0, shadow_alpha=40,
        )
        paint_ground_mist(sc, 380, (96, 116, 142), alpha=68)
        return sc, 59.0, 97.0

    elif num == 8:
        # #8《给骸马梳毛的马夫》: Warm campfire picket; humble groom brother oiling the ribs and mending
        # the leather saddle of bone_pegasus (+ bone_barding_pegasus)!
        sc = build_oil_backdrop(
            "mod_src/integration/pale_sovereign/gfx/ui/settlements/pale_castle_bg_04_night.jpg",
            (0.04, 0.10, 0.96, 0.68), False, (0.98, 0.90, 0.84), blur_r=2.6,
            engage_overlay="engage_steppe_night", engage_mix=0.48,
        )
        paint_campfire(sc, 235, 468, scale=0.92)
        bpeg = assemble_mount_bust(
            "pale_mounts_pegasus_gryphon.brush", "bone_pegasus", airborne=False,
            armor_brush="pale_marmor_pegasus_gryphon.brush", armor_id="bone_barding_pegasus",
        )
        place_sprite(
            sc,
            harmonize_to_oil(bpeg, scale=2.42, flip_x=False, ambient_rgb=(66, 58, 54), rim_left_rgb=(248, 168, 72), seed=801),
            565, 498, (54, 46, 40), 165, 52, seed=803,
        )
        paint_organic_mass(sc, [(760, 442), (825, 442), (816, 510), (768, 510)], (86, 58, 36), "hide", 805, blur_r=0.8, outline=True)
        groom = make_human("bust_body_02", "bust_head_14")
        place_sprite(
            sc,
            harmonize_to_oil(groom, scale=2.18, flip_x=True, ambient_rgb=(64, 54, 46), rim_left_rgb=(246, 166, 72), seed=807),
            935, 508, (76, 62, 46), 122, 118, seed=809,
        )
        return sc, 63.0, 98.0

    elif num == 9:
        # #9《雨夜发胀的腐龙膜》: Rain-soaked swamp camp; smoking mineral-salt & wax brazier fumigating
        # the tattered wing membrane of undead_wyvern_air while living brothers react to the stench!
        sc = build_oil_backdrop(
            "mod_src/integration/pale_sovereign/gfx/ui/screens/pale_flight_battle_swamp_wyverns.jpg",
            (0.04, 0.02, 0.96, 0.54), True, (0.86, 0.94, 0.88), blur_r=2.6,
            engage_overlay="engage_swamp_night", engage_mix=0.52,
        )
        uwyv = assemble_mount_bust(
            "pale_mounts_wyvern.brush", "undead_wyvern", airborne=True,
            armor_brush="pale_marmor_wyvern.brush", armor_id="bone_wyvern_barding",
        )
        place_sprite(
            sc,
            harmonize_to_oil(uwyv, scale=2.34, flip_x=False, ambient_rgb=(52, 60, 54), rim_right_rgb=(238, 164, 78), seed=901),
            395, 482, (46, 50, 42), 165, 48, seed=903,
        )
        paint_campfire(sc, 695, 468, scale=0.86, smoke_rgb=(146, 158, 144))
        butcher = make_human("bust_body_03", "bust_head_10")
        place_sprite(
            sc,
            harmonize_to_oil(butcher, scale=2.14, flip_x=True, ambient_rgb=(56, 58, 52), rim_left_rgb=(242, 164, 74), seed=905),
            905, 508, (72, 52, 42), 118, 118, seed=907,
        )
        queasy = make_human("bust_body_05", "bust_head_08", "bust_helmet_03")
        place_sprite(
            sc,
            harmonize_to_oil(queasy, scale=1.96, flip_x=True, ambient_rgb=(48, 54, 50), rim_left_rgb=(196, 144, 78), seed=909),
            1115, 508, (54, 52, 46), 110, 112, seed=911,
        )
        rain = Image.new("RGBA", sc.size, (0, 0, 0, 0))
        rd = ImageDraw.Draw(rain)
        rng = np.random.default_rng(915)
        for _ in range(130):
            rx = int(rng.integers(-40, W2 + 40))
            ry = int(rng.integers(-20, H2 - 20))
            rl = int(rng.integers(28, 62))
            rd.line([(rx, ry), (rx - int(rl * 0.32), ry + rl)], fill=(184, 198, 194, int(rng.integers(28, 64))), width=2)
        sc.alpha_composite(rain.filter(ImageFilter.GaussianBlur(radius=0.8)))
        return sc, 61.0, 97.0

    elif num == 10:
        # #10《高空争食的巨鹰与腐鹫》: Post-battle sky & ridge; wild_eagle_air and bp_ash_vulture_v1_air
        # clashing mid-air shedding golden & charred black feathers while archer watches below!
        sc = build_oil_backdrop(
            "mod_src/integration/pale_sovereign/gfx/ui/screens/pale_flight_battle_mountain_gryphons.jpg",
            (0.05, 0.02, 0.95, 0.56), False, (0.98, 0.94, 0.88), blur_r=2.4,
            engage_overlay="engage_mountains", engage_mix=0.46,
        )
        add_light_bloom(sc, 620, 180, 290, 150, (238, 206, 154), alpha=95, blur_r=38.0)
        eg_air = load_solo_beast("pale_raptor_vulture_beasts.brush", "wild_eagle", "_air", trim_px=4)
        place_sprite(
            sc,
            harmonize_to_oil(eg_air, scale=2.16, flip_x=False, rotate_deg=-10.0, ambient_rgb=(82, 72, 58), rim_right_rgb=(246, 214, 156), seed=1001),
            415, 345, None, 120, 0, shadow_alpha=0,
        )
        vul_air = load_solo_beast("pale_raptor_vulture_beasts.brush", "bp_ash_vulture", "_v1_air", trim_px=4)
        place_sprite(
            sc,
            harmonize_to_oil(vul_air, scale=2.16, flip_x=True, rotate_deg=11.0, ambient_rgb=(74, 62, 56), rim_left_rgb=(246, 208, 148), seed=1003),
            775, 355, None, 120, 0, shadow_alpha=0,
        )
        for fx, fy, frgb in [(575, 250, (186, 142, 74)), (615, 310, (52, 46, 44)), (545, 365, (194, 152, 82)), (655, 390, (58, 48, 46))]:
            paint_organic_mass(sc, [(fx - 18, fy - 5), (fx + 18, fy + 3), (fx + 6, fy + 11), (fx - 14, fy + 5)], frgb, "hide", fx + fy, blur_r=0.7)
        archer = make_human("bust_body_05", "bust_head_04", "bust_helmet_01")
        place_sprite(
            sc,
            harmonize_to_oil(archer, scale=1.96, flip_x=True, ambient_rgb=(66, 58, 50), rim_left_rgb=(236, 198, 142), seed=1005),
            1075, 512, (66, 54, 42), 115, 92, seed=1007,
        )
        return sc, 67.0, 96.0

    elif num == 11:
        # #11《双足飞龙的褪鳞期》: Quarry crag rock; living T3 wyvern_tamed rubbing thick emerald scales
        # off against rough boulder while gloved smith/hunter collects shed wyvern_scales!
        sc = build_oil_backdrop(
            "mod_src/integration/pale_sovereign/gfx/ui/settlements/pale_castle_bg_03.jpg",
            (0.04, 0.08, 0.96, 0.66), False, (0.94, 0.96, 0.90), blur_r=2.5,
            engage_overlay="engage_quarry", engage_mix=0.54,
        )
        # Layered jagged mossy crag rock strata in center (not a flat trapezoid!)
        paint_organic_mass(sc, [(475, 255), (565, 195), (655, 232), (725, 315), (765, 512), (435, 512)], (72, 70, 64), "stone", 1101, blur_r=1.2)
        paint_organic_mass(sc, [(520, 325), (625, 290), (710, 355), (745, 512), (485, 512)], (56, 56, 50), "stone", 1102, blur_r=1.1)

        wyv_t = assemble_mount_bust("pale_mounts_wyvern.brush", "wyvern_tamed", airborne=False)
        place_sprite(
            sc,
            harmonize_to_oil(wyv_t, scale=2.45, flip_x=False, rotate_deg=4.0, ambient_rgb=(58, 68, 56), rim_right_rgb=(216, 222, 186), seed=1103),
            345, 502, (52, 58, 46), 170, 52, seed=1105,
        )
        scale_icon = Image.open(MOD_DIR / r"gfx\ui\items\misc\wyvern_scales.png").convert("RGBA")
        sc_small = harmonize_to_oil(scale_icon, scale=1.28, ambient_rgb=(56, 74, 54), rim_left_rgb=(196, 224, 174), seed=1107)
        place_sprite(sc, sc_small, 655, 472, None, 45, 0, shadow_alpha=90)

        smith = make_human("bust_body_07", "bust_head_11")
        place_sprite(
            sc,
            harmonize_to_oil(smith, scale=2.18, flip_x=True, ambient_rgb=(64, 62, 56), rim_left_rgb=(222, 216, 182), seed=1109),
            935, 508, (74, 58, 44), 124, 118, seed=1111,
        )
        return sc, 65.0, 96.0

    elif num == 12:
        # #12《暗洞蝠与亡灵鸦的夜林拾遗》: Dark moonlit forest ravine; cave_bat_air and pale_barrow_crows_air
        # circling above an overturned merchant wagon wreck & spoked wheel while Mentor & scout watch!
        sc = build_oil_backdrop(
            "mod_src/integration/pale_sovereign/gfx/ui/screens/pale_flight_battle_night_swarms.jpg",
            (0.04, 0.04, 0.96, 0.58), False, (0.88, 0.92, 1.04), blur_r=2.5,
            engage_overlay="engage_needles_night", engage_mix=0.52,
        )
        # Tilted wrecked merchant wagon bed + spoked wooden wheel + spilled strongbox in gully
        paint_organic_mass(sc, [(125, 392), (425, 354), (452, 468), (110, 496)], (62, 44, 30), "hide", 1201, blur_r=1.0)
        wh = Image.new("RGBA", sc.size, (0, 0, 0, 0))
        whd = ImageDraw.Draw(wh)
        wcx, wcy, wr = 345, 448, 56
        whd.ellipse([wcx - wr, wcy - wr, wcx + wr, wcy + wr], outline=(86, 62, 40, 235), width=11)
        for ang in range(0, 180, 30):
            rad_a = math.radians(ang)
            dx, dy = int(wr * math.cos(rad_a)), int(wr * math.sin(rad_a))
            whd.line([(wcx - dx, wcy - dy), (wcx + dx, wcy + dy)], fill=(76, 54, 36, 225), width=5)
        whd.ellipse([wcx - 12, wcy - 12, wcx + 12, wcy + 12], fill=(54, 40, 28, 240))
        sc.alpha_composite(wh.filter(ImageFilter.GaussianBlur(radius=0.9)))
        paint_organic_mass(sc, [(475, 428), (582, 420), (594, 496), (468, 500)], (86, 62, 38), "hide", 1203, blur_r=0.9)

        bat_air = assemble_mount_bust("pale_mounts_bats_endgame.brush", "cave_bat", airborne=True)
        place_sprite(
            sc,
            harmonize_to_oil(bat_air, scale=1.98, flip_x=False, rotate_deg=6.0, ambient_rgb=(50, 54, 68), rim_right_rgb=(172, 196, 232), seed=1205),
            315, 295, None, 115, 0, shadow_alpha=0,
        )
        crows = load_solo_beast("pale_dark_endgame_beasts.brush", "pale_barrow_crows", "_air", trim_px=4)
        place_sprite(
            sc,
            harmonize_to_oil(crows, scale=1.92, flip_x=True, ambient_rgb=(46, 52, 66), rim_left_rgb=(168, 192, 228), seed=1207),
            635, 255, None, 105, 0, shadow_alpha=0,
        )
        add_light_bloom(sc, 835, 385, 175, 135, (244, 166, 68), alpha=118, blur_r=30.0)
        scout = make_human("bust_body_05", "bust_head_04", "bust_helmet_03")
        place_sprite(
            sc,
            harmonize_to_oil(scout, scale=2.10, flip_x=True, ambient_rgb=(54, 54, 62), rim_left_rgb=(246, 174, 78), seed=1209),
            885, 508, (58, 50, 44), 118, 116, seed=1211,
        )
        place_sprite(
            sc,
            harmonize_to_oil(mentor, scale=2.14, flip_x=True, ambient_rgb=(46, 48, 58), rim_left_rgb=(232, 164, 78), seed=1213),
            1095, 508, (46, 38, 48), 120, 120, seed=1215,
        )
        paint_ground_mist(sc, 395, (92, 108, 134), alpha=64)
        return sc, 60.0, 98.0

    elif num == 13:
        # #13《沙海驼铃惊战马》 (Group C): Camp picket line; startled Ground Cavalry warhorse rearing
        # away from war_camel (+ carpet_saddle) while northern & southern riders argue between them!
        sc = build_oil_backdrop(
            "mod_src/integration/pale_sovereign/gfx/ui/screens/pale_sovereign_battle_desert_out.jpg",
            (0.05, 0.16, 0.95, 0.80), False, (1.00, 0.93, 0.84), blur_r=2.5,
        )
        # Startled Northern Warhorse + linen_caparison shying back on left
        horse = assemble_mount_bust(
            "pale_mounts.brush", "warhorse",
            armor_brush="pale_mounts_armors.brush", armor_id="linen_caparison",
        )
        place_sprite(
            sc,
            harmonize_to_oil(horse, scale=2.36, flip_x=True, rotate_deg=7.0, ambient_rgb=(78, 66, 54), rim_right_rgb=(244, 198, 132), seed=1301),
            225, 496, (76, 62, 48), 155, 48, seed=1303,
        )
        # Northern rider & Southern nomad rider arguing in center beside salt block / hitching post
        north_r = make_human("bust_body_09", "bust_head_03", "bust_helmet_05")
        place_sprite(
            sc,
            harmonize_to_oil(north_r, scale=2.08, flip_x=False, ambient_rgb=(72, 62, 52), rim_right_rgb=(242, 196, 130), seed=1305),
            505, 508, (68, 56, 46), 114, 114, seed=1307,
        )
        south_r = make_human("bust_body_southern_06", "bust_head_southern_02", "bust_helmet_southern_01", southern=True)
        place_sprite(
            sc,
            harmonize_to_oil(south_r, scale=2.08, flip_x=True, ambient_rgb=(76, 64, 52), rim_left_rgb=(242, 196, 130), seed=1309),
            765, 508, (92, 72, 52), 114, 114, seed=1311,
        )
        # Calm Southern War Camel + carpet_saddle on right
        camel = assemble_mount_bust(
            "pale_mounts.brush", "war_camel",
            armor_brush="pale_mounts_armors.brush", armor_id="carpet_saddle",
        )
        place_sprite(
            sc,
            harmonize_to_oil(camel, scale=2.38, flip_x=True, ambient_rgb=(84, 70, 54), rim_left_rgb=(246, 202, 134), seed=1313),
            1055, 498, (88, 72, 54), 160, 50, seed=1315,
        )
        return sc, 67.0, 96.0

    elif num == 14:
        # #14《泥沼里倔强的铁鬃战猪》 (Group C): Swamp mud pit; ironmane_boar (+ ironmane_boar_armor)
        # wallowing belly-deep in glossy black mud while stitched zombies & mercenary haul taut ropes!
        sc = build_oil_backdrop(
            "mod_src/integration/pale_sovereign/gfx/ui/screens/pale_sovereign_battle_goblin_out_3.jpg",
            (0.05, 0.04, 0.95, 0.62), True, (0.92, 0.95, 0.88), blur_r=2.5,
            engage_overlay="engage_swamp", engage_mix=0.52,
        )
        # Glossy black swamp mud pit on left-center
        paint_organic_mass(sc, [(60, 415), (620, 410), (665, 512), (25, 512)], (36, 32, 28), "hide", 1401, blur_r=1.4)
        # Stubborn Ironmane War Boar sunk belly-deep in the black mud + half-unearthed rusted round shield!
        boar = assemble_mount_bust(
            "pale_mounts.brush", "ironmane_boar",
            armor_brush="pale_mounts_armors.brush", armor_id="ironmane_boar_armor",
            trim_pedestal_px=26,
        )
        place_sprite(
            sc,
            harmonize_to_oil(boar, scale=2.44, flip_x=False, rotate_deg=-4.0, ambient_rgb=(54, 56, 48), rim_right_rgb=(202, 208, 178), seed=1403),
            335, 492, None, 165, 0, shadow_alpha=150,
        )
        # Mud-lip overlapping lower belly + half-buried rusted shield glinting in mud
        paint_organic_mass(sc, [(115, 456), (555, 452), (585, 512), (95, 512)], (42, 36, 30), "hide", 1405, blur_r=1.6)
        sh_im, sh_m = P.load_vanilla_sprite("shield_round_01")
        sh_oil = harmonize_to_oil(assemble_entity_bust([(sh_im, sh_m, 0, 0)], trim_pedestal_px=18), scale=1.55, rotate_deg=34.0, ambient_rgb=(64, 56, 46), seed=1407)
        place_sprite(sc, sh_oil, 165, 498, None, 65, 0, shadow_alpha=90)

        # Two taut haul ropes stretching from boar's harness to straining zombie & mercenary on right
        paint_curved_rope(sc, (425, 392), (785, 376), 8.0, (148, 124, 88), width=7)
        paint_curved_rope(sc, (435, 412), (1015, 384), 10.0, (138, 116, 82), width=6)

        zom = make_pale_zombie(2)
        place_sprite(
            sc,
            harmonize_to_oil(zom, scale=2.14, flip_x=True, rotate_deg=8.0, ambient_rgb=(52, 58, 50), rim_left_rgb=(198, 206, 176), seed=1409),
            795, 508, (44, 46, 38), 118, 98, seed=1411,
        )
        merc = make_human("bust_body_08", "bust_head_06", "bust_helmet_04")
        place_sprite(
            sc,
            harmonize_to_oil(merc, scale=2.16, flip_x=True, rotate_deg=9.0, ambient_rgb=(58, 58, 50), rim_left_rgb=(208, 210, 180), seed=1413),
            1035, 508, (58, 48, 38), 122, 114, seed=1415,
        )
        return sc, 62.0, 96.0

    else:
        # #15《蛛丝缠鞍的清晨》 (Group C): Misty forest camp dawn; venomfang_spider mount beside
        # cobweb-draped saddle racks while archer cuts tough white silk & sellsword holds torch!
        sc = build_oil_backdrop(
            "mod_src/integration/pale_sovereign/gfx/ui/screens/pale_sovereign_battle_goblin_out_3.jpg",
            (0.05, 0.16, 0.95, 0.80), False, (0.92, 0.96, 0.96), blur_r=2.4,
        )
        # Finalized Ground Cavalry Venomfang Spider mount (+ spider_carapace) on left
        spider = assemble_mount_bust(
            "pale_mounts.brush", "venomfang_spider",
            armor_brush="pale_mounts_armors.brush", armor_id="spider_carapace",
        )
        place_sprite(
            sc,
            harmonize_to_oil(spider, scale=2.42, flip_x=False, ambient_rgb=(54, 62, 60), rim_right_rgb=(208, 224, 218), seed=1501),
            265, 496, (44, 52, 46), 165, 44, seed=1503,
        )
        # Timber saddle rack in center draped in thick glistening white spiderweb silk curtains & strands!
        paint_organic_mass(sc, [(495, 315), (785, 318), (805, 510), (765, 510), (750, 362), (530, 362), (515, 510), (475, 510)], (74, 54, 36), "hide", 1505, blur_r=0.9)
        paint_organic_mass(sc, [(545, 282), (735, 284), (752, 368), (528, 366)], (98, 68, 42), "hide", 1507, blur_r=0.8, outline=True)

        web = Image.new("RGBA", sc.size, (0, 0, 0, 0))
        wd = ImageDraw.Draw(web)
        # Translucent cobweb sheets + radial silk threads across saddle rack & ground posts
        wd.polygon([(465, 305), (645, 285), (795, 322), (825, 485), (445, 495)], fill=(224, 230, 228, 86))
        rng = np.random.default_rng(1509)
        anchors = [(470, 312), (555, 284), (645, 284), (738, 286), (792, 320), (445, 488), (635, 492), (822, 482), (370, 405)]
        for i in range(len(anchors)):
            for j in range(i + 1, len(anchors)):
                if rng.random() < 0.62:
                    wd.line([anchors[i], anchors[j]], fill=(238, 242, 240, int(rng.integers(95, 175))), width=2)
        sc.alpha_composite(web.filter(ImageFilter.GaussianBlur(radius=1.1)))

        # Hunter/archer cutting silk on right + brother holding warm dawn torch
        archer = make_human("bust_body_05", "bust_head_05", "bust_helmet_01")
        place_sprite(
            sc,
            harmonize_to_oil(archer, scale=2.14, flip_x=True, ambient_rgb=(58, 64, 62), rim_left_rgb=(236, 188, 122), seed=1511),
            915, 508, (62, 56, 46), 118, 118, seed=1513,
        )
        add_light_bloom(sc, 1045, 315, 155, 125, (246, 166, 68), alpha=110, blur_r=28.0)
        torch_bro = make_human("bust_body_06", "bust_head_12", "bust_helmet_04")
        place_sprite(
            sc,
            harmonize_to_oil(torch_bro, scale=2.04, flip_x=True, ambient_rgb=(56, 58, 56), rim_left_rgb=(246, 172, 74), seed=1515),
            1115, 508, (58, 48, 40), 114, 114, seed=1517,
        )
        paint_ground_mist(sc, 405, (168, 182, 180), alpha=58)
        return sc, 65.0, 96.0


# ---------------------------------------------------------------------------
# 4. Quantitative 640x256 Oil Banner Calibration (p90-p10 in [80,112], LapRMS in [35,45])
# ---------------------------------------------------------------------------

def measure_banner_metrics(im640: Image.Image) -> dict:
    arr = np.asarray(im640.convert("RGB"), dtype=np.float32)
    y = 0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2]
    med_y = float(np.median(y))
    p10 = float(np.percentile(y, 10))
    p90 = float(np.percentile(y, 90))
    p90_p10 = p90 - p10
    lap = -4.0 * y[1:-1, 1:-1] + y[:-2, 1:-1] + y[2:, 1:-1] + y[1:-1, :-2] + y[1:-1, 2:]
    lap_rms = float(np.sqrt(np.mean(lap * lap)))
    yb = np.asarray(
        Image.fromarray(np.clip(y, 0, 255).astype(np.uint8), mode="L").filter(ImageFilter.BoxBlur(5)),
        dtype=np.float32,
    )
    loc_rms = float(np.sqrt(np.mean((y - yb) ** 2)))
    return {
        "median_y": round(med_y, 2),
        "p10": round(p10, 2),
        "p90_p10": round(p90_p10, 2),
        "lap_rms": round(lap_rms, 2),
        "local_rms": round(loc_rms, 2),
    }


def calibrate_and_save_banner_640x256(
    scene_1280: Image.Image,
    out_jpg: Path,
    target_med: float = 64.0,
    target_span: float = 96.0,
    target_lap: float = 39.6,
    seed: int = 1001,
) -> Tuple[Image.Image, dict]:
    """
    Downsample 1280x512 narrative oil scene to 640x256, apply 1.7.12 black-point-anchored
    tonal & brushwork micro-contrast calibration, save progressive 4:4:4 RGB JPG, and
    re-open the saved JPG from disk to assert strict quantitative compliance:
      size == (640, 256), p90 - p10 in [80.0, 112.0], Laplacian RMS in [35.0, 45.0]!
    """
    im1x = scene_1280.convert("RGB").resize((BW, BH), Image.Resampling.LANCZOS)
    arr = np.array(im1x, dtype=np.float32, copy=True)

    # 1) Black-point-anchored dynamic range p90 - p10 calibration
    y = 0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2]
    cur_med = float(np.median(y))
    cur_span = max(12.0, float(np.percentile(y, 90) - np.percentile(y, 10)))
    arr = np.clip((arr - cur_med) * (target_span / cur_span) + target_med, 10.0, 244.0)

    y2 = 0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2]
    sp2 = max(12.0, float(np.percentile(y2, 90) - np.percentile(y2, 10)))
    if not (84.0 <= sp2 <= 108.0):
        arr = np.clip((arr - float(np.median(y2))) * (target_span / sp2) + target_med, 10.0, 244.0)

    cand = Image.fromarray(np.round(arr).astype(np.uint8), mode="RGB")

    # 2) Closed-loop painterly brushwork & post-JPEG micro-relief calibration (target ~40.0 in [35, 45])
    import io
    def _save_and_measure_jpg(img_rgb: Image.Image) -> Tuple[bytes, Image.Image, dict]:
        buf = io.BytesIO()
        img_rgb.save(buf, format="JPEG", quality=92, subsampling=0, progressive=True, optimize=True)
        raw_jpg = buf.getvalue()
        dec = Image.open(io.BytesIO(raw_jpg)).convert("RGB")
        return raw_jpg, dec, measure_banner_metrics(dec)

    # First add subtle painterly brushstroke unsharp definition on mid-scale forms
    cand_np = np.asarray(cand, dtype=np.float32)
    soft_np = np.asarray(cand.filter(ImageFilter.GaussianBlur(radius=1.2)), dtype=np.float32)
    cand = Image.fromarray(np.clip(np.round(cand_np + (cand_np - soft_np) * 0.42), 8, 246).astype(np.uint8), mode="RGB")

    jpg_bytes, disk_im, m_disk = _save_and_measure_jpg(cand)

    if m_disk["lap_rms"] > 42.2:
        lo, hi = 0.05, 3.20
        best = (abs(m_disk["lap_rms"] - target_lap), jpg_bytes, disk_im, m_disk)
        for _ in range(7):
            mid = 0.5 * (lo + hi)
            sm = cand.filter(ImageFilter.GaussianBlur(radius=mid))
            jb, di, ms = _save_and_measure_jpg(sm)
            err = abs(ms["lap_rms"] - target_lap)
            if err < best[0]:
                best = (err, jb, di, ms)
            if err <= 0.45:
                break
            if ms["lap_rms"] > target_lap:
                lo = mid
            else:
                hi = mid
        _, jpg_bytes, disk_im, m_disk = best
    elif m_disk["lap_rms"] < 37.8:
        rng = np.random.default_rng(seed)
        weave_a = rng.normal(0.0, 1.0, size=(BH, BW)).astype(np.float32)
        weave_b = np.roll(weave_a, 1, axis=1) * 0.35 + weave_a * 0.65
        weave_b = (weave_b - float(np.mean(weave_b))) / max(1e-5, float(np.std(weave_b)))
        base_np = np.asarray(cand, dtype=np.float32)
        luma_w = np.clip(0.55 + 0.45 * np.sin(np.clip((0.299 * base_np[:, :, 0] + 0.587 * base_np[:, :, 1] + 0.114 * base_np[:, :, 2]) / 255.0, 0.0, 1.0) * math.pi), 0.45, 1.0)
        relief = weave_b * luma_w
        lo, hi = 0.0, 18.0
        best = (abs(m_disk["lap_rms"] - target_lap), jpg_bytes, disk_im, m_disk)
        for _ in range(7):
            mid = 0.5 * (lo + hi)
            trial = Image.fromarray(np.clip(np.round(base_np + relief[:, :, None] * mid), 8, 246).astype(np.uint8), mode="RGB")
            jb, di, mt = _save_and_measure_jpg(trial)
            err = abs(mt["lap_rms"] - target_lap)
            if err < best[0]:
                best = (err, jb, di, mt)
            if err <= 0.45:
                break
            if mt["lap_rms"] < target_lap:
                lo = mid
            else:
                hi = mid
        _, jpg_bytes, disk_im, m_disk = best

    out_jpg.parent.mkdir(parents=True, exist_ok=True)
    out_jpg.write_bytes(jpg_bytes)

    disk_im = Image.open(out_jpg).convert("RGB")
    assert disk_im.size == (BW, BH), f"{out_jpg.name} size {disk_im.size} != (640, 256)"
    m_disk = measure_banner_metrics(disk_im)
    assert 80.0 <= m_disk["p90_p10"] <= 112.0, f"{out_jpg.name} p90-p10={m_disk['p90_p10']} outside [80, 112]"
    assert 35.0 <= m_disk["lap_rms"] <= 45.0, f"{out_jpg.name} lap_rms={m_disk['lap_rms']} outside [35, 45]"
    return disk_im, m_disk


# ---------------------------------------------------------------------------
# 5. Visual Review Sheet & CLI Entrypoint
# ---------------------------------------------------------------------------

def render_shard1_review_sheet(results: List[Tuple[int, str, str, Image.Image, dict]]) -> Path:
    """Render 2-column x 8-row full-size (640x256) review sheet of all 15 Shard-1 banners."""
    W, H = 1360, 2440
    sheet = Image.new("RGB", (W, H), (24, 24, 28))
    d = ImageDraw.Draw(sheet)
    d.text(
        (24, 14),
        "P5 NARRATIVE OIL EVENT BANNERS — SHARD 1 (#1-#15, 640x256 RGB JPG, 1.7.12 Calibration: p90-p10 [80-112], LapRMS [35-45])",
        fill=(236, 224, 196),
    )
    for idx, (num, fname, lbl, im, m) in enumerate(results):
        col = idx % 2
        row = idx // 2
        x0 = 24 + col * 668
        y0 = 48 + row * 296
        d.text(
            (x0, y0),
            f"{lbl} ({fname}) — p90-p10={m['p90_p10']}, LapRMS={m['lap_rms']}, MedY={m['median_y']}",
            fill=(216, 206, 180),
        )
        d.rectangle([x0 - 2, y0 + 20, x0 + 641, y0 + 279], outline=(94, 84, 68))
        sheet.paste(im, (x0, y0 + 22))

    out_path = HERE / "flight_p5_banners_shard1_sheet.png"
    sheet.save(out_path, optimize=True)
    return out_path


def main() -> None:
    parser = argparse.ArgumentParser(description="Build & audit P5 Oil Event Banners Shard 1 (#1-#15).")
    parser.add_argument(
        "--install",
        action="store_true",
        help="Copy staged banners into mod_src/integration/pale_sovereign/ (OFF by default until Mega-Acceptance 1 commits!).",
    )
    parser.add_argument("--preview-copy-dir", type=str, default="", help="Optional artifact directory to copy review sheet PNG.")
    args = parser.parse_args()

    t0 = time.time()
    out_dir = STAGED_DIR / "gfx/ui/events/pale"
    out_dir.mkdir(parents=True, exist_ok=True)

    results = []
    audit_banners = {}
    prompts_map = {}

    for num, fname, ev_id, desc in BANNER_SPECS:
        scene_hi, t_med, t_span = compose_banner_scene(num)
        jpg_path = out_dir / fname
        im640, metrics = calibrate_and_save_banner_640x256(
            scene_hi, jpg_path, target_med=t_med, target_span=t_span, target_lap=39.6, seed=5000 + num * 37
        )
        results.append((num, fname, desc, im640, metrics))
        audit_banners[fname] = {"event_id": ev_id, "size": [640, 256], **metrics}
        prompts_map[fname] = desc
        print(f"  [#{num:02d}] {fname}: p90-p10={metrics['p90_p10']} [80-112], LapRMS={metrics['lap_rms']} [35-45], MedY={metrics['median_y']}")

    sheet_path = render_shard1_review_sheet(results)
    if args.preview_copy_dir:
        cdir = Path(args.preview_copy_dir)
        cdir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(sheet_path, cdir / sheet_path.name)

    if args.install:
        dst_dir = MOD_DIR / "gfx/ui/events/pale"
        dst_dir.mkdir(parents=True, exist_ok=True)
        for _, fname, _, _, _ in results:
            shutil.copy2(out_dir / fname, dst_dir / fname)
        print(f"Installed 15 Shard-1 banners into {dst_dir}")

    report = {
        "elapsed_sec": round(time.time() - t0, 2),
        "installed_to_mod": bool(args.install),
        "banner_count": len(results),
        "staged_rel_dir": "gfx/ui/events/pale",
        "banners": audit_banners,
        "preview_sheet": str(sheet_path),
    }
    (HERE / "p5_shard1_audit_report.json").write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding="utf-8")
    (HERE / "prompts.json").write_text(json.dumps(prompts_map, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"DONE in {report['elapsed_sec']}s: {len(results)} 640x256 oil banners staged in {out_dir}")


if __name__ == "__main__":
    main()
