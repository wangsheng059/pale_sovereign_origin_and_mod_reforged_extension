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
MANIFEST_JSON = ROOT / "mod_src" / "art" / "flight_proof" / "full_repaint_manifest.json"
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
        ("起源与事件插画（75 项）", 3, 15), ("战役与战斗 2K 载入图 · 原有 81 张", 16, 29), ("旗帜与营地随从（V2.0.0 柔化缩容 12 项）", 30, 31),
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
        ("V4.5 · 6 把骑枪、12 刷战场图集与技能图标", 104, 104), ("V4.5 · 13 套自制身甲的中箭 / 中标枪尸体覆盖层（26 刷）", 105, 105),
        ("补收 · 升阶动画粒子（20 张）、冲锋/俯冲落点标记与画布", 106, 106)]),
    ("五、现行实装 · V4.5 飞行单位与飞行骑兵系统", [
        ("V4.5 · 飞行系统 2K 战斗载入油画（新增 5 张，总计 86 张）", 107, 107),
        ("V4.5 · P5 大地图叙事事件油画横幅（全 43 张 · 640×256）", 108, 112),
        ("V4.5 · 27 种飞行坐骑（108 变体）、残骸与营地分层表（24 张）", 113, 116),
        ("V4.5 · 15 套三维像素锁定翼铠（1,080 刷）、图标与 864 营地层", 117, 118),
        ("V4.5 · 12 种飞行巨兽/炎翼 Boss、大地图棋子、宠物与朝向头像", 119, 120),
        ("V4.5 · 三阵营飞行骑手军备、5 套标本护甲升级、龙盾与战利品", 121, 122),
        ("V4.5 · 89 枚飞行技能/状态图标、军情姿态徽标与 12 项粒子特效", 123, 124),
        ("V4.5 · 飞行系统原分辨率战场图集总览与 P1 基准测试集", 125, 125),
        ("V4.5 · 飞行系统勇士可缚之魂扩展（#26–#30）与咒蚀/失衡魂印", 126, 126)]),
    ("六、整合模组 · 视觉兼容", [
        ("魔化角饰、十枚技能浮现图标与大地图形象映射", 127, 127)]),
]

BOOKMARKS = [
    [2, "V4.5 · 6 把骑枪：库存图标、战场图集（12 刷）与技能图标", 104],
    [3, "pale_lances.brush / pale_lance_icons.brush", 104],
    [2, "V4.5 · 13 套自制身甲的中箭 / 中标枪尸体覆盖层（pale_corpse_marks · 26 刷）", 105],
    [2, "补收 · 升阶动画粒子（20 张）、冲锋/俯冲落点标记与空白画布", 106],
    [1, "五、现行实装 · V4.5 飞行单位与飞行骑兵系统", 107],
    [2, "V4.5 · 飞行系统 2K 战斗载入油画（新增 5 张 · 2560×1440）", 107],
    [2, "V4.5 · P5 大地图叙事事件油画横幅（全 43 张 · 640×256）", 108],
    [2, "V4.5 · 27 种飞行坐骑（108 变体）、残骸与 24 张营地分层表", 113],
    [3, "双足飞龙类（5 种）与 T5 冥渊骨龙", 113],
    [3, "巨鹰类（6 种）与腐鹫类（2 种）", 114],
    [3, "狮鹫类（5 种）与飞马类（5 种）", 115],
    [3, "巨蝠类（3 种）与 24 张营地整备分层表", 116],
    [2, "V4.5 · 15 套三维像素锁定翼铠（1,080 刷）、库存图标与 864 营地预览层", 117],
    [2, "V4.5 · 12 种独立飞行巨兽 / 炎翼飞龙双阶段 Boss、大地图棋子与宠物/头像", 119],
    [2, "V4.5 · 三阵营飞行骑手专属军备、5 套标本护甲升级、龙鳞盾与锻造素材", 121],
    [2, "V4.5 · 89 枚飞行技能/状态图标、军情姿态徽标与 12 项手绘粒子特效", 123],
    [2, "V4.5 · 飞行系统原分辨率图集总览与 P1 四态基准测试集", 125],
    [2, "V4.5 · 飞行系统勇士可缚之魂扩展（#26–#30）与咒蚀/失衡魂印（14 枚）", 126],
    [1, "六、整合模组 · 视觉兼容", 127],
    [2, "魔化角饰、技能浮现图标与大地图形象映射", 127],
    [3, "pale_integrated_overlays.brush / pale_world_figure_compat.brush", 127],
]

# Bookmarks an earlier hand edit left pointing nowhere.
LOST = {"2.2.1 · 37 坐骑、残骸徽标": 96, "2.2.2 · 151 种坐骑外观变体（上）": 100, "2.2.2 · 151 种坐骑外观变体（中）": 101, "2.2.2 · 151 种坐骑外观变体（下）": 102}

used = []  # every file shown or cataloged on a page this script draws


def register_rel(*rels):
    """Register live GFX relative paths into `used` so variant/alias sibling files are indexed in `asset_index.json`."""
    for rel in rels:
        p = GFX / rel
        assert p.is_file(), f"Missing live GFX file: {rel}"
        used.append(p)


def register_glob(pattern):
    files = sorted(GFX.glob(pattern))
    assert files, f"No files matched pattern: {pattern}"
    used.extend(files)
    return [f.relative_to(GFX).as_posix() for f in files]


class Sheet:
    def __init__(self, doc, number=None, kicker="", title="", lead=""):
        self.p = doc.new_page(width=W, height=H)
        for name, file in FONTS.items():
            self.p.insert_font(fontname=name, fontfile=file)
        self.box((0, 0, W, H), BG, None)
        if number:
            self.text(44, 38, kicker, 10.5, GOLD, "b", width=936)
            t_sz = 19.5 if METRIC["b"].text_length(title, 19.5) <= 936 else 17.5
            self.text(44, 70, title, t_sz, TEXT, "b", width=936)
            self.text(44, 92, lead, 9.8, MUTED, width=936)
            self.rule(102)
            self.rule(676)
            self.text(44, 695, "战场兄弟 · 亡灵主宰起源和重铸扩展美术总档案（V4.5 纯现行版）", 9.5, MUTED)
            self.text(980, 695, f"{number:03d}", 10.5, GOLD, "b", right=True)

    def text(self, x, y, s, size=9, color=TEXT, font="r", right=False, center=False, width=None):
        n = METRIC[font].text_length(s, size)
        if width is not None and n > width:
            while len(s) > 2 and METRIC[font].text_length(s + "…", size) > width:
                s = s[:-1]
            s = s + "…"
            n = METRIC[font].text_length(s, size)
        assert (x - n if right else x) >= 0 and (x if right else x + (n / 2 if center else n)) <= W - 18, (s, x, n)
        self.p.insert_text((x - n if right else x - n / 2 if center else x, y), s, fontsize=size, fontname=font, color=color)

    def box(self, r, fill=PANEL, line=LINE):
        self.p.draw_rect(fitz.Rect(r), color=line, fill=fill, width=0.6 if line else 0)

    def rule(self, y):
        self.p.draw_line((44, y), (980, y), color=LINE, width=0.7)

    def image(self, im, r):
        """Full pixels go into the PDF whatever size they are drawn at."""
        buf = io.BytesIO()
        im.save(buf, "PNG")
        x0, y0, x1, y1 = r
        k = min((x1 - x0) / im.width, (y1 - y0) / im.height)
        w, h, cx, cy = im.width * k / 2, im.height * k / 2, (x0 + x1) / 2, (y0 + y1) / 2
        self.p.insert_image(fitz.Rect(cx - w, cy - h, cx + w, cy + h), stream=buf.getvalue())

    def file(self, rel, r, flip=False):
        p = GFX / rel
        used.append(p)
        with Image.open(p) as im0:
            iw, ih = im0.size
            if flip:
                im = im0.convert("RGBA").transpose(Image.FLIP_TOP_BOTTOM)
                self.image(im, r)
                return
        x0, y0, x1, y1 = r
        k = min((x1 - x0) / iw, (y1 - y0) / ih)
        w, h, cx, cy = iw * k / 2, ih * k / 2, (x0 + x1) / 2, (y0 + y1) / 2
        self.p.insert_image(fitz.Rect(cx - w, cy - h, cx + w, cy + h), stream=p.read_bytes())


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()[:16]


def brushes(name):
    return read_brush((MOD / "brushes" / f"{name}.brush").read_bytes())


def upright(gfx, entry):
    return cut(gfx, entry["uv"]).transpose(Image.FLIP_TOP_BOTTOM)


def caption(s, x, y, rel, note, max_w=None):
    with Image.open(GFX / rel) as im:
        iw, ih = im.size
    s.text(x, y, pathlib.Path(rel).name, 8.8, TEXT, "b", width=max_w)
    s.text(x, y + 12.5, f"{iw}×{ih} · {note}", 8.2, MUTED, width=max_w)
    s.text(x, y + 24, "SHA256 " + sha(GFX / rel), 7.8, GREEN, width=max_w)


