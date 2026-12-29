"""Extract original V4.6 masters and pack the runtime resources. No painted pixels are synthesized."""
from __future__ import annotations

import hashlib
import json
from pathlib import Path
import sys
import numpy as np
from PIL import Image, ImageOps
from scipy import ndimage as ndi

ROOT = Path(__file__).resolve().parent
sys.path[:0] = [str(ROOT.parent / k) for k in ("cavalry_p3_icons", "faction_rework")]
import build_p3_icons as tools
import pack_faction as art

MASTERS = ROOT / "masters"
GFX = art.OUT / "gfx"
BRUSHES = {}
FILES = {}
SHEETS = {}
PREVIEW = {}
USED = {}
BANNERS = {
    "winter_stories": ("winter", "oil_merchant"),
    "imperial_stories": ("decree", "obelisk"),
    "veteran_ransom": ("veteran", "ransom"),
    "captivity_stories": ("night_market", "pit"),
    "orc_oath": ("pit_envoy", "orc_return"),
    "orc_broker": ("iron_trade", "guide"),
}
GRID = {
    "barding": ((427,855,1278,1607),(395,)),
    "black_hub": ((475,848,1331),(447,)),
    "blood_hub": ((360,729,1074,1419),(459,)),
    "frost_hub": ((458,887,1335),(448,)),
    "mire_hub": ((444,883,1329),(447,)),
    "scar_hub": ((463,878,1314),(453,)),
    "impacts": ((411,827),(410,803)),
    "regalia": ((408,852),(426,870)),
    "siege": ((397,807),(451,817)),
    "relics": ((506,1022),(504,)),
    "stained": ((486,1004),(504,)),
}
DIM = {"flags":(3,2),"provisions":(4,4),"mantles":(4,3)}
RESIZE = Image.Resampling.LANCZOS


def source(name):
    f = MASTERS / (name + ".png")
    record = json.loads(f.with_suffix(".json").read_text(encoding="utf8"))
    digest = hashlib.sha256(f.read_bytes()).hexdigest()
    assert digest == record["sha256"] and record["generator"] == "imagegen", name
    USED[name] = digest
    im = Image.open(f)
    im.load()
    return im


def isolate(im, cols, rows):
    # Ragged hems cross rectangular cells. Classify connected opaque regions
    # by center then assign fringe alpha to the closest source component.
    a = np.asarray(im)
    labels, _ = ndi.label(a[...,3] >= 54)
    indexes = np.zeros(labels.max()+1, dtype=np.int32)
    for k, rect in enumerate(ndi.find_objects(labels),1):
        y, x = rect
        if (x.stop-x.start)*(y.stop-y.start) < 400:
            continue
        cx, cy = (x.start+x.stop)/2, (y.start+y.stop)/2
        row = int(cy*rows/im.height)
        col = int(cx*cols/im.width)
        indexes[k] = 1+row*cols+col
    tags = indexes[labels]
    dist, pos = ndi.distance_transform_edt(tags==0,return_indices=True)
    nearest = tags[tuple(pos)]
    for k in range(1,cols*rows+1):
        rgba = a.copy()
        rgba[(nearest!=k) | (dist>4.0),3]=0
        yield Image.fromarray(rgba)


def cells(name):
    if name in SHEETS:
        return SHEETS[name]
    im = source(name)
    assert im.mode=="RGBA", name
    if name in DIM:
        pieces=list(isolate(im,*DIM[name]))
    else:
        xs,ys=GRID.get(name,((314,627,941),(314,627,941)))
        xs=(0,*xs,im.width)
        ys=(0,*ys,im.height)
        pieces=[im.crop((x,y,r,b)) for y,b in zip(ys,ys[1:]) for x,r in zip(xs,xs[1:])]
    result=[]
    for i,part in enumerate(pieces):
        rgba=np.array(part)
        rgba[rgba[...,3]<7,3]=0
        sprite=Image.fromarray(rgba)
        bounds=sprite.getbbox()
        if bounds is None: raise ValueError((name,i,"blank master cell"))
        sprite=sprite.crop(bounds)
        if sprite.width<65 or sprite.height<40: raise ValueError((name,i,sprite.size))
        result.append(sprite)
    SHEETS[name]=result
    return result


def save(path,im,size=None,pad=0):
    dest=GFX/path
    if size: im=art.centered(im,size,pad)
    if str(path) in FILES: raise ValueError("duplicate "+str(path))
    art.save(im,dest)
    FILES[str(path)]=list(im.size)
    return im


