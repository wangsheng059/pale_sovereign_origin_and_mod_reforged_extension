"""Refresh the art archive PDF: cover, contents, bookmarks, the pages from 104 on, and the embedded asset_index.json.

Pages 3-103 stay as they are; their images are checked against the files in the repository by SHA-256.
Everything this script draws is rebuilt on each run, so new art means: add or extend a page function and a CONTENTS row, run again.
Usage: python update_archive.py <output.pdf>   (writes a new file; put it in place of the archive after looking at it)
"""
import datetime, hashlib, io, json, pathlib, sys
import fitz
from PIL import Image

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parents[2]
MOD = ROOT / "mod_src" / "integration" / "pale_sovereign"
GFX = MOD / "gfx"
ARCHIVE = ROOT / "claude_project" / "亡灵主宰起源和重铸扩展美术总档案.pdf"
sys.path.insert(0, str(HERE.parent / "corpse_marks"))
from build_corpse_marks import BORROW, cut, read_brush  # noqa: E402

KEPT = 103  # pages drawn before this script existed
W, H = 1024, 720
rgb = lambda x: tuple((x >> s & 255) / 255 for s in (16, 8, 0))
BG, PANEL, LINE, GOLD, TEXT, MUTED, GREEN = map(rgb, (0x161614, 0x1C1B19, 0x3A3833, 0xD9A347, 0xF0EBE3, 0x9E998C, 0x3DB885))
LIGHT, FIELD = rgb(0xD8CDB4), rgb(0x5C584A)
FONTS = {"r": "C:/Windows/Fonts/msyh.ttc", "b": "C:/Windows/Fonts/msyhbd.ttc"}
METRIC = {k: fitz.Font(fontfile=v) for k, v in FONTS.items()}

LANCES = [("pale_war_lance", "军用骑枪"), ("pale_heavy_lance", "重骑士枪"), ("pale_crusader_lance", "祝圣骑枪"),
          ("pale_nether_lance", "冥铁骑枪"), ("named_pale_heavy_lance", "重骑士枪（命名）"), ("named_pale_crusader_lance", "祝圣骑枪（命名）")]

