local S=::PaleSovereign,F=S.FH,M=S.Mounts,E=::Elemental;
F.tuskPauldrons <- function(a)
{
    // Actors inherit getItems, so an "in" test misses it. Preview tables have none and land in the catch.
    local it=null;
    try { it=E.equipped(a,::Const.ItemSlot.Body); } catch (preview) { return false; }
    if (!E.valid(it)) return false;
    local up=::BBFusion.upgrade(it);
    return E.valid(up) && up.getID()=="armor_upgrade.tusk_shoulders";
};
F.orcSteel <- function(w)
{
    if (!E.valid(w) || !w.isItemType(::Const.Items.ItemType.Weapon) || this.isCopy(w)) return false;
    local id=w.getID(), key=w.ClassName;
    return id.find("orc_")!=null || key.find("orc_")!=null || id.find("pale_fh_bloodfang_")!=null || id.find("pale_fh_mirefang_")!=null
        || id.find("pale_fh_skullsplitter_")!=null || id=="weapon.axe_orc" || id=="weapon.cleaver_orc";
};
F.ironEligible <- function(w)
{
    return this.orcSteel(w) && E.flag(E.storeGetFlags(w),"BlackIronGrip")==0;
};
F.applyIron <- function(w)
{
    if (!this.orcSteel(w)) return;
    local f=E.storeGetFlags(w);
    if (E.flag(f,"BlackIronGrip")!=1 || !f.has("FH_OriginalMax")) return;
    local r=::BBFusion.field(w,"BBF",null), load=f.getAsInt("FH_OriginalLoad"), dmg=f.getAsInt("FH_OriginalMax"), fatigue=f.getAsInt("FH_OriginalFatigue");
    if (r!=null && r.Kind=="weapon")
    {
        load=r.Original.StaminaModifier;
        dmg=r.Original.RegularDamageMax;
        fatigue="FatigueOnSkillUse" in r.Original?r.Original.FatigueOnSkillUse:fatigue;
    }
    w.m.StaminaModifier=::Math.round(load*0.80).tointeger();
    local upper=::Math.round(dmg*0.95).tointeger();
    if (r!=null && r.Kind=="weapon")
    {
        r.IronVersion <- 1;
        upper+=::BBFusion.change(upper,::BBFusion.value(r.Stats,"DMG"));
    }
    w.m.RegularDamageMax=::Math.max(w.m.RegularDamage,upper);
    w.m.FatigueOnSkillUse=fatigue>0?::Math.round(fatigue*0.60).tointeger():fatigue;
};
F.refitIron <- function(w,paid=false)
{
    local stash=::World.Assets.getStash();
    if (!this.ironEligible(w) || stash.getItems().find(w)==null || !paid && S.countItems("misc.orc_black_iron_ingot")<1) return false;
    local uid=E.storeAssignUID(w);
    if (uid==null) return false;
    local z=this.frontierState(), key="grip."+uid;
    if (key in z.Costs) return false;
    local flags=E.storeEnsureFlags(w);
    if (flags==null) return false;
    if (!paid && !S.takeItems("misc.orc_black_iron_ingot",1)) return false;
    flags.set("FH_OriginalLoad",w.m.StaminaModifier);
    flags.set("FH_OriginalMax",w.m.RegularDamageMax);
    flags.set("FH_OriginalFatigue",::BBFusion.field(w,"FatigueOnSkillUse"));
    flags.set("BlackIronVersion",1);
    flags.set("BlackIronGrip",1);
    z.Costs[key] <- {Type=w.getID(),Day=this.D.Day};
    this.applyIron(w);
    return true;
};
F.townHasSmith <- function(s)
{
    if (s==null || ::MSU.isNull(s) || !s.isAlive()) return false;
    try
    {
        return s.hasBuilding("building.weaponsmith") || s.hasBuilding("building.weaponsmith_oriental")
            || s.hasBuilding("building.armorsmith") || s.hasBuilding("building.armorsmith_oriental");
    }
    catch (e) { return false; }
};
F.townSmithReady <- function(s)
{
    if (!this.townHasSmith(s) || this.travelDist(s)>1) return false;
    try { if (s.isInCombat() || s.hasSituation("situation.besieged")) return false; } catch (e) {}
    if (s.getFlags().get("IsPlayerBase")==true || ::Conquest.isOwnedByPlayer(s)) return true;
    local h=this.of(s);
    if (h!=null && this.hasInsider(h)) return true;
    try { if (s.isAlliedWithPlayer()) return true; } catch (e) {}
    local fac=::World.FactionManager.getFaction(s.getFaction());
    return fac!=null && fac.isAlliedWithPlayer();
};
F.ironServiceReady <- function(s)
{
    if (s==null || ::MSU.isNull(s) || !s.isAlive()) return false;
    return this.northService(s,30) || this.townSmithReady(s);
};
F.refitIronAt <- function(site,w)
{
    if (!this.ironServiceReady(site) || !this.refitIron(w,false)) return false;
    return "已消耗 1 块黑铁粗铸锭，完成【"+w.getName()+"】削柄配重（额外挥击疲劳 −40%，装备负重 −20%，伤害上限 −5%）。";
};
S.Mod.hook("scripts/skills/skill",function(q)
{
    q.onShieldHit = @(__original) function(_info)
    {
        local reflect=E.enabled() && "Shield" in _info && E.valid(_info.Shield) && _info.Shield.getID()=="shield.pale_ancient_well_shield"
            && _info.Shield.getCondition()>0 && !("FH_WellHit" in _info);
        local r=__original(_info);
        if (reflect && F.frontLive(_info.User) && F.frontLive(_info.TargetEntity))
        {
            _info.FH_WellHit <- true;
            E.deal(_info.User,_info.TargetEntity,this,3,::Math.rand(8,12),"echo",-1,false);
        }
        return r;
    }
});
S.Mod.hook("scripts/items/weapons/weapon",function(q)
{
    q.getTooltip = @(__original) function()
    {
        local tt=__original();
        if (E.flag(E.storeGetFlags(this),"BlackIronGrip")==1) tt.push({id=9191,type="text",icon="ui/items/misc/orc_black_iron_ingot.png",
            text="削柄配重　额外挥击疲劳 −40%，装备负重 −20%，伤害上限 −5%。已永久改装。"});
        return tt;
    }
    q.getValue = @(__original) function()
    {
        local n=__original();
        return E.flag(E.storeGetFlags(this),"BlackIronGrip")==1?::Math.round(n*1.1).tointeger():n;
    }
});
S.Mod.hook("scripts/items/armor_upgrades/armor_upgrade",function(q)
{
    q.getTooltip = @(__original) function()
    {
        local list=__original(), id=this.getID();
        if (E.enabled() && id in E.armorRows)
        {
            local rec=E.armorRows[id];
            list.push({id=9233,type="text",icon="ui/fh/resist/"+E.Keys[rec[0]].tolower()+".png",text=E.Names[rec[0]]+"抗性 +"+rec[1]+"%"});
        }
        return list;
    }
});
F.SmithMats <- {
    ["misc.mammoth_tusk"]=["冻原猛犸象牙","misc/mammoth_tusk"],["misc.mammoth_hide"]=["猛犸厚绒皮","misc/mammoth_hide"],
    ["misc.rock_unhold_core"]=["结晶巨魔岩核","misc/rock_unhold_core"],["misc.frost_unhold_fur"]=["冰霜巨魔皮","misc/frost_unhold_fur_item"],
    ["misc.ancient_obelisk_shard"]=["黑石冥金残片","misc/ancient_obelisk_shard"],["misc.orc_black_iron_ingot"]=["黑铁粗铸锭","misc/orc_black_iron_ingot"],
    ["misc.fh_wyvern_egg"]=["飞龙蛋","misc/fh_wyvern_egg"],["misc.salt"]=["矿盐","trade/salt_item"],["misc.copper_ingots"]=["铜锭","trade/copper_ingots_item"]
};
if (S.SharedRewardItems.find("misc/fh_wyvern_egg")==null) S.SharedRewardItems.push("misc/fh_wyvern_egg");
if (S.SharedRewardItems.find("misc/wyvern_venom_gland_item")==null) S.SharedRewardItems.push("misc/wyvern_venom_gland_item");
foreach (i,key in E.Schools)
{
    local path="misc/fh_oil_"+key.tolower();
    F.SmithMats["misc.fh_oil_"+key.tolower()] <- [E.OilNames[i],path];
    if (S.SharedRewardItems.find(path)==null) S.SharedRewardItems.push(path);
}
foreach (key,mat in F.SmithMats)
{
    S.ForgeMaterials[key] <- mat;
    S.ForgeRefundPaths[key] <- mat[1];
}
F.ForgeLine <- {};
F.newForgeLine <- function(key,name,kind,target,items,reserve,tier,hours,icon,desc,count=1)
{
    local list=[];
    foreach (m in items) list.push(S.ForgeMaterials[m[0]][0]+" ×"+m[1]);
    local cost=reserve>0?reserve+" 防腐尸骸":"";
    foreach (x in list) cost+=(cost==""?"":" + ")+x;
    S.ForgeJobIcons[key] <- icon;
    local row={Key=key,Name=name,Cost=cost,Items=items,Reserve=reserve,Pet=false,Unit=false,Route=0,Desc=desc,Hours=hours,
        FHProduct=kind,Output=target,Tier=tier,Count=count};
    this.ForgeLine[key] <- S.CastleJobs.len();
    S.CastleJobs.push(row);
};
F.newForgeLine("fh_mammoth","铸造骸骨猛犸","mount","undead_mammoth",[["misc.pale_jade",1],["misc.mammoth_tusk",2]],30,3,120,"skills/fh_mammoth_body.png","在三级魂炉中铸造一头骸骨猛犸。");
foreach (alt in [false,true]) F.newForgeLine(alt?"fh_dread_fur":"fh_dread_core","铸造冥骸战象"+(alt?" · 冰霜巨魔皮":" · 结晶岩核"),"mount","dread_war_mammoth",
    [["misc.pale_jade",2],["misc.mammoth_tusk",3],[alt?"misc.frost_unhold_fur":"misc.rock_unhold_core",1]],50,4,120,"skills/fh_charge.png","在四级魂炉中铸造一头冥骸战象。");
