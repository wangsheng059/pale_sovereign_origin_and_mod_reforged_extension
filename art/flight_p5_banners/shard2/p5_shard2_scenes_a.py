"""
Polished narrative oil scene builders for Flight System P5 Event Banners Shard 2 — Part A (#16-#22).
Uses 100% verified character-free 2K oil sky/terrain/interior crops, authentic multi-layer BB busts
(zero stick legs, real `bust_helmet_63` + `bust_body_74` Necromancer Mentor), and fixed OpenGL UVs.
"""

from __future__ import annotations

import math
from typing import Tuple

import numpy as np
from PIL import Image, ImageDraw, ImageOps

import p5_shard2_painter as P


def paint_tent_smooth(
    canvas: np.ndarray,
    x_center: float,
    y_base: float,
    w: float,
    h: float,
    cloth_rgb: Tuple[int, int, int] = (64, 54, 44),
    seed: int = 11,
) -> None:
    """Paint a smooth, weathered medieval canvas tent with ridgepole & shadowed flap (no noisy streaks)."""
    P.paint_oil_polygon(
        canvas,
        [(x_center - w * 0.52, y_base), (x_center - w * 0.05, y_base - h), (x_center + w * 0.46, y_base - h * 0.94), (x_center + w * 0.56, y_base)],
        cloth_rgb, bristle_angle=62.0, relief_amp=3.4, seed=seed,
    )
    P.paint_oil_polygon(
        canvas,
        [(x_center - w * 0.14, y_base), (x_center - w * 0.05, y_base - h * 0.88), (x_center + w * 0.08, y_base)],
        (20, 16, 15), bristle_angle=88.0, relief_amp=2.0, seed=seed + 1,
    )


def render_16_serpent_shed() -> np.ndarray:
    """#16 《冥蛇蜕皮与古墓冷火》: Gilded necroserpent (single forward-gliding hood!) shedding skin by cold-lit tomb stele, 3 skeletons watching."""
    # Pure night moon/clouds (y <= 0.23 has ZERO skeletons!) + ruined tomb masonry + moonlit desert dunes
    sky = P.grade_backdrop(
        P.load_screen_region("pale_sovereign_battle_moon.jpg", (0.0, 0.0, 0.45, 0.23)),
        mul_rgb=(0.76, 0.84, 0.96), add_rgb=(4, 8, 16), gamma=1.05, blur_px=0.9,
    )
    ruins = P.grade_backdrop(
        P.load_screen_region("pale_sovereign_battle_smoke.jpg", (0.0, 0.06, 1.0, 0.38)),
        mul_rgb=(0.44, 0.52, 0.66), add_rgb=(6, 10, 18), gamma=1.12, blur_px=1.0,
    )
    dunes = P.grade_backdrop(
        P.load_screen_region("pale_sovereign_battle_dunes.jpg", (0.0, 0.74, 1.0, 0.98)),
        mul_rgb=(0.42, 0.48, 0.60), add_rgb=(8, 12, 20), gamma=1.08, blur_px=0.8,
    )
    top_mix = P.blend_horizon_strata(sky, ruins, y_split=0.34, feather=0.18, wave_seed=160)
    canvas = P.blend_horizon_strata(top_mix, dunes, y_split=0.58, feather=0.16, wave_seed=16)

    # Carved ancient stone stele on left-center with recessed cold tomb-fire niche (smooth stone blocks, no hair noise!)
    P.paint_oil_polygon(
        canvas,
        [(154, 456), (170, 118), (218, 92), (272, 108), (288, 458)],
        (68, 74, 82), light_dir=(0.7, -0.4), bristle_angle=86.0, relief_amp=4.2,
        rim_rgb=P.SOUL_CYAN, rim_strength=0.38, seed=161,
    )
    P.paint_oil_polygon(
        canvas, [(218, 92), (272, 108), (288, 458), (242, 458), (228, 108)],
        (46, 52, 60), bristle_angle=86.0, relief_amp=3.4, seed=162,
    )
    P.paint_oil_polygon(canvas, [(196, 304), (200, 220), (236, 216), (242, 306)], (20, 30, 36), relief_amp=2.4, seed=163)
    P.paint_flame_tongues(canvas, cx=218, base_y=298, width=34, height=58, soul_mode=True, seed=164, sparks=12)

    # 3 authentic permanent skeletons watching silently from behind a desert sand-and-rubble ridge on the right!
    for idx, (sx, sy, sc) in enumerate([(868, 198, 0.86), (984, 182, 0.94), (1100, 196, 0.88)]):
        sk = P.scale_rgba(P.build_humanoid_actor("skeleton", variant=idx, facing_right=False, drape_skirt=True), sc)
        P.paste_lit_subject(
            canvas, sk, (sx, sy),
            ambient_mul=(0.70, 0.78, 0.88),
            key_dir=(-0.85, -0.25), key_rgb=P.SOUL_CYAN, key_strength=0.36,
            rim_dir=(0.7, -0.6), rim_rgb=P.MOON_ICE, rim_strength=0.26,
            ground_fade_frac=0.26, ground_tint=(30, 36, 46),
        )

    # Translucent shimmering shed serpent skin husk trailing behind the serpent on the moonlit sand!
    shed_pts = [
        (78, 464), (150, 424), (242, 404), (344, 400), (420, 416),
        (400, 452), (310, 448), (206, 460), (114, 486),
    ]
    P.paint_oil_polygon(
        canvas, shed_pts, (152, 184, 192), light_dir=(-0.4, -0.8), bristle_angle=14.0,
        relief_amp=4.6, rim_rgb=(215, 248, 244), rim_strength=0.50,
        outline_rgb=(54, 74, 80), outline_alpha=0.32, alpha=0.50, feather_px=2.2, seed=165,
    )

    # Finalized 1024px HD `gilded_necroserpent` (single thick forward-gliding cobra hood — NO basket coil!)
    serp = P.load_master_v4_rgba("master_gilded_necroserpent_v4.png", mirror_x=False)
    serp_sc = P.resize_premult(serp, (434, 360))
    P.paste_lit_subject(
        canvas, serp_sc, (324, 122),
        ambient_mul=(0.80, 0.86, 0.94),
        key_dir=(-0.85, -0.20), key_rgb=P.SOUL_CYAN, key_strength=0.40,
        rim_dir=(0.65, -0.65), rim_rgb=(220, 195, 130), rim_strength=0.32,
        ground_fade_frac=0.10, ground_tint=(32, 38, 48),
    )

    # Shimmering golden-cyan dust motes around neck plates & shed skin
    rng = np.random.default_rng(169)
    for _ in range(22):
        mx, my = float(rng.uniform(210, 670)), float(rng.uniform(185, 462))
        col = P.SANCTUM_GOLD if rng.random() < 0.45 else P.SOUL_CYAN
        P.add_radial_glow(canvas, mx, my, float(rng.uniform(3.0, 7.0)), float(rng.uniform(3.0, 7.0)), col, strength=0.46)

    # Foreground sand-dune ridge grounding skeletons & stele naturally
    P.paint_oil_polygon(
        canvas,
        [(0, 462), (245, 448), (560, 466), (885, 418), (1120, 412), (1280, 434), (1280, 512), (0, 512)],
        (30, 36, 46), bristle_angle=8.0, relief_amp=3.8, outline_alpha=0.0, alpha=0.88, feather_px=5.0, seed=170,
    )
    P.apply_vignette(canvas, strength=0.34)
    return canvas


