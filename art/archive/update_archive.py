"""Rebuild the current game art archive from its three source trees.
Usage: python art/archive/update_archive.py OUTPUT.pdf [--commit REV]
The destination is staged for review. The existing reference PDF is never overwritten here.
"""
import argparse
from contextlib import contextmanager
import datetime
import hashlib
import io
import json
from pathlib import Path
import re
import subprocess
import tempfile
from zipfile import ZipFile

import fitz
from PIL import Image

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
MOD = ROOT / "mod_src" / "integration" / "pale_sovereign"
GFX = MOD / "gfx"
ARCHIVE = ROOT / "claude_project" / "亡灵主宰起源和重铸扩展美术总档案.pdf"
OTHER = [MOD.parent / "necromancy_companions" / "gfx", ROOT / "mod_src/rules/perks/gfx"]
SOURCE = ROOT / "mod_src"
W, H = 1024, 720
VERSION = "V6.0"
rgb = lambda x: tuple((x >> s & 255) / 255 for s in (16, 8, 0))
BG, PANEL, LINE, GOLD, TEXT, MUTED, GREEN = map(rgb, (0x171715, 0x21211D, 0x414037, 0xE2B261, 0xF0EBE3, 0xB6AE9C, 0x6BC1A9))
FONTS = {"r": "C:/Windows/Fonts/msyh.ttc", "b": "C:/Windows/Fonts/msyhbd.ttc"}
METRIC = {k: fitz.Font(fontfile=v) for k, v in FONTS.items()}

# Chapter, section, number of columns, number of rows.
SECTIONS = {
    "start": ("战役画卷", "亡灵法师导师与三大强敌", 1, 1),
    "faction": ("战役画卷", "边境、主堡与阵营攻防", 2, 2),
    "sky": ("战役画卷", "巡空、猛扑与巨兽", 2, 2),
    "load": ("战役画卷", "大地图与战场载入图", 2, 2),
    "story_g": ("事件插画", "王庭、圣廷与边地见闻", 2, 3),
    "story_p": ("事件插画", "亡灵主宰专属场景", 2, 3),
    "story_m": ("事件插画", "骑兵、飞行与导师故事", 2, 3),
    "story": ("事件插画", "旧日同袍、灵魂与城堡", 2, 3),
    "city": ("阵营与据点", "战区军情与营地插图", 2, 3),
    "crest": ("阵营与据点", "军情、命令与阵营标记", 9, 5),
    "fort": ("阵营与据点", "古堡、设施与城镇", 3, 3),
    "flag": ("阵营与据点", "旗帜、随从与行军朝向", 6, 4),
    "portrait": ("阵营与据点", "身世与肖像", 7, 4),
    "trait": ("亡灵与战技", "常驻亡灵、锁魂者与特殊特质", 8, 5),
    "skills": ("亡灵与战技", "技能与战场状态", 9, 5),
    "perk": ("亡灵与战技", "特技、天赋与界面标识", 8, 5),
    "rite": ("亡灵与战技", "仪式、进阶与灵体特效", 5, 3),
    "companion": ("亡灵与战技", "棺椁、驯兽与亡灵伙伴", 8, 5),
    "bg": ("亡灵与战技", "背景专属特技与吞魂", 8, 5),
    "gear": ("军械与物资", "武器、弹药、盾牌与战利品", 7, 5),
    "armor": ("军械与物资", "盔甲、头盔与附件", 7, 5),
    "mount": ("骑兵与坐骑", "坐骑、变体与残骸", 7, 5),
    "saddle": ("骑兵与坐骑", "鞍甲、翼鞍与披挂", 7, 5),
    "preview": ("骑兵与坐骑", "整备预览与完整外观", 2, 2),
    "wyvern_tack": ("骑兵与坐骑", "飞龙专用鞍面与胸带预览", 2, 1),
    "plate": ("骑兵与坐骑", "鞍具前后层、飞行与损伤状态", 6, 4),
    "atlas_f": ("原尺寸战场图集", "阵营首领、器械与王庭巨蛛", 1, 1),
    "atlas_m": ("原尺寸战场图集", "地面骑兵、飞骑与坐骑鞍甲", 1, 1),
    "atlas_j": ("原尺寸战场图集", "J 版单位与坐骑分层样件", 1, 1),
    "atlas": ("原尺寸战场图集", "亡灵、敌军、装备与战场特效", 1, 1),
}
EVENT_TITLES = {
    "evt_mount_gryphon_pride": "狮鹫嫌鞍", "evt_mount_hyena_bones": "笑声里的碎骨堆",
    "evt_flight_high_wind": "山风试翼", "evt_mount_tilt_drill": "暮色冲枪",
    "evt_undead_ashen_shrine": "灰烬圣龛前的试胆",
}
ATLAS = {
    "fh_armament": "首领传奇武器与盾牌", "fh_markers": "阵营指示与地标", "fh_people": "王庭、贵族与城邦人物",
    "fh_sites": "战略据点与附属设施", "fh_skills": "战区技能", "fh_spiders": "暗洞巨蛛与亡灵巨蛛",
    "mounts_armors_atlas": "地面坐骑鞍甲", "mounts_atlas": "地面坐骑本体", "mounts_spectral_atlas": "灵体战马",
    "mounts_t5_dragon": "冥渊骨龙", "lich_atlas": "导师与巫妖", "castle_world": "亡灵古堡",
    "wyvern_tack": "飞龙专用鞍面与胸带 · 完好和破损",
    "study_j": "J 版分层样件 · 骑手、飞兽、巨蛛与大元帅",
    "field_j_all": "J 版分层样件 · 各阵营新兵、骑手与坐骑",
}
START = {"pale_sovereign_loading": "亡灵主宰", "pale_sovereign_camp_loading": "地精王与巨蛛",
         "pale_sovereign_champion_loading": "皇家狮鹫与元帅", "pale_sovereign_scourge_loading": "炎翼双足飞龙"}