F.newForgeLine("fh_mammoth_ascend","骸骨猛犸升华","ascend","dread_war_mammoth",[["misc.pale_jade",1],["misc.mammoth_tusk",2]],35,4,120,
    "skills/fh_charge.png","只升华仓库内由亡灵宠物上鞍的三阶骸骨猛犸。保留原编号、伤势与血统。");
F.newForgeLine("fh_bone_barding","冥骸战象骨铠","saddle","nether_bone_mammoth_barding",[["misc.pale_jade",1],["misc.mammoth_hide",1]],20,3,120,
    "ui/items/mounts/armor/pale_marmor_nether_bone_mammoth_barding.png","仅亡灵猛犸可用。支持骨质修复，近战命中坐骑者受到死灵反震。");
foreach (row in [
    ["polearm","冥渊古帝战戟","weapons/legendary/pale_ancient_nether_polearm","pale/pale_ancient_nether_polearm_70"],
    ["plate","永夜黑石仪仗重铠","armor/legendary/pale_ancient_obelisk_plate","armor/icon_pale_ancient_obelisk_plate"],
    ["shield","尖碑刻符古帝塔盾","shields/legendary/pale_ancient_well_shield","shields/icon_pale_ancient_well_shield"]])
F.newForgeLine("fh_black_"+row[0],row[1],"imperial",row[2],[["misc.ancient_obelisk_shard",2],["misc.pale_jade",1]],0,1,120,"ui/items/"+row[3]+".png",
    "冥界威压达到 60 后，可用黑石冥金重铸古帝军备。");