def render_17_hellhound_howl() -> np.ndarray:
    """#17 《地狱犬与冥狼的夜半争嚎》: Hellhound & Hellwolf King howling under full moon on ridge; sleepless mercenaries by campfire."""
    # Clean full moon + night clouds (`y <= 0.23` = ZERO giant background skeleton!) + `snowbound` camp tents & snow ground
    sky = P.grade_backdrop(
        P.load_screen_region("pale_sovereign_battle_moon.jpg", (0.0, 0.0, 0.45, 0.23)),
        mul_rgb=(0.86, 0.92, 1.02), add_rgb=(2, 6, 12), gamma=1.04, blur_px=0.8,
    )
    camp_bg = P.grade_backdrop(
        P.load_screen_region("pale_sovereign_battle_snowbound.jpg", (0.0, 0.10, 0.65, 0.54)),
        mul_rgb=(0.56, 0.62, 0.74), add_rgb=(4, 6, 12), gamma=1.10, blur_px=0.9,
    )
    snow_ground = P.grade_backdrop(
        P.load_screen_region("pale_sovereign_battle_moon.jpg", (0.0, 0.79, 1.0, 0.99)),
        mul_rgb=(0.48, 0.54, 0.64), add_rgb=(6, 8, 14), gamma=1.08, blur_px=0.8,
    )
    top_mix = P.blend_horizon_strata(sky, camp_bg, y_split=0.38, feather=0.18, wave_seed=170)
    canvas = P.blend_horizon_strata(top_mix, snow_ground, y_split=0.64, feather=0.16, wave_seed=17)

    # Elevated snow-dusted rocky ridge on left half
    P.paint_oil_polygon(
        canvas,
        [(0, 314), (175, 266), (410, 256), (595, 298), (680, 430), (700, 512), (0, 512)],
        (40, 46, 58), light_dir=(0.4, -0.85), bristle_angle=16.0, relief_amp=4.4,
        rim_rgb=P.MOON_ICE, rim_strength=0.32, seed=172,
    )

    # Undead direwolf + Hellwolf King + Hellhound howling toward the cold full moon!
    dw = P.scale_rgba(P.load_cavalry_comp("mount_undead_direwolf.png", mirror_x=False), 1.34)
    P.paste_lit_subject(
        canvas, dw, (38, 152),
        ambient_mul=(0.70, 0.78, 0.90), key_dir=(0.7, -0.7), key_rgb=P.MOON_ICE, key_strength=0.30,
        rim_dir=(0.8, -0.5), rim_rgb=P.SOUL_CYAN, rim_strength=0.28, ground_fade_frac=0.20, ground_tint=(40, 46, 58),
    )

    wk = P.scale_rgba(P.load_cavalry_comp("mount_hellwolf_king.png", mirror_x=False), 1.76).rotate(12, resample=Image.Resampling.BICUBIC, expand=True)
    P.paste_lit_subject(
        canvas, wk, (148, 70),
        ambient_mul=(0.80, 0.88, 0.98), key_dir=(0.65, -0.75), key_rgb=P.MOON_ICE, key_strength=0.36,
        rim_dir=(0.8, -0.4), rim_rgb=P.SOUL_CYAN, rim_strength=0.40, ground_fade_frac=0.18, ground_tint=(42, 48, 60),
    )

    hh = P.resize_premult(P.load_master_v4_rgba("master_hellhound_v4_var1.png", mirror_x=False), (274, 236)).rotate(10, resample=Image.Resampling.BICUBIC, expand=True)
    P.paste_lit_subject(
        canvas, hh, (352, 88),
        ambient_mul=(0.78, 0.86, 0.96), key_dir=(0.5, -0.8), key_rgb=P.SOUL_CYAN, key_strength=0.38,
        rim_dir=(-0.7, -0.5), rim_rgb=P.MOON_ICE, rim_strength=0.32, ground_fade_frac=0.18, ground_tint=(42, 48, 60),
    )
    P.paint_flame_tongues(canvas, cx=285, base_y=218, width=38, height=40, soul_mode=True, seed=173, sparks=8)
    P.paint_flame_tongues(canvas, cx=474, base_y=228, width=42, height=44, soul_mode=True, seed=174, sparks=10)

    # Smooth snowy ridge crest occluding beast socket bottoms cleanly
    P.paint_oil_polygon(
        canvas,
        [(0, 310), (185, 268), (402, 264), (585, 306), (636, 382), (0, 392)],
        (54, 62, 76), light_dir=(0.3, -0.9), bristle_angle=10.0, relief_amp=3.8,
        rim_rgb=(176, 198, 220), rim_strength=0.30, outline_alpha=0.0, alpha=0.90, feather_px=3.5, seed=175,
    )

    # Right foreground: 2 sleepless living mercenaries framed waist-up behind campfire & timber log!
    paint_tent_smooth(canvas, 1130, 380, 290, 156, cloth_rgb=(62, 52, 44), seed=176)
    m1 = P.scale_rgba(P.build_humanoid_actor("mercenary", variant=0, facing_right=False, drape_skirt=True), 0.96)
    m2 = P.scale_rgba(P.build_humanoid_actor("mercenary", variant=3, facing_right=False, drape_skirt=True), 1.00)
    P.paste_lit_subject(
        canvas, m1, (798, 204),
        ambient_mul=(0.78, 0.74, 0.76), key_dir=(0.7, 0.35), key_rgb=P.FIRE_AMBER, key_strength=0.46,
        rim_dir=(-0.8, -0.5), rim_rgb=P.MOON_ICE, rim_strength=0.26, ground_fade_frac=0.26, ground_tint=(32, 30, 34),
    )
    P.paste_lit_subject(
        canvas, m2, (1012, 198),
        ambient_mul=(0.78, 0.74, 0.76), key_dir=(-0.8, 0.35), key_rgb=P.FIRE_AMBER, key_strength=0.48,
        rim_dir=(-0.6, -0.6), rim_rgb=P.MOON_ICE, rim_strength=0.22, ground_fade_frac=0.26, ground_tint=(32, 30, 34),
    )
    # Campfire & foreground sitting log occluding lower hems naturally
    P.paint_oil_polygon(canvas, [(748, 434), (1245, 428), (1260, 488), (736, 492)], (52, 38, 28), bristle_angle=4.0, relief_amp=3.6, seed=177)
    P.paint_flame_tongues(canvas, cx=956, base_y=432, width=56, height=74, soul_mode=False, seed=178, sparks=16)
    P.apply_vignette(canvas, strength=0.33)
    return canvas