CONTENTS = [
    ("一、现行实装 · 亡灵主宰核心美术", [
        ("起源与事件插画（75 项）", 3, 15), ("战役与战斗 2K 载入图 · 全 81 张", 16, 29), ("旗帜与营地随从（V2.0.0 柔化缩容 12 项）", 30, 31),
        ("古堡设施 · 昼夜与高亮（24 项）", 32, 34), ("技能、状态、野心与吞魂图标", 35, 40), ("特质、背景与常驻单位头像（64 项）", 41, 42),
        ("库存物品与界面标记（25 项）", 43, 43), ("战场贴图与高清特效图集（11 张）", 44, 54)]),
    ("二、现行实装 · 亡灵主宰 1.8.0–2.1.4 扩展", [
        ("1.8.0 · 无根幽魂事件横幅、头像、灵匣、特质与幽冥本能", 55, 57), ("1.9.0 · 净世圣教军事件横幅与圣火战旗（banner_91）", 58, 58),
        ("1.9.0 · 圣教军图标、圣廷据点图集与 34 套祝圣军备", 59, 61), ("2.1.3 · 净世圣廷三大 Boss 专属传奇全套图集与 9 枚图标", 62, 62),
        ("1.9.0 补充 · 「报仇雪恨」野心插画与图标", 63, 63), ("1.9.0 补充 · 7 类纯灵体幽灵头部与躯干", 64, 65),
        ("2.1.4 升级 · 升阶动画双环反向旋转发光法阵（12 贴图）", 66, 66), ("2.0.0 · 营火防遮挡实景排版 + 318 款亡灵躯干受伤覆盖层", 67, 67),
        ("2.0.0 · 黑金字塔恐狼冠军与古墓木乃伊专属亡灵贴图", 68, 68), ("2.0.0 补充 · 幽灵大地图事件横幅与圣教军粒子特效", 69, 69),
        ("2.1.1 · 尸妖王专属分层贴图、事件横幅与勇士载入图", 70, 71), ("2.1.2 · 常驻亡灵联动特质与锁魂者特质（32 枚）", 72, 74),
        ("2.1.2 · 常驻亡灵与锁魂者事件横幅（9 张）", 75, 76), ("2.1.4 · 苍白古堡 1–4 级城内昼夜全景背景（8 张）", 77, 77),
        ("2.1.4 · 苍白古堡 1–4 级主堡建筑昼夜与悬停高亮（16 张）", 78, 78), ("2.1.4 · 古堡大地图图集、营火盾标与圣教军战旗（5 项）", 79, 79),
        ("2.1.4 · 勇士可缚之魂扩展（#22–#25）与 #4「护驾遗志」魂章", 80, 80)]),
    ("三、现行实装 · 背景专属特技与配件兄弟", [
        ("专属特技与特技组（88 项）", 81, 83), ("技能、死灵联动特技、棺椁、尸毒与召唤精通", 84, 87),
        ("复活单位与外观变体图集（3 张 2K）", 88, 90), ("亡灵战犬（01–04）与亡灵猎犬（01–02）专属贴图", 91, 91)]),
    ("四、现行实装 · 亡灵主宰骑兵系统与战场补充", [
        ("2.2.1 · 骑兵叙事事件横幅（3 张）与骑手分层装配", 92, 92), ("2.2.1 · 37 种无腿坐骑 + 幽灵马 + 15 残骸", 93, 93),
        ("2.2.1 · 16 套鞍甲（完好 / 破损双态）", 94, 94), ("2.2.1 · 缚灵骑士（5×10）与 4 张原分辨率战场图集", 95, 95),
        ("2.2.1 · 37 坐骑、残骸徽标与 16 鞍甲库存图标（54 枚）", 96, 96), ("2.2.1 · 骑兵主动、骑术特技、状态与军情图标（47 枚）", 97, 97),
        ("2.2.1 · 深坐鞍座、握缰手臂与装备适配（46 刷）", 98, 98), ("2.2.1 · 无头骑士与墓地骑士图集（7 刷）", 99, 99),
        ("2.2.2 · 151 种坐骑变体总览（八大种类 v0–v3）", 100, 102), ("2.2.2 · 独角兽长角穿甲、112 变体图标与 144 残骸", 103, 103),
        ("V4.0 · 6 把骑枪、12 刷战场图集与技能图标", 104, 104), ("V4.0 · 13 套自制身甲的中箭 / 中标枪尸体覆盖层（26 刷）", 105, 105),
        ("补收 · 升阶动画粒子（20 张）、冲锋落点标记与空白画布", 106, 106)]),
]
BOOKMARKS = [[2, "V4.0 · 6 把骑枪：库存图标、战场图集（12 刷）与技能图标", 104], [3, "pale_lances.brush / pale_lance_icons.brush", 104],
             [2, "V4.0 · 13 套自制身甲的中箭 / 中标枪尸体覆盖层（pale_corpse_marks · 26 刷）", 105],
             [2, "补收 · 升阶动画粒子（20 张）、冲锋落点标记与空白画布", 106]]
# Bookmarks an earlier hand edit left pointing nowhere.
LOST = {"2.2.1 · 37 坐骑、残骸徽标": 96, "2.2.2 · 151 种坐骑外观变体（上）": 100, "2.2.2 · 151 种坐骑外观变体（中）": 101, "2.2.2 · 151 种坐骑外观变体（下）": 102}

used = []  # every file shown on a page this script draws


class Sheet:
    def __init__(self, doc, number=None, kicker="", title="", lead=""):
        self.p = doc.new_page(width=W, height=H)
        for name, file in FONTS.items():
            self.p.insert_font(fontname=name, fontfile=file)
        self.box((0, 0, W, H), BG, None)
        if number:
            self.text(44, 38, kicker, 10.5, GOLD, "b")
            self.text(44, 70, title, 20, TEXT, "b")
            self.text(44, 92, lead, 10, MUTED)
            self.rule(102)
            self.rule(676)
            self.text(44, 695, "战场兄弟 · 亡灵主宰起源和重铸扩展美术总档案（V4.0 纯现行版）", 9.5, MUTED)
            self.text(980, 695, f"{number:03d}", 10.5, GOLD, "b", right=True)

    def text(self, x, y, s, size=9, color=TEXT, font="r", right=False, center=False, width=None):
        n = METRIC[font].text_length(s, size)
        assert width is None or n <= width, (s, n, width)
        assert (x - n if right else x) >= 0 and (x if right else x + (n / 2 if center else n)) <= W - 20, s
        self.p.insert_text((x - n if right else x - n / 2 if center else x, y), s, fontsize=size, fontname=font, color=color)

    def box(self, r, fill=PANEL, line=LINE):
        self.p.draw_rect(fitz.Rect(r), color=line, fill=fill, width=0.6 if line else 0)

    def rule(self, y):
        self.p.draw_line((44, y), (980, y), color=LINE, width=0.7)

    def image(self, im, r):
        """Full pixels go into the PDF whatever size they are drawn at."""
        buf = io.BytesIO()
        im.save(buf, "PNG")
        x0, y0, x1, y1 = r  # keep_proportion does nothing for images with transparency, so fit here
        k = min((x1 - x0) / im.width, (y1 - y0) / im.height)
        w, h, cx, cy = im.width * k / 2, im.height * k / 2, (x0 + x1) / 2, (y0 + y1) / 2
        self.p.insert_image(fitz.Rect(cx - w, cy - h, cx + w, cy + h), stream=buf.getvalue())

    def file(self, rel, r, flip=False):
        im = Image.open(GFX / rel).convert("RGBA")
        used.append(GFX / rel)
        self.image(im.transpose(Image.FLIP_TOP_BOTTOM) if flip else im, r)


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()[:16]


