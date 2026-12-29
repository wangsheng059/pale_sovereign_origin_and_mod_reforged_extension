// Named, typed attack sources. A damage packet may contain a physical part and multiple channels.
local E=::Elemental;
E.ArmorShare <- [0,0,75,35,25,85,30,20];
E.Status <- ["","", "elem_burning","elem_frost","elem_shock","elem_acid","elem_holy_burn","elem_necro_blight"];
E.Conversion <- {};
foreach (x in [
    ["Fire",-1,"pale_flamewing_breath pale_vulture_ember pale_mount_vulture_ember ignite_firelance fire_lance fire_breath throw_fire_bomb sling_fire_bomb rf_sling_fire_bomb sb_fireball_skill sb_flamewave_skill"],
    ["Ice",-1,"sb_frostblast_skill"],
    ["Thunder",-1,"orc_shaman_totem_gaze lightning_storm lightning_strike sb_electric_skill"],
    ["Thunder",0,"xxitem_mstaffaa_skill"],
    ["Acid",-1,"pale_wyvern_spit pale_mount_wyvern_spit"],
    ["Acid",100,"throw_acid_flask sling_acid_flask rf_sling_acid_flask"],
    ["Holy",-1,"pale_crusader_sanctify throw_holy_water sling_holy_water rf_sling_holy_water sb_holyspear_skill"],
    ["Holy",0,"sb_puri_skill"],
    ["Necro",-1,"orc_shaman_skull_crack pale_mount_bone_dragon_breath fh_blood_curse"],
    ["Necro",0,"pale_ghost_touch ghastly_touch ph_champ_ghastly_touch rf_ethereal_bite nightmare alp_nightmare"],
    ["Magic",60,"xxitem_arcanespearaa_skill"]
]) foreach (id in ::split(x[2]," ")) E.Conversion["actives."+id] <- {School=x[0], Armor=x[1]};
E.Partial <- { ["actives.pale_frost_peck"]=["Ice",25], ["actives.rf_vampire_bite"]=["Necro",25] };
E.RoundWeapons <- {
    rf_skeleton_legatus=["Necro",6,9], rf_draugr_huskarl=["Ice",4,6], rf_draugr_hero=["Ice",7,10],
    ghost_knight=["Necro",6,9], rr_skeleton_ash=["Fire",6,10]
};
E.skillElement <- function(a,id,h=null)
{
    if (!this.enabled()) return null;
    if (h!=null && "FHElem" in h) return h.FHElem.School;
    if (id in this.Conversion) return this.Conversion[id].School;
    if (id=="effects.rf_sanguine_curse" || id=="effects.mummy_miasma_aura") return "Necro";
    if (id=="effects.rf_frostbound" || id=="perk.uc_grave_cold") return "Ice";
    return null;
};
E.detectVanillaElement <- function(a,sk,h) { return this.skillElement(a,this.skillID(sk),h); };
E.ActionID <- 0;
E.UsedSkills <- [];
E.Active <- null;
E.RoundUses <- {};
E.newAction <- function(primary=null)
{
    return {Serial=++this.ActionID,Primary=primary,Targets={},Oil=null,OilParts=null,Spent=false,Drain=0,Restored=0,Extras={},Shock=false,Resolving=false};
};
E.enterAction <- function(sk,tile,free)
{
    local prev=this.Active;
    if (prev==null || !free)
    {
        local aim=tile!=null && tile.IsOccupiedByActor ? tile.getEntity().getID() : null;
        this.Active=this.newAction(aim);
    }
    if (!("FHAction" in sk.m) || sk.m.FHAction==null) this.UsedSkills.push(sk.weakref());
    sk.m.FHAction <- this.Active;
    return prev;
};
E.leaveAction <- function(prev,sk,a,ok)
{
    local action=this.Active;
    this.Active=prev;
    if (!ok || action==null || action==prev || !this.enabled()) return;
    if (this.valid(a) && a.isAlive() && this.has(a,"effects.elem_shock") && !action.Shock)
    {
        action.Shock=true;
        a.setFatigue(::Math.min(a.getFatigueMax(),a.getFatigue()+4));
    }
};
E.getAction <- function(sk,h=null)
{
    if (h!=null && "FHAction" in h) return h.FHAction;
    if (this.Active!=null) return this.Active;
    if (this.valid(sk) && "FHAction" in sk.m && sk.m.FHAction!=null) return sk.m.FHAction;
    return this.newAction();
};
E.forTarget <- function(action,target)
{
    local id=target.getID();
    if (!(id in action.Targets)) action.Targets[id] <- {Weapon=false,Stacked={},Burst=false,Used={},Primary=action.Primary==null || action.Primary==id};
    return action.Targets[id];
};
E.once <- function(a,key,commit)
{
    if (!this.valid(a)) return false;
    local id=a.getID()+"."+key, round=::Time.getRound();
    if (id in this.RoundUses && this.RoundUses[id]==round) return false;
    if (commit) this.RoundUses[id] <- round;
    return true;
};
E.undead <- function(u)
{
    if (!this.valid(u) || u.ClassName=="mod_cultist_sacrifice") return false;
    return ::PaleSovereign.isUndeadTarget(u);
};
E.holyTarget <- function(u)
{
    if (!this.valid(u) || u.ClassName=="mod_cultist_sacrifice") return false;
    return this.undead(u) || u.ClassName.find("mod_cultist_")==0 || this.has(u,"trait.cultist") || this.has(u,"background.cultist");
};
E.bonus <- function(a,t,col,mode)
{
    if (!this.valid(a) || col==0) return 0;
    local total=0;
    if (this.has(a,"perk.elem_empower")) total+=30;
    if (col>1 && this.has(a,"trait.elem_affinity_"+this.Keys[col].tolower())) total+=15;
    if ((col==3 || col==7) && this.nearMaster(a)) total+=15;
    if ((col==3 || col==7) && a.isAlliedWithPlayer() && this.undead(a) && "PaleSovereign" in ::getroottable()
        && "FH" in ::PaleSovereign && "siphoning" in ::PaleSovereign.FH && ::PaleSovereign.FH.siphoning()) total+=12;
    if (col==7 && mode=="direct" && this.valid(t) && !a.isAlliedWith(t) && !this.undead(t) && this.has(t,"effects.elem_necro_blight")) total+=15;
    if (mode=="burst" && this.has(a,"perk.elem_mastery")) total+=35;
    if (this.has(a,"effects.fh_siphon") && col==7) total+=15;
    return total;
};
E.validWeaponParts <- function(a,sk,t,action,apply)
{
    local parts=[],it=this.hitWeapon(a,sk);
    if (it==null) return parts;
    local rec=this.forTarget(action,t);
    if (rec.Weapon) return parts;
    if (apply) rec.Weapon=true;
    local id=sk.getID(),key=this.keyOf(a), wid=it.getID(), ranged=sk.isRanged();
    local repeats=action.Oil!=null && ::MSU.isEqual(action.Oil,it);
    if (repeats) parts=clone action.OilParts;
    else
    {
        parts=this.fixedChannels(it,a);
        local f=this.storeGetFlags(it), charges=this.flag(f,"PaleOilUses");
        if (apply && charges>0 && !action.Spent)
        {
            action.Oil=it;
            action.OilParts=clone parts;
            action.Spent=true;
            if (charges==1) this.clearOil(it);
            else f.set("PaleOilUses",charges-1);
        }
    }
    if (id=="actives.pale_conqueror_obelisk_cleave")
        for(local i=parts.len()-1;i>=0;--i) if(parts[i].Source=="传奇" && parts[i].Col==7) parts.remove(i);
    if (wid=="weapon.moonblade" && !::World.getTime().IsDaytime && this.once(a,"moon",apply))
        this.mergePart(parts,this.part("Ice",6,10,"残酷月光"));
    if (!rec.Primary)
        foreach (i,p in parts)
        {
            local q=clone p;
            q.Lo=q.Lo/2; q.Hi=q.Hi/2; q.Undead=q.Undead/2;
            parts[i]=q;
        }
    if (rec.Primary && !ranged && key in this.RoundWeapons && (key!="rr_skeleton_ash" || this.has(a,"racial.fh_embers")) && this.once(a,"native",apply))
    {
        local v=this.RoundWeapons[key];
        parts.push(this.part(v[0],v[1],v[2],"种族"));
    }
    if (rec.Primary && !ranged && (key=="rf_knight_anointed" || key=="oathbringer" || key=="oathkeeper") && this.undead(t))
    {
        local occupied=false;
        foreach (p in parts) if (p.Col==6) occupied=true;
        if (!occupied && this.once(a,"oath",apply)) parts.push(this.part("Holy",4,6,"誓约"));
    }
    if (id=="actives.rf_flaming_arrows")
    {
        local found=false;
        foreach (p in parts) if (p.Col==2) found=true;
        if (!found) parts.push(this.part("Fire",6,9,"燃烧箭"));
    }
    if (rec.Primary && wid=="weapon.pale_fh_sun_bow" && this.once(a,"sunbow",apply)) parts.push(this.part("Fire",7,11,"日炎"));
    local M=::PaleSovereign.Mounts,state=M.getState(a);
    if (state!=null && state.Riding)
    {
        if (key=="goblin_sky_hunter" && !ranged && state.Mount.ID=="sky_hunter_bat" && !::World.getTime().IsDaytime && this.once(a,"bat",apply))
            parts.push(this.part("Necro",3,5,"猎空"));
        if (key=="barbarian_frost_eagle_rider" && ranged && state.Mount.ID=="frost_eagle_mount" && ::PaleSovereign.Flight.isAirborne(a)
            && !::PaleSovereign.Flight.isAirborne(t) && it.isWeaponType(::Const.Items.WeaponType.Throwing) && this.once(a,"eagle",apply))
            parts.push(this.part("Ice",4,7,"寒岭"));
    }
    if (rec.Primary && "blessingParts" in this) this.blessingParts(a,sk,it,parts,apply);
    return parts;
};
E.addNative <- function(a,t,sk,action,parts,apply)
{
    if (!this.valid(a) || !this.valid(sk)) return;
    local id=sk.getID(), key=this.keyOf(a);
    if (key=="ijirok" && a.getFlags().has("FH_IjirokReturn") && sk.isAttack() && !sk.isRanged() && this.once(a,"teleport",apply))
    {
        parts.push(this.part("Ice",12,18,"霜跃"));
        if (apply) a.getFlags().remove("FH_IjirokReturn");
    }
    if (id=="actives.pale_flamewing_bite" && this.once(a,"bite",apply)) parts.push(this.part("Fire",8,12,"重咬"));
    if ((id=="actives.lindwurm_bite" || id=="actives.lindwurm_gorge") && this.once(a,"acidbite",apply)) parts.push(this.part("Acid",8,12,"酸血"));
    if ((key=="unhold_frost" || key=="unhold_frost_armored") && (id=="actives.sweep" || id=="actives.unhold_sweep" || id=="actives.smash")
        && this.once(a,"frost",apply)) parts.push(this.part("Ice",6,10,"霜拳"));
    if (id=="actives.bog_unhold_mire_slam") parts.push(this.part("Acid",8,12,"腐泥猛拍"));
    if (id=="actives.pale_conqueror_obelisk_cleave") parts.push(this.part("Necro",20,30,"黑石裂魂斩"));
    if (id=="actives.fh_skull_crush" && (this.has(t,"effects.bleeding") || a.getFlags().has("FH_CrushReady")))
    {
        parts.push(this.part("Necro",10,14,"崩山碎颅击"));
        if (apply) a.getFlags().remove("FH_CrushReady");
    }
};
E.estimate <- function(a,t,sk,physical,armor=0)
{
    if (!this.enabled() || !this.valid(t)) return physical;
    local v=this.preview(a,t,sk,physical,0.0,armor,physical);
    return this.previewValue(v,t);
};