def render_18_mentor_crow_seal() -> np.ndarray:
    """#18 《鸦群衔回的旧印》: Barrow crow landing on authentic Mentor's raised arm with wax-sealed silver signet ring, 4 circling crows at dusk."""
    # Character-free dramatic dusk clouds & ruined barrow masonry (`smoke_top`) + moor ground (`moon_bot` warm-graded)
    sky = P.grade_backdrop(
        P.load_screen_region("pale_sovereign_battle_smoke.jpg", (0.0, 0.0, 1.0, 0.38)),
        mul_rgb=(0.88, 0.80, 0.76), add_rgb=(8, 6, 8), gamma=1.06, blur_px=0.8,
    )
    moor = P.grade_backdrop(
        P.load_screen_region("pale_sovereign_battle_moon.jpg", (0.0, 0.79, 1.0, 0.99)),
        mul_rgb=(0.56, 0.50, 0.44), add_rgb=(10, 8, 8), gamma=1.08, blur_px=0.8,
    )
    canvas = P.blend_horizon_strata(sky, moor, y_split=0.58, feather=0.16, wave_seed=18)

    # Curious living brother watching from right behind a weathered stone wall
    bro = P.scale_rgba(P.build_humanoid_actor("mercenary", variant=1, facing_right=False, drape_skirt=True), 0.94)
    P.paste_lit_subject(
        canvas, bro, (956, 198),
        ambient_mul=(0.80, 0.76, 0.74), key_dir=(-0.8, -0.4), key_rgb=(220, 172, 126), key_strength=0.32,
        ground_fade_frac=0.28, ground_tint=(38, 34, 32),
    )

    # Authentic Hooded Necromancer Mentor (`bust_helmet_63` + `bust_body_74`) raising forearm with cold soul-fire!
    mentor = P.scale_rgba(
        P.build_mentor_figure(pose="standing", facing_right=True, with_staff=False, arm_action="raise_forearm", soul_flame=True, seed=181),
        1.16,
    )
    P.paste_lit_subject(
        canvas, mentor, (220, 74),
        ambient_mul=(0.88, 0.84, 0.88),
        key_dir=(0.8, -0.4), key_rgb=(222, 178, 134), key_strength=0.30,
        rim_dir=(0.85, -0.3), rim_rgb=P.SOUL_CYAN, rim_strength=0.36,
        ground_fade_frac=0.20, ground_tint=(32, 28, 30),
    )

    # Finalized `bust_pale_barrow_crows` with tabletop stone pedestal cropped off so ONLY airborne crows appear!
    crow_bp = P.P4_34_STAGED / "brushes" / "pale_dark_endgame_beasts.brush"
    crow_raw, _ = P.load_brush_sprite(crow_bp, P.P4_34_STAGED, "bust_pale_barrow_crows_air")
    crow_t = P.trim_rgba(crow_raw, pad=1)
    # Remove lower 34% stone pedestal disc baked into the battle bust; keep pure flying undead crows!
    crow_flock = P.trim_rgba(crow_t.crop((0, 0, crow_t.width, int(crow_t.height * 0.64))), pad=2)
    # Extract single lead crow from upper-right quadrant for close shoulder perch!
    single_crow = P.trim_rgba(crow_flock.crop((int(crow_flock.width * 0.46), 0, crow_flock.width, int(crow_flock.height * 0.62))), pad=2)
    if single_crow.width < 12:
        single_crow = crow_flock

    crow_main = ImageOps.mirror(P.scale_rgba(single_crow, 2.35))
    P.paste_lit_subject(
        canvas, crow_main, (434, 128),
        ambient_mul=(0.88, 0.90, 0.94),
        key_dir=(-0.7, 0.4), key_rgb=P.SOUL_CYAN, key_strength=0.38,
        rim_dir=(0.6, -0.7), rim_rgb=(224, 184, 138), rim_strength=0.32,
        shadow_alpha=0.22, ground_fade_frac=0.0,
    )

    # Shimmering ancient silver signet ring + dark-crimson wax seal dangling from the perched crow's beak!
    rx, ry = 438, 194
    P.add_radial_glow(canvas, rx, ry, 28, 28, P.SOUL_CYAN, strength=0.44)
    im_r = Image.fromarray(np.clip(canvas, 0, 255).astype(np.uint8), "RGB")
    drr = ImageDraw.Draw(im_r)
    drr.ellipse((rx - 9, ry - 9, rx + 9, ry + 9), outline=(192, 202, 214), width=3)
    drr.ellipse((rx - 7, ry + 9, rx + 7, ry + 23), fill=(138, 30, 28), outline=(64, 14, 14), width=2)
    canvas[:, :, :] = np.asarray(im_r, dtype=np.float32)

    # 4 circling barrow crow flocks silhouetted cleanly against the dusk sky (zero stone pedestals!)
    for cx, cy, sc, ang, mir in [
        (96, 48, 0.84, -10, False),
        (686, 36, 0.96, 8, True),
        (882, 82, 0.72, -6, True),
        (1078, 44, 0.62, 14, False),
    ]:
        c_im = P.scale_rgba(crow_flock, sc)
        if mir:
            c_im = ImageOps.mirror(c_im)
        c_im = c_im.rotate(ang, resample=Image.Resampling.BICUBIC, expand=True)
        P.paste_lit_subject(
            canvas, c_im, (cx, cy),
            ambient_mul=(0.70, 0.70, 0.76), key_dir=(0.0, 1.0), key_rgb=(215, 166, 122), key_strength=0.24,
            shadow_alpha=0.0, ground_fade_frac=0.0,
        )

    P.apply_vignette(canvas, strength=0.34)
    return canvas