def brushes(name):
    return read_brush((MOD / "brushes" / f"{name}.brush").read_bytes())


def upright(gfx, entry):
    return cut(gfx, entry["uv"]).transpose(Image.FLIP_TOP_BOTTOM)


def caption(s, x, y, rel, note):
    im = Image.open(GFX / rel)
    s.text(x, y, pathlib.Path(rel).name, 9, TEXT, "b")
    s.text(x, y + 13, f"{im.width}×{im.height} · {note}", 8.5, MUTED)
    s.text(x, y + 25, "SHA256 " + sha(GFX / rel), 8, GREEN)


def lances(doc):
    s = Sheet(doc, 104, "亡灵主宰 · V4.0 骑枪武器系统 · 库存图标、战场图集与技能图标", "6 把骑枪：库存大小图标、常规 / 沾血战场贴图与两个主动技能",
              "每把依次为 70×140 库存大图、70×70 小图、战场常规与 _bloodied 沾血态；明暗双底核对轮廓。图集存储时上下翻转，此处均已翻回正立。")
    atlas, own = Image.open(GFX / "pale_lances_atlas.png").convert("RGBA"), brushes("pale_lances")
    for i, (key, name) in enumerate(LANCES):
        x = 44 + i * 106
        s.box((x, 114, x + 100, 664))
        s.box((x + 1, 402, x + 99, 663), LIGHT, None)
        s.text(x + 50, 130, name, 9, TEXT, "b", center=True, width=98)
        s.file(f"ui/items/pale/{key}_140.png", (x + 15, 136, x + 85, 276))
        s.file(f"ui/items/pale/{key}_70.png", (x + 27, 280, x + 73, 326))
        for j, tail in enumerate(("", "_bloodied")):
            im = upright(atlas, own[f"icon_{key}{tail}"])
            s.image(im, (x + 3 + j * 48, 330, x + 49 + j * 48, 400))
            s.image(im, (x + 6, 408 + j * 126, x + 94, 532 + j * 126))
    s.box((690, 114, 980, 420))
    s.file("pale_lances_atlas.png", (700, 120, 970, 372), flip=True)
    caption(s, 700, 386, "pale_lances_atlas.png", f"{len(own)} 刷正立")
    s.box((690, 430, 980, 664))
    s.text(700, 448, "主动技能图标（56×56）", 10, GOLD, "b")
    for i, (key, name) in enumerate((("pale_lance_thrust", "骑枪突刺"), ("pale_lance_poke", "短握刺击"))):
        x = 700 + i * 136
        s.file(f"skills/{key}.png", (x, 456, x + 56, 512))
        s.file(f"skills/{key}_sw.png", (x + 62, 456, x + 118, 512))
        s.text(x, 526, name + " / 禁用态 _sw", 8.5, MUTED)
    s.text(700, 548, "施放时飘出的同名图标（pale_lance_icons.brush）", 10, GOLD, "b")
    s.file("pale_lance_icons.png", (700, 556, 796, 652), flip=True)
    caption(s, 806, 600, "pale_lance_icons.png", f"{len(brushes('pale_lance_icons'))} 刷")


