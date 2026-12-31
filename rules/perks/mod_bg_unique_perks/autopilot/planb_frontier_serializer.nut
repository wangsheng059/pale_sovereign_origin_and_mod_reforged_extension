// Only used for offline snapshots. The shipping client has no Plan B bridge.
local F=::BGP.Autopilot.Frontline;

F.frontierSnapshotJson <- function(a)
{
    local S=::PaleSovereign, f=S.FH, M=S.Mounts, skills=a.getSkills(), fl=a.getFlags(), key=a.ClassName;
    local tile=a.getTile(), now=::Time.getRound(), tags=0, kind=fl.get("FH_Kind"), u=a.getCurrentProperties();
    local w=::Elemental.equipped(a,::Const.ItemSlot.Mainhand), typ=::Const.Items.WeaponType;
    local races=[], status=[], cd={}, info={key=key, size=f.bodySize(a)};
    if (fl.has("pale_sky_hunter_loadout")) info.skyHunter <- 1;
    foreach (id,_ in f.Racials)
    {
        local sk=skills.getSkillByID("racial."+id);
        if (sk==null || ::MSU.isNull(sk) || sk.isGarbage()) continue;
        races.push("\""+id+"\"");
        if (id=="orc_ironscar_berserk") info.ire <- sk.m.Ire;
        if (id=="orc_scarhide") info.pain <- sk.m.Pain;
        if (id=="orc_feral_reaver") info.steps <- sk.m.Steps;
        if (id=="barbarian_ancestor") info.defied <- sk.m.Defied;
        if (id=="rock_unhold" || id=="bog_unhold") info.recover <- sk.m.Recover;
        if (id=="conqueror_imperium")
        {
            info.phase <- fl.getAsInt("FH_EmperorPhase");
            info.wasMounted <- fl.get("FH_EmperorMounted")==true;
            if (f.Active!=null)
                info.wakes <- ::Math.max(0,(f.operating(f.getHub("undead"),0)?2:1)-fl.getAsInt("FH_EmperorWakes"));
        }
    }
    foreach (i,id in ["song","skald_axe","howl","warcry","adrenaline","pain","blood_roar","wyvern_howl",
        "boiling_blood","edict","hooked","mud","trophy","mushroom","shaken","ambush","red_eye",
        "pale_fh_marshal_rally","pale_fh_vizier_decree","orc_shaman_ere_we_go"])
    {
        local sk=skills.getSkillByID((i<17?"effects.fh_":"effects.")+id);
        if (sk==null || ::MSU.isNull(sk) || sk.isGarbage()) continue;
        local left=i<17?sk.m.Until-now:i==19?sk.m.TurnsLeft:sk.m.Turns;
        if (i==5) info.count <- sk.m.Count;
        if (left>0) status.push("["+i+","+left+","+(i<17 && sk.m.Start==now?1:0)+","+(i<17 && sk.m.Spent?1:0)+"]");
    }
    foreach(sk in skills.getAllSkillsOfType(::Const.SkillType.Active))
    {
        if (sk==null || ::MSU.isNull(sk) || sk.isGarbage()) continue;
        local sid=sk.getID(), id=sid.slice(::Math.min(sid.len(),8)), left=0;
        if (id in f.Actions || id=="pale_fh_marshal_rally" || id=="pale_fh_vizier_decree")
            left=sk.m.Until-now;
        if (id=="orc_shaman_ere_we_go" || id=="orc_shaman_skull_crack" || id=="orc_shaman_totem_gaze")
            left=sk.m.CooldownLeft;
        if (left>0) cd[sid] <- left;
    }
    if (f.isWolf(a)) tags=tags | (1<<17);
    if (key.find("barbarian")!=null || fl.get("barbarian")==true || kind=="barbarian") tags=tags | (1<<18);
    if (key=="barbarian_chosen" || key=="barbarian_champion") tags=tags | (1<<19);
    if (key.find("orc_")!=null || fl.has("orc")) tags=tags | (1<<20);
    if (key.find("wyvern")!=null || key.find("unhold")!=null) tags=tags | (1<<21);
    if (fl.get("FH_Tribe")=="orc_bloodfang" && (key.find("orc_warrior")!=null || key=="orc_rock_unhold")) tags=tags | (1<<22);
    if (kind=="undead" && !fl.has("FH_Defector") && !fl.has("FH_Boss"))
    {
        tags=tags | (1<<23);
        info.imperium <- !(skills.hasSkill("effects.fh_shaken") && now<=1) && f.nearRace(a,"conqueror_imperium",4)!=null;
    }
    if (kind==null && !S.isUndeadTarget(a))
    {
        local path=M.Enemies.baseScriptOf(a);
        if (path!=null && path.find("crusader")==null && (path.find("humans/")!=null || path.find("noble_")!=null || path.find("southern_")!=null))
        {
            kind=path.find("southern_")!=null?"south":"north";
            foreach (k in ["conscript","gunner","officer","engineer","assassin","mortar","slave"])
                if (path.find("/"+k)!=null) kind="south";
        }
    }
    if (kind=="north") tags=tags | (1<<24);
    if (kind=="south") tags=tags | (1<<25);
    if (key=="orc_shaman") tags=tags | (1<<26);
    if (fl.has("FH_Indestructible")) tags=tags | (1<<27);
    if (skills.hasSkill("racial.orc_flayer") && f.canFlayerRend(a))
    {
        tags=tags | (1<<28);
        local other=::Elemental.equipped(a,::Const.ItemSlot.Offhand);
        local dr=0;
        try { dr=other.m.Reach-w.m.Reach; } catch(e) {}
        info.off <- [other.m.RegularDamage-w.m.RegularDamage,other.m.RegularDamageMax-w.m.RegularDamageMax,
            other.m.ArmorDamageMult/::Math.maxf(0.01,w.m.ArmorDamageMult),
            other.m.DirectDamageMult+other.m.DirectDamageAdd-w.m.DirectDamageAdd,
            other.m.ChanceToHitHead-w.m.ChanceToHitHead,dr,f.bbfWeaponAcc(other)-f.bbfWeaponAcc(w),w.m.DirectDamageMult];
    }
    if (w!=null && w.isWeaponType(typ.Axe)) tags=tags | (1<<29);
    if (u.IsImmuneToKnockBackAndGrab && !skills.hasSkill("effects.fh_edict") && !skills.hasSkill("effects.fh_blood_roar"))
        tags=tags | (1<<30);
    info.tags <- tags;
    info.guard <- key.find("skeleton")!=null && S.isUndeadTarget(a);
    info.sealed <- fl.has("PaleNoResurrection");
    info.returned <- key=="ijirok" && fl.has("FH_IjirokReturn");
    info.eligible <- info.guard && key.find("boss")==null && (key.find("heavy")!=null || key.find("elite")!=null ||
        key.find("centurion")!=null || key.find("decanus")!=null);
    info.crush <- fl.get("FH_CrushReady")==true;
    info.tribe <- fl.has("FH_Tribe");
    info.green <- fl.has("greenskin") || fl.has("orc") || fl.has("FH_Tribe");
    info.bow <- w!=null && (w.isWeaponType(typ.Bow) || w.isWeaponType(typ.Crossbow));
    info.totem <- f.totemBuff(a);
    info.mud <- f.mudUntil(tile)>now &&
        !S.Flight.isAirborne(a) && !skills.hasSkill("racial.bog_unhold");
    info.races <- races;
    info.status <- status;
    return ",\"fh\":{"+this.jsonFields(info)+",\"cd\":{"+this.jsonFields(cd)+"}}";
};