def render_19_mentor_desk_pet() -> np.ndarray:
    """#19 《案头打盹的异兽》: Authentic command-tent interior; Mentor writing soul-furnace diagrams while drowsy young wyvern tips inkwell by brazier."""
    # Authentic character-free command-tent/workshop oil backdrop (`camp_loading.jpg` TL crop!)
    canvas = P.grade_backdrop(
        P.load_screen_region("pale_sovereign_camp_loading.jpg", (0.0, 0.0, 0.62, 0.52)),
        mul_rgb=(0.64, 0.60, 0.58), add_rgb=(6, 5, 6), gamma=1.10, blur_px=1.1,
    )

    # Seated authentic Hooded Necromancer Mentor on left-center writing with feather quill
    mentor = P.scale_rgba(
        P.build_mentor_figure(pose="seated", facing_right=True, with_staff=False, arm_action="writing_quill", soul_flame=False, seed=194),
        1.26,
    )
    P.paste_lit_subject(
        canvas, mentor, (152, 48),
        ambient_mul=(0.88, 0.84, 0.84),
        key_dir=(0.85, 0.25), key_rgb=P.FIRE_AMBER, key_strength=0.44,
        rim_dir=(0.9, -0.2), rim_rgb=P.SOUL_CYAN, rim_strength=0.26,
        ground_fade_frac=0.08,
    )

    # Smooth multi-plank weathered oak desk across lower foreground
    P.paint_oak_table(canvas, x_left=44, x_right=1236, y_top=346, y_front=476, rim_col=P.FIRE_AMBER, with_legs=False, seed=195)

    # Unrolled parchment scroll with soul-furnace ritual circles & calligraphy
    P.paint_oil_polygon(
        canvas, [(338, 358), (792, 354), (828, 456), (304, 462)],
        (194, 174, 138), light_dir=(0.4, -0.8), bristle_angle=6.0, relief_amp=3.2, seed=196,
    )
    p_im = Image.fromarray(np.clip(canvas, 0, 255).astype(np.uint8), "RGB")
    dr = ImageDraw.Draw(p_im)
    dr.ellipse((456, 374, 616, 438), outline=(62, 44, 34), width=3)
    dr.ellipse((484, 385, 588, 427), outline=(44, 108, 110), width=2)
    dr.polygon([(536, 378), (578, 422), (494, 422)], outline=(72, 48, 36))
    for ly in range(374, 436, 15):
        dr.line((356, ly, 434, ly), fill=(68, 48, 36), width=2)
    # Tipped-over iron inkwell & glossy spilled black-blue ink puddle across right edge of parchment!
    dr.polygon([(668, 396), (734, 386), (788, 404), (804, 434), (742, 448), (678, 436), (650, 414)], fill=(18, 22, 30))
    dr.arc((680, 396, 776, 432), start=190, end=340, fill=(118, 152, 174), width=2)
    canvas[:, :, :] = np.asarray(p_im, dtype=np.float32)
    P.paint_oil_polygon(canvas, [(636, 370), (678, 366), (684, 396), (640, 400)], (54, 58, 66), relief_amp=3.0, rim_rgb=P.FIRE_AMBER, rim_strength=0.36, seed=198)

    # Drowsy tamed young wyvern (`bust_wild_wyvern_young` — now 100% upright & crisp!) curled asleep beside the brazier!
    wyv_bp = P.P3_STAGED / "brushes" / "pale_wyvern_beasts.brush"
    wyv_im, _ = P.load_brush_sprite(wyv_bp, P.P3_STAGED, "bust_wild_wyvern_young")
    wyv_pet = ImageOps.mirror(P.scale_rgba(P.trim_rgba(wyv_im), 1.82)).rotate(-6, resample=Image.Resampling.BICUBIC, expand=True)
    P.paste_lit_subject(
        canvas, wyv_pet, (764, 166),
        ambient_mul=(0.88, 0.84, 0.80),
        key_dir=(0.85, 0.25), key_rgb=P.FIRE_AMBER, key_strength=0.46,
        rim_dir=(-0.7, -0.4), rim_rgb=P.SOUL_CYAN, rim_strength=0.28,
        shadow_offset=(-8, 12), shadow_alpha=0.55, ground_fade_frac=0.05,
    )

    # Right foreground: glowing iron charcoal brazier + cyan soul-lantern on desk
    P.paint_flame_tongues(canvas, cx=1086, base_y=334, width=64, height=62, soul_mode=False, seed=199, sparks=14)
    P.paint_oil_polygon(
        canvas, [(1022, 332), (1150, 332), (1128, 396), (1044, 396)],
        (48, 44, 46), light_dir=(0.0, -1.0), relief_amp=3.6, rim_rgb=P.FIRE_AMBER, rim_strength=0.44, seed=200,
    )
    P.paint_oil_polygon(canvas, [(602, 274), (644, 274), (650, 348), (596, 348)], (44, 54, 60), relief_amp=3.0, seed=201)
    P.paint_flame_tongues(canvas, cx=623, base_y=336, width=22, height=36, soul_mode=True, seed=202, sparks=5)

    P.apply_vignette(canvas, strength=0.35)
    return canvas