def corpse_marks(doc):
    names = {"monk_robe": "苦修链衬僧袍", "battle_monk_coat": "圣战银纹鳞袍", "witch_coat": "猎巫人银扣大衣", "inquisitor_coat": "审判官精甲风衣",
             "oath_hauberk": "圣教铭誓重锁甲", "paladin_plate": "圣殿祝圣板锁甲", "exemplar_plate": "圣光裁决全身板甲", "priest_vestment": "圣职祝圣祭袍",
             "cardinal_plate": "枢机金丝法袍甲", "cardinal_vestment": "枢机圣焰金袍", "eternal_plate": "圣廷永昼板甲", "judgement_coat": "断罪银扣猎魔风衣"}
    s = Sheet(doc, 105, "亡灵主宰 · V4.0 自制身甲尸体覆盖层 · pale_corpse_marks.brush", "13 套自制身甲倒地贴图：原样、中箭（_arrows）与中标枪（_javelin）",
              "圣教军 12 套与镀金骨骸。箭、枪借用原版 bust_body_01 / 05 / 09 的同画布覆盖层，按原锚点叠在本模组的倒地护甲上；缺这两张会使死亡流程中断。")
    marks, atlas = brushes("pale_corpse_marks"), Image.open(GFX / "pale_corpse_marks.png").convert("RGBA")
    sheets = [(brushes(n), Image.open(GFX / f"{n}.png").convert("RGBA")) for n in ("pale_crusader_gear", "pale_crusader_boss_gear", "pale_field_art")]
    step, k = 72, 0.53
    for row, label in enumerate(("倒地原样 _dead", "被弓弩射死 _dead_arrows", "被标枪打死 _dead_javelin")):
        y = 112 + row * 104
        s.box((44, y, 980, y + 98), LIGHT if row == 2 else FIELD)
        s.text(50, y + 12, label, 8.5, BG if row == 2 else TEXT, "b")
    for col, corpse in enumerate(BORROW):
        cx = 44 + step * (col + 0.5)
        body, art = next((b[corpse], g) for b, g in sheets if corpse in b)
        for row, tail in enumerate((None, "_arrows", "_javelin")):
            cy = 112 + row * 104 + 56
            for entry, gfx in [(body, art)] + ([(marks[corpse + tail], atlas)] if tail else []):
                x0, x1, y0, y1 = entry["xy"]
                s.image(upright(gfx, entry), (cx + x0 * k, cy - y1 * k, cx + x1 * k, cy - y0 * k))
        key = corpse.removeprefix("bust_pc_").removesuffix("_dead")
        s.text(cx, 434 + (col % 2) * 12, names.get(key, "镀金骨骸"), 8, TEXT, "b", center=True)
    s.box((44, 458, 640, 664))
    s.file("pale_corpse_marks.png", (54, 464, 630, 612), flip=True)
    caption(s, 54, 628, "pale_corpse_marks.png", f"6 块图像供 {len(marks)} 刷共用，正立")
    s.box((650, 458, 980, 664))
    s.text(662, 478, "刷子命名与检查", 11, GOLD, "b")
    for i, line in enumerate(("• 名称固定为 <SpriteCorpse>_arrows / _javelin", "• 13 套身甲 × 2 = 26 刷；命名款与普通款共用", "• 画布、锚点照抄原版同名条目",
                              "• 构建脚本 art/corpse_marks/build_corpse_marks.py", "• 实机测试 g7 核对全部刷子名", "• 实机测试 g9 让每种单位各被弩箭、标枪打死一次")):
        s.text(662, 502 + i * 21, line, 9.2, TEXT, width=310)


