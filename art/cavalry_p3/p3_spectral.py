"""
Pale Sovereign Cavalry System P3 - Warhammer 3 Hexwraiths Spectral Knight 5x10 Extractor.
Extracts:
  - pale_ghost_spectral_knight_body_01..05 (5 distinct armored spectral torsos)
  - pale_ghost_spectral_knight_head_01..10 (10 distinct helmed/hooded glowing-eyed spectral heads)
All 50 combinations (5 bodies x 10 heads) share universal neck-collar alignment (eye anchor (+4, +24))
and high-opacity core (Alpha 245-255, 0.0 magenta spill, 0 white edge).
"""

import os
import numpy as np
from PIL import Image, ImageDraw
import p3_core as C


def _fill_inner_neck_recess(body_u8, neck_poly, fill_rgba=(12, 32, 38, 255)):
    """Paint shadowed dark spectral neck backing inside collar opening so any smaller head never gaps."""
    im = Image.new("RGBA", (body_u8.shape[1], body_u8.shape[0]), (0, 0, 0, 0))
    ImageDraw.Draw(im).polygon(neck_poly, fill=fill_rgba)
    # Composite UNDER the body (body armor collar sits on top of the shadowed recess!)
    fg = Image.fromarray(body_u8, "RGBA")
    im.alpha_composite(fg)
    return np.array(im, dtype=np.uint8)