def render_20_mentor_bone_cracks() -> np.ndarray:
    """#20 《龙骨上的应力裂痕》: Moonlit camp after soul-furnace extinguished; Mentor fusing dive-stress cracks on undead_wyvern wing bone."""
    # Clean full-moon night sky (`embers_top` y <= 0.23 = ZERO sleeping soldier!) + quiet camp ground
    sky = P.grade_backdrop(
        P.load_screen_region("pale_sovereign_battle_embers.jpg", (0.0, 0.0, 0.46, 0.23)),
        mul_rgb=(0.80, 0.88, 1.00), add_rgb=(4, 8, 16), gamma=1.04, blur_px=0.8,
    )
    ground = P.grade_backdrop(
        P.load_screen_region("pale_sovereign_battle_moon.jpg", (0.0, 0.78, 1.0, 0.99)),
        mul_rgb=(0.44, 0.50, 0.62), add_rgb=(6, 10, 16), gamma=1.08, blur_px=0.8,
    )
    canvas = P.blend_horizon_strata(sky, ground, y_split=0.52, feather=0.16, wave_seed=20)

    # Extinguished cold iron soul-furnace brazier & camp tent on far left
    paint_tent_smooth(canvas, 118, 344, 230, 128, cloth_rgb=(46, 44, 50), seed=202)
    P.paint_oil_polygon(
        canvas, [(76, 362), (186, 362), (170, 434), (94, 434)],
        (42, 48, 56), relief_amp=3.4, rim_rgb=P.MOON_ICE, rim_strength=0.24, seed=203,
    )

    # Massive lowered spread skeletal wing & body of `undead_wyvern` resting grounded in camp!
    u_wyv = P.build_flying_mount_composite("undead_wyvern", airborne=True, facing_right=False)
    u_wyv_sc = P.scale_rgba(u_wyv, 1.22).rotate(-10, resample=Image.Resampling.BICUBIC, expand=True)
    P.paste_lit_subject(
        canvas, u_wyv_sc, (510, 74),
        ambient_mul=(0.86, 0.90, 0.98),
        key_dir=(-0.75, -0.45), key_rgb=P.SOUL_CYAN, key_strength=0.42,
        rim_dir=(0.5, -0.8), rim_rgb=P.MOON_ICE, rim_strength=0.35,
        ground_fade_frac=0.18, ground_tint=(28, 34, 44),
    )

    # Hairline dive-stress fractures glowing with cyan soul-fire along the skeletal wing-bone spar!
    im_tmp = Image.fromarray(np.clip(canvas, 0, 255).astype(np.uint8), "RGB")
    dr = ImageDraw.Draw(im_tmp)
    crack_pts = [(574, 252), (606, 240), (638, 250), (672, 232), (704, 240)]
    dr.line(crack_pts, fill=(28, 24, 22), width=5)
    dr.line(crack_pts, fill=(148, 250, 242), width=2)
    dr.line([(606, 240), (620, 220)], fill=(148, 250, 242), width=2)
    dr.line([(638, 250), (654, 270)], fill=(148, 250, 242), width=2)
    canvas[:, :, :] = np.asarray(im_tmp, dtype=np.float32)
    P.add_radial_glow(canvas, 604, 246, 68, 46, P.SOUL_CYAN, strength=0.52)

    # Authentic Hooded Necromancer Mentor reaching fingertips with cyan soul-fire onto the cracked wing bone!
    mentor = P.scale_rgba(
        P.build_mentor_figure(pose="standing", facing_right=True, with_staff=False, arm_action="reach_forward", soul_flame=True, seed=204),
        1.18,
    )
    P.paste_lit_subject(
        canvas, mentor, (226, 76),
        ambient_mul=(0.82, 0.86, 0.94),
        key_dir=(0.85, -0.25), key_rgb=P.SOUL_CYAN, key_strength=0.44,
        rim_dir=(-0.6, -0.7), rim_rgb=P.MOON_ICE, rim_strength=0.28,
        ground_fade_frac=0.18, ground_tint=(26, 32, 40),
    )

    # Foreground wooden tool crate with coiled iron binding wire & smithing pliers
    P.paint_oak_table(canvas, x_left=420, x_right=630, y_top=398, y_front=488, rim_col=P.SOUL_CYAN, with_legs=False, seed=205)
    im_t2 = Image.fromarray(np.clip(canvas, 0, 255).astype(np.uint8), "RGB")
    dr2 = ImageDraw.Draw(im_t2)
    dr2.ellipse((456, 406, 526, 434), outline=(154, 168, 182), width=4)
    dr2.ellipse((464, 410, 518, 430), outline=(118, 132, 146), width=3)
    dr2.line((548, 432, 608, 412), fill=(138, 146, 158), width=5)
    dr2.line((550, 416, 606, 434), fill=(120, 128, 140), width=5)
    canvas[:, :, :] = np.asarray(im_t2, dtype=np.float32)

    P.apply_vignette(canvas, strength=0.34)
    return canvas