def leftovers(doc):
    s = Sheet(doc, 106, "亡灵主宰 · 此前未收录的现行贴图", "升阶动画粒子（5 类 × 4 色）、冲锋落点标记图集与空白画布",
              "粒子由 pale_promotion.js 与第 66 页的法阵叠加播放，四种配色按单位类别选用。冲锋标记画在地面上，预告冲锋路线与风险。")
    kinds = [("rays", "光芒", 124), ("wave", "冲击波", 124), ("pillar", "光柱", 62), ("star", "星芒", 72), ("mote", "光点", 48)]
    s.box((44, 114, 640, 664))
    for row, color in enumerate(("cyan", "gold", "green", "violet")):
        x, y = 90, 134 + row * 132
        s.text(52, y + 62, color, 9, MUTED)
        for kind, name, size in kinds:
            s.file(f"ui/events/pale_evo_{kind}_{color}.png", (x, y, x + size, y + 124))
            if row == 0:
                im = Image.open(GFX / f"ui/events/pale_evo_{kind}_{color}.png")
                s.text(x + size / 2, 128, f"{name} {im.width}×{im.height}", 8.2, GOLD, "b", center=True)
            x += size + 26
    s.box((650, 114, 980, 440))
    own, marks = brushes("pale_charge_marks"), Image.open(GFX / "pale_charge_marks.png").convert("RGBA")
    s.file("pale_charge_marks.png", (670, 120, 940, 390), flip=True)
    caption(s, 662, 406, "pale_charge_marks.png", f"{len(own)} 刷正立")
    for i, (kind, name) in enumerate((("step", "途经格 _step"), ("land", "落点 _land"), ("alt", "可换的落点 _alt"))):
        y = 176 + i * 70
        s.text(676, y + 34, name, 9.2, TEXT)
        for j, tier in enumerate(("clear", "caution", "danger")):
            s.image(upright(marks, own[f"pale_charge_{kind}_{tier}"]), (770 + j * 66, y, 826 + j * 66, y + 60))
            if i == 0:
                s.text(798 + j * 66, 172, ("安全", "有风险", "危险")[j], 8.5, GOLD, "b", center=True)
    s.box((650, 450, 980, 664))
    s.box((662, 462, 762, 562), FIELD)
    s.file("pale_mount_canvas.png", (662, 462, 762, 562), flip=True)
    caption(s, 662, 580, "pale_mount_canvas.png", "全透明")
    for i, line in enumerate(("全透明的空白画布。头像按", "图层尺寸裁切，这一层给骑", "马弟兄的头顶留出空间。")):
        s.text(774, 480 + i * 16, line, 9.2, TEXT)


def cover(doc, count, pages, art):
    s = Sheet(doc)
    s.text(44, 50, "战场兄弟", 11, GOLD, "b")
    s.rule(64)
    s.text(44, 157, "亡灵主宰起源和重铸扩展", 20, TEXT, "b")
    s.text(44, 232, "美术总档案", 38, TEXT, "b")
    s.text(44, 272, "亡灵主宰 × 骑兵系统 × 背景专属特技", 14, TEXT, "b")
    s.text(44, 303, "含 8 种类无腿坐骑（151 变体）、16 鞍甲、6 把骑枪、三阶骑手、圣教军与古堡视觉", 9, MUTED, width=365)
    s.text(44, 323, "已整理移除全部历史旧版、过时对照与原始预览附件", 9, MUTED)
    s.text(44, 345, "本次收入 · 骑枪武器系统、中箭与中标枪的尸体覆盖层", 10.5, GREEN, "b")
    s.box((412, 98, 980, 443))
    s.p.insert_image(fitz.Rect(422, 108, 970, 433), stream=art, keep_proportion=True)
    s.text(420, 467, "亡灵主宰 · 起源载入主视觉（pale_sovereign_loading.jpg）", 9.5, MUTED)
    s.rule(507)
    for x, n, note, color in ((44, count, "个现行实装图片文件", GOLD), (236, pages, "页纯现行美术总档案", GOLD), (426, 81, "张 2K 战役与战斗载入图", TEXT), (744, 0, "份旧版或历史冗余留档", GREEN)):
        s.text(x, 570, f"{n:,}", 30, color, "b")
        s.text(x, 594, note, 9.5, MUTED)
    s.rule(633)
    s.text(44, 669, f"收录截至 {datetime.date.today()} · 亡灵主宰 V4.0（37 坐骑 / 151 变体 / 16 鞍甲 / 6 骑枪 / 921+10+7+12+2 骑兵刷 / 26 尸体刷）· 附 asset_index.json", 9.5, MUTED)
    s.text(980, 666, "查阅目录 →", 10.5, GOLD, "b", right=True)
    return [((880, 646, 992, 684), 1)]