def add(key,sprite):
    if key in BRUSHES: raise ValueError(key)
    BRUSHES[key]=sprite


def skill(key,im,disabled=False,marker=False):
    active=save("skills/"+key+".png",im,(56,56),1)
    if disabled:
        sw=Image.fromarray(tools.make_sw_exact(np.asarray(active)))
        assert np.array_equal(np.asarray(sw)[...,3],np.asarray(active)[...,3])
        save("skills/"+key+"_sw.png",sw)
    if marker: add(key,art.icon(im))
    PREVIEW.setdefault("icons",[]).append(active)


def gear():
    weapons=["pale_fh_"+k for k in ("khan_cleaver","bloodfang_cleaver","mirefang_axe","skullsplitter_hammer","conqueror_blade")]
    weapons.append("pale_ancient_nether_polearm")
    for i,key in enumerate(weapons):
        w,h,x,y=[(106,105,-10,55),(98,102,-8,52),(108,104,-12,56),(99,109,-7,57),(92,96,1,45),(115,119,-13,65)][i]
        for suffix,src in (("","relics"),("_bloodied","stained")):
            cell=cells(src)[i]
            yy,xx=np.nonzero(np.array(cell)[...,3]>90)
            assert np.corrcoef(xx,yy)[0,1]<-0.35,(key,suffix)
            hand=art.scaled(cell,(w,h))
            add("icon_"+key+suffix,art.spr(hand,x,y,(260,200)))
            PREVIEW.setdefault("hands",[]).append(hand)
            if not suffix:
                save(f"ui/items/pale/{key}_70.png",cell,(70,70),2)
                tall=cell.rotate(28,expand=True,resample=Image.Resampling.BICUBIC)
                save(f"ui/items/pale/{key}_140.png",tall,(70,140),3)
    common=cells("regalia")
    for i,(key,category,group) in enumerate([
            ("pale_ancient_well_shield","shields","shield_"),
            ("pale_ancient_obelisk_plate","armor","bust_"),("pale_conqueror_crown","helmets","bust_")]):
        save(f"ui/items/{category}/icon_{key}.png",common[i],(70,70),2)
        save(f"ui/items/{category}/inventory_{key}.png",common[i],(70,70 if i==2 else 140),2)
        for state in range(3):
            pic=common[i+3*state]
            suffix=("","_damaged","_destroyed" if i==0 else "_dead")[state]
            w,h,x,y=[(58,89,5,31),(86,70,-44,18),(67,50,-31,62)][i]
            if state==2: w,h,x,y=[(72,54,-29,3),(94,59,-48,15),(56,40,-30,17)][i]
            rendered=art.scaled(pic,(w,h))
            add(group+key+suffix,art.spr(rendered,x,y,(140,150),20 if state==2 else 35,state==2))
            PREVIEW.setdefault("equipment",[]).append(rendered)
    for index,key in enumerate(("rock_shell_plate","mammoth_fur","tusk_shoulders","frost_eagle_cloak")):
        pic=cells("mantles")[index]
        stem="ui/items/armor_upgrades/"
        if index!=3:
            save(stem+key+".png",pic,(70,70),2)
            save(stem+"icon_"+key+".png",pic,(70,70),2)
            save(stem+"inventory_"+key+".png",pic,(70,140),2)
        for j,suffix in enumerate(("","_damaged","_dead")):
            original=cells("mantles")[index+4*j]
            w,h,x,y=[(82,61,-41,15),(96,58,-48,24),(99,50,-50,28),(94,54,-46,23)][index]
            if j==2: w,h,x,y=(91,52,-46,14)
            attachment=art.scaled(original,(w,h))
            if index!=3:
                add("upgrade_"+key+"_front"+suffix,art.spr(attachment,x,y,(124,148),20 if j==2 else 35,j==2))
            PREVIEW["equipment"].append(attachment)
    for i,id_ in enumerate(("mammoth_hide_war_harness","mammoth_iron_spiked_barding","nether_bone_mammoth_barding",
            "bone_spike_boar_saddle","blackstone_imperial_barding")):
        for j,suffix in enumerate(("","_damaged")):
            item=cells("barding")[i+5*j]
            if not j:
                save("ui/items/mounts/armor/pale_marmor_"+id_+".png",item,(70,70),2)
                save("ui/items/mounts/armor/pale_marmor_"+id_+"_70x70.png",item,(70,70),2)
            fit=art.scaled(item,[(114,64),(118,71),(118,71),(88,53),(97,64)][i])
            x,y=-fit.width//2,9
            cut=round(fit.height*.55)
            for part,top,bottom in (("back",0,cut),("front",cut,fit.height)):
                add(f"pale_marmor_{part}_{id_}{suffix}",art.spr(fit.crop((0,top,fit.width,bottom)),x,y-top,(184,148)))
            PREVIEW["equipment"].append(fit)