def build_spectral_knight_5x10():
    """Return dict of 15 sprite specs: pale_ghost_spectral_knight_body_01..05 & head_01..10."""
    sprites = {}

    # 1) Variant 01 from master_spectral_knight_rider.png (proven v3 exact calibration)
    sk1 = C.chroma_key_master(os.path.join(C.MASTERS_DIR, "master_spectral_knight_rider.png"), mode="magenta")
    H, W = sk1.shape[:2]
    sk1_head_m = C.soft_mask(C.poly_mask((H, W), [
        (330, 60), (740, 60), (740, 395), (712, 450), (668, 466),
        (595, 488), (528, 482), (468, 452), (418, 412), (345, 370),
    ]), blur_r=2.0)
    sk1_body_m = C.soft_mask(C.poly_mask((H, W), [
        (80, 340), (370, 340), (435, 405), (518, 442), (610, 442),
        (695, 392), (735, 345), (925, 345), (925, 975), (80, 975),
    ]), blur_r=2.0)
    sk1_body = _fill_inner_neck_recess(
        C.apply_mask(sk1, sk1_body_m),
        [(430, 370), (675, 370), (655, 485), (455, 485)],
    )
    sk1_head = C.apply_mask(sk1, sk1_head_m)
    SKR_ANCHOR_M = (515.0, 952.0)
    SKR_ANCHOR_BB = (0.0, -59.0)
    SKR_SX = 94.0 / 794.0
    SKR_SY = 106.0 / 875.0

    sprites["pale_ghost_spectral_knight_body_01"] = C.master_to_bb_sprite(
        sk1_body, SKR_ANCHOR_M, SKR_ANCHOR_BB, SKR_SX, SKR_SY,
        canvas_wh=(104, 142), spill_mode="magenta", core_alpha_boost=True,
    )
    sprites["pale_ghost_spectral_knight_head_01"] = C.master_to_bb_sprite(
        sk1_head, SKR_ANCHOR_M, SKR_ANCHOR_BB, SKR_SX, SKR_SY,
        canvas_wh=(104, 142), spill_mode="magenta", core_alpha_boost=True,
    )

    # 2) Variants 02..05 from master_spectral_knight_variants_2x2.png (4 distinct Hexwraith bodies + heads)
    sk2x2 = C.chroma_key_master(os.path.join(C.MASTERS_DIR, "master_spectral_knight_variants_2x2.png"), mode="magenta")
    # Quadrant definitions (local 512x512 coordinates inside each quadrant!)
    quads = [
        # body_02 / head_02: Top-Left (Bat-winged greathelm + tattered cloak & spiked pauldrons)
        {
            "idx": "02", "crop": (0, 0, 512, 512),
            "waist": (257.0, 496.0), "width": 409.0,
            "head_poly": [
                (40, 10), (470, 10), (465, 190), (370, 212), (348, 250),
                (302, 266), (242, 248), (195, 210), (145, 185), (40, 150),
            ],
            "body_poly": [
                (20, 165), (175, 165), (218, 215), (295, 232), (345, 205),
                (382, 170), (495, 170), (495, 508), (20, 508),
            ],
            "neck_fill": [(208, 198), (346, 198), (336, 262), (218, 262)],
            "eye": (292.0, 162.0), "head_scale": 0.228,
        },
        # body_03 / head_03: Top-Right (Crowned skull helm + skull-clasp plate armor)
        {
            "idx": "03", "crop": (512, 0, 1024, 512),
            "waist": (250.0, 496.0), "width": 408.0,
            "head_poly": [
                (125, 10), (390, 10), (380, 218), (332, 246), (275, 254),
                (215, 240), (165, 208), (140, 175),
            ],
            "body_poly": [
                (20, 180), (165, 180), (208, 224), (288, 232), (336, 212),
                (372, 185), (495, 185), (495, 508), (20, 508),
            ],
            "neck_fill": [(200, 204), (332, 204), (326, 256), (208, 256)],
            "eye": (282.0, 162.0), "head_scale": 0.232,
        },
        # body_04 / head_04: Bottom-Left (Ram-horned tattered hood skull + chained ribcage)
        {
            "idx": "04", "crop": (0, 512, 512, 1024),
            "waist": (256.0, 492.0), "width": 410.0,
            "head_poly": [
                (85, 25), (435, 25), (425, 175), (365, 222), (328, 244),
                (268, 252), (212, 238), (162, 212), (95, 165),
            ],
            "body_poly": [
                (20, 160), (162, 160), (202, 212), (285, 224), (338, 204),
                (376, 172), (495, 172), (495, 508), (20, 508),
            ],
            "neck_fill": [(195, 195), (336, 195), (328, 252), (204, 252)],
            "eye": (292.0, 156.0), "head_scale": 0.228,
        },
        # body_05 / head_05: Bottom-Right (Slatted visor sallet + draped shoulder cape over riveted plate)
        {
            "idx": "05", "crop": (512, 512, 1024, 1024),
            "waist": (248.0, 492.0), "width": 410.0,
            "head_poly": [
                (125, 18), (395, 18), (382, 205), (332, 244), (275, 250),
                (205, 232), (145, 198), (125, 165),
            ],
            "body_poly": [
                (20, 178), (155, 178), (200, 218), (285, 228), (336, 206),
                (382, 180), (495, 180), (495, 508), (20, 508),
            ],
            "neck_fill": [(195, 198), (330, 198), (324, 250), (202, 250)],
            "eye": (282.0, 148.0), "head_scale": 0.232,
        },
    ]

    EYE_TARGET_BB = (3.5, 24.0)
    for q in quads:
        x0, y0, x1, y1 = q["crop"]
        sub = sk2x2[y0:y1, x0:x1].copy()
        qh, qw = sub.shape[:2]
        hm = C.soft_mask(C.poly_mask((qh, qw), q["head_poly"]), blur_r=1.5)
        bm = C.soft_mask(C.poly_mask((qh, qw), q["body_poly"]), blur_r=1.5)
        body_cut = _fill_inner_neck_recess(C.apply_mask(sub, bm), q["neck_fill"])
        head_cut = C.apply_mask(sub, hm)
        body_cut = C.remove_small_components(body_cut, min_area=400, alpha_thresh=16)
        head_cut = C.remove_small_components(head_cut, min_area=400, alpha_thresh=16)

        bsc = 94.0 / q["width"]
        sprites[f"pale_ghost_spectral_knight_body_{q['idx']}"] = C.master_to_bb_sprite(
            body_cut, q["waist"], (0.0, -59.0), bsc, bsc * 1.02,
            canvas_wh=(104, 142), spill_mode="magenta", core_alpha_boost=True,
        )
        sprites[f"pale_ghost_spectral_knight_head_{q['idx']}"] = C.master_to_bb_sprite(
            head_cut, q["eye"], EYE_TARGET_BB, q["head_scale"], q["head_scale"],
            canvas_wh=(104, 142), spill_mode="magenta", core_alpha_boost=True,
        )

    # 3) Heads 06..10 from master_spectral_knight_heads_3x2.png (5 distinct standalone helms/skulls!)
    sk3x2 = C.chroma_key_master(os.path.join(C.MASTERS_DIR, "master_spectral_knight_heads_3x2.png"), mode="magenta")
    # Pick 5 visually non-overlapping designs (skipping r0c1 plain hood since head_01 is already plain hood)
    extra_heads = [
        # head_06: Spiked bucket greathelm (r0c0)
        {"idx": "06", "crop": (0, 0, 336, 480), "eye": (205.0, 268.0), "scale": 0.134},
        # head_07: Crowned chainmail coif skull (r1c1)
        {"idx": "07", "crop": (336, 495, 676, 1000), "eye": (196.0, 250.0), "scale": 0.130},
        # head_08: Beaked houndskull bascinet (r0c2)
        {"idx": "08", "crop": (678, 0, 1020, 480), "eye": (188.0, 264.0), "scale": 0.134},
        # head_09: Antler + winged dark helm skull (r1c0)
        {"idx": "09", "crop": (0, 482, 344, 960), "eye": (212.0, 286.0), "scale": 0.142},
        # head_10: Iron-masked hooded revenant (r1c2)
        {"idx": "10", "crop": (650, 520, 1020, 995), "eye": (210.0, 224.0), "scale": 0.134},
    ]
    for eh in extra_heads:
        x0, y0, x1, y1 = eh["crop"]
        sub = C.remove_small_components(sk3x2[y0:y1, x0:x1].copy(), min_area=600, alpha_thresh=16)
        sprites[f"pale_ghost_spectral_knight_head_{eh['idx']}"] = C.master_to_bb_sprite(
            sub, eh["eye"], EYE_TARGET_BB, eh["scale"], eh["scale"],
            canvas_wh=(104, 142), spill_mode="magenta", core_alpha_boost=True,
        )

    return sprites