// Support spells choose only after the original heal or dispel has actually completed.
E.cleanCount <- function(t)
{
    local n=0;
    foreach (id in ["effects.bleeding","effects.spider_poison","effects.goblin_poison","effects.poison","effects.sleeping",
        "effects.dazed","effects.rf_dazed","effects.rooted","effects.net","effects.web","effects.bgp_fly_swarm",
        "effects.horrified","effects.rf_grieving_malaise","effects.pale_wail_shaken","effects.pale_daunted"])
        if (this.has(t,id)) ++n;
    return n;
};
E.support <- function(a,sk,centers,limit,lo,hi)
{
    if (!this.enabled() || !this.valid(a) || !a.isAlive() || lo<1) return;
    local list=[],seen={};
    foreach (center in centers)
        foreach (u in this.candidates(a,center,1,true,true))
        {
            if (u.getID() in seen) continue;
            seen[u.getID()] <- true;
            list.push(u);
        }
    list.sort(function(x,y)
    {
        local dx=x.getHitpointsPct()<=>y.getHitpointsPct();
        return dx!=0 ? dx : x.getID()<=>y.getID();
    });
    foreach (i,t in list)
    {
        if (i>=limit) break;
        this.deal(t,a,sk,6,::Math.rand(lo,hi),"echo",-1,false);
    }
};
E.blessingParts <- function(a,sk,it,parts,apply)
{
    local ranged=sk.isRanged(), skills=a.getSkills();
    local bonus=skills.getSkillByID("effects.pale_crusader_holy_prayer"), seal=skills.getSkillByID("effects.pale_crusader_seal_"+(ranged?"inquisitor":"vanguard"));
    local fervor=skills.getSkillByID("effects.pale_crusader_flagellate_fervor");
    foreach (pair in [[bonus,6,10],[seal,6,9],[ranged ? null : fervor,4,6]])
    {
        local effect=pair[0];
        if (!this.valid(effect) || ("FHSpent" in effect.m && effect.m.FHSpent)) continue;
        parts.push(this.part("Holy",pair[1],pair[2],effect.getName(),0,false));
        if (apply) effect.m.FHSpent <- true;
        break;
    }
    if (ranged) return;
    foreach (x in [["fh_boiling_blood","Necro"],["fh_wyvern_howl","Acid"],["fh_skald_axe","Ice"]])
    {
        local buff=skills.getSkillByID("effects."+x[0]);
        if (!this.valid(buff) || buff.m.Spent) continue;
        if (x[0]=="fh_skald_axe" && !it.isWeaponType(::Const.Items.WeaponType.Axe)) continue;
        this.mergePart(parts,this.part(x[1],5,8,buff.getName(),0,false));
        if (apply) buff.m.Spent=true;
    }
};