def render_21_mentor_sky_gaze() -> np.ndarray:
    """#21 《俯瞰群山的一瞥》: Mentor mounted aloft on spread-wing dread_gryphon gazing down at winding pale bone column & distant castle lights."""
    # Pure high-altitude alpine mountain peaks (`snowbound_TL` y <= 0.28 = 0% close-up campfire people!) + deep misty gorge floor
    peaks = P.grade_backdrop(
        P.load_screen_region("pale_sovereign_battle_snowbound.jpg", (0.04, 0.0, 0.66, 0.28)),
        mul_rgb=(0.82, 0.88, 0.98), add_rgb=(4, 8, 16), gamma=1.04, blur_px=0.7,
    )
    valley = P.grade_backdrop(
        P.load_screen_region("pale_sovereign_battle_moon.jpg", (0.0, 0.79, 1.0, 0.99)),
        mul_rgb=(0.36, 0.44, 0.58), add_rgb=(6, 10, 18), gamma=1.12, blur_px=1.0,
    )
    canvas = P.blend_horizon_strata(peaks, valley, y_split=0.54, feather=0.22, wave_seed=21)

    # Dark rocky mountain spur on far right crag grounding the distant human castle silhouette naturally!
    P.paint_oil_polygon(
        canvas,
        [(945, 340), (1035, 224), (1185, 220), (1280, 268), (1280, 410), (920, 410)],
        (34, 42, 56), light_dir=(-0.6, -0.7), relief_amp=3.6, rim_rgb=P.MOON_ICE, rim_strength=0.18, alpha=0.88, seed=210,
    )
    P.paint_oil_polygon(
        canvas,
        [(1060, 228), (1066, 188), (1088, 188), (1096, 172), (1116, 172), (1122, 192), (1152, 196), (1158, 230)],
        (26, 32, 44), relief_amp=2.4, seed=212,
    )
    for lx, ly in [(1078, 206), (1104, 190), (1112, 208), (1138, 210), (1092, 212)]:
        P.add_radial_glow(canvas, lx, ly, 8, 6, P.FIRE_AMBER, strength=0.70)

    # Winding Pale Legion bone-column & faint soul-fire pinpricks deep in the misty valley floor!
    im_v = Image.fromarray(np.clip(canvas, 0, 255).astype(np.uint8), "RGB")
    drv = ImageDraw.Draw(im_v, "RGBA")
    road_pts = []
    for i in range(48):
        t = i / 47.0
        ry = 316 + t * 182
        rx = 765 + math.sin(t * 6.2) * (36 + 44 * t) + t * 52
        road_pts.append((rx, ry))
        r = 1.3 + t * 1.9
        drv.ellipse((rx - r * 1.3, ry - r, rx + r * 1.3, ry + r), fill=(182, 196, 210, int(85 + 85 * t)))
    canvas[:, :, :] = np.asarray(im_v, dtype=np.float32)
    for rx, ry in road_pts[::7]:
        P.add_radial_glow(canvas, rx, ry, 13, 8, P.SOUL_CYAN, strength=0.34)

    # High-altitude cloud mist bank lower-left
    P.add_radial_glow(canvas, 320, 456, 360, 110, (132, 154, 182), strength=0.26)

    # Foreground left-center soaring aloft: Authentic Hooded Mentor seated snugly in `dread_gryphon` saddle!
    rider = P.scale_rgba(
        P.build_mentor_figure(pose="mounted", facing_right=True, with_staff=True, arm_action="calm", soul_flame=False, seed=213),
        0.50,
    )
    mount_aloft = P.build_flying_mount_composite("dread_gryphon", airborne=True, facing_right=True, rider_rgba=rider)
    mount_sc = P.scale_rgba(mount_aloft, 1.12)
    P.paste_lit_subject(
        canvas, mount_sc, (82, 26),
        ambient_mul=(0.88, 0.92, 0.98),
        key_dir=(0.75, -0.55), key_rgb=P.MOON_ICE, key_strength=0.34,
        rim_dir=(0.85, 0.25), rim_rgb=P.SOUL_CYAN, rim_strength=0.34,
        shadow_alpha=0.0, ground_fade_frac=0.0,
    )

    P.apply_vignette(canvas, strength=0.33)
    return canvas