def group(p, width):
    if p.is_relative_to(OTHER[0]):
        return "companion"
    if p.is_relative_to(OTHER[1]):
        return "bg"
    folder = p.parent.relative_to(GFX).as_posix()
    n = p.stem
    if folder == ".":
        if n in ("pale_study_j", "pale_field_j_all"):
            return "atlas_j"
        if n.startswith("pale_fh_"):
            return "atlas_f"
        return "atlas_m" if re.search(r"mount|marmor|flight|rider|lance|gryphon|raptor|wyvern", n) else "atlas"
    if folder == "ui/screens":
        return "start" if n in START else "faction" if "_fh_" in n else "sky" if n.startswith("pale_flight") else "load"
    if folder == "ui/events/pale":
        return "story_p" if n.startswith("fh_pale_") else "story_g" if n.startswith("fh_") else "story_m" if n.startswith("evt_") else "story"
    if folder == "ui/fh":
        return "city" if width > 320 else "crest"
    if folder == "ui/mounts/preview":
        if n.startswith("wyvern_tack_v"):
            return "wyvern_tack"
        return "preview" if width > 320 else "plate"
    if folder == "ui/items/mounts":
        return "mount"
    if folder == "ui/items/mounts/armor":
        return "saddle"
    if folder.startswith(("ui/items/armor", "ui/items/helmets")):
        return "armor"
    if folder.startswith("ui/items/accessory/companions"):
        return "companion"
    if folder.startswith("ui/items"):
        return "gear"
    if folder in ("ui/settlements", "ui/settlement_sprites"):
        return "fort"
    if folder in ("ui/banners", "ui/orientation", "ui/campfire"):
        return "flag"
    return {"ui/traits": "trait", "ui/backgrounds": "portrait", "skills": "skills", "ui/events": "rite"}.get(folder, "perk")


@contextmanager
def source_files(revision):
    """Read a pinned source tree without modifying the worktree or the game's build mirror."""
    if not revision:
        yield None
        return
    git = ["git", "-C", str(SOURCE)]
    commit = subprocess.check_output(
        [*git, "rev-parse", "--verify", "--end-of-options", revision + "^{commit}"], text=True
    ).strip()
    roots = [GFX, *OTHER, MOD / "pale_sovereign", MOD / "scripts/events/events"]
    # A single private stream avoids creating thousands of disposable files or
    # depending on a candidate directory that a concurrent build can replace.
    with tempfile.TemporaryFile() as stream:
        subprocess.run([*git, "archive", "--format=zip", "-0", commit, "--",
                        *(p.relative_to(SOURCE).as_posix() for p in roots)], stdout=stream, check=True)
        stream.seek(0)
        with ZipFile(stream) as archive:
            print("Source commit", commit, flush=True)
            yield archive


def read_asset(p, source):
    return p.read_bytes() if source is None else source.read(p.relative_to(SOURCE).as_posix())


def list_assets(folder, source):
    if source is None:
        return sorted(p for p in folder.rglob("*") if p.is_file())
    prefix = folder.relative_to(SOURCE).as_posix() + "/"
    return sorted(SOURCE / name for name in source.namelist() if name.startswith(prefix) and not name.endswith("/"))