def contents(doc, count, pages):
    s, links = Sheet(doc), []
    s.text(44, 39, "导航", 10.5, GOLD, "b")
    s.text(44, 77, "目录", 27, TEXT, "b")
    s.text(44, 103, "点击条目可直接跳转至对应章节。本档案仅收录当前现行实装美术，左侧书签支持按场景快速定位。", 10, MUTED)
    s.rule(116)
    for x, right, parts in ((44, 490, CONTENTS[:2]), (534, 980, CONTENTS[2:])):
        y = 144
        for title, rows in parts:
            s.text(x, y, title, 13.5, GOLD, "b")
            y += 21
            for name, first, last in rows:
                s.text(x, y, name, 9.8, TEXT, width=right - x - 66)
                s.text(right, y, f"{first:03d}" if first == last else f"{first:03d} – {last:03d}", 9.8, GOLD, right=True)
                links.append(((x - 2, y - 12, right, y + 4), first - 1))
                y += 17.6
            y += 20
    s.box((534, 566, 980, 660))
    s.text(546, 588, f"共收录 {count:,} 项现行实装资产，合计 {pages} 页。", 10.5, TEXT, "b")
    for i, line in enumerate(("载入图、古堡全景与战场图集均按原分辨率嵌入，可放大审阅。", "内嵌 asset_index.json，逐项列出路径、尺寸与 SHA-256。", "刷新脚本：mod_src/art/archive/update_archive.py")):
        s.text(546, 608 + i * 17, line, 9.5, MUTED)
    s.rule(676)
    s.text(44, 695, "战场兄弟 · 亡灵主宰起源和重铸扩展美术总档案（V4.0 纯现行版）", 9.5, MUTED)
    s.text(980, 695, "002", 10.5, GOLD, "b", right=True)
    return links


def main():
    out = pathlib.Path(sys.argv[1]).resolve()
    assert out != ARCHIVE.resolve(), "write to a new file first"
    doc = fitz.open(ARCHIVE)
    index = json.loads(doc.embfile_get("asset_index.json"))
    toc = [[lvl, title, next((n for t, n in LOST.items() if title.startswith(t)), page) if page < 1 else page] for lvl, title, page, *_ in doc.get_toc()]
    toc = [t for t in toc if t[2] <= KEPT] + BOOKMARKS
    assert all(t[2] >= 1 for t in toc), [t for t in toc if t[2] < 1]
    if doc.page_count > KEPT:
        doc.delete_pages(KEPT, doc.page_count - 1)

    tail = fitz.open()
    for draw in (lances, corpse_marks, leftovers):
        draw(tail)
    new = {p.relative_to(ROOT).as_posix(): p for p in used}
    assets = [a for a in index["assets"] if a["path"] not in new]
    for a in assets:
        assert sha(ROOT / a["path"]) == a["sha256"], a["path"] + " changed since its page was drawn"
    for path, p in new.items():
        width, height = Image.open(p).size
        assets.append({"path": path, "filename": p.name, "width": width, "height": height, "bytes": p.stat().st_size, "sha256": sha(p)})
    listed = {a["path"] for a in assets}
    missing = [f for f in GFX.rglob("*") if f.suffix in (".png", ".jpg") and f.relative_to(ROOT).as_posix() not in listed]
    assert not missing, ["not in the archive yet:"] + [str(f.relative_to(GFX)) for f in missing]

    pages = KEPT + tail.page_count
    art = Image.open(GFX / "ui" / "screens" / "pale_sovereign_loading.jpg").convert("RGB").resize((1600, 900), Image.LANCZOS)
    buf = io.BytesIO()
    art.save(buf, "JPEG", quality=92)
    front = fitz.open()
    links = [cover(front, len(assets), pages, buf.getvalue()), contents(front, len(assets), pages)]
    front.subset_fonts()
    tail.subset_fonts()
    doc.insert_pdf(tail)
    for n in (0, 1):
        page = doc[n]
        for link in page.get_links():
            page.delete_link(link)
        blank = doc.get_new_xref()
        doc.update_object(blank, "<<>>")
        doc.update_stream(blank, b" ")
        page.set_contents(blank)
        doc.xref_set_key(page.xref, "Resources", "<<>>")
        page = doc.reload_page(page)
        page.show_pdf_page(page.rect, front, n)
        for r, target in links[n]:
            page.insert_link({"kind": fitz.LINK_GOTO, "from": fitz.Rect(r), "page": target, "to": fitz.Point(0, 0)})
    doc.set_toc(toc)
    index.update(as_of=str(datetime.date.today()), page_count=pages, asset_count=len(assets), assets=assets,
                 version="pale_sovereign V4.0 (Cavalry Lances + Corpse Arrow/Javelin Overlays + 151 Mount Variants) / mod_local_rules 1.6.20+")
    doc.embfile_del("asset_index.json")
    doc.embfile_add("asset_index.json", json.dumps(index, ensure_ascii=False, indent=1).encode(), filename="asset_index.json")
    assert doc.page_count == pages
    doc.save(out, garbage=3, deflate=True)
    print(pages, "pages,", len(assets), "assets,", out.stat().st_size, "bytes,", sha(out))


if __name__ == "__main__":
    main()