def world():
    hubs={"frost":"barbarian","blood":"orc_bloodfang","mire":"orc_mirefang","scar":"orc_skullsplitter","black":"undead"}
    for source_name,key in hubs.items():
        tiles=cells(source_name+"_hub")
        stride=len(tiles)//2
        for y in range(2):
            for index,part in enumerate(("hub","0","1","2")):
                item=tiles[y*stride+index+stride-4]
                label=key+"_"+part+("_ruins" if y else "")
                if not y and index==0: save(f"ui/fh/capital_{key}.png",item,(64,56),2)
                save(f"ui/fh/fh_{label}.png",item,(80,70),2)
                width,height=(146,128) if not index else (102,90)
                centered=art.centered(item,(width,height),1)
                add("fh_"+label,art.spr(centered,-width//2,round(height*.77),(168,148),0))
                PREVIEW.setdefault("towns",[]).append(centered)
    for i,key in enumerate(("orc_bloodfang_flag","orc_mirefang_flag","orc_skullsplitter_flag","exile","revival","smuggler")):
        item=cells("flags")[i]
        size=(35,47) if i<3 else (113,87)
        icon=art.centered(item,size,1)
        add("fh_"+key,art.spr(icon,-15 if i<3 else -57,111 if i<3 else 69,(165,140),0))
        save(f"ui/fh/{key}.png",item,(56,56),2)
        PREVIEW["towns"].append(icon)
    for i,key in enumerate(("totem","totem_damaged","ruin_totem","mushroom","mushroom_burst","ruin_mushroom","obelisk_active","obelisk_spent","obelisk_broken")):
        item=cells("siege")[i]
        size=(58,97) if i<2 else (75,40) if i in (2,5) else (65,65) if i<6 else (102,90)
        icon=ImageOps.contain(item.convert("RGBa"),size,method=RESIZE).convert("RGBA")
        x,y=-(icon.width//2),icon.height
        if i>=6: y=round(icon.height*.77)
        if i in (2,5): y//=2
        add("fh_"+key,art.spr(icon,x,y,(164,154),0,i in (2,5)))
        save(f"ui/fh/{key}.png",item,(56,56),2)
        PREVIEW.setdefault("props",[]).append(icon)
    for i,key in enumerate(("snow","granite","rivets","rock","crack","edict_ring","rune","soul_flame","spores","mushroom_burst")):
        item=cells("impacts")[i] if i<9 else cells("siege")[4]
        scale=(138,99) if i in (0,1,2,5) else (106,92)
        icon=art.centered(item,scale,1)
        add("fh_fx_"+key,art.spr(icon,-icon.width//2,icon.height//2,(160,150),0))
        PREVIEW["props"].append(icon)
    for name,(a,b) in BANNERS.items():
        im=source(name)
        assert im.mode=="RGB" and im.width>1000 and im.height>850
        for i,key in enumerate((a,b)):
            panel=im.crop((0,i*im.height//2+5,im.width,(i+1)*im.height//2-5))
            out=ImageOps.fit(panel,(640,256),method=RESIZE)
            path="ui/events/pale/fh_"+key+".jpg"
            out.save(GFX/path,quality=96,subsampling=0)
            FILES[path]=list(out.size)
            PREVIEW.setdefault("banners",[]).append(out.convert("RGBA"))


def icons():
    tables={
        "northern":"siege_tusks winter_fleece massive_frame battle_tried old_knee worn_tusks mammoth_body rock_body bog_body song ancestor pack diver scars shaman ire",
        "frontier_status":"fh_rock_fracture fh_fracture ironscar pain boiling_blood imperium shaken red_eye warcry tower ambush venom soul_mammoth soul_orc soul_emperor eclipse",
        "combat_actions":"song_action chop howl dive charge sweep stomp smash pounce rend boar_crash slam bloodboil trophy hook edict",
        "imperial_actions":"blood_lord mire_lord scar_lord emperor blood_roar venom_roar scar_roar crush cleave wake ram quake mud shard fire_pole puppet",
        "elements":"elem_burning elem_frost elem_shock elem_acid elem_holy_burn elem_necro_blight fire_burst fh_frozen thunder_burst acid_burst holy_burst necro_burst elem_path elem_empower elem_mastery embers",
        "auxiliary":"egg black_key chains scroll scar_skin flayer spirit_ire boar wheel_flag silence ward_totem spores occupied forge ransom soul_fire",
    }
    all_cells={}
    for name,keys in tables.items():
        for i,key in enumerate(keys.split()):
            if key in all_cells: raise ValueError(key)
            im=cells(name)[i]
            all_cells[key]=im
            active=name in ("combat_actions","imperial_actions") or key=="warcry"
            skill("fh_"+key,im,active,active or name in ("elements","frontier_status","northern"))
    for i,key in enumerate(("mammoth_king","orc_chief","conqueror")):
        skill("pale_soul_"+key,cells("frontier_status")[12+i],True,True)
    for i,key in enumerate(("path","empower","mastery")):
        active=save(f"ui/perks/fh_elem_{key}.png",cells("elements")[12+i],(56,56),1)
        save(f"ui/perks/fh_elem_{key}_sw.png",Image.fromarray(tools.make_sw_exact(np.asarray(active))))
    for i,key in enumerate(("mammoth_tusk","mammoth_hide","rock_unhold_core","ancient_obelisk_shard","orc_black_iron_ingot")):
        save(f"ui/items/misc/{key}.png",cells("provisions")[i],(70,70),2)
    for i,key in enumerate(("fire","ice","thunder","acid","holy","necro")):
        raw=cells("provisions")[8+i]
        save(f"ui/items/misc/fh_oil_{key}.png",raw,(70,70),2)
        skill("fh_oil_"+key,raw,True,True)
        save(f"ui/traits/fh_elem_affinity_{key}.png",cells("elements")[i],(56,56),1)
        save(f"ui/traits/fh_elem_fear_{key}.png",cells("elements")[6+i],(56,56),1)
    for key,src in {"fh_wyvern_egg":"egg","fh_treasure_key":"black_key"}.items():
        save(f"ui/items/misc/{key}.png",all_cells[src],(70,70),1)
    save("ui/settlement_status/fh_occupied.png",all_cells["occupied"],(56,56),1)
    for name,key in {"wild_tundra_mammoth":"mammoth_body","barbarian_tundra_mammoth":"battle_tried","wild_rock_unhold":"rock_body",
                     "orc_rock_unhold":"ram","orc_bog_unhold":"bog_body"}.items():
        save("ui/items/pale/pet_"+name+".png",all_cells[key],(70,70),2)
    pools={"TribalWarband":"ancestor","MammothHerd":"mammoth_body","FrostEaglePool":"diver","BoarHerd":"boar","RockTrollCage":"rock_body",
           "BogTrollCage":"bog_body","ShamanTotem":"ward_totem","WarbandStock":"blood_lord","WyvernBrood":"egg","BerserkFury":"pain",
           "LegionCohort":"tower","SoulEssence":"soul_fire","NecroSteedPool":"massive_frame","NecroAirPool":"eclipse"}
    for key,src in pools.items(): save("ui/fh/"+key+".png",all_cells[src],(56,56),2)
    for key,src in {"mammoth_bones":"massive_frame","frost_wings":"diver","rock_pit":"rock_body","dragon_bones":"egg",
                    "blood_furnace":"forge","imperial_foundry":"imperium","nether_dragon":"soul_fire"}.items():
        save("ui/fh/"+key+".png",all_cells[src],(56,56),2)


def main():
    gear()
    world()
    icons()
    info=art.pack("pale_frontier_v46",BRUSHES)
    for key,cols,cell in (("hands",6,(124,124)),("equipment",6,(122,99)),("icons",10,(61,61)),
                          ("towns",8,(150,132)),("props",5,(142,108)),("banners",3,(320,128))):
        art.sheet(PREVIEW[key],cols,cell,"frontier_"+key)
    assert len(USED)==len(list(MASTERS.glob("*.png")))
    for path,size in FILES.items():
        with Image.open(GFX/path) as px:
            px.load()
            assert list(px.size)==size
            if path.endswith(".png"): assert px.mode=="RGBA" and px.getchannel("A").getextrema()[1]>60,path
    record={"masters":USED,"atlas":info,"paths":dict(sorted(FILES.items())),"brushes":sorted(BRUSHES)}
    (ROOT/"assets.json").write_text(json.dumps(record,ensure_ascii=False,indent=2)+"\n",encoding="utf8")
    print(f"{len(USED)} masters, {len(FILES)} UI files, {len(BRUSHES)} brushes")


if __name__=="__main__":
    main()
