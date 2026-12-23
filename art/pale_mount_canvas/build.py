"""空白画布：一张全透明贴图，只用来撑高整备页骑手头像的画框。
引擎按图层自身大小裁头像、不算抬到鞍上的偏移，不撑高就会切掉头顶；头像渲染也不认透明度，所以不能借用现成贴图。"""
import os, sys
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
MOD = os.path.join(ROOT, "integration", "pale_sovereign")
sys.path.insert(0, os.path.join(ROOT, "art", "cavalry_p3"))
from p3_core import pack_atlas_and_write_brush, parse_brush_verify

# 高盔顶到 116，亡灵骑手最大 1.12 倍、最多再抬 33：116 * 1.12 + 33 = 163
blank = {"rgba": np.zeros((8, 8, 4), np.uint8), "xy": (-90, 90, -163, 163), "canvas": (180, 326), "is_decal": False}
brush = os.path.join(MOD, "brushes", "pale_mount_canvas.brush")
print(pack_atlas_and_write_brush({"pale_mount_canvas": blank}, os.path.join(MOD, "gfx", "pale_mount_canvas.png"), brush, "gfx/pale_mount_canvas.png"))
parse_brush_verify(open(brush, "rb").read())
