"""Pack the lossless hand-painted faction masters. No procedural drawing."""
from __future__ import annotations

from pathlib import Path
import argparse
import hashlib
import json
import sys
import numpy as np
from PIL import Image, ImageOps, ImageEnhance, ImageFilter
from scipy import ndimage as ndi

ART = Path(__file__).resolve().parent
REPO = ART.parents[1]
OUT = REPO / "integration/pale_sovereign"
UI = OUT / "gfx/ui"
PROOFS = REPO / "dist/faction_refs"
PROOFS.mkdir(exist_ok=True,parents=True)
sys.path.insert(0,str(ART.parent / "flight_proof"))
import flight_nb_core as B

DRAW = Image.Resampling.LANCZOS
INDEX = {}
def load(stem, folder="sprites"):
    path = ART / ("masters_" + folder) / (stem + ".png")
    INDEX[str(path.relative_to(ART)).replace("\\","/")] = hashlib.sha256(path.read_bytes()).hexdigest()
    return Image.open(path).convert("RGBA")


def rgba(im):
    return np.array(im.convert("RGBA"),dtype=np.uint8)


def scaled(im, wh):
    return im.convert("RGBa").resize(wh,DRAW).convert("RGBA")


def save(im, path):
    path.parent.mkdir(parents=True,exist_ok=True)
    im.save(path,compress_level=9)


