"""
Polished narrative oil scene builders for Flight System P5 Event Banners Shard 2 — Part B (#23-#29).
Uses 100% verified character-free 2K oil sky/terrain/interior crops, authentic multi-layer BB busts
(zero stick legs, real `bust_helmet_63` + `bust_body_74` Necromancer Mentor, real `bust_body_69` + `bust_helmet_66`
Soulbound Ancient Legionnaire), and fixed OpenGL UVs.
"""

from __future__ import annotations

import math

import numpy as np
from PIL import Image, ImageDraw

import p5_shard2_painter as P
from p5_shard2_scenes_a import paint_tent_smooth


def render_23_mentor_nightmare_hooves() -> np.ndarray:
    """#23 《梦魇兽的冷焰蹄印》: Nightmare scorching cold-blue hoof rings in dry grass; Mentor kneeling with tongs & soul-fire re-shoeing."""
    # Clean full moon + gnarled tree night sky (`embers_top` y <= 0.23) + dry winter grass (`moon_bot`)
    sky = P.grade_backdrop(
        P.load_screen_region("pale_sovereign_battle_embers.jpg", (0.0, 0.0, 0.46, 0.23)),
        mul_rgb=(0.76, 0.84, 0.98), add_rgb=(4, 8, 16), gamma=1.05, blur_px=0.8,
    )
    grass = P.grade_backdrop(
        P.load_screen_region("pale_sovereign_battle_moon.jpg", (0.0, 0.78, 1.0, 0.99)),
        mul_rgb=(0.46, 0.48, 0.54), add_rgb=(6, 8, 12), gamma=1.08, blur_px=0.8,
    )
    canvas = P.blend_horizon_strata(sky, grass, y_split=0.50, feather=0.16, wave_seed=23)

    # Distant camp tent & hesitant living mercenary keeping back on far left
    paint_tent_smooth(canvas, 122, 332, 220, 114, cloth_rgb=(50, 44, 42), seed=230)
    far_bro = P.scale_rgba(P.build_humanoid_actor("mercenary", variant=4, facing_right=True, drape_skirt=True), 0.66)
    P.paste_lit_subject(
        canvas, far_bro, (52, 224),
        ambient_mul=(0.66, 0.70, 0.78), key_dir=(0.8, 0.2), key_rgb=P.SOUL_CYAN, key_strength=0.24,
        ground_fade_frac=0.28, ground_tint=(28, 30, 36),
    )

    # Charred black hoofprint rings glowing with cold-blue soul-embers on dry wasteland grass!
    im_h = Image.fromarray(np.clip(canvas, 0, 255).astype(np.uint8), "RGB")
    drh = ImageDraw.Draw(im_h)
    hoof_rings = [(675, 442, 34, 15), (788, 458, 38, 16), (892, 438, 36, 15), (1012, 454, 38, 16)]
    for hx, hy, rx, ry in hoof_rings:
        drh.ellipse((hx - rx - 8, hy - ry - 4, hx + rx + 8, hy + ry + 4), fill=(14, 15, 18))
        drh.arc((hx - rx, hy - ry, hx + rx, hy + ry), start=20, end=330, fill=(96, 236, 230), width=4)
    canvas[:, :, :] = np.asarray(im_h, dtype=np.float32)
    for hx, hy, rx, _ in hoof_rings:
        P.add_radial_glow(canvas, hx, hy, rx * 1.9, 26, P.SOUL_CYAN, strength=0.46)

    # Right-center: Finalized 1024px HD `nightmare` (`master_nightmare_v4.png`)
    nm = P.resize_premult(P.load_master_v4_rgba("master_nightmare_v4.png", mirror_x=True), (446, 364))
    P.paste_lit_subject(
        canvas, nm, (662, 78),
        ambient_mul=(0.82, 0.88, 0.96),
        key_dir=(-0.8, 0.35), key_rgb=P.SOUL_CYAN, key_strength=0.42,
        rim_dir=(0.6, -0.7), rim_rgb=P.MOON_ICE, rim_strength=0.30,
        ground_fade_frac=0.12, ground_tint=(26, 30, 38),
    )
    P.paint_flame_tongues(canvas, cx=755, base_y=424, width=44, height=42, soul_mode=True, seed=232, sparks=9)

    # Left-center foreground: Kneeling authentic Hooded Mentor holding smithing tongs & tempering warped horseshoe!
    mentor = P.scale_rgba(
        P.build_mentor_figure(pose="kneeling", facing_right=True, with_staff=False, arm_action="kneel_tongs", soul_flame=False, seed=233),
        1.16,
    )
    P.paste_lit_subject(
        canvas, mentor, (218, 126),
        ambient_mul=(0.82, 0.86, 0.94),
        key_dir=(0.85, 0.25), key_rgb=P.SOUL_CYAN, key_strength=0.46,
        rim_dir=(-0.6, -0.6), rim_rgb=P.MOON_ICE, rim_strength=0.26,
        ground_fade_frac=0.20, ground_tint=(24, 28, 34),
    )

    # Portable iron anvil block & glowing cyan-hot warped horseshoe held in Mentor's tongs!
    P.paint_oil_polygon(
        canvas,
        [(516, 398), (618, 396), (630, 434), (604, 438), (610, 484), (528, 486), (534, 438), (508, 432)],
        (56, 62, 70), light_dir=(0.0, -1.0), relief_amp=3.4, rim_rgb=P.SOUL_CYAN, rim_strength=0.42, seed=234,
    )
    P.paint_flame_tongues(canvas, cx=568, base_y=396, width=40, height=50, soul_mode=True, seed=235, sparks=12)
    im_s = Image.fromarray(np.clip(canvas, 0, 255).astype(np.uint8), "RGB")
    drs = ImageDraw.Draw(im_s)
    drs.line((448, 366, 554, 390), fill=(96, 104, 114), width=5)
    drs.line((450, 378, 554, 394), fill=(76, 84, 94), width=5)
    drs.arc((544, 380, 594, 406), start=15, end=295, fill=(212, 252, 248), width=5)
    canvas[:, :, :] = np.asarray(im_s, dtype=np.float32)

    P.apply_vignette(canvas, strength=0.34)
    return canvas