F.newForgeLine("fh_iron","绿皮重兵削柄配重","iron","",[["misc.orc_black_iron_ingot",1]],0,1,48,"ui/items/misc/orc_black_iron_ingot.png","只改装仓库里的兽人武器。每件武器终身限一次。");
foreach (i,k in E.Schools)
{
    local name="fh_oil_"+k.tolower();
    F.newForgeLine("fh_temper_"+k,E.Names[i+2]+"定向淬炼","temper",k,[["misc.pale_jade",1],["misc."+name,1]],0,1,120,
        "ui/items/misc/"+name+".png","永久赋予武器对应元素。最多两系，不重复覆盖更高效果。");
}
// Append new Soul Furnace recipes at the end to keep existing CastleJobs slot indices intact on saves.
F.newForgeLine("fh_temper_Acid_egg","强酸定向淬炼 · 飞龙蛋","temper","Acid",[["misc.pale_jade",1],["misc.fh_wyvern_egg",1]],0,1,120,
    "ui/items/misc/fh_wyvern_egg.png","以飞龙蛋替代飞龙强酸涂膏，永久赋予武器强酸伤害（8–12）。仍需 1 枚古代魂玉，最多两系。");
F.newForgeLine("fh_brew_egg_acid","魂炉萃酸 · 飞龙蛋","brew","misc/fh_oil_acid",[["misc.fh_wyvern_egg",1]],4,1,24,
    "ui/items/misc/fh_wyvern_egg.png","用飞龙蛋与防腐尸骸在魂炉中提炼 3 瓶飞龙强酸涂膏（每瓶 5 次命中）。",3);