def centered(im, wh, pad=0):
    w,h = wh
    src = im.crop(im.getbbox())
    k = min((w-2*pad)/src.width,(h-2*pad)/src.height)
    src = scaled(src, (max(1,round(src.width*k)),max(1,round(src.height*k))))
    result = Image.new("RGBA",wh)
    result.alpha_composite(src,((w-src.width)//2,(h-src.height)//2))
    return result


def matte(im, stem):
    px = rgba(im)
    a = px[:,:,3].astype(np.float32)
    edge = np.hstack([a[:4].ravel(),a[-4:].ravel(),a[:,0].ravel(),a[:,-1].ravel()])
    # The generator sometimes leaves a translucent white surround. Recover the authored contour.
    if stem == 'mount_giant_3':
        opacity = np.clip((a - 235) / 10, 0, 1)
        contrast = np.clip((202-px[:,:,:3].mean(2))/68,0,1)
        a = np.minimum(opacity,contrast)*255
    elif stem in ['mount_giant_1','wild_giant_4'] or np.median(edge)>16:
        if np.median(edge)>226 or im.getextrema()[3][0] == 255:
            a = np.clip((240-px[:,:,:3].mean(2))/30,0,1)*255
        else:
            low = max(150, min(225,np.quantile(edge,.99)+14))
            a = np.clip((a-low)/(246-low),0,1)*255
    else:
        a = np.clip((a-12)*(255/234),0,255)
    px[:,:,3] = a.round().astype(np.uint8)
    return px


def axis_cuts(profile,n):
    total = len(profile)
    spacing = total/n
    breaks = [0]
    for idx in range(1,n):
        c = int(idx*spacing)
        r = int(spacing*0.16)
        xs = np.arange(c-r,c+r)
        score = ndi.gaussian_filter1d(profile.astype(float),0.8)[xs]+np.abs(xs-c)/spacing*8
        breaks.append(int(xs[np.argmin(score)]))
    return breaks+[total]


def parts(stem, folder="sprites", cols=3, rows=2):
    im = load(stem,folder)
    px = matte(im,stem)
    mask = px[:,:,3]>100
    ys = axis_cuts(mask.sum(axis=1),rows)
    result = []
    for y0,y1 in zip(ys,ys[1:]):
        xs = axis_cuts(mask[y0:y1,:].sum(axis=0),cols)
        for x0,x1 in zip(xs,xs[1:]):
            cell = px[y0:y1,x0:x1].copy()
            shapes,num = ndi.label(cell[:,:,3]>22,structure=np.ones((3,3)))
            sizes = np.bincount(shapes.ravel(),minlength=2)
            sizes[0]=0
            sizes[1:][sizes[1:]<max(16,np.amax(sizes)*0.001)] = 0
            good = sizes[shapes]>0
            if stem in ('mount_giant_3', 'wild_giant_4','mount_giant_1'):
                good = ndi.binary_fill_holes(ndi.binary_closing(good,iterations=2)) if stem=='mount_giant_3' else ndi.binary_fill_holes(good)
                cell[:,:,3] = np.where(ndi.binary_erosion(good,iterations=2),255,cell[:,:,3])
            cell[~good] = 0
            piece = Image.fromarray(cell)
            box=piece.getbbox()
            if box is None or min(box[2]-box[0],box[3]-box[1]) < 40:
                raise ValueError(f"{stem} cell {len(result)} empty or incomplete {box}")
            result.append(piece.crop(box))
    return result


def pack(name,entries):
    if not entries:
        raise ValueError(name)
    info=B.write_packed_brush_and_png(entries,OUT,name+".brush","gfx/"+name+".png")
    print(info)
    return info


def spr(im,x,y,canvas=(184,148),offset=35,decal=False):
    box=im.getbbox()
    if not box: raise ValueError("blank brush")
    l,t,r,b=box
    return {"rgba":rgba(im.crop(box)), "xy":(x+l,x+r,y-b,y-t), "canvas":canvas,
            "is_decal":decal,"oy_m":offset}


# Facility frame on the world map, native scale. 2.25 times the first release (1.5 x 1.5).
MAP_SITE = (230,202)
def map_spr(im):
    # Vanilla settlements are centred on their tile, slightly above the middle.
    w,h=im.size
    return spr(im,-w//2,round(h*.56),(w+26,h+26),0)


def icon(im,n=56,lift=0,margin=1):
    sprite=centered(im,(n,n),margin)
    return spr(sprite,-n//2,n//2+lift,(n,n),0)


def v_suffix(v):
    return "_v"+str(v) if v else ""


def sheet(items,cols,cell,name,background=(108,103,91)):
    w,h=cell
    result=Image.new("RGB",(cols*w,((len(items)+cols-1)//cols)*h),background)
    for i,img in enumerate(items):
        im=img.copy()
        im.thumbnail((w-4,h-4),DRAW)
        result.paste(im,((i%cols)*w+(w-im.width)//2,(i//cols)*h+(h-im.height)//2),im)
    result.save(PROOFS/(name+".png"))


def split_layers(src):
    # Retain the entire artwork at every state, splitting the tack, near side and far side at the seat.
    img = rgba(src)
    y,x = np.mgrid[:img.shape[0],:img.shape[1]]
    x=x/float(img.shape[1])
    y=y/float(img.shape[0])
    front = x>=np.interp(y,[0,.19,.28,.45,1],[.74,.69,.62,.47,.38])
    seat = ~front & (y<.33) & (x>.24)
    masks=[~(front|seat),seat,front]
    layers=[]
    for m in masks:
        layer=img.copy()
        layer[~m] = 0
        layers.append(Image.fromarray(layer))
    restored=Image.new("RGBA",src.size)
    for part in layers: restored.alpha_composite(part)
    actual=rgba(restored)
    assert np.array_equal(actual[:,:,3],img[:,:,3])
    assert np.array_equal(actual[img[:,:,3]>0],img[img[:,:,3]>0])
    return layers


def spiders():
    sprites={}
    panels,standing=[],[]
    preview=UI/"mounts/preview"
    for i in range(8):
        mid = ('undead_' if i>=4 else '')+'giant_spider'
        v=i%4
        suffix=v_suffix(v)
        parts_m=parts('mount_giant_'+str(i))
        raw=parts_m[0]
        save(centered(raw,(70,70),1),UI/f"items/mounts/pale_mount_{mid}{suffix}_70x70.png")
        for state,piece in enumerate(parts_m):
            im=scaled(piece,(160,96 if state!=5 else 74))
            panels.append(im)
            if state==5:
                sprites[f'pale_mount_wreck_{mid}_v{v}']=spr(im,-75,12,(190,148),20,True)
                continue
            layers=split_layers(im)
            stacked=Image.new('RGBA',(172,148))
            for k,layer in enumerate(layers):
                side=('back','saddle','front')[k]
                key=f"pale_mount_{side}_{mid}{suffix}" if state==0 else f"fh_sp_{i}_{state}_{side}"
                sprites[key]=spr(layer,-69,30,(192,160))
                stacked.alpha_composite(layer,(11,44))
                if v==0 and state==1 and mid=='giant_spider' and side!='saddle':
                    sprites[f"pale_marmor_{side}_giant_spider_chitin_armor"]=sprites[key]
                if v==0 and state==2 and mid=='giant_spider' and side!='saddle':
                    sprites[f"pale_marmor_{side}_giant_spider_chitin_armor_damaged"]=sprites[key]
                if state==3 and side=='front':
                    sprites[f'pale_mount_inj_{mid}{suffix}']=sprites[key]
                if state==0 and v==0 and side=='saddle':
                    sprites[f'pale_tack_{mid}']=sprites[key]
                if side=='back':
                    back=layer.copy()
                    back.alpha_composite(layers[1])
                    shown=back
                elif side=='front': shown=layer
                else: continue
                piece_camp=Image.new('RGBA',(172,148))
                piece_camp.alpha_composite(shown,(11,44))
                save(piece_camp,preview/f"fh_sp_{i}_{state}_{side}.png")
                if i==0 and state in (1,2):
                    save(piece_camp,preview/("giant_spider_chitin_armor_"+side+("_damaged" if state==2 else "")+".png"))
            if state==0:
                if v==0: save(stacked,preview/f"{mid}_composite.png")
                standing.append(stacked)
        if i%2==0:
            beasts=parts("wild_giant_"+str(i))
        wild=beasts[(i%2)*3:(i%2+1)*3]
        key = 'bust_fh_'+('undead_' if i>=4 else 'giant_')+'spider_v'+str(v)
        for state,piece in enumerate(wild):
            im=scaled(piece,(159,109 if state!=2 else 79))
            if state==2: sprites[key+"_dead"]=spr(im,-79,23,(190,156),20,True)
            else: sprites[key+("_injured" if state else "")]=spr(im,-76,44,(198,168))
        pet="undead_giant_spider" if i>=4 else "wild_giant_spider"
        save(centered(wild[0],(70,70),1),UI/f"items/accessory/companions/pale_pet_{pet}{suffix}_70x70.png")
        if i<4: sprites["wild_giant_spider"+suffix+"_orientation"]=icon(wild[0],46,0,0)
    sheet(panels,6,(168,104),'giant_states')
    sheet([Image.open(preview/'venomfang_spider_composite.png').convert('RGBA')]+standing,3,(176,151),'giant_size')
    pack("pale_fh_spiders",sprites)


SKILLS={
    'fh_actives': ['giant_spider_bite','giant_spider_web','court_mist','bat_tide','dark_swarm','saddle_sabotage'],
    'fh_traits': ['soul_goblin_court','soul_arch_shaman','soul_royal_gryphon','soul_royal_pegasus','soul_southern_gold','spider_walker'],
    'fh_status': ['giant_spider_poison','goblin_court_poison','arch_swarm','mist_aura','saddle_guard','bat_advisor'],
    'fh_armor': ['spider_fire','spider_shell','saddle_cut','goblin_fighter','royal_tourney','fh_evidence']
}


def skills():
    entries,panels={},[]
    for stem,ids in SKILLS.items():
        items=parts(stem,"skills")
        for name,item in zip(ids,items):
            key='pale_'+name
            im=centered(item,(56,56),1)
            save(im,OUT/f'gfx/skills/{key}.png')
            sw=ImageOps.grayscale(im).convert("RGBA")
            sw=ImageEnhance.Brightness(sw).enhance(.75)
            sw.putalpha(im.getchannel("A"))
            save(sw,OUT/f'gfx/skills/{key}_sw.png')
            entries[key]=icon(im,56)
            entries["mini_"+key]=icon(im,20,43,0)
            panels.append(im)
    sheet(panels,6,(64,64),"skills")
    pack("pale_fh_skills",entries)


def illustrations():
    for kind,size,path,prefix in [('events',(640,256),UI/'events/pale','fh_'),('loading',(2560,1440),UI/'screens','pale_sovereign_battle_fh_')]:
        files=sorted((ART/('masters_'+kind)).glob("*.png"))
        assert len(files)==(36 if kind=="events" else 20)
        for file in files:
            im=load(file.stem,kind).convert("RGB")
            thumb=ImageOps.fit(im,size,method=DRAW,centering=(0.5,0.5))
            dest=path/(prefix+file.stem+'.jpg')
            thumb.save(dest,quality=95,progressive=True,subsampling=0,optimize=True)
            with Image.open(dest) as loaded:
                loaded.load()
                assert loaded.mode=='RGB' and loaded.size==size and loaded.info.get('progressive')
        print(kind,len(files),size)

def world():
    sprites,panels={},[]
    for stem,labels in {
        "map_church":["holy_0","holy_1","holy_2"],
        "map_court":["court_0","court_1","court_2"],
        "map_north":["north_0","north_1","north_2"],
        "map_south":["south_0","south_1","south_2"],
        "map_village":["north_3","south_3","scaffold"]
    }.items():
        for i,item in enumerate(parts(stem,'world')):
            name="fh_"+labels[i%3]+("_ruins" if i>=3 else "")
            im=centered(item,MAP_SITE,1)
            sprites[name]=map_spr(im)
            save(centered(item,(80,70),2),UI/("fh/"+name+".png"))
            panels.append(im)
    sheet(panels,6,(238,208),"facilities")
    pack("pale_fh_sites",sprites)

def gear():
    a,b,c=[parts('fh_weapons_'+str(i),'gear') for i in [1,2,3]]
    mapping=[
        ('thorn_halberd',a[0],a[3],(112,112),(-12,61)),
        ('bat_staff',a[1],a[4],(77,83),(5,37)),
        ('tide_crossbow',c[0],c[3],(82,73),(-9,29)),
        ('heraldic_greatsword',a[2],a[5],(97,98),(3,50)),
        ('royal_wing_lance',b[0],b[3],(112,105),(-10,57)),
        ('gilded_scimitar',b[1],b[4],(77,74),(5,32)),
        ('sun_bow',b[2],b[5],(90,88),(-14,32))]
    entries,views={},[]
    for key,src,other,wh,(x,y) in mapping:
        for v,part in enumerate([src,other]):
            suffix = ('' if v==0 else ('_unloaded' if key=='tide_crossbow' else '_bloodied'))
            hand=scaled(part,wh)
            entries["icon_pale_fh_"+key+suffix]=spr(hand,x,y,(260,200))
            if key=="tide_crossbow" and v==0: entries["icon_pale_fh_"+key+"_loaded"]=spr(hand,x,y,(260,200))
            views.append(hand)
        # Tall inventory render retains the full original silhouette.
        tall=src if key=='tide_crossbow' else src.rotate(28,expand=True,resample=Image.Resampling.BICUBIC)
        save(centered(tall,(70,140),3),UI/f'items/pale/pale_fh_{key}_140.png')
        save(centered(src,(70,70),2),UI/f'items/pale/pale_fh_{key}_70.png')
    shell=parts('fh_shell','gear')[0]
    save(centered(shell,(70,70),1),UI/'items/mounts/armor/pale_marmor_giant_spider_chitin_armor.png')
    sheet(views,4,(126,126),"weapons")
    pack('pale_fh_armament',entries)


GEAR = [["thorn_crown","王庭金棘重盔",140,6,"head"],["bat_crown","蝠羽巫冠",95,4,"head"],["wolf_helm","督军狼首重盔",130,6,"head"],["goblin_cap","地精铆钉轻盔",75,4,"head"],["silk_coat","蛛丝嵌甲",150,10,"body"],["cave_robe","暗洞祭袍",100,6,"body"],["wolf_mail","督军铁片甲",145,10,"body"],["sapper_coat","地精工兵皮衣",80,7,"body"],["tamer_coat","驯蝠手皮衣",85,6,"body"],["poisoner_coat","毒匠短褂",80,5,"body"],["scout_coat","狼蛛斥候皮甲",90,7,"body"],["eagle_coat","御苑射手鳞甲",125,12,"body"],["marshal_mail","纹章衬链胸甲",290,32,"body"],["winged_plate","皇家羽纹胸甲",210,24,"body"]]
FACES = ["goblin_king_boss","goblin_arch_shaman_boss","goblin_marshal_boss","noble_citadel_marshal_boss","noble_aerie_commander_boss","southern_vizier_general_boss","southern_golden_eagle_captain_boss","southern_eagle_archer","goblin_infantry_sapper","goblin_skirmisher","goblin_ambusher","goblin_herder"]

# Normalized jawline curves (u in [0,1], v in [0,1]) in native right-facing master space.
# Battle Brothers renders body -> armor -> head -> helmet, so bare neck stumps on head sprites
# would float in front of the armor collar. Trim cleanly along the jawline without changing bbox size.
JAW_CURVES = {
    0: [(0.00, 1.00), (0.31, 1.00), (0.33, 0.72), (0.48, 0.84), (0.63, 0.96), (0.76, 0.99), (1.00, 1.00)],
    1: [(0.00, 1.00), (0.34, 1.00), (0.36, 0.75), (0.50, 0.85), (0.64, 0.96), (0.76, 0.99), (1.00, 1.00)],
    2: [(0.00, 1.00), (0.33, 1.00), (0.35, 0.79), (0.50, 0.87), (0.65, 0.92), (0.80, 0.93), (0.90, 0.91), (1.00, 1.00)],
    4: [(0.00, 1.00), (0.14, 1.00), (0.17, 0.73), (0.34, 0.84), (0.56, 0.91), (0.72, 0.95), (0.84, 0.93), (1.00, 1.00)],
    6: [(0.00, 1.00), (0.17, 1.00), (0.20, 0.75), (0.42, 0.83), (0.58, 0.89), (0.67, 0.96), (0.75, 1.00), (1.00, 1.00)],
    7: [(0.00, 1.00), (0.15, 1.00), (0.18, 0.77), (0.40, 0.87), (0.60, 0.94), (0.76, 0.97), (0.90, 0.96), (1.00, 1.00)],
    8: [(0.00, 1.00), (0.31, 1.00), (0.34, 0.77), (0.50, 0.86), (0.66, 0.93), (0.80, 0.96), (1.00, 1.00)],
    9: [(0.00, 1.00), (0.28, 1.00), (0.31, 0.76), (0.50, 0.87), (0.66, 0.96), (0.78, 0.99), (1.00, 1.00)],
    10: [(0.00, 1.00), (0.31, 1.00), (0.34, 0.77), (0.52, 0.87), (0.66, 0.95), (0.78, 0.98), (1.00, 1.00)],
    11: [(0.00, 1.00), (0.27, 1.00), (0.30, 0.79), (0.48, 0.88), (0.66, 0.94), (0.82, 0.95), (1.00, 1.00)],
}


def trim_face_neck(im, face_idx):
    pts = JAW_CURVES.get(face_idx)
    if not pts:
        return im
    arr = np.array(im.convert("RGBA"), dtype=np.float32)
    h, w = arr.shape[:2]
    us = np.array([p[0] for p in pts], dtype=np.float32)
    vs = np.array([p[1] for p in pts], dtype=np.float32)
    y_cut = np.interp(np.linspace(0.0, 1.0, w, dtype=np.float32), us, vs) * h
    y_cut = ndi.gaussian_filter1d(y_cut, sigma=max(1.5, w * 0.012))
    dist = np.arange(h, dtype=np.float32)[:, None] - y_cut[None, :]
    feather = max(4.0, h * 0.014)
    keep = np.clip(1.0 - (dist + feather * 0.3) / feather, 0.0, 1.0)
    cut_active = (y_cut < h * 0.985)[None, :]
    rim = cut_active & (dist >= -feather * 2.4) & (dist <= feather * 0.7) & (arr[:, :, 3] > 80)
    rim_w = np.clip(1.0 - np.abs(dist + feather * 0.7) / (feather * 1.6), 0.0, 1.0) * rim.astype(np.float32)
    dark_col = np.array([36.0, 28.0, 20.0], dtype=np.float32)
    arr[:, :, :3] = arr[:, :, :3] * (1.0 - 0.52 * rim_w[:, :, None]) + dark_col[None, None, :] * (0.52 * rim_w[:, :, None])
    arr[:, :, 3] = arr[:, :, 3] * keep
    return Image.fromarray(np.clip(arr, 0, 255).round().astype(np.uint8), "RGBA")


def apparel():
    sprites,panels={},[]
    projectiles = parts("corpse_missiles","apparel")
    for i,key in enumerate(FACES):
        if i%2==0: faces=parts("face_"+chr(97+i//2),"heads")
        variants=faces[3*(i%2):3*(i%2)+3]
        native_left=i<=2 or i==8
        is_goblin = native_left or i>=9
        for j,im in enumerate(variants):
            tag="bust_fh_face_"+str(i)+("","_injured","_dead")[j]
            if j<2: im=trim_face_neck(im,i)
            if native_left: im=ImageOps.mirror(im)
            width,height=(79,63) if is_goblin else (49,60)
            fitted=scaled(im,(width,height))
            if j==2: sprites[tag]=spr(fitted,-width//2,18,(124,152),20,True)
            else: sprites[tag]=spr(fitted,(-41 if native_left else -37) if is_goblin else -20,39 if is_goblin else 47,(104,142))
            if j==0:
                if i>=9:
                    base=("goblin_beast_scout","goblin_poisoner","goblin_bat_tamer")[i-9]
                    save(centered(variants[j],(40,40)),UI/f"backgrounds/{base}.png")
                save(centered(variants[j],(70,70),2),UI/f'fh/portrait_{key}.png')
                sprites["fh_"+key+"_orientation"]=icon(variants[j],46,0,0)
            panels.append(fitted)
    for i,(key,name,hp,weight,kind) in enumerate(GEAR):
        if i%2==0:
            page=["helm_ab","helm_cd","armor_ab","armor_cd","armor_ef","armor_gh","armor_ij"][i//2]
            kit=parts(page,"apparel")
        category='helmets' if kind=="head" else "armor"
        native_left=i<=2 or 4<=i<=7
        for j,im in enumerate(kit[(i%2)*3:(i%2)*3+3]):
            suffix=("","_damaged","_dead")[j]
            tag="bust_fh_"+key+suffix
            if j==0:
                save(centered(im,(70,70),2),UI/f'items/{category}/icon_fh_{key}.png')
                save(centered(im,(70,70) if kind=='head' else (70,140),2),UI/f'items/{category}/inventory_fh_{key}.png')
            if native_left: im=ImageOps.mirror(im)
            if kind=="body":
                if 4<=i<=7: width,height,x,y=(82,58,-42,10)
                elif 8<=i<=10: width,height,x,y=(84,60,-43,10)
                else: width,height,x,y=(88,65,-45,13)
            else:
                width,height,x,y=[(65,44,-29,60),(72,55,-32,62),(65,54,-30,60),(61,49,-31,59)][i]
            if j==2:
                width,height,x,y=(56,40,-30,17) if kind=="head" else (94,59,-48,15)
            fitted=scaled(im,(width,height))
            panels.append(fitted)
            sprites[tag]=spr(fitted,x,y,(124,148) if j==2 else (104,142),20 if j==2 else 35,j==2)
            if j==2 and kind=="body":
                for k,tail in enumerate(["_arrows","_javelin"]):
                    shaft=scaled(projectiles[k*3+i%3],(32 if not k else 45,40 if not k else 58))
                    sprite=spr(shaft,-6,29 if not k else 43,(124,148),20,True)
                    sprites[tag+tail]=sprite
            if i in [3,7]:
                sprites["bust_fh_player_"+key+suffix]=spr(ImageOps.mirror(fitted),-x-width,y,(124,148) if j==2 else (104,142),20 if j==2 else 35,j==2)
    sheet(panels,9,(100,74),"faces_gear")
    from goblin_fit import register
    register(sprites)
    pack('pale_fh_people',sprites)


def export_illustration(stem, folder, dest, size):
    img=load(stem,folder).convert("RGB")
    dest.parent.mkdir(exist_ok=True,parents=True)
    ImageOps.fit(img,size,method=DRAW,centering=(0.5,0.5)).save(dest,quality=95,progressive=True,subsampling=0,optimize=True)
    with Image.open(dest) as decoded:
        decoded.load()
        assert decoded.mode=='RGB' and decoded.size==size and decoded.info.get('progressive')
        assert all(s[1:3]==(1,1) for s in decoded.layer)

def campaign():
    for stem,slot in (("wyvern","scourge"),("court","camp"),("gryphon","champion")):
        src = ART / "masters_campaign" / (stem + ".png")
        INDEX[src.relative_to(ART).as_posix()] = hashlib.sha256(src.read_bytes()).hexdigest()
        sigma = {"wyvern":24.0, "court":48.0, "gryphon":40.0}[stem]
        print(stem, B.calibrate_2k_loading_jpg(src, UI/"screens"/f"pale_sovereign_{slot}_loading.jpg", range_sigma=sigma), flush=True)


def refresh():
    banners=sorted((ART/'masters_refresh_events').glob('*.png'))
    loads=sorted((ART/'masters_refresh_loading').glob('*.png'))
    assert len(banners)==31 and len(loads)==10
    for file in banners:
        export_illustration(file.stem,'refresh_events',UI/'events/pale'/file.with_suffix('.jpg').name,(640,256))
    for file in loads:
        stem=file.stem
        revision=stem.replace('pale_', 'pale2_') if stem.startswith('pale_') else 'common2_'+stem
        revised=(ART/'masters_refresh_revisions'/(revision+'.png')).is_file()
        if revised:
            load(stem,'refresh_loading')
        export_illustration(revision if revised else stem,'refresh_revisions' if revised else 'refresh_loading',UI/'screens'/('pale_flight_battle_'+stem+'.jpg'),(2560,1440))
    print("Flight and mounts: 31 banners and 10 loading screens, RGB 4:4:4")

BADGES = {
    "hub_01": "capital_court capital_north capital_south capital_holy bat spider",
    "hub_02": "wolf death_forge sky_altar eagle_altar salt_works champion",
    "goods_01": "ticket bone_pass signet giant_gland corpse_bomb coupon",
    "goods_02": "foal mortar sulfur soul_core davkul_token membrane",
    "davkul_01": "extinguished bowl tablet witness rescue missing",
    "interface_01": "intel threat sites supply contracts nearby",
    "interface_02": "track locate unknown pending siege cut",
    "interface_03": "construction returning expired away EmergencyRepairFund StrategicCrowns",
    "interface_04": "tier0 tier1 tier2 tier3 available reserved",
    "treasury_01": "Stockpile Armory Manpower SpiceGold AlchemyPowder Zeal",
    "treasury_02": "SanctifiedArmory BatBrood WolfPack SpiderBrood WarhorsePool SkyAeriePool",
    "treasury_03": "CamelSerpentPool EaglePool SanctumAerie party_spider party_bat party_wolf",
    "court_01": "trust dread poison tribute_beast military advisor",
    "court_02": "scout toxins cut_saddle sabotage duel lancers",
    "court_03": "aerial teams champions clues protected unavailable"
}
FIELD = {
    "field_01": "nest arms gold levy engineers captured",
    "field_02": "tide north south joint grandmaster witch_master",
    "field_03": "return damage warning scaffold pennant teeth",
    "special_fx": "net1 net2 mist1 mist2 bats2 swarm2",
    "special_fx2": "bats1 bats3 swarm1 swarm3 net3 mist3",
    "converted": "court north south goblin_necropolis border_keep gilded_necropolis"
}
def insignia():
    entries,panels,rows={},[],[]
    def ui_icon(key,source,states=False):
        image=centered(source,(56,56),2)
        save(image,UI/f'fh/{key}.png')
        if states:
            active=ImageEnhance.Brightness(image).enhance(1.22)
            active.putalpha(image.getchannel("A"))
            save(active,UI/f'fh/{key}_b.png')
            disabled=ImageEnhance.Brightness(ImageOps.grayscale(image).convert("RGBA")).enhance(.76)
            disabled.putalpha(image.getchannel("A"))
            save(disabled,UI/f'fh/{key}_sw.png')
    for stem,tags in BADGES.items():
        for name,asset in zip(tags.split(),parts(stem,'insignia'),strict=True):
            ui_icon(name,asset,stem.startswith('interface') or name=='advisor')
            if name.startswith("capital_") or name in ["extinguished","tablet","missing","witness","rescue","bowl","champion","away"]:
                entries["fh_mark_"+name]=icon(asset,27,64)
            if stem.startswith("goods"):
                save(centered(asset,(70,70),1),UI/f'items/misc/fh_{name}.png')
            panels.append(centered(asset,(70,70),2))
    for stem,tags in FIELD.items():
        for name,asset in zip(tags.split(),parts(stem,'tokens'),strict=True):
            if stem=='converted':
                sprite=centered(asset,(158,135),1)
                entries['fh_city_'+name]=spr(sprite,-79,104,(180,158),0)
                ui_icon('city_'+name,asset)
            elif stem.startswith('special'):
                size=98 if name.startswith('mist') else (76 if name.startswith('swarm') else 61)
                entries['fh_fx_'+name]=icon(asset,size,25)
            elif stem=='field_03':
                entries['fh_state_'+name]=icon(asset,35,45)
                ui_icon('state_'+name,asset)
            else:
                sprite=centered(asset,(86,76),2)
                entries['fh_party_'+name]=spr(sprite,-43,63,(100,100),0)
                ui_icon('group_'+name,asset)
            rows.append(centered(asset,(110,95),2))
    pack("pale_fh_markers",entries)
    sheet(panels,12,(73,73),'insignia')
    sheet(rows,6,(115,99),'party_caps')
    for file in sorted((ART/'masters_government').glob('*.png')):
        export_illustration(file.stem,'focus' if (ART/'masters_focus'/file.name).exists() else 'government',UI/'fh'/file.with_suffix('.jpg').name,(800,320))

def focus():
    entries=sorted((ART/'masters_focus').glob('*.png'))
    assert len(entries)==19
    for file in entries:
        event=file.stem.startswith("pale_")
        folder=UI/'events/pale' if event else UI/'fh'
        filename=('fh_' if event else '')+file.stem+'.jpg'
        export_illustration(file.stem,'focus',folder/filename,(640,256) if event else (800,320))
    print('Verified',len(entries),'origin and government banners.')

if __name__ == "__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument('groups',nargs='+')
    args=parser.parse_args()
    for key in args.groups:
        globals()[key]()
    checksumfile=ART/'master_hashes.json'
    old=json.loads(checksumfile.read_text(encoding='utf8')) if checksumfile.exists() else {}
    old.update(INDEX)
    checksumfile.write_text(json.dumps(old,indent=2,sort_keys=True)+'\n',encoding='utf8')