def lances(doc):
    s = Sheet(doc, 104, "亡灵主宰 · V4.5 骑枪武器系统 · 库存图标、战场图集与技能图标", "6 把骑枪：库存大小图标、常规 / 沾血战场贴图与两个主动技能",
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
    s = Sheet(doc, 105, "亡灵主宰 · V4.5 自制身甲尸体覆盖层 · pale_corpse_marks.brush", "13 套自制身甲倒地贴图：原样、中箭（_arrows）与中标枪（_javelin）",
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
    s = Sheet(doc, 106, "亡灵主宰 · 升阶粒子与地面冲锋/俯冲落点标记", "升阶动画粒子（5 类 × 4 色）、冲锋与空中俯冲/飞跃落点标记（14 刷）及空白画布",
              "粒子由 pale_promotion.js 与第 66 页的法阵叠加播放；pale_charge_marks.brush 同时承载地面冲锋与 V4.5 飞行俯冲 / 飞跃障碍地面标记。")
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
    s.box((650, 114, 980, 468))
    own, marks = brushes("pale_charge_marks"), Image.open(GFX / "pale_charge_marks.png").convert("RGBA")
    register_rel("pale_charge_marks.png")
    for i, (kind, name, tiers) in enumerate((
        ("step", "途经格 _step", ("clear", "caution", "danger")),
        ("land", "冲锋落点 _land", ("clear", "caution", "danger")),
        ("alt", "备选落点 _alt", ("clear", "caution", "danger")),
        ("dive", "俯冲落点 _dive", ("clear", "caution", "danger")),
        ("flyover", "飞跃障碍 _flyover", ("clear", "caution")),
    )):
        y = 142 + i * 54
        s.text(662, y + 28, name, 8.6, TEXT)
        for j, tier in enumerate(tiers):
            s.image(upright(marks, own[f"pale_charge_{kind}_{tier}"]), (778 + j * 62, y, 830 + j * 62, y + 48))
            if i == 0:
                s.text(804 + j * 62, 134, ("安全", "有风险", "危险")[j], 8.2, GOLD, "b", center=True)
    caption(s, 662, 424, "pale_charge_marks.png", f"{len(own)} 刷（含 5 枚飞行俯冲/飞跃标记）", max_w=308)
    s.box((650, 478, 980, 664))
    s.box((662, 490, 756, 584), FIELD)
    s.file("pale_mount_canvas.png", (662, 490, 756, 584), flip=True)
    s.file("pale_flight_fx.png", (766, 490, 860, 584), flip=True)
    caption(s, 662, 600, "pale_mount_canvas.png", "地面与飞行头像防裁切透明画布", max_w=308)


# ---------------------------------------------------------------------------
# Section 五 (Pages 107–125): V4.5 Flight Units & Flying Cavalry System
# ---------------------------------------------------------------------------

def flight_loading_2k(doc):
    s = Sheet(doc, 107, "五、现行实装 · V4.5 飞行单位与飞行骑兵系统 · 2K 战斗载入油画",
              "新增 5 张 2K 暗色中世纪叙事战斗载入图（2560×1440 Progressive 4:4:4 JPG）",
              "沿用 1.7.12 边缘保护柔化校准基线（1080p 比对亮度中位 70–75、LapRMS 10–15），零贴纸剪贴，全数按 2K 原分辨率嵌入。")
    screens = [
        ("ui/screens/pale_flight_battle_swamp_wyverns.jpg", "沼泽毒雾 · 兽人飞龙骑手空袭（pale_flight_battle_swamp_wyverns.jpg）"),
        ("ui/screens/pale_flight_battle_sanctum_gryphon.jpg", "圣廷高空 · 圣廷狮鹫与飞马骑士冲锋（pale_flight_battle_sanctum_gryphon.jpg）"),
        ("ui/screens/pale_flight_battle_mountain_gryphons.jpg", "寒岭峭壁 · 荒野狮鹫与巨鹰巢穴激战（pale_flight_battle_mountain_gryphons.jpg）"),
        ("ui/screens/pale_flight_battle_night_swarms.jpg", "荒坟夜幕 · 血翼巨蝠、荒坟鸦群与霜翼渡鸦夜袭（pale_flight_battle_night_swarms.jpg）"),
        ("ui/screens/pale_flight_battle_flamewing_boss.jpg", "黑金字塔熔火 · 炎翼双足飞龙 Boss 决战（pale_flight_battle_flamewing_boss.jpg）"),
    ]
    boxes = [
        (44, 114, 498, 376),
        (514, 114, 980, 376),
        (44, 388, 344, 658),
        (358, 388, 662, 658),
        (676, 388, 980, 658),
    ]
    for (rel, note), (x0, y0, x1, y1) in zip(screens, boxes):
        s.box((x0, y0, x1, y1))
        s.file(rel, (x0 + 8, y0 + 8, x1 - 8, y1 - 44))
        s.text(x0 + 10, y1 - 28, note, 8.2, TEXT, "b", width=x1 - x0 - 20)
        s.text(x0 + 10, y1 - 14, f"2560×1440 · SHA256 {sha(GFX / rel)}", 7.8, GREEN, width=x1 - x0 - 20)


def flight_p5_banners(doc):
    evts = json.loads(MANIFEST_JSON.read_text(encoding="utf-8"))["p5_events_43"]
    group_titles = [
        ("P5 大地图叙事事件横幅（一 · #01–#09）：野外驯获与飞兽营地日常", "640×256（5:2）Progressive 4:4:4 JPG，§1.7.12 油画柔化校准（p90–p10 80–112，LapRMS 35–45），零胸像拼贴。"),
        ("P5 大地图叙事事件横幅（二 · #10–#18）：双翼整备、腐鹫争食与地面群兽联动", "每幅均由 16:9 暗色中世纪叙事油画母图定向取景裁切，确保飞兽双翼、枝头哨卫与前景人物零截断。"),
        ("P5 大地图叙事事件横幅（三 · #19–#27）：亡灵法师导师与飞兽、梦魇及冥渊巨蛇互动", "严格核对《术语表.md》角色装备与亡灵主宰军阵细节（亡灵法师导师、常驻行尸、骸骨巨鹰与亡灵双足飞龙）。"),
        ("P5 大地图叙事事件横幅（四 · #28–#36）：亡灵法师导师与常驻亡灵、锁魂者及骷髅领主", "涵盖魂契墨印、雪夜尸墙、无头骑士誓言、二三阶纯灵体幽魂与常驻骷髅弓手演武叙事。"),
        ("P5 大地图叙事事件横幅（五 · #37–#43）：尸妖王披风终局事件与工匠行会联动", "至此全模组 43 幅 P5 大地图事件油画横幅 100% 原分辨率收录完毕。"),
    ]
    for pg_i in range(5):
        chunk = evts[pg_i * 9 : (pg_i + 1) * 9]
        t_str, l_str = group_titles[pg_i]
        s = Sheet(doc, 108 + pg_i, "五、现行实装 · V4.5 飞行系统 · P5 大地图叙事事件横幅", t_str, l_str)
        for j, ev in enumerate(chunk):
            c, r = j % 3, j // 3
            x0 = 44 + c * 316
            y0 = 114 + r * 184
            rel = f"ui/events/pale/{ev['banner_file']}"
            s.box((x0, y0, x0 + 304, y0 + 174))
            s.file(rel, (x0 + 6, y0 + 6, x0 + 298, y0 + 123))
            s.text(x0 + 8, y0 + 138, f"#{ev['index']:02d} {ev['title_zh']}", 8.6, TEXT, "b", width=288)
            s.text(x0 + 8, y0 + 152, f"{ev['banner_file']} · 640×256", 7.8, MUTED, width=288)
            s.text(x0 + 8, y0 + 165, f"SHA256 {sha(GFX / rel)}", 7.5, GREEN, width=288)


def _composite_mount_upright(m_atl, m_own, mid, suf=""):
    keys = [k for k in (f"pale_mount_back_{mid}{suf}", f"pale_mount_saddle_{mid}{suf}", f"pale_mount_front_{mid}{suf}") if k in m_own]
    min_x = min(m_own[k]["xy"][0] for k in keys)
    max_x = max(m_own[k]["xy"][1] for k in keys)
    min_y = min(m_own[k]["xy"][2] for k in keys)
    max_y = max(m_own[k]["xy"][3] for k in keys)
    bw = max(8, int(round(max_x - min_x)) + 4)
    bh = max(8, int(round(max_y - min_y)) + 4)
    canvas = Image.new("RGBA", (bw, bh), (0, 0, 0, 0))
    for k in keys:
        ent = m_own[k]
        spr = upright(m_atl, ent)
        x0, x1, y0, y1 = ent["xy"]
        tw = max(1, int(round(x1 - x0)))
        th = max(1, int(round(y1 - y0)))
        if spr.size != (tw, th):
            spr = spr.resize((tw, th), Image.LANCZOS)
        px = int(round(x0 - min_x)) + 2
        py = int(round(max_y - y1)) + 2
        canvas.alpha_composite(spr, (px, py))
    return canvas


def _draw_mount_species_card(s, x0, y0, w, h, m_atl, m_own, w_atl, w_own, mid, zh_name):
    s.box((x0, y0, x0 + w, y0 + h))
    s.box((x0 + 4, y0 + 24, x0 + w - 4, y0 + h - 42), FIELD, None)
    s.text(x0 + 8, y0 + 16, f"{zh_name}（{mid}）", 8.4, GOLD, "b", width=w - 16)
    # Show upright full 3-layer folded and spread `_air` mounts + wreck + 4 variant 70x70 icons
    hw = (w - 16) // 3
    for k_idx, suf in enumerate(("", "_air")):
        bx0 = x0 + 6 + k_idx * hw
        im_full = _composite_mount_upright(m_atl, m_own, mid, suf)
        s.image(im_full, (bx0, y0 + 28, bx0 + hw - 2, y0 + h - 46))
    im_w = upright(w_atl, w_own[f"pale_mount_wreck_{mid}_v0"])
    s.image(im_w, (x0 + 6 + 2 * hw, y0 + 42, x0 + w - 8, y0 + h - 48))
    ic_step = min(38, (w - 16) // 4)
    ic_sz = min(34, ic_step - 3)
    for vi in range(4):
        vtag = "" if vi == 0 else f"_v{vi}"
        rel_ic = f"ui/items/mounts/pale_mount_{mid}{vtag}_70x70.png"
        ix = x0 + 8 + vi * ic_step
        s.file(rel_ic, (ix, y0 + h - 39, ix + ic_sz, y0 + h - 39 + ic_sz))


def flight_mounts_pages(doc):
    # Page 113: Wyverns (5) + T5 Bone Dragon (1)
    s = Sheet(doc, 113, "五、现行实装 · V4.5 飞行坐骑图鉴（一）· 双足飞龙类与 T5 冥渊骨龙",
              "5 种双足飞龙（T2 幼龙 / T3 巨兽 / T4 冥铁骸骨飞龙）与 T5 终阶真龙「冥渊骨龙」（各 4 变体）",
              "每卡依次展示收翼驻地态、展翼悬空态（_air）、无鞍侧卧残骸与 v0–v3 四枚朝左 70×70 库存图标（轮廓锁定 IoU ≥ 0.97）。")
    wy_atl, wy_own = Image.open(GFX / "pale_mounts_wyvern.png").convert("RGBA"), brushes("pale_mounts_wyvern")
    wy_w_atl, wy_w_own = Image.open(GFX / "pale_mounts_wyvern_wrecks.png").convert("RGBA"), brushes("pale_mounts_wyvern_wrecks")
    be_atl, be_own = Image.open(GFX / "pale_mounts_bats_endgame.png").convert("RGBA"), brushes("pale_mounts_bats_endgame")
    be_w_atl, be_w_own = Image.open(GFX / "pale_mounts_bats_endgame_wrecks.png").convert("RGBA"), brushes("pale_mounts_bats_endgame_wrecks")
    t5_atl, t5_own = Image.open(GFX / "pale_mounts_t5_dragon.png").convert("RGBA"), brushes("pale_mounts_t5_dragon")
    t5_w_atl, t5_w_own = Image.open(GFX / "pale_mounts_t5_dragon_wrecks.png").convert("RGBA"), brushes("pale_mounts_t5_dragon_wrecks")

    p113_specs = [
        (wy_atl, wy_own, wy_w_atl, wy_w_own, "wyvern_young", "T2 驯化双足飞龙幼龙"),
        (wy_atl, wy_own, wy_w_atl, wy_w_own, "undead_wyvern_young", "T2 亡灵双足飞龙幼龙"),
        (wy_atl, wy_own, wy_w_atl, wy_w_own, "wyvern_tamed", "T3 驯化双足飞龙"),
        (wy_atl, wy_own, wy_w_atl, wy_w_own, "undead_wyvern", "T3 亡灵双足飞龙"),
        (be_atl, be_own, be_w_atl, be_w_own, "nether_bone_wyvern", "T4 冥铁骸骨飞龙"),
        (t5_atl, t5_own, t5_w_atl, t5_w_own, "bone_dragon", "T5 冥渊骨龙（终阶真龙）"),
    ]
    for i, (ma, mo, wa, wo, mid, zh) in enumerate(p113_specs):
        _draw_mount_species_card(s, 44 + (i % 3) * 316, 114 + (i // 3) * 276, 304, 266, ma, mo, wa, wo, mid, zh)

    # Page 114: Raptors (6) & Vultures (2)
    s = Sheet(doc, 114, "五、现行实装 · V4.5 飞行坐骑图鉴（二）· 巨鹰类与腐鹫类",
              "6 种巨鹰（驯化 / 沙漠 / 驯化寒岭 / 黄金 / 亡灵 / 骸骨）与 2 种腐鹫（葬沙腐鹫 / 焦骨腐鹫）",
              "全部采用 16:9 宽幅母图（1820×1024）制作，展翼翼展达 275–295 px，双目正偏 3/4 透视清晰且骑手双姿态零遮脸。")
    rv_atl, rv_own = Image.open(GFX / "pale_mounts_raptor_vulture.png").convert("RGBA"), brushes("pale_mounts_raptor_vulture")
    rv_w_atl, rv_w_own = Image.open(GFX / "pale_mounts_raptor_vulture_wrecks.png").convert("RGBA"), brushes("pale_mounts_raptor_vulture_wrecks")
    p114_specs = [
        ("tamed_eagle", "T2 驯化巨鹰"), ("desert_eagle", "T2 沙漠巨鹰"), ("frost_eagle_mount", "T3 驯化寒岭巨鹰"), ("golden_eagle", "T3 黄金巨鹰"),
        ("undead_eagle", "T2 亡灵巨鹰"), ("bone_eagle", "T3 骸骨巨鹰"), ("carrion_vulture", "T2 葬沙腐鹫"), ("ash_vulture", "T3 焦骨腐鹫"),
    ]
    for i, (mid, zh) in enumerate(p114_specs):
        _draw_mount_species_card(s, 44 + (i % 4) * 236, 114 + (i // 4) * 276, 226, 266, rv_atl, rv_own, rv_w_atl, rv_w_own, mid, zh)

    # Page 115: Gryphons (5) & Bespoke Bretonnian Pegasus (5)
    s = Sheet(doc, 115, "五、现行实装 · V4.5 飞行坐骑图鉴（三）· 狮鹫类与飞马类",
              "5 种狮鹫（驯化 / 皇家 / 圣廷 / 亡灵 / 冥骸）与 5 种巴托尼亚风格全生物定制飞马（含专属侧卧残骸）",
              "飞马类全部采用 16:9 宽幅完整生物母图定制（飞马 / 皇家飞马 / 无角圣廷飞马 / 亡灵飞马 / 无腿骸骨飞马，展翼 235–264 px，双态零遮脸）。")
    pg_atl, pg_own = Image.open(GFX / "pale_mounts_pegasus_gryphon.png").convert("RGBA"), brushes("pale_mounts_pegasus_gryphon")
    pg_w_atl, pg_w_own = Image.open(GFX / "pale_mounts_pegasus_gryphon_wrecks.png").convert("RGBA"), brushes("pale_mounts_pegasus_gryphon_wrecks")
    p115_specs = [
        ("tamed_gryphon", "T3 驯化狮鹫"), ("royal_gryphon", "T4 皇家狮鹫"), ("sanctum_gryphon", "T4 圣廷狮鹫"),
        ("undead_gryphon", "T3 亡灵狮鹫"), ("dread_gryphon", "T4 冥骸狮鹫"),
        ("pegasus", "T2 飞马"), ("royal_pegasus", "T3 皇家飞马"), ("sanctum_pegasus", "T4 圣廷飞马"),
        ("undead_pegasus", "T2 亡灵飞马"), ("bone_pegasus", "T3 骸骨飞马"),
    ]
    for i, (mid, zh) in enumerate(p115_specs):
        _draw_mount_species_card(s, 44 + (i % 5) * 188, 114 + (i // 5) * 276, 180, 266, pg_atl, pg_own, pg_w_atl, pg_w_own, mid, zh)

    # Page 116: Giant Bats (3) + All 24 Camp Preview Family Sheets (`flight_<family>_v0..v3.png`)
    s = Sheet(doc, 116, "五、现行实装 · V4.5 飞行坐骑图鉴（四）· 巨蝠类与 24 张营地整备分层表",
              "3 种巨蝠（暗洞巨蝠 / 猎空巨蝠 / 血翼巨蝠）及六大飞行坐骑种类 v0–v3 营地整备面板表（172×148 零越界）",
              "营地预览表每坐骑 10 槽（驻地/翼伤/展翼悬空前后层），同时供营地坐骑面板与 V4.5 坐骑升阶/缚骨重塑动画高分合成调用。")
    for i, (mid, zh) in enumerate((("cave_bat", "T1 暗洞巨蝠"), ("sky_hunter_bat", "T2 猎空巨蝠"), ("vampiric_bat_mount", "T3 血翼巨蝠"))):
        _draw_mount_species_card(s, 44 + i * 316, 114, 304, 232, be_atl, be_own, be_w_atl, be_w_own, mid, zh)

    s.box((44, 356, 980, 664))
    s.text(56, 376, "六大飞行坐骑种类营地整备分层表（flight_<family>_v0..v3.png · 共 24 张原分辨率 PNG，此处展示 v0 并全量建档 v0–v3）", 9.5, GOLD, "b")
    fams = [("wyvern", "双足飞龙类 6×10"), ("raptor", "巨鹰类 6×10"), ("vulture", "腐鹫类 2×10"),
            ("gryphon", "狮鹫类 5×10"), ("pegasus", "飞马类 5×10"), ("giant_bat", "巨蝠类 3×10")]
    for fi, (fk, flbl) in enumerate(fams):
        fx = 56 + (fi % 3) * 306
        fy = 386 + (fi // 3) * 136
        s.box((fx, fy, fx + 296, fy + 128), FIELD)
        s.file(f"ui/mounts/preview/flight_{fk}_v0.png", (fx + 4, fy + 4, fx + 292, fy + 104))
        for vi in (1, 2, 3):
            register_rel(f"ui/mounts/preview/flight_{fk}_v{vi}.png")
        s.text(fx + 8, fy + 120, f"flight_{fk}_v0..v3.png（{flbl} · 4 变体）", 8.0, TEXT, "b", width=280)


def flight_bardings_pages(doc):
    # Register all 96 formal armor 70x70 icons + all 864 camp barding layer PNGs while drawing full visual gallery!
    register_glob("ui/mounts/preview/*_back*.png")
    register_glob("ui/mounts/preview/*_front*.png")
    register_glob("ui/items/mounts/armor/pale_marmor_*.png")

    s = Sheet(doc, 117, "五、现行实装 · V4.5 三维像素锁定翼铠系统（一）· 15 套翼铠图标与营地层",
              "12 套飞兽专属三维翼铠（v0–v3 共 96 枚图标）+ 3 套巴托尼亚飞马三维定制翼铠（共 1,080 刷）",
              "全部基于同源无甲坐骑母图做像素锁定三维提取（躯干 IoU ≥ 0.97，零局部贴片拼合），具备真实 _damaged 战损缺口、驻地/_air 双态及 864 张 172×148 营地预览层。")
    canonical_12 = [
        ("wyvern_hide_saddle", "飞龙皮鞍具"), ("crude_wyvern_barding", "兽人粗锻飞龙甲"), ("bone_wyvern_barding", "骸骨飞龙甲"),
        ("nether_wyvern_barding", "冥铁飞龙重铠"), ("bat_leather_harness", "暗蝠轻皮鞍带"), ("bone_bat_harness", "骸骨巨蝠甲"),
        ("feathered_caparison", "羽饰披甲"), ("raptor_scale_barding", "巨鹰轻鳞甲"), ("gryphon_mail_barding", "狮鹫锁子鞍甲"),
        ("gryphon_plate_barding", "狮鹫皇家板铠"), ("blessed_gryphon_barding", "圣廷狮鹫圣铠"), ("nether_gryphon_barding", "冥铁狮鹫重铠"),
    ]
    for i, (aid, azh) in enumerate(canonical_12):
        c, r = i % 4, i // 4
        x0, y0 = 44 + c * 236, 114 + r * 124
        s.box((x0, y0, x0 + 226, y0 + 116))
        s.text(x0 + 8, y0 + 16, f"{azh}（{aid}）", 8.4, GOLD, "b", width=210)
        for vi in range(4):
            vtag = "" if vi == 0 else f"_v{vi}"
            s.file(f"ui/items/mounts/armor/pale_marmor_{aid}{vtag}_70x70.png", (x0 + 8 + vi * 53, y0 + 24, x0 + 56 + vi * 53, y0 + 72))
            s.text(x0 + 32 + vi * 53, y0 + 86, f"v{vi}", 7.8, MUTED, center=True)
        s.text(x0 + 8, y0 + 105, "含完好 / _damaged × 驻地 / _air × 前后层", 7.6, TEXT, width=210)

    # Bottom row of p.117: representative 172x148 camp barding preview cells (including 3 Pegasus wing-cuff bardings!)
    s.box((44, 492, 980, 664))
    s.text(56, 512, "营地整备翼铠分层预览代表样张（172×148 零裁切 · 全 864 张已同步收录进 asset_index.json）", 9.5, GOLD, "b")
    camp_samples = [
        ("wyvern_hide_saddle_wyvern_front_air.png", "飞龙皮鞍 _air"),
        ("nether_wyvern_barding_wyvern_front_air.png", "冥铁飞龙甲 _air"),
        ("raptor_scale_barding_raptor_front_air.png", "巨鹰轻鳞甲 _air"),
        ("gryphon_plate_barding_gryphon_front_air.png", "狮鹫板铠 _air"),
        ("linen_caparison_pegasus_front_air.png", "飞马布衣披甲 _air"),
        ("mail_barding_pegasus_front_air.png", "飞马锁子鞍甲 _air"),
        ("bone_barding_pegasus_front_air.png", "飞马骸骨鞍甲 _air"),
        ("bone_bat_harness_giant_bat_front_air.png", "骸骨蝠甲 _air"),
    ]
    for ci, (cfn, clbl) in enumerate(camp_samples):
        cx = 56 + ci * 114
        s.box((cx, 522, cx + 108, 634), FIELD)
        s.file(f"ui/mounts/preview/{cfn}", (cx + 3, cx * 0 + 526, cx + 105, 628))
        s.text(cx + 54, 650, clbl, 7.8, TEXT, "b", center=True, width=106)

    # Page 118: All 4 `pale_marmor_*.png` 4096x2048 Full-Resolution Upright Barding Atlases
    s = Sheet(doc, 118, "五、现行实装 · V4.5 三维像素锁定翼铠系统（二）· 四大翼铠原分辨率战场图集",
              "四大翼铠图集（192 + 224 + 320 + 344 = 1,080 刷，0 历史遗留程序化贴图，全正立原尺寸嵌入）",
              "全部通过 SDBM64 哈希、严格 EOF、0 UV 重叠、0 绿/洋红溢色与 0 白边校验。")
    marmor_sheets = [
        ("pale_marmor_wyvern.png", "pale_marmor_wyvern", "双足飞龙三套翼铠"),
        ("pale_marmor_bats_endgame.png", "pale_marmor_bats_endgame", "冥铁飞龙甲与三套巨蝠鞍甲"),
        ("pale_marmor_raptor_vulture.png", "pale_marmor_raptor_vulture", "巨鹰与腐鹫跨体型翼铠"),
        ("pale_marmor_pegasus_gryphon.png", "pale_marmor_pegasus_gryphon", "六套狮鹫铠与三套巴托尼亚飞马铠"),
    ]
    for mi, (mpng, mbr, mnote) in enumerate(marmor_sheets):
        x0, y0 = 44 + (mi % 2) * 474, 114 + (mi // 2) * 276
        s.box((x0, y0, x0 + 462, y0 + 266))
        s.file(mpng, (x0 + 8, y0 + 8, x0 + 454, y0 + 216), flip=True)
        caption(s, x0 + 10, y0 + 228, mpng, f"{len(brushes(mbr))} 刷正立 · {mnote}", max_w=442)


def flight_solos_world_pets_pages(doc):
    # Page 119: 11 Wild Solo Flyers + Multi-Phase Flamewing Wyvern Boss (P1 + P2 = 72 brushes) + 4 Beast Atlases
    s = Sheet(doc, 119, "五、现行实装 · V4.5 独立飞行巨兽与黑金字塔炎翼飞龙领主",
              "11 种原生朝左荒野/亡灵飞行生物（各 35 刷）+ 炎翼双足飞龙领主双阶段（72 刷）",
              "独立飞行野兽全部去除马鞍与缰绳，按原版野兽朝左规范烘焙（含驻地、_air、_wingdmg、_dead 及中箭/中标枪尸体层）。")
    wb_atl, wb_own = Image.open(GFX / "pale_wyvern_beasts.png").convert("RGBA"), brushes("pale_wyvern_beasts")
    rb_atl, rb_own = Image.open(GFX / "pale_raptor_vulture_beasts.png").convert("RGBA"), brushes("pale_raptor_vulture_beasts")
    gb_atl, gb_own = Image.open(GFX / "pale_gryphon_beasts.png").convert("RGBA"), brushes("pale_gryphon_beasts")
    eb_atl, eb_own = Image.open(GFX / "pale_dark_endgame_beasts.png").convert("RGBA"), brushes("pale_dark_endgame_beasts")

    solos_12 = [
        (wb_atl, wb_own, "bust_wild_wyvern_young", "荒野双足飞龙幼龙"),
        (wb_atl, wb_own, "bust_wild_wyvern", "荒野双足飞龙"),
        (rb_atl, rb_own, "bust_wild_eagle", "荒野巨鹰"),
        (rb_atl, rb_own, "bust_frost_eagle", "荒野寒岭巨鹰"),
        (rb_atl, rb_own, "bust_bp_ash_vulture", "荒野腐鹫"),
        (gb_atl, gb_own, "bust_wild_gryphon", "荒野狮鹫（无鞍）"),
        (eb_atl, eb_own, "bust_vampiric_bat", "荒野血翼巨蝠（无鞍）"),
        (eb_atl, eb_own, "bust_rf_draugr_frost_raven", "霜翼渡鸦"),
        (eb_atl, eb_own, "bust_pale_barrow_crows", "荒坟鸦群（悬浮）"),
        (eb_atl, eb_own, "bust_bp_gargoyle", "石像鬼"),
        (eb_atl, eb_own, "bust_bp_flamewing_wyvern_boss", "炎翼双足飞龙 Boss · P1"),
        (eb_atl, eb_own, "bust_bp_flamewing_wyvern_boss_p2", "炎翼双足飞龙 Boss · P2"),
    ]
    for si, (satl, sown, skey, szh) in enumerate(solos_12):
        c, r = si % 4, si // 4
        x0, y0 = 44 + c * 236, 114 + r * 184
        s.box((x0, y0, x0 + 226, y0 + 176))
        s.box((x0 + 4, y0 + 22, x0 + 222, y0 + 154), FIELD, None)
        s.text(x0 + 8, y0 + 16, szh, 8.5, GOLD, "b", width=210)
        s.image(upright(satl, sown[skey]), (x0 + 6, y0 + 26, x0 + 108, y0 + 150))
        air_k = skey if skey.endswith("_p2") else f"{skey}_air"
        s.image(upright(satl, sown[air_k]), (x0 + 112, y0 + 26, x0 + 220, y0 + 150))
        s.text(x0 + 8, y0 + 168, skey, 7.5, MUTED, width=210)

    # Page 120: 10 World-Map `figure_*` Tokens + 44 Pet `70x70` Icons + 50 Orientation `70x70` Portraits
    s = Sheet(doc, 120, "五、现行实装 · V4.5 大地图飞行部队棋子、44 枚宠物图标与 50 枚行动条头像",
              "10 枚大地图漫游飞兽棋子（4 套 world 图集）+ 11 系驯养飞宠（v0–v3）+ 50 枚 70×70 朝向头像",
              "大地图 figure_* 棋子边缘做抗光晕亮度钳制，深色森林/雪原无白边；驯兽与死灵缚魂飞宠共享 v0–v3 外观变体。")
    s.box((44, 114, 980, 250))
    s.text(56, 132, "大地图漫游飞兽棋子（figure_* · 10 刷，分属 4 套 *_world.brush 原分辨率图集）", 9.5, GOLD, "b")
    world_sets = [
        ("pale_wyvern_world.png", "pale_wyvern_world"),
        ("pale_raptor_vulture_world.png", "pale_raptor_vulture_world"),
        ("pale_gryphon_world.png", "pale_gryphon_world"),
        ("pale_dark_endgame_world.png", "pale_dark_endgame_world"),
    ]
    wx = 56
    for wpng, wbr in world_sets:
        register_rel(wpng)
        watl, wown = Image.open(GFX / wpng).convert("RGBA"), brushes(wbr)
        for fid in sorted(wown):
            s.box((wx, 140, wx + 84, 224), FIELD)
            s.image(upright(watl, wown[fid]), (wx + 6, 146, wx + 78, 218))
            s.text(wx + 42, 238, fid.removeprefix("figure_"), 7.4, TEXT, center=True, width=82)
            wx += 92

    # Middle panel: 44 Pet 70x70 icons (`ui/items/accessory/companions/pale_pet_*_70x70.png`)
    pet_rels = register_glob("ui/items/accessory/companions/pale_pet_*_70x70.png")
    s.box((44, 260, 980, 452))
    s.text(56, 278, f"驯养与死灵飞宠库存图标（ui/items/accessory/companions/ · 共 {len(pet_rels)} 枚 70×70，此处展示 11 物种 v0–v1 代表）", 9.5, GOLD, "b")
    pet_v0s = [r for r in pet_rels if "_v1_" not in r and "_v2_" not in r and "_v3_" not in r]
    for pi, prel in enumerate(pet_v0s):
        px = 56 + pi * 83
        s.file(prel, (px, 288, px + 68, 356))
        v1_rel = prel.replace("_70x70.png", "_v1_70x70.png")
        if (GFX / v1_rel).is_file():
            s.file(v1_rel, (px + 8, 360, px + 60, 412))
        s.text(px + 34, 434, pathlib.Path(prel).stem.removeprefix("pale_pet_").removesuffix("_70x70"), 7.2, MUTED, center=True, width=80)

    # Bottom panel: 50 Orientation 70x70 icons (`ui/orientation/*.png`)
    or_rels = register_glob("ui/orientation/*.png")
    s.box((44, 462, 980, 664))
    s.text(56, 480, f"战斗行动条与军情朝向头像（ui/orientation/ · 共 {len(or_rels)} 枚 70×70 PNG，含炎翼 P1/P2 与 2 枚飞行军情大图）", 9.5, GOLD, "b")
    or_reps = [r for r in or_rels if "_v1_" not in r and "_v2_" not in r and "_v3_" not in r]
    for oi, orel in enumerate(or_reps[:15]):
        ox = 56 + oi * 61
        s.file(orel, (ox, 494, ox + 54, 548))
        s.text(ox + 27, 564, pathlib.Path(orel).stem.removesuffix("_orientation").removesuffix("_70x70"), 6.8, TEXT, center=True, width=59)
    for oi2, orel2 in enumerate([r for r in or_rels if "_v1_" in r][:15]):
        ox = 56 + oi2 * 61
        s.file(orel2, (ox, 580, ox + 50, 630))
        s.text(ox + 25, 646, pathlib.Path(orel2).stem.removesuffix("_orientation"), 6.6, MUTED, center=True, width=59)


def flight_gear_taxidermy_loot_pages(doc):
    # Register all item/upgrade/helmet/armor/weapon/shield/ammo/accessory/misc/consumable PNGs!
    register_glob("ui/items/armor/*orc_shaman*.png")
    register_glob("ui/items/weapons/*orc_shaman*.png")
    register_glob("ui/items/weapons/ranged/*wyvern_bone_javelin*.png")
    register_glob("ui/items/helmets/*noble_*.png")
    register_glob("ui/items/helmets/*orc_shaman*.png")
    register_glob("ui/items/armor_upgrades/*.png")
    register_glob("ui/items/shields/*wyvern*.png")
    register_glob("ui/items/ammo/eagle_quiver*.png")
    register_glob("ui/items/accessory/gryphon_talon_trophy*.png")
    register_glob("ui/items/misc/*.png")
    register_glob("ui/items/consumables/*.png")

    # Page 121: Enemy Flying Rider Gear Atlases (`pale_orc_flight`, `pale_orc_flight_corpse_marks`, `pale_noble_flight`, `pale_goblin_flight`)
    s = Sheet(doc, 121, "五、现行实装 · V4.5 三阵营飞行骑手专属军备图集与尸体箭枪覆盖层",
              "兽人萨满/翼袭手/飞龙骑手与飞龙毒骨标枪（52+8 刷）、贵族飞马/狮鹫骑士（36 刷）与地精蝠骑手（12 刷）",
              "严格区分绿皮躯干朝左与手持武器/人类贵族原生朝右规范；兽人萨满长袍配套 8 刷 _dead_arrows / _dead_javelin 防崩溃覆盖层。")
    gear_atlases = [
        ("pale_orc_flight.png", "pale_orc_flight", "兽人萨满装备、飞龙骑手肩甲与飞龙毒骨标枪（普通/红武）"),
        ("pale_noble_flight.png", "pale_noble_flight", "贵族狮鹫鹰盔、飞马翼盔与三阶披风肩甲"),
        ("pale_goblin_flight.png", "pale_goblin_flight", "地精蝠骨面具与暗洞/猎空蝠骑肩带（朝左）"),
        ("pale_orc_flight_corpse_marks.png", "pale_orc_flight_corpse_marks", "兽人萨满长袍倒地中箭 / 中标枪覆盖层"),
    ]
    for gi, (gpng, gbr, gnote) in enumerate(gear_atlases):
        x0, y0 = 44 + (gi % 2) * 474, 114 + (mi_g := gi // 2) * 204
        s.box((x0, y0, x0 + 462, y0 + 194))
        s.file(gpng, (x0 + 8, y0 + 8, x0 + 454, y0 + 146), flip=True)
        caption(s, x0 + 10, y0 + 156, gpng, f"{len(brushes(gbr))} 刷正立 · {gnote}", max_w=442)

    s.box((44, 526, 980, 664))
    s.text(56, 544, "骑手掉落、飞龙毒骨标枪（含红武/空袋）与可穿戴装备库存图标（70×140 大图与 70×70 小图全量收录）", 9.5, GOLD, "b")
    rider_icons = [
        ("ui/items/armor/inventory_orc_shaman_robe_01.png", "萨满骨袍"),
        ("ui/items/helmets/icon_orc_shaman_crown_01.png", "萨满颅冠"),
        ("ui/items/weapons/orc_shaman_staff_01.png", "萨满图腾杖"),
        ("ui/items/weapons/ranged/wyvern_bone_javelin_140.png", "飞龙毒骨标枪"),
        ("ui/items/weapons/ranged/named_wyvern_bone_javelin_140.png", "命名毒骨标枪"),
        ("ui/items/helmets/noble_gryphon_helm_01_70x140.png", "贵族狮鹫盔"),
        ("ui/items/helmets/noble_pegasus_winged_helm_01_70x140.png", "贵族飞马翼盔"),
        ("ui/items/shields/inventory_wyvern_scale_shield_01.png", "双足飞龙鳞盾"),
        ("ui/items/shields/inventory_flamewing_wyvern_shield_01.png", "炎翼龙鳞大盾"),
        ("ui/items/ammo/eagle_quiver_of_arrows_01.png", "巨鹰箭袋"),
        ("ui/items/ammo/eagle_quiver_of_arrows_01_empty.png", "巨鹰空箭袋"),
        ("ui/items/accessory/gryphon_talon_trophy_01.png", "狮鹫猎空爪坠"),
    ]
    for ri, (rrel, rlbl) in enumerate(rider_icons):
        rx = 54 + ri * 76
        s.file(rrel, (rx, 552, rx + 70, 640))
        s.text(rx + 35, 654, rlbl, 7.2, TEXT, center=True, width=74)

    # Page 122: 3 Taxidermy Atlases (`48 + 78 + 210 = 336` brushes) + 5 Upgrade Icons + 13 Crafting Materials
    s = Sheet(doc, 122, "五、现行实装 · V4.5 标本护甲升级、龙鳞重盾与 13 种飞兽锻造素材",
              "5 套飞兽标本护甲升级（前后统一世界坐标 1:1 锁缝切分）+ 2 面龙盾 + 13 种战利品与药水",
              "护甲升级先按人类胸甲全宽统一拟合，再做 bust_head_01 下颌避让与前后层拆分，确保双肩饱满贴合且零遮挡胡须/面甲。")
    tax_atlases = [
        ("pale_taxidermy_p4_1.png", "pale_taxidermy_p4_1", "飞龙鳞片披肩 + 焦羽防火斗篷"),
        ("pale_taxidermy_p4_2.png", "pale_taxidermy_p4_2", "狮鹫羽披肩（含别名全集）"),
        ("pale_taxidermy_p4_34.png", "pale_taxidermy_p4_34", "寒岭冰羽披肩 + 黑曜石护心板 + 双龙盾 + 巨鹰箭袋"),
    ]
    for ti, (tpng, tbr, tnote) in enumerate(tax_atlases):
        x0 = 44 + ti * 316
        s.box((x0, 114, x0 + 304, 344))
        s.file(tpng, (x0 + 8, 122, x0 + 296, 294), flip=True)
        caption(s, x0 + 10, 304, tpng, f"{len(brushes(tbr))} 刷 · {tnote}", max_w=284)

    s.box((44, 356, 980, 488))
    s.text(56, 374, "5 套标本护甲升级库存图标（70×140 叠加大图 + 70×70 图标，共 162 枚变体与规范别名全量建档）", 9.5, GOLD, "b")
    upgs = [
        ("wyvern_scales", "飞龙鳞片披肩"), ("ash_vulture_cloak", "焦羽防火斗篷"), ("gryphon_mantle", "狮鹫羽披肩"),
        ("frost_eagle_cloak", "寒岭冰羽披肩"), ("gargoyle_obsidian_plate", "黑曜石护心板"),
    ]
    for ui, (uid, uzh) in enumerate(upgs):
        ux = 56 + ui * 184
        s.file(f"ui/items/armor_upgrades/inventory_{uid}_01.png", (ux, 382, ux + 64, 466))
        s.file(f"ui/items/armor_upgrades/icon_{uid}_01.png", (ux + 70, 396, ux + 134, 460))
        s.text(ux + 68, 480, uzh, 8.2, TEXT, "b", center=True, width=172)

    s.box((44, 498, 980, 664))
    s.text(56, 516, "13 种飞兽解剖锻造素材与 2 种夜视/剧毒炼金消耗品（70×70）", 9.5, GOLD, "b")
    misc_13 = [
        ("wyvern_scales", "飞龙鳞片"), ("wyvern_venom_gland", "飞龙毒腺"), ("wyvern_venom_paste", "飞龙剧毒涂膏"),
        ("eagle_feathers", "巨鹰羽毛"), ("frost_eagle_plumes", "寒岭巨鹰羽毛"), ("ash_vulture_feathers", "腐鹫焦羽"),
        ("gryphon_feathers", "狮鹫羽毛"), ("gryphon_talons", "狮鹫弯爪"), ("frost_raven_feathers", "霜翼渡鸦羽毛"),
        ("vampiric_bat_membrane", "血翼蝠膜"), ("night_bat_hawk_elixir", "夜蝠鹰眼药水"), ("gargoyle_obsidian", "石像鬼黑曜核"),
        ("flamewing_wyvern_remains", "炎翼飞龙遗骸"),
    ]
    for mi, (mid, mzh) in enumerate(misc_13):
        mx = 56 + mi * 70
        s.file(f"ui/items/misc/{mid}.png", (mx, 530, mx + 62, 592))
        s.text(mx + 31, 612 + (mi % 2) * 14, mzh, 7.3, TEXT, center=True, width=68)


def flight_skills_and_vfx_pages(doc):
    # Page 123: All 89 Flight Skill/Status PNGs (`50` active/status + `38` Rec.601 `_sw` + `pale_grounded`) + 5 Stance/Intel UI Icons
    s = Sheet(doc, 123, "五、现行实装 · V4.5 飞行技能、状态与大地图军情图标全集",
              "51 枚 56×56 主动技能与状态图标 + 38 枚 Rec.601（1.00）禁用态 _sw + 5 枚军情/姿态徽标",
              "所有技能均同步打包进 6 套 pale_flight*_icons.brush（共 110 刷，含施放飘字 Overlay、20×20 血条 IconMini 与 46×46 行动条头像）。")
    flight_sk_all = sorted(
        p.name for p in (GFX / "skills").glob("*.png")
        if (p.name.startswith("pale_") or p.name.startswith("orc_shaman_"))
        and not p.name.startswith("pale_lance_")
    )
    # Register every flight skill PNG (including `_sw.png`) and draw all non-`_sw` + paired `_sw`!
    actives = []
    for fn in flight_sk_all:
        register_rel(f"skills/{fn}")
        if not fn.endswith("_sw.png"):
            actives.append(fn)

    # Filter out pre-existing non-flight `pale_*` skills from pages 35-40 / 97 by checking against our 51 flight skills
    flight_51_prefixes = (
        "orc_shaman_", "pale_take_off", "pale_land", "pale_fly_over", "pale_pass_under", "pale_wing_buffet_takeoff",
        "pale_airborne", "pale_grounded", "pale_forced_landing", "pale_wing_injury", "pale_stance_lock",
        "pale_rider_stunned_aloft", "pale_beast_charge", "pale_wyvern_", "pale_mount_wyvern_", "pale_mount_bone_dragon_",
        "pale_flamewing_", "pale_orc_", "pale_eagle_", "pale_vulture_", "pale_mount_vulture_", "pale_gryphon_",
        "pale_bat_", "pale_mount_bat_", "pale_crow_", "pale_frost_", "pale_gargoyle_",
    )
    flight_51 = [fn for fn in actives if fn.startswith(flight_51_prefixes)]
    for idx, fn in enumerate(flight_51):
        c, r = idx % 9, idx // 9
        x0, y0 = 44 + c * 104, 114 + r * 82
        s.box((x0, y0, x0 + 98, y0 + 76))
        s.file(f"skills/{fn}", (x0 + 6, y0 + 6, x0 + 50, y0 + 50))
        sw_fn = fn[:-4] + "_sw.png"
        if (GFX / "skills" / sw_fn).is_file():
            s.file(f"skills/{sw_fn}", (x0 + 54, y0 + 12, x0 + 88, y0 + 46))
        s.text(x0 + 49, y0 + 66, fn[:-4].removeprefix("pale_"), 6.8, TEXT, center=True, width=92)

    # Bottom right of p.123: 5 UI icons (`pale_intel_flying_{rider,squad}.png` + `pale_stance_{airborne,grounded,wing_injury}.png`)
    ui_icons_5 = [
        ("ui/icons/pale_intel_flying_rider.png", "飞行骑手军情"),
        ("ui/icons/pale_intel_flying_squad.png", "飞行编队军情"),
        ("ui/icons/pale_stance_airborne.png", "悬空姿态标"),
        ("ui/icons/pale_stance_grounded.png", "驻地姿态标"),
        ("ui/icons/pale_stance_wing_injury.png", "翼伤姿态标"),
    ]
    s.box((668, 524, 980, 664))
    s.text(678, 542, "军情侦察与营地姿态小图标（32×32）", 9.0, GOLD, "b")
    for ui_i, (urel, ulbl) in enumerate(ui_icons_5):
        ux = 680 + ui_i * 58
        s.file(urel, (ux, 556, ux + 44, 600))
        s.text(ux + 22, 620 + (ui_i % 2) * 14, ulbl, 7.0, TEXT, center=True, width=56)

    # Page 124: 6 `pale_flight*_icons.png` Atlases + 3 `pale_flight*_fx.png` Atlases (12 Painted VFX + Shadows/Nets)
    s = Sheet(doc, 124, "五、现行实装 · V4.5 图标浮现图集（6 张）与战场粒子特效图集（3 张）",
              "6 套 Overlay / IconMini 图标图集（110 刷）与 3 套手绘战场粒子特效图集（42 刷）",
              "火焰吐息、图腾绿芒、毒液飞溅、腐鹫余烬、蝠啸声波、寒鸦冰雾与黑曜碎块均由原生黑底母图无损软提取 Alpha。")
    icon_sheets_6 = [
        ("pale_flight_icons.png", "pale_flight_icons"),
        ("ui/pale_flight_p3_icons.png", "pale_flight_p3_icons"),
        ("ui/pale_flight_p4_1_icons.png", "pale_flight_p4_1_icons"),
        ("ui/pale_flight_p4_2_icons.png", "pale_flight_p4_2_icons"),
        ("ui/pale_flight_p4_34_icons.png", "pale_flight_p4_34_icons"),
        ("ui/pale_flight_t5_dragon_icons.png", "pale_flight_t5_dragon_icons"),
    ]
    for ii, (ipng, ibr) in enumerate(icon_sheets_6):
        x0 = 44 + (ii % 3) * 316
        y0 = 114 + (ii // 3) * 136
        s.box((x0, y0, x0 + 304, y0 + 128))
        s.file(ipng, (x0 + 8, y0 + 8, x0 + 150, y0 + 118), flip=True)
        caption(s, x0 + 158, y0 + 42, ipng, f"{len(brushes(ibr))} 刷正立", max_w=138)

    fx_sheets_3 = [
        ("pale_flight_p3_fx.png", "pale_flight_p3_fx", "飞龙毒液/图腾弹道、四档昼夜飞行阴影与大翼捕网"),
        ("pale_flight_p4_1_fx.png", "pale_flight_p4_1_fx", "腐鹫余烬弹道、余烬光环与寒岭冰霜粒子"),
        ("pale_flight_p4_34_fx.png", "pale_flight_p4_34_fx", "炎翼龙息火锥/焦痕、蝠啸声波、鸦羽爆散与黑曜碎裂"),
    ]
    for fi, (fpng, fbr, fnote) in enumerate(fx_sheets_3):
        x0 = 44 + fi * 316
        s.box((x0, 392, x0 + 304, 664))
        s.file(fpng, (x0 + 8, 400, x0 + 296, 608), flip=True)
        caption(s, x0 + 10, 620, fpng, f"{len(brushes(fbr))} 刷 · {fnote}", max_w=284)


def flight_atlases_and_p1_test_page(doc):
    # Page 125: Remaining Full-Resolution Mount/Beast/World Atlases + P1 4-State Test Harness Entities (`g11`)
    s = Sheet(doc, 125, "五、现行实装 · V4.5 坐骑/残骸/巨兽原分辨率图集总览与 P1 基准测试集",
              "14 张飞行坐骑、残骸与巨兽原分辨率图集（全正立嵌入）+ P1 四态自动化验收基准测试集",
              "所有战场图集均按原像素流无损嵌入 PDF，可放大至 400% 审阅羽翼描边；底部收录 g11 自动化四态测试基准图集与测试图标。")
    core_atlases = [
        ("pale_mounts_wyvern.png", "pale_mounts_wyvern"),
        ("pale_mounts_wyvern_wrecks.png", "pale_mounts_wyvern_wrecks"),
        ("pale_mounts_raptor_vulture.png", "pale_mounts_raptor_vulture"),
        ("pale_mounts_raptor_vulture_wrecks.png", "pale_mounts_raptor_vulture_wrecks"),
        ("pale_mounts_pegasus_gryphon.png", "pale_mounts_pegasus_gryphon"),
        ("pale_mounts_pegasus_gryphon_wrecks.png", "pale_mounts_pegasus_gryphon_wrecks"),
        ("pale_mounts_bats_endgame.png", "pale_mounts_bats_endgame"),
        ("pale_mounts_bats_endgame_wrecks.png", "pale_mounts_bats_endgame_wrecks"),
        ("pale_mounts_t5_dragon.png", "pale_mounts_t5_dragon"),
        ("pale_mounts_t5_dragon_wrecks.png", "pale_mounts_t5_dragon_wrecks"),
        ("pale_wyvern_beasts.png", "pale_wyvern_beasts"),
        ("pale_raptor_vulture_beasts.png", "pale_raptor_vulture_beasts"),
        ("pale_gryphon_beasts.png", "pale_gryphon_beasts"),
        ("pale_dark_endgame_beasts.png", "pale_dark_endgame_beasts"),
    ]
    for ai, (apng, abr) in enumerate(core_atlases):
        c, r = ai % 5, ai // 5
        x0, y0 = 44 + c * 188, 114 + r * 142
        s.box((x0, y0, x0 + 180, y0 + 134))
        s.file(apng, (x0 + 6, y0 + 6, x0 + 174, y0 + 98), flip=True)
        s.text(x0 + 8, y0 + 112, apng.removesuffix(".png"), 7.0, TEXT, "b", width=164)
        s.text(x0 + 8, y0 + 125, f"{len(brushes(abr))} 刷 · SHA {sha(GFX / apng)[:10]}", 6.8, GREEN, width=164)

    # Bottom right 15th slot + bottom strip: `pale_flight_p1_test.png` + 6 P1 test mount/barding 70x70 icons (`g11` harness)
    s.box((796, 398, 980, 532))
    s.file("pale_flight_p1_test.png", (802, 404, 974, 496), flip=True)
    s.text(804, 510, "pale_flight_p1_test", 7.2, TEXT, "b", width=168)
    s.text(804, 523, f"{len(brushes('pale_flight_p1_test'))} 刷 · g11 四态测试集", 6.8, GREEN, width=168)

    s.box((44, 544, 980, 664))
    s.text(56, 564, "g11 自动化四态回归测试专用基准图标（仅限测试包调用，战役不刷出 · 共 6 枚 70×70）", 9.2, GOLD, "b")
    p1_test_icons = [
        "ui/items/mounts/pale_mount_test_fly_light_70x70.png",
        "ui/items/mounts/pale_mount_test_fly_medium_70x70.png",
        "ui/items/mounts/pale_mount_test_fly_heavy_70x70.png",
        "ui/items/mounts/armor/pale_marmor_test_wing_barding_light.png",
        "ui/items/mounts/armor/pale_marmor_test_wing_barding_medium.png",
        "ui/items/mounts/armor/pale_marmor_test_wing_barding_heavy.png",
    ]
    for ti, trel in enumerate(p1_test_icons):
        tx = 56 + ti * 150
        s.file(trel, (tx, 574, tx + 64, 638))
        s.text(tx + 32, 654, pathlib.Path(trel).stem.removeprefix("pale_mount_").removeprefix("pale_marmor_"), 7.0, MUTED, center=True, width=142)


def flight_soul_medallions_page(doc):
    s = Sheet(doc, 126, "五、现行实装 · V4.5 飞行系统勇士可缚之魂扩展（#26–#30）与衍生状态",
              "5 枚飞行强敌可缚之魂勋章（#26–#30）+ 2 枚衍生减益魂印（各含彩色与 Rec.601 _sw 禁用态 · 共 14 枚 56×56）",
              "采用暗黑奇幻青铜圆环配幽绿魂火/剧毒/雷芒手绘（52×52 标准圆径居中于 56×56 画布，外缘 0 绿溢色、0 白边），总可缚之魂扩充至 30 项。")
    souls_7 = [
        ("pale_soul_wyvern_rider", "#26 飞龙骑手之魂", "兽人飞龙骑手 / 兽人翼袭手", "生命 +15、破甲 +15%、穿甲 +8%；近战伤血施加 2 回合飞龙剧毒"),
        ("pale_soul_gryphon", "#27 狮鹫之魂", "荒野狮鹫", "近战 +5、先手 +12、决心 +10；对半血以下增伤 +15%，近战伤血触发 −10 士气检定"),
        ("pale_soul_orc_shaman", "#28 兽人萨满之魂", "兽人萨满", "决心 +15、疲劳恢复 +3；3 格友军亡灵战吼增伤 +8%，命中施加 1 回合「图腾咒蚀」"),
        ("pale_soul_totem_curse", "状态 · 图腾咒蚀", "兽人萨满之魂衍生减益", "受图腾邪雷侵蚀：近战防御 −8、远程防御 −8、造成的总伤害 −10%（持续 1 回合）"),
        ("pale_soul_sky_hunter", "#29 猎空蝠骑之魂", "地精猎空蝠骑", "免疫夜战惩罚、视野 +1、远防 +6、致伤阈值 −25%；对悬空/被网/带伤目标命中 +10、伤害 +15%"),
        ("pale_soul_eagle", "#30 巨鹰之魂", "荒野巨鹰 / 荒野寒岭巨鹰", "视野 +2、先手 +15、近防 +5；对悬空或高打低增伤 +10%，命中施加 1 回合「鹰爪失衡」"),
        ("pale_soul_eagle_offbalance", "状态 · 鹰爪失衡", "巨鹰之魂衍生减益", "被凌空猛禽利爪扑击失衡：近战技能 −10、远程防御 −10、先手值 −15（持续 1 回合）"),
    ]
    for i, (stem, title_zh, src_zh, desc_zh) in enumerate(souls_7):
        c, r = i % 2, i // 2
        x0 = 44 + c * 474
        y0 = 116 + r * 136
        w_card = 462 if i < 6 else 936
        if i == 6:
            x0 = 44
        s.box((x0, y0, x0 + w_card, y0 + 124))
        s.box((x0 + 10, y0 + 12, x0 + 96, y0 + 112), FIELD)
        s.box((x0 + 102, y0 + 12, x0 + 178, y0 + 112), LIGHT)
        s.file(f"skills/{stem}.png", (x0 + 25, y0 + 20, x0 + 81, y0 + 76))
        s.file(f"skills/{stem}_sw.png", (x0 + 112, y0 + 20, x0 + 168, y0 + 76))
        s.text(x0 + 53, y0 + 100, "激活态 56×56", 7.4, TEXT, center=True)
        s.text(x0 + 140, y0 + 100, "禁用态 _sw", 7.4, BG, "b", center=True)
        tx = x0 + 192
        mw = w_card - 204
        s.text(tx, y0 + 30, f"{title_zh}（{stem}.png）", 10.2, GOLD, "b", width=mw)
        s.text(tx, y0 + 52, f"魂源 / 类型：{src_zh}", 8.6, TEXT, "b", width=mw)
        s.text(tx, y0 + 74, desc_zh, 8.4, MUTED, width=mw)
        s.text(tx, y0 + 102, f"56×56 RGBA · SHA256 {sha(GFX / f'skills/{stem}.png')}  |  _sw SHA256 {sha(GFX / f'skills/{stem}_sw.png')}", 7.6, GREEN, width=mw)


def integrated_overlays(doc):
    s = Sheet(doc, 127, "六、整合模组 · 剑宗首徒及大地图形象",
              "魔化角饰与十枚技能浮现图标",
              "魔化沿用技能的深红染色。技能栏与战场浮现使用同一套图案，十枚技能图标均取自整合包中的现有原图。")
    stem = "pale_integrated_overlays"
    tex = Image.open(GFX / (stem + ".png")).convert("RGBA")
    entries = brushes(stem)
    register_rel(stem + ".png")
    horn = upright(tex, entries["xxhorn_1"])
    s.box((44, 118, 980, 270))
    s.box((56, 130, 282, 258), FIELD)
    s.image(horn, (67, 137, 271, 249))
    s.box((292, 130, 468, 258), LIGHT)
    s.image(horn, (318, 162, 442, 226))
    s.text(492, 151, "魔化 · xxhorn_1", 13, GOLD, "b")
    s.text(492, 175, "原始角饰保留透明间隙，纹理为 124 × 64，游戏中显示为 62 × 32。", 10, TEXT)
    s.text(492, 196, "以 104 × 142 人物画布定位，角根位于眼部特效上方 3 像素。", 10, TEXT)
    s.text(492, 223, "技能使用 #7D0000 染色。此处展示的是引擎着色前的纹理。", 9.1, MUTED)
    s.text(492, 244, "art/integration_overlays/xxhorn_1_source.png", 8.8, GREEN)
    names = [
        ("sb2_chokentoss", "窒息翻腾"), ("sb_acciattack", "偶然性攻击"), ("sb_backstab", "背刺"),
        ("sb_beartrap", "捕熊陷阱"), ("sb_devablow", "毁灭打击"), ("sb_gale", "疾风断"),
        ("sb_judo", "柔道摔"), ("sb_multishot", "多重箭"), ("sb_pull", "万象天引"), ("sb_stormfury", "暴风斩")
    ]
    for i, (skill, label) in enumerate(names):
        x, y = 44 + 189 * (i % 5), 282 + 119 * (i // 5)
        key = "pale_" + skill
        s.box((x, y, x + 180, y + 109))
        s.image(upright(tex, entries[key]), (x + 62, y + 9, x + 118, y + 65))
        s.text(x + 90, y + 81, label, 10, TEXT, "b", center=True)
        s.text(x + 90, y + 98, key, 8.5, MUTED, center=True, width=170)
    s.box((44, 525, 980, 660))
    s.text(60, 547, "图集与兼容资源", 10.8, GOLD, "b")
    s.text(60, 569, "pale_integrated_overlays.png  ·  512 × 512  ·  11 个图案  ·  SHA-256 前 16 位 " + sha(GFX / (stem + ".png")), 9.4, TEXT)
    s.text(60, 589, "pale_world_figure_compat.brush  ·  大地图形象沿用原版 world_entity_0.png 中的五个区域。", 9.4, TEXT)
    s.text(60, 612, "野蛮人、蛮王和精锐重甲骷髅分别使用 figure_wildman_03、figure_wildman_04 和 figure_skeleton_03。", 9.2, MUTED)
    s.text(60, 632, "南方形象目录中的两个旧名称分别对应 figure_southern_01_12 和 figure_southern_02_12。", 9.2, MUTED)
    s.text(60, 649, "直抵眉心的状态浮图使用本地兼容名称，引用原技能图案。", 9.2, MUTED)
    s.file(stem + ".png", (837, 536, 956, 655), flip=True)


def cover(doc, count, pages, art):
    s = Sheet(doc)
    s.text(44, 50, "战场兄弟", 11, GOLD, "b")
    s.rule(64)
    s.text(44, 157, "亡灵主宰起源和重铸扩展", 20, TEXT, "b")
    s.text(44, 232, "美术总档案", 38, TEXT, "b")
    s.text(44, 272, "亡灵主宰 × 地面与飞行骑兵系统 × 背景专属特技", 13.5, TEXT, "b")
    s.text(44, 303, "37 款地面坐骑、27 款飞行坐骑、259 种变体、31 套鞍甲及翼铠", 8.8, MUTED, width=365)
    s.text(44, 323, "含 19 个新战术单位、43 幅飞行事件横幅及圣教军与古堡美术", 9, MUTED)
    s.text(44, 345, "V4.5  ·  飞行骑兵、魔化角饰与整合技能图标", 9.8, GREEN, "b", width=365)
    s.box((412, 98, 980, 443))
    s.p.insert_image(fitz.Rect(422, 108, 970, 433), stream=art, keep_proportion=True)
    s.text(420, 467, "亡灵主宰 · 起源载入主视觉（pale_sovereign_loading.jpg）", 9.5, MUTED)
    s.rule(507)
    for x, n, note, color in ((44, count, "个现行实装图片文件", GOLD), (236, pages, "页纯现行美术总档案", GOLD), (426, 86, "张 2K 战役与战斗载入图", TEXT), (744, 0, "份旧版或历史冗余留档", GREEN)):
        s.text(x, 570, f"{n:,}", 30, color, "b")
        s.text(x, 594, note, 9.5, MUTED)
    s.rule(633)
    s.text(44, 669, f"收录截至 {datetime.date.today()} · 亡灵主宰 V4.5（64 陆空坐骑 / 259 变体 / 31 鞍甲翼铠 / {len(list((MOD / 'brushes').glob('*.brush')))} 套 .brush 含原版派生和兼容映射 / 43 幅 P5 事件横幅）· 附 asset_index.json", 8.8, MUTED)
    s.text(980, 666, "查阅目录 →", 10.5, GOLD, "b", right=True)
    return [((880, 646, 992, 684), 1)]


def contents(doc, count, pages):
    s, links = Sheet(doc), []
    s.text(44, 39, "导航", 10.5, GOLD, "b")
    s.text(44, 75, "目录", 26, TEXT, "b")
    s.text(44, 100, "点击条目可直接跳转至对应章节。本档案仅收录当前现行实装美术，左侧书签支持按场景快速定位。", 9.8, MUTED)
    s.rule(112)
    for x, right, parts in ((44, 490, CONTENTS[:2]), (534, 980, CONTENTS[2:])):
        y = 134
        for title, rows in parts:
            s.text(x, y, title, 12.6, GOLD, "b")
            y += 18.5
            for name, first, last in rows:
                s.text(x, y, name, 9.2, TEXT, width=right - x - 64)
                s.text(right, y, f"{first:03d}" if first == last else f"{first:03d} – {last:03d}", 9.2, GOLD, right=True)
                links.append(((x - 2, y - 11, right, y + 3), first - 1))
                y += 15.2
            y += 11.5
    s.box((44, 598, 490, 668))
    s.text(56, 616, f"共收录 {count:,} 项现行实装资产，合计 {pages} 页。", 10.0, TEXT, "b")
    s.text(56, 634, "载入图、古堡全景与战场图集均按原分辨率嵌入，可放大审阅。", 9.0, MUTED)
    s.text(56, 651, "内嵌 asset_index.json（含 SHA-256） · 刷新脚本：mod_src/art/archive/update_archive.py", 9.0, MUTED)
    s.rule(676)
    s.text(44, 695, "战场兄弟 · 亡灵主宰起源和重铸扩展美术总档案（V4.5 纯现行版）", 9.5, MUTED)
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
    for draw in (
        lances,
        corpse_marks,
        leftovers,
        flight_loading_2k,
        flight_p5_banners,
        flight_mounts_pages,
        flight_bardings_pages,
        flight_solos_world_pets_pages,
        flight_gear_taxidermy_loot_pages,
        flight_skills_and_vfx_pages,
        flight_atlases_and_p1_test_page,
        flight_soul_medallions_page,
        integrated_overlays,
    ):
        draw(tail)
    new = {p.relative_to(ROOT).as_posix(): p for p in used}
    assets = [a for a in index["assets"] if a["path"] not in new]
    for a in assets:
        assert sha(ROOT / a["path"]) == a["sha256"], a["path"] + " changed since its page was drawn"
    for path, p in sorted(new.items()):
        with Image.open(p) as im_chk:
            width, height = im_chk.size
        assets.append({"path": path, "filename": p.name, "width": width, "height": height, "bytes": p.stat().st_size, "sha256": sha(p)})
    listed = {a["path"] for a in assets}
    missing = [f for f in sorted(GFX.rglob("*")) if f.is_file() and f.suffix.lower() in (".png", ".jpg") and f.relative_to(ROOT).as_posix() not in listed]
    assert not missing, ["not in the archive yet:"] + [str(f.relative_to(GFX)) for f in missing[:30]]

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
    index.update(
        as_of=str(datetime.date.today()),
        page_count=pages,
        asset_count=len(assets),
        assets=assets,
        version="pale_sovereign V4.5 (Flight and Cavalry + 43 Event Banners + 151 Ground and 108 Flying Mount Variants + Integrated Overlays) / mod_local_rules 1.6.20+",
    )
    doc.embfile_del("asset_index.json")
    doc.embfile_add("asset_index.json", json.dumps(index, ensure_ascii=False, indent=1).encode(), filename="asset_index.json")
    assert doc.page_count == pages
    doc.save(out, garbage=3, deflate=True)
    print(pages, "pages,", len(assets), "assets,", out.stat().st_size, "bytes,", sha(out))


if __name__ == "__main__":
    main()