F.newForgeLine("fh_brew_necro","魂炉炼油 · 冥霜死灵骨油","brew","misc/fh_oil_necro",[["misc.salt",1]],8,1,24,
    "ui/items/misc/fh_oil_necro.png","以常规矿盐与防腐尸骸炼制 2 瓶冥霜死灵骨油（便携耗材，不影响定向淬炼）。",2);
F.newForgeLine("fh_brew_ice","魂炉炼油 · 寒羽冰霜膏","brew","misc/fh_oil_ice",[["misc.salt",1]],6,1,24,
    "ui/items/misc/fh_oil_ice.png","以常规矿盐与防腐尸骸炼制 2 瓶寒羽冰霜膏。",2);
F.newForgeLine("fh_brew_thunder","魂炉炼油 · 雷霆矿石淬粉","brew","misc/fh_oil_thunder",[["misc.copper_ingots",1]],6,1,24,
    "ui/items/misc/fh_oil_thunder.png","以常规铜锭与防腐尸骸炼制 2 瓶雷霆矿石淬粉。",2);
F.newForgeLine("fh_brew_fire","魂炉炼油 · 烈焰火油膏","brew","misc/fh_oil_fire",[["misc.copper_ingots",1],["misc.salt",1]],0,1,24,
    "ui/items/misc/fh_oil_fire.png","以常规铜锭与矿盐炼制 2 瓶烈焰火油膏。",2);