def render_22_mentor_holy_stare() -> np.ndarray:
    """#22 《圣兽的凝视》: Consecrated sanctum_gryphon (banner_91 strap) + sanctum_pegasus (no horn!) glaring nose-to-hood at Mentor."""
    # Dusk camp forest & real oil tents (`snowbound_TL` graded to autumn dusk!) + camp dirt ground
    camp_top = P.grade_backdrop(
        P.load_screen_region("pale_sovereign_battle_snowbound.jpg", (0.04, 0.08, 0.65, 0.50)),
        mul_rgb=(0.76, 0.72, 0.66), add_rgb=(8, 7, 6), gamma=1.08, blur_px=0.9,
    )
    ground = P.grade_backdrop(
        P.load_screen_region("pale_sovereign_battle_dunes.jpg", (0.0, 0.74, 1.0, 0.98)),
        mul_rgb=(0.46, 0.44, 0.42), add_rgb=(8, 8, 8), gamma=1.10, blur_px=0.9,
    )
    canvas = P.blend_horizon_strata(camp_top, ground, y_split=0.58, feather=0.16, wave_seed=22)

    # Timber horse-line picket posts & rail
    for px in [695, 980, 1210]:
        P.paint_oil_polygon(canvas, [(px - 9, 278), (px + 9, 278), (px + 11, 452), (px - 10, 452)], (68, 48, 34), relief_amp=3.4, seed=222 + px)
    P.paint_oil_polygon(canvas, [(690, 322), (1215, 318), (1215, 334), (690, 338)], (78, 56, 40), relief_amp=3.0, seed=223)

    # Nervous living squire on far left + consecrated `sanctum_pegasus` (clean forehead, NO horn!) tethered on far right!
    squire = P.scale_rgba(P.build_humanoid_actor("mercenary", variant=2, facing_right=True, drape_skirt=True), 0.88)
    P.paste_lit_subject(
        canvas, squire, (56, 206),
        ambient_mul=(0.78, 0.76, 0.78), key_dir=(0.8, -0.4), key_rgb=P.SANCTUM_IVORY, key_strength=0.25,
        ground_fade_frac=0.26, ground_tint=(36, 32, 30),
    )

    s_peg = P.build_flying_mount_composite("sanctum_pegasus", airborne=False, facing_right=False)
    s_peg_sc = P.scale_rgba(s_peg, 0.86)
    P.paste_lit_subject(
        canvas, s_peg_sc, (946, 212),
        ambient_mul=(0.88, 0.86, 0.84), key_dir=(-0.7, -0.5), key_rgb=(246, 224, 178), key_strength=0.28,
        ground_fade_frac=0.18, ground_tint=(38, 34, 32),
    )

    # Left-center foreground: Authentic Hooded Necromancer Mentor in tense standoff, chill necrotic mist beneath sleeve!
    mentor = P.scale_rgba(
        P.build_mentor_figure(pose="standing", facing_right=True, with_staff=True, arm_action="calm", soul_flame=False, seed=224),
        1.18,
    )
    P.paste_lit_subject(
        canvas, mentor, (226, 72),
        ambient_mul=(0.86, 0.84, 0.88),
        key_dir=(0.85, -0.25), key_rgb=(244, 218, 162), key_strength=0.34,
        rim_dir=(-0.7, -0.4), rim_rgb=P.SOUL_CYAN, rim_strength=0.26,
        ground_fade_frac=0.18, ground_tint=(32, 28, 30),
    )
    P.add_radial_glow(canvas, 444, 348, 82, 46, (54, 138, 146), strength=0.34)

    # Right-center foreground: Consecrated `sanctum_gryphon` grounded at picket line with wings taut & raised in warning!
    s_gryph = P.build_flying_mount_composite("sanctum_gryphon", airborne=True, facing_right=False)
    s_gryph_sc = P.scale_rgba(s_gryph, 1.06)
    P.add_radial_glow(canvas, 738, 256, 160, 130, (238, 206, 138), strength=0.26)
    P.paste_lit_subject(
        canvas, s_gryph_sc, (544, 88),
        ambient_mul=(0.92, 0.90, 0.88),
        key_dir=(-0.75, -0.45), key_rgb=(252, 232, 186), key_strength=0.30,
        rim_dir=(0.7, -0.6), rim_rgb=P.SANCTUM_GOLD, rim_strength=0.28,
        ground_fade_frac=0.18, ground_tint=(38, 34, 32),
    )

    P.apply_vignette(canvas, strength=0.34)
    return canvas