F.frontierTileJson <- function(a,tile,x,y,now)
{
    local S=::PaleSovereign, f=S.FH, tt=::Const.Tactical.TerrainType, p=tile.Properties;
    local bits=S.Mounts.mammothSnow(tile)?1:0, mud=0, k=0, team=1, hp=1;
    if (tile.Type==tt.Swamp) bits=bits | 2;
    if (tile.Type==tt.Impassable || tile.Type==tt.DeepWater) bits=bits | 4;
    if (tile.IsVisibleForPlayer)
    {
        mud=::Math.max(0,f.mudUntil(tile)-now);
        if (p.has("Corpse"))
        {
            local c=p.get("Corpse");
            if (c!=null && "Type" in c && c.Type!=null && c.Type.find("skeleton")!=null && c.Type.find("boss")==null &&
                (c.Type.find("heavy")!=null || c.Type.find("elite")!=null || c.Type.find("centurion")!=null || c.Type.find("decanus")!=null) &&
                (!("IsHeadAttached" in c) || c.IsHeadAttached) && !("PaleNoResurrection" in c && c.PaleNoResurrection) &&
                !("FH_Reserved" in c) && !("BGP_Consumed" in c && c.BGP_Consumed) && !("UC_Consumed" in c && c.UC_Consumed) &&
                !("PaleShot" in c && c.PaleShot) && !::BGP.Necro.isPendingResurrection(c)) bits=bits | 8;
        }
        if (f.Active!=null && "Objectives" in f.Active)
        {
            local o=f.objectiveAt(tile);
            if (o!=null && !o.Broken)
            {
                k=o.Key=="totem"?1:o.Key=="mushroom"?2:o.Key=="trophy"?3:4;
                if (k==1) hp=o.HP+o.Armor;
                if (f.Active.Team==a.getFaction()) team=0;
            }
        }
    }
    if (bits==0 && mud==0 && k==0) return "";
    return "["+x+","+y+","+bits+","+mud+","+k+","+team+","+hp+"]";
};