def render_24_mentor_wolfking_howl() -> np.ndarray:
    """#24 《冥府狼王的孤嚎》: Northern snow-pine full moon outside command tent; massive hellwolf_king locked in battle of wills with Mentor's soul-chains."""
    # Clean full moon (`moon_TL` y <= 0.23, mirrored to upper-right) + snowbound pines (`snowbound_TL`) + pure snowdrifts
    sky = P.grade_backdrop(
        P.load_screen_region("pale_sovereign_battle_moon.jpg", (0.0, 0.0, 0.45, 0.23), mirror_x=True),
        mul_rgb=(0.84, 0.92, 1.02), add_rgb=(4, 8, 16), gamma=1.04, blur_px=0.8,
    )
    pines = P.grade_backdrop(
        P.load_screen_region("pale_sovereign_battle_snowbound.jpg", (0.0, 0.04, 0.65, 0.50)),
        mul_rgb=(0.56, 0.64, 0.78), add_rgb=(6, 10, 18), gamma=1.08, blur_px=0.9,
    )
    snow = P.grade_backdrop(
        P.load_screen_region("pale_sovereign_battle_snowbound.jpg", (0.0, 0.58, 0.38, 0.98)),
        mul_rgb=(0.60, 0.68, 0.82), add_rgb=(6, 10, 18), gamma=1.06, blur_px=0.8,
    )
    top_mix = P.blend_horizon_strata(sky, pines, y_split=0.36, feather=0.18, wave_seed=240)
    canvas = P.blend_horizon_strata(top_mix, snow, y_split=0.64, feather=0.16, wave_seed=24)

    # Left side: Mentor's heavy dark command tent with warm interior slit
    paint_tent_smooth(canvas, 134, 404, 350, 224, cloth_rgb=(42, 36, 44), seed=242)
    P.add_radial_glow(canvas, 128, 344, 42, 62, P.FIRE_AMBER, strength=0.34)

    # Left-center: Authentic Hooded Necromancer Mentor extending gauntlet with spectral soul-chains!
    mentor = P.scale_rgba(
        P.build_mentor_figure(pose="standing", facing_right=True, with_staff=False, arm_action="reach_forward", soul_flame=True, seed=243),
        1.18,
    )
    P.paste_lit_subject(
        canvas, mentor, (206, 78),
        ambient_mul=(0.82, 0.88, 0.96),
        key_dir=(0.85, -0.35), key_rgb=P.SOUL_CYAN, key_strength=0.40,
        rim_dir=(0.7, -0.7), rim_rgb=P.MOON_ICE, rim_strength=0.32,
        ground_fade_frac=0.20, ground_tint=(48, 56, 72),
    )

    # Right-center on moonlit snowbank: Massive `hellwolf_king` crouched tense facing left against the Mentor!
    wk = P.scale_rgba(P.load_cavalry_comp("mount_hellwolf_king.png", mirror_x=True), 2.38)
    P.paste_lit_subject(
        canvas, wk, (648, 124),
        ambient_mul=(0.84, 0.90, 0.98),
        key_dir=(-0.85, -0.25), key_rgb=P.SOUL_CYAN, key_strength=0.42,
        rim_dir=(0.6, -0.75), rim_rgb=P.MOON_ICE, rim_strength=0.38,
        ground_fade_frac=0.14, ground_tint=(52, 60, 76),
    )

    # Taut spectral cyan soul-chains arcing between Mentor's outstretched hand and Wolf King's neck!
    im_c = Image.fromarray(np.clip(canvas, 0, 255).astype(np.uint8), "RGB")
    drc = ImageDraw.Draw(im_c)
    for off_y, sag in [(0, 22), (12, 36)]:
        pts_chain = []
        for i in range(19):
            t = i / 18.0
            cx = 516 + t * (742 - 516)
            cy = (244 + off_y) * (1 - t) + (266 + off_y) * t + math.sin(t * math.pi) * sag
            pts_chain.append((cx, cy))
        drc.line(pts_chain, fill=(58, 188, 192), width=5)
        for lx, ly in pts_chain[::2]:
            drc.ellipse((lx - 5, ly - 3, lx + 5, ly + 3), outline=(196, 252, 248), width=2)
    canvas[:, :, :] = np.asarray(im_c, dtype=np.float32)
    P.add_radial_glow(canvas, 632, 272, 125, 42, P.SOUL_CYAN, strength=0.42)
    P.add_radial_glow(canvas, 682, 252, 48, 32, (190, 224, 238), strength=0.34)

    # Foreground snowbank drift grounding feet & paws cleanly
    P.paint_oil_polygon(
        canvas,
        [(0, 456), (310, 440), (690, 452), (980, 434), (1280, 456), (1280, 512), (0, 512)],
        (56, 66, 82), light_dir=(0.4, -0.9), bristle_angle=10.0, relief_amp=3.8,
        rim_rgb=P.MOON_ICE, rim_strength=0.28, outline_alpha=0.0, alpha=0.86, feather_px=4.0, seed=245,
    )
    P.apply_vignette(canvas, strength=0.33)
    return canvas