def names(source):
    labels = dict(START)
    for v in range(4):
        labels[f"wyvern_tack_v{v}"] = f"飞龙鞍甲 · 配色 {v+1} · 收翼与展翼、完好与破损"
    ps = MOD / "pale_sovereign"
    for f in [ps / "undead_events.nut", ps / "living_events.nut"]:
        txt = read_asset(f, source).decode("utf-8")
        for title, name in re.findall(r'Title\s*=\s*"([^"]+)"\s*,\s*Image\s*=\s*"([^"]+)"', txt):
            labels[name] = title
    for f in list_assets(MOD / "scripts/events/events", source):
        if not f.match("pale_evt_*.nut"):
            continue
        txt = read_asset(f, source).decode("utf-8")
        title = re.search(r'this.m.Title\s*=\s*"([^"]+)"', txt)
        banner = re.search(r'this.m.Banner\s*=\s*"([^"]+).jpg"', txt)
        if title and banner:
            labels[banner[1]] = title[1]
    txt = read_asset(ps / "undead_recruits.nut", source).decode("utf-8")
    labels.update({"pale_" + key: title for key, title in re.findall(r'^\s*(\w+)\s*=\s*\{\s*Name\s*=\s*"([^"]+)"',txt,re.M)})
    labels.update(EVENT_TITLES)
    labels["pale_balance"] = "纹章督阵、镀金号令与折翼狂暴"
    for key, title in re.findall(r'^\s*(\w+)=\["([^"]+)"', read_asset(ps / "species_balance.nut", source).decode("utf-8"), re.M):
        stem = "pale_" + ("flamewing_scales" if key == "flamewing_boss" else key)
        labels[stem] = title
        labels[stem + "_sw"] = title + "（禁用）"
        labels[stem + "_status"] = title + "（状态）"
    return labels


def inventory(source):
    by = {k: [] for k in SECTIONS}
    rows = {}
    for folder in (GFX, *OTHER):
        for path in list_assets(folder, source):
            if path.suffix.lower() not in (".jpg", ".png", ".jpeg"):
                continue
            data = read_asset(path, source)
            with Image.open(io.BytesIO(data)) as src:
                w, h = src.size
                src.verify()
            k = group(path, w)
            by[k].append(path)
            rows[path] = dict(path=path.relative_to(ROOT).as_posix(), filename=path.name, width=w, height=h,
                              bytes=len(data), sha256=hashlib.sha256(data).hexdigest(), section=SECTIONS[k][1])
    missing = [k for k, v in by.items() if not v and k not in ("atlas_j", "wyvern_tack")]
    assert not missing, missing
    by["start"].sort(key=lambda p: list(START).index(p.stem))
    return by, rows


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
            self.text(44, 695, "战场兄弟    /    亡灵主宰与重铸扩展美术总档案    /    V6.0", 9.5, MUTED)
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


    def asset(self, p, region, row, source, flip=False):
        # Preserve original pixels; world/tactical atlases use a bottom-up texture coordinate system.
        x, y, x1, y1 = region
        width, height = row["width"], row["height"]
        ratio = min((x1-x)/width, (y1-y)/height)
        dw, dh = width*ratio, height*ratio
        left, top = (x+x1-dw)/2, (y+y1-dh)/2
        data = read_asset(p, source)
        assert hashlib.sha256(data).hexdigest() == row["sha256"], f"Source changed while rendering: {p}"
        self.p.insert_image(fitz.Rect(left,top,left+dw,top+dh), stream=data)
        if flip:
            stream = self.p.get_contents()[-1]
            obj = self.p.parent
            data = obj.xref_stream(stream)
            data = re.sub(rb"[-\d.]+ 0 0 [-\d.]+ [-\d.]+ [-\d.]+ cm",
                          f"{dw:.6f} 0 0 {-dh:.6f} {left:.6f} {H-top:.6f} cm".encode(), data, count=1)
            obj.update_stream(stream, data)


def captions(path, labels):
    stem = path.stem
    short = stem.removeprefix("pale_sovereign_battle_").removeprefix("pale_sovereign_").removeprefix("pale_")
    if stem in labels:
        return labels[stem]
    if stem.startswith("fh_pale_"):
        return labels.get(stem[8:], stem[8:])
    return ATLAS.get(short, re.sub(r"_(70x70|56x56|48x48)$", "", short))