F.forgeAvailable <- function(town,row)
{
    if (town==null || !S.isActive() || !S.castleHas(town,"pale_soul_furnace") || S.effectiveCastleTier(town)<row.Tier) return false;
    if (row.FHProduct=="temper" || row.FHProduct=="brew") return E.enabled();
    if (row.FHProduct=="imperial") return this.hasImperium(60);
    if (row.FHProduct=="mount" || row.FHProduct=="ascend") return this.on("BarbarianHub") && row.Output in M.Mounts;
    if (row.FHProduct=="saddle") return this.on("BarbarianHub") && row.Output in M.Armors;
    return this.on("OrcHub");
};
F.forgeTarget <- function(row,item)
{
    if (row.FHProduct=="ascend")
    {
        if (!E.valid(item) || item.getID()!=M.MountItemID) return false;
        local rec=item.getRecord();
        return rec!=null && rec.Mount=="undead_mammoth" && !rec.Wreck && rec.Dur>0 && "PetUID" in rec && rec.PetUID!="";
    }
    if (item==null || ::MSU.isNull(item) || !item.isItemType(::Const.Items.ItemType.Weapon) || this.isCopy(item)) return false;
    if (row.FHProduct=="iron") return this.ironEligible(item);
    if (row.FHProduct!="temper" || !E.enabled()) return false;
    local parts=E.fixedChannels(item,null,false), value=E.OilBounds[E.Schools.find(row.Output)];
    return E.mergePart(parts,E.part(row.Output,value[0],value[1],"淬炼"));
};
F.forgeItem <- function(uid)
{
    if (uid=="") return null;
    foreach (it in ::World.Assets.getStash().getItems())
    {
        if (!E.valid(it)) continue;
        if (uid.find("pet.")==0 && it.getID()==M.MountItemID && it.getRecord()!=null && "pet."+it.getRecord().UID==uid) return it;
        local f=E.storeGetFlags(it);
        if (f!=null && f.has("Elem_UID") && f.get("Elem_UID")==uid) return it;
    }
    return null;
};
F.forgeCraft <- function(row,extra)
{
    if (row.FHProduct=="mount") { M.storeRecord(M.newRecord(row.Output,{Source="forge"})); return true; }
    if (row.FHProduct=="saddle") {M.storeRecord(M.newArmorRecord(row.Output,{Source="forge"}),true);return true;}
    if (row.FHProduct=="imperial") return this.holdItem(this.next("imperial_forge"),[::new("scripts/items/"+row.Output)]);
    if (row.FHProduct=="brew") return this.fixedPrize(this.next("forge_oil"),row.Output,"Count" in row?row.Count:1);
    local item=this.forgeItem(extra);
    if (!this.forgeTarget(row,item)) return false;
    if (row.FHProduct=="ascend")
    {
        local src=item.getRecord(), dest=M.deriveMount(src,row.Output,"forge",4);
        foreach (key,value in src) if (key.find("Pet")==0 || key.find("Armor")==0) dest[key] <- value;
        dest.Dur=::Math.max(1,::Math.floor(dest.DurMax*src.Dur.tofloat()/::Math.max(1,src.DurMax)).tointeger());
        dest.PetSyncDur=dest.Dur;dest.PetSyncMax=dest.DurMax;dest.PetPaidTier=4;
        item.setRecord(dest);
        return item.getRecord().UID==src.UID && item.getRecord().Mount==row.Output;
    }
    if (row.FHProduct=="iron") return this.refitIron(item,true);
    local value=E.OilBounds[E.Schools.find(row.Output)];
    return E.temper(item,row.Output,value[0],value[1]);
};
F.showForgeLine <- function(town,screen,id)
{
    local row=S.CastleJobs[id];
    S.craftPage(screen,row.Desc,"没有可加工的物品，或当前魂炉不满足条件。");
    if (!this.forgeAvailable(town,row)) return "fort_forge";
    local perItem=row.FHProduct=="iron" || row.FHProduct=="temper" || row.FHProduct=="ascend";
    local pool=perItem?::World.Assets.getStash().getItems():[null];
    foreach (it in pool)
    {
        if (perItem && !this.forgeTarget(row,it)) continue;
        local item=it;
        S.craftRow(screen,{verb="入炉",name=perItem?it.getName():row.Name,sub=S.forgeCostLabel(id),kind=row.Name,
            icon=perItem?"ui/items/"+it.getIcon():S.ForgeJobIcons[row.Key],need=[S.forgeSlotNeed(town)],cost=S.forgeJobCost(id),time=S.forgeDays(row.Hours),
            lore=row.Desc},function()
        {
            if (!F.forgeAvailable(town,row) || perItem && (!F.forgeTarget(row,item) || ::World.Assets.getStash().getItems().find(item)==null)) return "加工条件已改变。";
            local uid=row.FHProduct=="ascend"?"pet."+item.getRecord().UID:perItem?E.storeAssignUID(item):"";
            if (uid==null) return "无法标记待加工武器。";
            return S.queueCastleForge(town,id,null,false,uid);
        });
    }
    return "fort_forge";
};