def render_25_mentor_serpent_obelisk() -> np.ndarray:
    """#25 《鎏金墓蛇的旧碑铭》: Half-buried desert obelisk; gilded_necroserpent (gliding hood!) touching runes with tongue as Mentor & historian decipher."""
    # Character-free warm desert dusk clouds & ruined masonry (`smoke_top` warm-graded) + pure desert dunes (`dunes_bot`)
    sky = P.grade_backdrop(
        P.load_screen_region("pale_sovereign_battle_smoke.jpg", (0.0, 0.0, 1.0, 0.36), mirror_x=True),
        mul_rgb=(0.94, 0.80, 0.66), add_rgb=(12, 8, 4), gamma=1.06, blur_px=0.9,
    )
    sand = P.grade_backdrop(
        P.load_screen_region("pale_sovereign_battle_dunes.jpg", (0.0, 0.74, 1.0, 0.98), mirror_x=True),
        mul_rgb=(0.74, 0.64, 0.52), add_rgb=(8, 6, 4), gamma=1.08, blur_px=0.8,
    )
    canvas = P.blend_horizon_strata(sky, sand, y_split=0.52, feather=0.16, wave_seed=25)

    # Living historian brother behind Mentor on far left (framed naturally behind sand dune, NO stick legs!)
    hist = P.scale_rgba(P.build_humanoid_actor("mercenary", variant=3, facing_right=True, drape_skirt=True), 0.92)
    P.paste_lit_subject(
        canvas, hist, (74, 198),
        ambient_mul=(0.86, 0.80, 0.72), key_dir=(0.8, -0.4), key_rgb=(236, 192, 130), key_strength=0.30,
        ground_fade_frac=0.28, ground_tint=(64, 52, 40),
    )

    # Center half-buried Ancient Empire carved sandstone obelisk (smooth carved masonry, no hair noise!)
    P.paint_oil_polygon(
        canvas,
        [(548, 456), (578, 104), (624, 48), (674, 110), (694, 460)],
        (118, 102, 82), light_dir=(-0.6, -0.6), bristle_angle=84.0, relief_amp=4.0,
        rim_rgb=(228, 188, 118), rim_strength=0.34, seed=251,
    )
    P.paint_oil_polygon(
        canvas, [(624, 48), (674, 110), (694, 460), (636, 458), (624, 108)],
        (76, 66, 54), bristle_angle=86.0, relief_amp=3.4, seed=252,
    )
    im_r = Image.fromarray(np.clip(canvas, 0, 255).astype(np.uint8), "RGB")
    drr = ImageDraw.Draw(im_r)
    for ry in range(138, 382, 28):
        col = (126, 238, 228) if (ry // 28) % 2 == 0 else (238, 196, 102)
        drr.line((592, ry, 616, ry + 4), fill=col, width=3)
        drr.line((604, ry - 6, 602, ry + 12), fill=col, width=2)
        drr.rectangle((586, ry + 8, 595, ry + 16), outline=col, width=2)
    canvas[:, :, :] = np.asarray(im_r, dtype=np.float32)
    P.add_radial_glow(canvas, 608, 248, 65, 115, (148, 224, 198), strength=0.38)

    # Left-center: Authentic Hooded Necromancer Mentor deciphering the obelisk runes!
    mentor = P.scale_rgba(
        P.build_mentor_figure(pose="standing", facing_right=True, with_staff=True, arm_action="reach_forward", soul_flame=False, seed=253),
        1.16,
    )
    P.paste_lit_subject(
        canvas, mentor, (218, 76),
        ambient_mul=(0.88, 0.82, 0.78),
        key_dir=(0.85, -0.3), key_rgb=(228, 198, 136), key_strength=0.34,
        rim_dir=(0.9, 0.0), rim_rgb=P.SOUL_CYAN, rim_strength=0.30,
        ground_fade_frac=0.20, ground_tint=(60, 48, 38),
    )

    # Right-center: Finalized 1024px HD `gilded_necroserpent` (single forward-gliding hood facing left toward obelisk!)
    serp = P.resize_premult(P.load_master_v4_rgba("master_gilded_necroserpent_v4.png", mirror_x=True), (442, 366))
    P.paste_lit_subject(
        canvas, serp, (664, 106),
        ambient_mul=(0.90, 0.86, 0.80),
        key_dir=(-0.85, -0.25), key_rgb=(236, 198, 122), key_strength=0.36,
        rim_dir=(-0.9, 0.1), rim_rgb=P.SOUL_CYAN, rim_strength=0.34,
        ground_fade_frac=0.11, ground_tint=(60, 48, 38),
    )
    # Forked serpent tongue touching the glowing rune groove!
    im_t = Image.fromarray(np.clip(canvas, 0, 255).astype(np.uint8), "RGB")
    drt = ImageDraw.Draw(im_t)
    drt.line([(692, 232), (634, 236)], fill=(198, 74, 82), width=3)
    drt.line([(634, 236), (616, 229)], fill=(216, 96, 104), width=2)
    drt.line([(634, 236), (616, 243)], fill=(216, 96, 104), width=2)
    canvas[:, :, :] = np.asarray(im_t, dtype=np.float32)

    # Foreground sand dune burying base of obelisk, historian & serpent cleanly
    P.paint_oil_polygon(
        canvas,
        [(0, 444), (240, 434), (620, 428), (940, 454), (1280, 464), (1280, 512), (0, 512)],
        (72, 58, 44), bristle_angle=8.0, relief_amp=3.8, outline_alpha=0.0, alpha=0.88, feather_px=4.5, seed=255,
    )
    P.apply_vignette(canvas, strength=0.34)
    return canvas


def render_26_mentor_boar_cellar() -> np.ndarray:
    """#26 《铁鬃尸猪的泥坑战利品》: Muddy ironmane_rotten_boar smashing collapsed stone cellar wall with armored skeleton & orc trophies before Mentor."""
    # Character-free ruined stone archway masonry (`smoke_top` mossy-swamp graded!) + muddy swamp ground
    ruin_sky = P.grade_backdrop(
        P.load_screen_region("pale_sovereign_battle_smoke.jpg", (0.0, 0.0, 1.0, 0.38)),
        mul_rgb=(0.68, 0.76, 0.70), add_rgb=(4, 8, 6), gamma=1.08, blur_px=0.8,
    )
    mud = P.grade_backdrop(
        P.load_screen_region("pale_sovereign_battle_moon.jpg", (0.0, 0.78, 1.0, 0.99)),
        mul_rgb=(0.38, 0.38, 0.32), add_rgb=(8, 8, 6), gamma=1.10, blur_px=0.8,
    )
    canvas = P.blend_horizon_strata(ruin_sky, mud, y_split=0.56, feather=0.16, wave_seed=26)

    # Collapsed multi-block mossy stone cellar wall & dark breached cellar opening on left-center!
    P.paint_oil_polygon(canvas, [(44, 426), (56, 152), (206, 132), (378, 178), (394, 428)], (62, 66, 58), relief_amp=4.2, seed=260)
    # Stone course mortar lines for authentic masonry look
    im_m = Image.fromarray(np.clip(canvas, 0, 255).astype(np.uint8), "RGB")
    drm = ImageDraw.Draw(im_m)
    for my in range(175, 410, 34):
        drm.line((54, my, 386, my + 4), fill=(32, 34, 30), width=3)
        for mx in range(86 + (my % 2) * 32, 365, 68):
            drm.line((mx, my, mx - 2, my + 34), fill=(32, 34, 30), width=3)
    canvas[:, :, :] = np.asarray(im_m, dtype=np.float32)
    P.paint_oil_polygon(canvas, [(122, 424), (136, 212), (274, 204), (328, 268), (344, 426)], (16, 18, 16), relief_amp=2.2, seed=261)
    for bx, by, bw, bh in [(88, 422, 46, 28), (354, 408, 52, 30), (420, 430, 46, 26)]:
        P.paint_oil_polygon(canvas, [(bx, by), (bx + bw * 0.2, by - bh), (bx + bw, by - bh * 0.8), (bx + bw * 0.9, by + 6)], (70, 74, 66), relief_amp=3.4, seed=262 + bx)

    # Living boar-rider mercenary on far right (no stick legs!)
    rider_bro = P.scale_rgba(P.build_humanoid_actor("mercenary", variant=0, facing_right=False, drape_skirt=True), 0.94)
    P.paste_lit_subject(
        canvas, rider_bro, (1034, 198),
        ambient_mul=(0.80, 0.82, 0.78), key_dir=(-0.8, -0.3), key_rgb=P.SOUL_CYAN, key_strength=0.28,
        ground_fade_frac=0.26, ground_tint=(32, 32, 26),
    )

    # Bursting from the cellar mud pit: `ironmane_rotten_boar`!
    boar = P.scale_rgba(P.load_cavalry_comp("mount_ironmane_rotten_boar.png", mirror_x=False), 2.38)
    P.paste_lit_subject(
        canvas, boar, (186, 144),
        ambient_mul=(0.86, 0.86, 0.82),
        key_dir=(0.85, -0.35), key_rgb=P.SOUL_CYAN, key_strength=0.36,
        rim_dir=(-0.6, -0.7), rim_rgb=(176, 186, 168), rim_strength=0.26,
        ground_fade_frac=0.13, ground_tint=(34, 30, 24),
    )

    # Unearthed old iron-armored skeleton remains (now 100% crisp with fixed OpenGL UVs!) & orc cleaver trophy in the mud!
    dead_sk = P.scale_rgba(P.build_humanoid_actor("skeleton", variant=2, facing_right=True, drape_skirt=False), 0.82)
    dead_sk = dead_sk.rotate(-64, resample=Image.Resampling.BICUBIC, expand=True)
    P.paste_lit_subject(
        canvas, dead_sk, (486, 308),
        ambient_mul=(0.78, 0.78, 0.74), key_dir=(0.6, -0.7), key_rgb=P.SOUL_CYAN, key_strength=0.38,
        ground_fade_frac=0.22, ground_tint=(34, 30, 24),
    )
    P.paint_oil_polygon(
        canvas, [(622, 434), (684, 380), (706, 394), (642, 446)],
        (114, 118, 120), bristle_angle=-40.0, relief_amp=3.4, rim_rgb=P.SOUL_CYAN, rim_strength=0.35, seed=265,
    )

    # Right-center: Authentic Hooded Necromancer Mentor inspecting the unearthed remains with soul-flame & staff!
    mentor = P.scale_rgba(
        P.build_mentor_figure(pose="standing", facing_right=False, with_staff=True, arm_action="reach_forward", soul_flame=True, seed=266),
        1.16,
    )
    P.paste_lit_subject(
        canvas, mentor, (696, 74),
        ambient_mul=(0.86, 0.88, 0.86),
        key_dir=(-0.85, -0.25), key_rgb=P.SOUL_CYAN, key_strength=0.40,
        rim_dir=(0.6, -0.6), rim_rgb=(176, 188, 178), rim_strength=0.24,
        ground_fade_frac=0.20, ground_tint=(32, 30, 24),
    )

    P.apply_vignette(canvas, strength=0.34)
    return canvas


def render_27_mentor_soulbound_ink() -> np.ndarray:
    """#27 《认出旧主笔迹的锁魂者》: Authentic tent table with journal; armored PaleSoulbound Ancient Legionnaire transfixed by crossed-out regiment name."""
    # Authentic character-free command-tent interior (`camp_loading.jpg` mirrored & cool-graded!)
    canvas = P.grade_backdrop(
        P.load_screen_region("pale_sovereign_camp_loading.jpg", (0.0, 0.0, 0.62, 0.52), mirror_x=True),
        mul_rgb=(0.56, 0.54, 0.58), add_rgb=(6, 6, 8), gamma=1.12, blur_px=1.2,
    )

    # Left: Seated authentic Hooded Necromancer Mentor beside the journal
    mentor = P.scale_rgba(
        P.build_mentor_figure(pose="seated", facing_right=True, with_staff=False, arm_action="calm", soul_flame=False, seed=272),
        1.26,
    )
    P.paste_lit_subject(
        canvas, mentor, (158, 52),
        ambient_mul=(0.86, 0.82, 0.84),
        key_dir=(0.85, 0.30), key_rgb=P.FIRE_AMBER, key_strength=0.46,
        rim_dir=(0.8, -0.3), rim_rgb=P.SOUL_CYAN, rim_strength=0.26,
        ground_fade_frac=0.08,
    )

    # Right-center standing rigidly transfixed beside the table: `PaleSoulbound` (`bust_body_69` + `bust_helmet_66` + `pale_necropolis_knight`)!
    sb = P.scale_rgba(P.build_humanoid_actor("soulbound", variant=0, facing_right=False, drape_skirt=False), 1.48)
    P.paste_lit_subject(
        canvas, sb, (754, 52),
        ambient_mul=(0.86, 0.88, 0.92),
        key_dir=(-0.75, 0.45), key_rgb=P.FIRE_AMBER, key_strength=0.42,
        rim_dir=(-0.6, -0.5), rim_rgb=P.SOUL_CYAN, rim_strength=0.40,
        ground_fade_frac=0.06,
    )
    # Subtle iron soul-shackle chain links across chest & cyan eye glow toward the journal page!
    P.add_radial_glow(canvas, 868, 152, 28, 20, P.SOUL_CYAN, strength=0.52)

    # Smooth multi-plank weathered oak field table across lower foreground
    P.paint_oak_table(canvas, x_left=44, x_right=1236, y_top=352, y_front=480, rim_col=P.FIRE_AMBER, with_legs=False, seed=273)

    # Open weathered leather-bound early journal with faded handwriting & crossed-out ancient regiment name!
    P.paint_oil_polygon(canvas, [(426, 362), (802, 358), (830, 458), (398, 462)], (60, 38, 26), relief_amp=3.0, seed=274)
    P.paint_oil_polygon(canvas, [(440, 366), (610, 366), (606, 450), (416, 452)], (196, 176, 140), relief_amp=3.0, seed=275)
    P.paint_oil_polygon(canvas, [(614, 366), (786, 364), (810, 450), (614, 450)], (190, 170, 134), relief_amp=3.0, seed=276)

    im_j = Image.fromarray(np.clip(canvas, 0, 255).astype(np.uint8), "RGB")
    drj = ImageDraw.Draw(im_j)
    for ly in range(380, 434, 11):
        drj.line((454, ly, 588, ly), fill=(68, 50, 38), width=2)
        drj.line((630, ly, 764, ly), fill=(68, 50, 38), width=2)
    drj.rectangle((684, 418, 780, 438), outline=(92, 34, 28), width=2)
    drj.line((678, 428, 786, 426), fill=(26, 18, 16), width=4)
    drj.line((682, 435, 782, 421), fill=(128, 28, 24), width=3)
    canvas[:, :, :] = np.asarray(im_j, dtype=np.float32)

    # Tallow candle illuminating the journal & faces
    P.paint_oil_polygon(canvas, [(594, 288), (616, 288), (620, 354), (590, 354)], (198, 184, 152), relief_amp=2.6, seed=277)
    P.paint_flame_tongues(canvas, cx=605, base_y=288, width=26, height=44, soul_mode=False, seed=278, sparks=6)

    P.apply_vignette(canvas, strength=0.35)
    return canvas


def render_28_mentor_snow_wall() -> np.ndarray:
    """#28 《暴雪中的无声盾墙》: Blizzard night; 4 snow-caked skeletons & stitched zombies holding shieldwall before tent; Mentor & living brother."""
    # Authentic snow-pines & blizzard night camp (`snowbound_TL` + `snowbound_ground`)
    sky = P.grade_backdrop(
        P.load_screen_region("pale_sovereign_battle_snowbound.jpg", (0.0, 0.0, 0.65, 0.48)),
        mul_rgb=(0.66, 0.76, 0.90), add_rgb=(4, 8, 16), gamma=1.06, blur_px=0.9,
    )
    snow = P.grade_backdrop(
        P.load_screen_region("pale_sovereign_battle_snowbound.jpg", (0.0, 0.58, 0.38, 0.98)),
        mul_rgb=(0.62, 0.70, 0.84), add_rgb=(6, 10, 18), gamma=1.06, blur_px=0.8,
    )
    canvas = P.blend_horizon_strata(sky, snow, y_split=0.56, feather=0.16, wave_seed=28)

    # Right side: Mentor's large dark command tent sheltered behind the undead shieldwall + warm brazier light!
    paint_tent_smooth(canvas, 1105, 420, 420, 260, cloth_rgb=(46, 40, 46), seed=280)
    P.paint_flame_tongues(canvas, cx=1075, base_y=406, width=48, height=58, soul_mode=False, seed=281, sparks=12)

    # Living mercenary brother watching from warm firelit tent opening on far right
    watch_bro = P.scale_rgba(P.build_humanoid_actor("mercenary", variant=1, facing_right=False, drape_skirt=True), 0.96)
    P.paste_lit_subject(
        canvas, watch_bro, (1088, 192),
        ambient_mul=(0.82, 0.78, 0.82), key_dir=(-0.7, 0.4), key_rgb=P.FIRE_AMBER, key_strength=0.48,
        rim_dir=(-0.8, -0.5), rim_rgb=P.MOON_ICE, rim_strength=0.24, ground_fade_frac=0.24, ground_tint=(48, 54, 68),
    )

    # 4 snow-caked permanent undead (2 armored skeletons + 2 stitched grey-green zombies — now 100% crisp!)
    wall_specs = [
        ("zombie", 0, "shield_round_01", 96, 168, 0.98),
        ("skeleton", 1, "shield_kite_01", 236, 158, 1.02),
        ("zombie", 1, "shield_auxiliary_01", 382, 154, 1.04),
        ("skeleton", 0, "shield_heater_01", 528, 148, 1.08),
    ]
    for role, var, sh_id, ux, uy, sc in wall_specs:
        u_im = P.scale_rgba(
            P.build_humanoid_actor(role, variant=var, facing_right=False, drape_skirt=True, shield_id=sh_id, snow_cap=0.90),
            sc,
        )
        P.paste_lit_subject(
            canvas, u_im, (ux, uy),
            ambient_mul=(0.82, 0.88, 0.96),
            key_dir=(-0.9, -0.35), key_rgb=(202, 218, 238), key_strength=0.36,
            rim_dir=(0.85, 0.2), rim_rgb=P.FIRE_AMBER, rim_strength=0.28,
            ground_fade_frac=0.22, ground_tint=(58, 68, 84),
        )

    # Authentic Hooded Necromancer Mentor stepping out behind the shieldwall to tighten the skeleton's shoulder buckle!
    mentor = P.scale_rgba(
        P.build_mentor_figure(pose="standing", facing_right=False, with_staff=False, arm_action="reach_forward", soul_flame=False, seed=284),
        1.14,
    )
    P.paste_lit_subject(
        canvas, mentor, (680, 92),
        ambient_mul=(0.84, 0.88, 0.94),
        key_dir=(0.85, 0.25), key_rgb=P.FIRE_AMBER, key_strength=0.40,
        rim_dir=(-0.85, -0.45), rim_rgb=P.MOON_ICE, rim_strength=0.32,
        ground_fade_frac=0.20, ground_tint=(52, 60, 74),
    )

    # Deep windward snowdrift banking right up to the lower shields & hems!
    P.paint_oil_polygon(
        canvas,
        [(0, 412), (175, 386), (410, 398), (645, 424), (940, 454), (1280, 464), (1280, 512), (0, 512)],
        (134, 148, 170), light_dir=(-0.6, -0.8), bristle_angle=10.0, relief_amp=4.2,
        rim_rgb=(218, 230, 244), rim_strength=0.32, outline_alpha=0.0, alpha=0.86, feather_px=4.5, seed=285,
    )

    # Driving diagonal blizzard snow streaks blocked behind the undead shieldwall!
    rng = np.random.default_rng(288)
    im_sn = Image.fromarray(np.clip(canvas, 0, 255).astype(np.uint8), "RGB")
    drsn = ImageDraw.Draw(im_sn, "RGBA")
    for _ in range(160):
        sx = float(rng.uniform(-40, 1240))
        sy = float(rng.uniform(0, 480))
        if sx > 680 and sy > 185 and rng.random() < 0.76:
            continue
        slen = float(rng.uniform(14, 38))
        al = int(rng.uniform(45, 130))
        drsn.line((sx, sy, sx + slen, sy + slen * 0.36), fill=(224, 234, 246, al), width=2)
    canvas[:, :, :] = np.asarray(im_sn, dtype=np.float32)

    P.apply_vignette(canvas, strength=0.32)
    return canvas


def render_29_mentor_empty_mug() -> np.ndarray:
    """#29 《前活人兄弟的空酒杯》: Veteran mercenary pushing ale mug across camp plank table to skeletal PaleFormerLiving brother as Mentor approaches."""
    # Clean night camp sky (`embers_top` y <= 0.23, mirrored) + warm firelit mercenary camp (`snowbound_TL` warm earth-graded!)
    sky = P.grade_backdrop(
        P.load_screen_region("pale_sovereign_battle_embers.jpg", (0.0, 0.0, 0.46, 0.23), mirror_x=True),
        mul_rgb=(0.74, 0.80, 0.94), add_rgb=(4, 6, 14), gamma=1.06, blur_px=0.8,
    )
    camp = P.grade_backdrop(
        P.load_screen_region("pale_sovereign_battle_snowbound.jpg", (0.12, 0.14, 0.64, 0.50)),
        mul_rgb=(0.62, 0.56, 0.52), add_rgb=(8, 6, 6), gamma=1.10, blur_px=1.0,
    )
    dirt = P.grade_backdrop(
        P.load_screen_region("pale_sovereign_battle_dunes.jpg", (0.0, 0.74, 1.0, 0.98)),
        mul_rgb=(0.38, 0.34, 0.32), add_rgb=(6, 6, 8), gamma=1.10, blur_px=0.9,
    )
    top_mix = P.blend_horizon_strata(sky, camp, y_split=0.38, feather=0.18, wave_seed=290)
    canvas = P.blend_horizon_strata(top_mix, dirt, y_split=0.66, feather=0.16, wave_seed=29)

    # Warm crackling campfire behind the plank table
    P.paint_flame_tongues(canvas, cx=448, base_y=366, width=58, height=74, soul_mode=False, seed=293, sparks=16)

    # Left of plank table: Grizzled veteran living mercenary pushing wooden mug of ale
    vet = P.scale_rgba(P.build_humanoid_actor("mercenary", variant=0, facing_right=True, drape_skirt=False), 1.38)
    P.paste_lit_subject(
        canvas, vet, (162, 92),
        ambient_mul=(0.88, 0.82, 0.78),
        key_dir=(0.85, 0.25), key_rgb=P.FIRE_AMBER, key_strength=0.48,
        rim_dir=(-0.7, -0.5), rim_rgb=P.MOON_ICE, rim_strength=0.20,
        ground_fade_frac=0.06,
    )

    # Center-right at plank table: Skeletal `PaleFormerLiving` brother (now 100% upright & crisp!) in worn mercenary mail & kettle helm!
    sk_bro = P.scale_rgba(P.build_humanoid_actor("former_living", variant=0, facing_right=False, drape_skirt=False), 1.38)
    P.paste_lit_subject(
        canvas, sk_bro, (566, 92),
        ambient_mul=(0.86, 0.86, 0.90),
        key_dir=(-0.85, 0.25), key_rgb=P.FIRE_AMBER, key_strength=0.44,
        rim_dir=(0.85, -0.35), rim_rgb=P.SOUL_CYAN, rim_strength=0.30,
        ground_fade_frac=0.06,
    )

    # Right emerging quietly from the cool night shadows: Authentic Hooded Necromancer Mentor with staff!
    mentor = P.scale_rgba(
        P.build_mentor_figure(pose="standing", facing_right=False, with_staff=True, arm_action="calm", soul_flame=False, seed=294),
        1.14,
    )
    P.paste_lit_subject(
        canvas, mentor, (914, 68),
        ambient_mul=(0.78, 0.82, 0.90),
        key_dir=(-0.85, 0.20), key_rgb=P.FIRE_AMBER, key_strength=0.34,
        rim_dir=(0.7, -0.6), rim_rgb=P.MOON_ICE, rim_strength=0.28,
        ground_fade_frac=0.20, ground_tint=(24, 26, 34),
    )

    # Smooth multi-plank camp table across lower-left/center foreground
    P.paint_oak_table(canvas, x_left=82, x_right=838, y_top=366, y_front=432, rim_col=P.FIRE_AMBER, with_legs=True, seed=295)

    # Two iron-hooped wooden ale mugs on the table + veteran's hand & skeleton's bony fingers on the rim!
    im_m = Image.fromarray(np.clip(canvas, 0, 255).astype(np.uint8), "RGB")
    drm = ImageDraw.Draw(im_m)
    for mx, my in [(352, 314), (534, 312)]:
        P.paint_oil_polygon(
            canvas, [(mx, my), (mx + 42, my), (mx + 46, my + 58), (mx - 4, my + 58)],
            (92, 62, 38), light_dir=(-0.6, -0.4), relief_amp=3.2, rim_rgb=P.FIRE_AMBER, rim_strength=0.38, seed=298 + mx,
        )
        P.paint_oil_polygon(
            canvas, [(mx + 2, my - 4), (mx + 40, my - 4), (mx + 42, my + 8), (mx, my + 8)],
            (226, 212, 184), relief_amp=2.2, outline_alpha=0.2, seed=299 + mx,
        )
    im_m = Image.fromarray(np.clip(canvas, 0, 255).astype(np.uint8), "RGB")
    drm = ImageDraw.Draw(im_m)
    for mx, my in [(352, 314), (534, 312)]:
        drm.line((mx - 1, my + 18, mx + 43, my + 18), fill=(46, 48, 52), width=3)
        drm.line((mx - 3, my + 44, mx + 45, my + 44), fill=(46, 48, 52), width=3)

    # Veteran's hand pushing mug + Skeletal brother's articulated pale bony fingers touching the second mug's rim!
    drm.rounded_rectangle((312, 330, 353, 352), radius=5, fill=(172, 134, 106), outline=(32, 22, 16), width=2)
    for fy_off in [0, 7, 14]:
        drm.line([(618, 324 + fy_off), (590, 315 + fy_off), (570, 315 + fy_off)], fill=(210, 196, 168), width=4)
        drm.ellipse((587, 312 + fy_off, 593, 318 + fy_off), fill=(166, 150, 124))
    canvas[:, :, :] = np.asarray(im_m, dtype=np.float32)

    P.apply_vignette(canvas, strength=0.34)
    return canvas