def draw_section(doc, key, stack, rows, labels, source):
    chapter, title, cols, lines = SECTIONS[key]
    step = cols*lines
    total = len(stack)
    for start in range(0, total, step):
        paths = stack[start:start+step]
        number = doc.page_count + 1
        leaf = len(paths) == 1 and step == 1
        atlas = key.startswith("atlas")
        label = captions(paths[0], labels) if leaf else title
        note = (paths[0].name + "    /    " + str(rows[paths[0]]["width"]) + " × " + str(rows[paths[0]]["height"]) +
                " px") if leaf else f"{start+1:03d} – {start + len(paths):03d}    /    {total:03d} 项"
        if key == "atlas_j":
            note += "    /    仅在验收场景中指定装配"
        if key == "wyvern_tack":
            note += "    /    左四列收翼，右四列展翼。各组依次为完好鞍面、完好胸带、破损鞍面与破损胸带。"
        s = Sheet(doc, number, "重铸扩展    /    亡灵主宰    /    " + chapter, label, note)
        jump = fitz.Rect(881,22,980,47)
        s.text(980,38,"返回目录",10,MUTED,"r",right=True)
        s.p.insert_link({"kind":fitz.LINK_GOTO,"from":jump,"page":1,"to":fitz.Point(0,0)})
        sx, sy = 942 / cols, 558 / lines
        for j, p in enumerate(paths):
            x, y = 44+(j%cols)*sx, 111+(j//cols)*sy
            w, h = sx-6, sy-6
            row = rows[p]
            row.update(page=number, cell=j+1, chapter=chapter)
            large = atlas or key in ("plate", "preview", "wyvern_tack")
            s.box((x,y,x+w,y+h), rgb(0x716A58) if large else PANEL)
            inset = 7 if leaf else 4
            s.asset(p,(x+inset,y+inset,x+w-inset,y+h-(inset if leaf else 19)),row,source,flip=atlas)
            if not leaf:
                cap = captions(p,labels)
                if key == "plate":
                    for word, alias in (("_barding_", " / "), ("_front", " 前层"), ("_back", " 后层"),
                                        ("_damaged", " 受损"), ("_flying", " 飞行")):
                        cap = cap.replace(word, alias)
                    cap = re.sub(r"_v(\d+)$", r" · \1", cap)
                    if METRIC["r"].text_length(cap, 8) > w-9:
                        suffix = cap.rsplit(" / ", 1)[-1]
                        cap = cap[:6] + "… " + suffix if suffix != cap else cap[:8] + "…" + cap[-15:]
                number_str = f"{start+j+1:03d}"
                if cols<=3:
                    s.text(x+8,y+h-6,number_str,8.2,GOLD,"b")
                    s.text(x+32,y+h-6,cap,8.7,TEXT,width=w-48)
                else:
                    s.text(x+w/2,y+h-6,cap,7.5 if cols>6 else 8.0,TEXT,center=True,width=w-9)


def front_pages(doc, by, rows, sections, count, source):
    art = GFX / "ui/screens/pale_sovereign_loading.jpg"
    s = Sheet(doc)
    s.text(44,46,"战场兄弟     /     BATTLE BROTHERS",11,GOLD,"b")
    s.text(980,46,VERSION,12,GOLD,"b",right=True)
    s.rule(62)
    s.text(44,161,"重铸扩展    /    亡灵主宰",22,TEXT,"b")
    s.text(44,220,"美术总档案",38,TEXT,"b")
    s.text(44,270,"主堡、王庭与圣廷",15,GOLD,"b")
    s.text(44,300,"战役插画、地面骑兵与飞行单位",12,TEXT)
    s.text(44,323,"军械、鞍甲、亡灵与锁魂者特质",12,TEXT)
    s.text(44,405,"打开目录",12,GREEN,"b")
    s.box((400,103,980,439))
    s.asset(art,(406,109,974,433),rows[art],source)
    s.text(400,457,"亡灵主宰    /    战役载入图",9.0,MUTED)
    s.rule(495)
    metrics = [(len(rows),"现行图片"), (sum(map(lambda k:len(by[k]),("start","faction","sky","load"))),"战役与战场载入图"),
               (sum(len(by[k]) for k in by if k.startswith("story")),"事件横幅"),
               (sum(len(by[k]) for k in by if k.startswith("atlas")),"原尺寸战场图集")]
    for i,(n,label) in enumerate(metrics):
        x = 44+i*243
        s.text(x,555,f"{n:,}",29,GOLD,"b")
        s.text(x,583,label,11,TEXT)
    s.rule(649)
    s.text(44,681,"收录当前版本随包图像    /    逐项位置与 SHA-256 见内嵌索引",9.8,MUTED)
    s.text(980,681,f"{count} 页",10.5,GOLD,"b",right=True)
    t = Sheet(doc)
    t.text(44,42,"重铸扩展    /    亡灵主宰    /    V6.0",10.5,GOLD,"b")
    t.text(44,82,"目录",24,TEXT,"b")
    t.text(980,81,"点击章节跳转    /    各页右上角可返回目录",10,MUTED,right=True)
    t.rule(101)
    links = []
    for side,items in enumerate((sections[:4],sections[4:])):
        x=44+side*483
        right=x+451
        y=129
        for title,group in items:
            t.text(x,y,title,13,GOLD,"b")
            y+=22
            for sub,first,last in group:
                t.text(x+5,y,sub,10,TEXT,width=364)
                span=f"{first:03d}" if first==last else f"{first:03d} – {last:03d}"
                t.text(right,y,span,9.8,GOLD,"r",right=True)
                links.append((fitz.Rect(x,y-13,right,y+3),first-1))
                y+=20
            y+=12
        assert y<676
    t.rule(676)
    t.text(44,696,"asset_index.json    /    文件名、原始尺寸、页码、位置与 SHA-256",9,MUTED)
    t.text(980,696,"002",10.5,GOLD,"b",right=True)
    return links


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--commit", help="Read art and captions from a single Git revision")
    args = parser.parse_args()
    out = args.output.resolve()
    if out == ARCHIVE.resolve():
        raise ValueError("Stage the new document separately and review before replacement")
    with source_files(args.commit) as source:
        build_archive(out, source)


def build_archive(out, source):
    by, rows = inventory(source)
    labels = names(source)
    doc=fitz.open()
    doc.new_page(width=W,height=H)
    doc.new_page(width=W,height=H)
    toc=[[1,"封面",1],[1,"目录",2]]
    sections=[]
    for k,paths in by.items():
        if not paths:
            continue
        chapter,title,*_ = SECTIONS[k]
        first=doc.page_count+1
        if not sections or sections[-1][0]!=chapter:
            sections.append((chapter,[]))
            toc.append([1,chapter,first])
        toc.append([2,title,first])
        draw_section(doc,k,paths,rows,labels,source)
        sections[-1][1].append((title,first,doc.page_count))
        for p in paths:
            if rows[p]["cell"]==1:
                toc.append([3,captions(p,labels),rows[p]["page"]])
        print(k,len(paths),first,doc.page_count,flush=True)
    # Draw the two opening pages before replacing their blank placeholders.
    count=doc.page_count
    links=front_pages(doc,by,rows,sections,count,source)
    doc.select([count,count+1]+list(range(2,count)))
    doc[0].insert_link({"kind":fitz.LINK_GOTO,"from":fitz.Rect(40,384,172,418),"page":1,"to":fitz.Point(0,0)})
    for area,num in links:
        doc[1].insert_link({"kind":fitz.LINK_GOTO,"from":area,"page":num,"to":fitz.Point(0,0)})
    for n in range(2,doc.page_count):
        if not doc[n].get_links():
            doc[n].insert_link({"kind":fitz.LINK_GOTO,"from":fitz.Rect(881,22,980,47),"page":1,"to":fitz.Point(0,0)})
    doc.set_toc(toc)
    doc.set_metadata({"title":"重铸扩展 · 亡灵主宰 · 美术总档案 V6.0", "subject":"Battle Brothers | Pale Sovereign"})
    idx=dict(as_of=str(datetime.date.today()), version=VERSION, mode="current", page_count=doc.page_count,
             asset_count=len(rows), assets=sorted(rows.values(),key=lambda r:(r['page'],r['cell'])))
    doc.embfile_add("asset_index.json",json.dumps(idx,ensure_ascii=False,indent=1).encode(),filename="asset_index.json")
    doc.subset_fonts()
    doc.save(out, garbage=3,deflate=True)
    doc.close()
    verify(out, len(rows), len(links))


def verify(out, asset_count, link_count):
    with fitz.open(out) as pdf:
        assert f"{len(pdf)} 页" in " ".join(pdf[0].get_text().split())
        assert pdf.embfile_names()==["asset_index.json"]
        assert len(pdf[1].get_links())==link_count
        assert all(1<=p<=len(pdf) for n,t,p in pdf.get_toc())
        assert all(pdf[n].get_links()[0]["page"]==1 for n in range(2,len(pdf)))
        assert all(pdf[n-1].get_images() for n in range(3,len(pdf)+1))
        print(len(pdf), "pages,",asset_count,"assets,",out.stat().st_size,"bytes",flush=True)


if __name__=="__main__":
    main()
