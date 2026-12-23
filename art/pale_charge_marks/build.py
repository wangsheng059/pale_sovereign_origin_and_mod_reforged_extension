"""冲锋标记：把原版的靴子光标和格子剑标按风险调色，生成 pale_charge_marks 图集。
途经格用靴子，落点用剑，可换的落点用小一号的半透明剑；绿安全、黄有风险、红危险。"""
import io, os, sys, zipfile
import numpy as np
from PIL import Image, ImageOps

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
MOD = os.path.join(ROOT, "integration", "pale_sovereign")
sys.path.insert(0, os.path.join(ROOT, "art", "cavalry_p3"))
from p3_core import pack_atlas_and_write_brush, parse_brush_verify

COLORS = {"clear": (170, 224, 96), "caution": (246, 190, 66), "danger": (240, 74, 58)}
# 原版 gfx/ui.png 里的像素框（图集上下颠倒存放）
BOXES = {"step": (324, 7, 356, 37), "land": (1798, 804, 1827, 850)}
VANILLA_OY, WRITER_OY = 8, 35      # 原版格子标记的纵偏移与打包器写死的纵偏移，差值补进坐标


def tint(im, color):
    a = np.asarray(im.convert("RGBA")).astype(float)
    lum = a[..., :3] @ (0.35, 0.5, 0.15)
    solid = a[..., 3] > 120
    lum = np.clip(lum / np.percentile(lum[solid], 92), 0, 1.15)[..., None]
    a[..., :3] = np.clip(lum * np.array(color), 0, 255)
    return Image.fromarray(a.astype(np.uint8), "RGBA")


def sprite(im, alpha=1.0):
    a = np.asarray(im).copy()
    a[..., 3] = (a[..., 3] * alpha).astype(np.uint8)
    h, w = a.shape[:2]
    y = -h / 2.0 + VANILLA_OY - WRITER_OY
    return {"rgba": a, "xy": (-w / 2.0, w / 2.0, y, y + h), "canvas": (w, h), "is_decal": False}


def main():
    atlas = Image.open(io.BytesIO(zipfile.ZipFile(os.path.join(ROOT, "..", "data", "data_001.dat")).read("gfx/ui.png")))
    base = {k: ImageOps.flip(atlas.crop(b)) for k, b in BOXES.items()}
    out = {}
    for tier, color in COLORS.items():
        step, land = tint(base["step"], color), tint(base["land"], color)
        out["pale_charge_step_" + tier] = sprite(step)
        out["pale_charge_land_" + tier] = sprite(land.resize((36, 57), Image.LANCZOS))
        out["pale_charge_alt_" + tier] = sprite(land.resize((22, 35), Image.LANCZOS), 0.75)
    brush = os.path.join(MOD, "brushes", "pale_charge_marks.brush")
    print(pack_atlas_and_write_brush(out, os.path.join(MOD, "gfx", "pale_charge_marks.png"), brush, "gfx/pale_charge_marks.png")[0])
    parse_brush_verify(open(brush, "rb").read())


main()
