local S=::PaleSovereign,F=S.FH,M=S.Mounts;
F.Hires <- {
    goblin_bat_tamer={ Label="暗洞驯蝠手", Cost=1450, Pay=16, Face=11, Armor="tamer_coat", Mounted=true,
        Gear=["weapons/greenskins/goblin_notched_blade","tools/reinforced_throwing_net"],
        Text="这名驯蝠手手上留着一圈又一圈细小的齿印。他说，能在黑暗里把网打成活结，比挥舞长柄斧有用得多。",
        Perks=[["sword","throwing"],["swift","ranged"],["light_armor"],["fast","agile"],["raider"]],
        Spread=[-8,-4,1,3,-5,0,3,2,10,13,3,4,5,6,12,15], Talents=["Initiative","RangedDefense","RangedSkill"] },
    goblin_poisoner={ Label="王庭毒匠", Cost=1700, Pay=19, Face=10, Armor="poisoner_coat", Mounted=false,
        Gear=["weapons/greenskins/goblin_bow","ammo/quiver_of_arrows"],
        Text="毒匠沿着每支箭尾刻上细痕，标明毒膏出炉的日期。连看惯死人的老兵也不愿替他洗那只研钵。",
        Perks=[["bow","crossbow","throwing"],["ranged","swift"],["light_armor"],["agile","vicious"],["raider"]],
        Spread=[-10,-7,2,5,-6,-2,-4,0,20,22,0,1,6,8,10,12], Talents=["RangedSkill","RangedDefense","Initiative"] },
    goblin_beast_scout={ Label="狼蛛斥候", Cost=1550, Pay=17, Face=9, Armor="scout_coat", Mounted=true,
        Gear=["weapons/greenskins/goblin_notched_blade","tools/throwing_net"],
        Text="他能在露水蒸干前辨出哪一根蛛丝牵着巢穴，也能只用膝盖让座狼停步。接过军饷时，他问你的兽棚有没有干肉。",
        Perks=[["sword","spear","dagger"],["swift","shield"],["light_armor"],["agile","trained"],["raider"]],
        Spread=[-5,-2,1,3,2,5,6,8,4,5,5,6,5,6,14,18], Talents=["MeleeSkill","MeleeDefense","Fatigue"] }
};
S.isGoblinBrother <- function( actor )
{
    if (actor==null || ::MSU.isNull(actor)) return false;
    local flags=actor.getFlags();
    return flags!=null && flags.has("FH_GoblinBrother");
};
S.isHumanBrother <- function( actor )
{
    return actor!=null && !::MSU.isNull(actor) && ::isKindOf(actor,"player") && !actor.getFlags().has("undead") &&
        !actor.getFlags().has("goblin") && !this.isGoblinBrother(actor);
};
F.skinGoblin <- function( actor )
{
    if (!S.isGoblinBrother(actor)) return;
    local key=actor.getFlags().get("FH_GoblinBrother");
    if (!(key in this.Hires)) return;
    foreach (slot in ["tattoo_body","tattoo_head","warpaint","beard","beard_top","hair","hair_back","surcoat"])
        if (actor.hasSprite(slot)) actor.getSprite(slot).Visible=false;
    if (actor.hasSprite("body") && ::doesBrushExist("bust_goblin_01_body"))
    {
        actor.getSprite("body").setBrush("bust_goblin_01_body");
        actor.getSprite("body").Color=::createColor("#ffffff");
    }
    if (actor.hasSprite("injury_body") && ::doesBrushExist("bust_goblin_01_body_injured"))
        actor.getSprite("injury_body").setBrush("bust_goblin_01_body_injured");
    this.face(actor,this.Hires[key].Face);
};
F.goblinsAllowed <- function( item )
{
    if (item==null || ::MSU.isNull(item)) return false;
    local slot=item.getSlotType();
    if (slot!=::Const.ItemSlot.Head && slot!=::Const.ItemSlot.Body) return true;
    local path=::IO.scriptFilenameByHash(item.ClassNameHash), short=S.scriptBase(path);
    local allowed=slot==::Const.ItemSlot.Head ?
        ["fh_goblin_cap","goblin_light_helmet","goblin_skirmisher_helmet","goblin_shaman_helmet"] :
        ["fh_scout_coat","fh_tamer_coat","fh_poisoner_coat","fh_sapper_coat","goblin_skirmisher_armor","goblin_light_armor","goblin_shaman_armor"];
    return allowed.find(short)!=null;
};
F.goblinBlocked <- function( actor, item )
{
    if (actor==null || item==null || ::MSU.isNull(actor) || ::MSU.isNull(item) || !S.isGoblinBrother(actor)) return false;
    return !this.goblinsAllowed(item);
};
F.fitGoblin <- function( bro, type, talent=false )
{
    local def=this.Hires[type], flags=bro.getFlags();
    flags.set("goblin",true);
    flags.set("FH_GoblinBrother",type);
    local skills=bro.getSkills();
    if (!skills.hasSkill("racial.rf_goblin")) skills.add(::new("scripts/skills/racial/rf_goblin_racial"));
    if (type=="goblin_poisoner" && !skills.hasSkill("racial.goblin_ambusher"))
        skills.add(::new("scripts/skills/racial/goblin_ambusher_racial"));
    local bp=bro.getBaseProperties();
    bp.Reach=2;
    bp.IsAffectedByNight=false;
    if (talent)
    {
        local talents=bro.getTalents();
        talents.clear();
        talents.resize(::Const.Attributes.COUNT,0);
        foreach (i,name in def.Talents) talents[::Const.Attributes[name]]=i==0?::Math.rand(2,3) : ::Math.rand(1,2);
        bro.m.Attributes=[];
        bro.fillAttributeLevelUpValues(::Const.XP.MaxLevelWithPerkpoints-1);
    }
    local tree=bro.getPerkTree();
    if (tree!=null && def.Mounted && (flags.has("FH_BornRider") || talent && M.Content.arePerkRollsEnabled()))
    {
        flags.set("FH_BornRider",true);
        if (!tree.hasPerkGroup(M.PerkGroupID)) tree.addPerkGroup(M.PerkGroupID);
        flags.set("PaleHorsemanshipOwned",true);
    }
    flags.set("PaleHorsemanshipRolled",true);
    flags.set("PaleHorsemanshipBackfilled",true);
    this.skinGoblin(bro);
    skills.update();
    if (talent) bro.setHitpointsPct(1.0);
};
F.goblins <- function( create=false )
{
    local h=this.getHub("court"), s=this.site(h);
    if (s==null || h.Destroyed) return null;
    local flags=s.getFlags(), id=flags.getAsInt("FH_Recruits"), r=null;
    if (id>0) r=::World.getRoster(id);
    if (r==null && create)
    {
        id=::Math.rand(100000000,999999999);
        r=::World.createRoster(id);
        flags.set("FH_Recruits",id);
    }
    return r;
};
F.rollHires <- function()
{
    if (!this.canCourt("brother")) return null;
    local c=this.D.Court, pool=this.goblins(true);
    if (pool==null || c.NextHire>this.D.Day) return pool;
    local count=::Math.rand(4,6), types=["goblin_bat_tamer","goblin_poisoner","goblin_beast_scout"];
    foreach (bro in pool.getAll()) pool.remove(bro);
    c.NextHire=this.D.Day+7;
    c.Recruits.clear();
    for (local i=0;i<count;++i)
    {
        local type=types[i<3?i: ::Math.rand(0,2)], def=this.Hires[type];
        local gear=["armor/fh_"+def.Armor,"helmets/fh_goblin_cap"];
        gear.extend(def.Gear);
        local bro=S.spawnBrother(type+"_background",gear,-1,false,pool,true);
        this.fitGoblin(bro,type,true);
        local token=this.next("employee");
        bro.getFlags().set("FH_OfferID",token);
        c.Recruits.push({ Token=token, Key=type, Price=def.Cost, Name=bro.getName(), Hired=false, Until=c.NextHire });
    }
    return pool;
};
F.offeredBro <- function( token )
{
    local pool=this.goblins();
    if (pool!=null)
        foreach (bro in pool.getAll()) if (bro.getFlags().get("FH_OfferID")==token) return bro;
    return null;
};
F.signBrother <- function( token )
{
    if (!this.canCourt("brother") || ::World.getPlayerRoster().getSize()>=::World.Assets.getBrothersMax()) return false;
    local c=this.D.Court, pool=this.goblins(), chosen=this.offeredBro(token);
    if (chosen==null || pool==null || c.NextHire<=this.D.Day) return false;
    foreach (row in c.Recruits)
    {
        if (row.Token!=token || row.Hired || ::World.Assets.getMoney()<row.Price) continue;
        ::World.getPlayerRoster().add(chosen);
        pool.remove(chosen);
        row.Hired=true;
        chosen.m.HireTime=::Time.getVirtualTimeF();
        chosen.getFlags().remove("FH_OfferID");
        ::World.Assets.addMoney(-row.Price);
        ::World.Assets.updateFormation(true);
        return true;
    }
    return false;
};
F.Hooks.Rebind.push(function()
{
    if (!F.on("GoblinEcology")) return;
    local pool=F.goblins();
    foreach (roster in [::World.getPlayerRoster(),pool])
        if (roster!=null)
            foreach (bro in roster.getAll())
                if (S.isGoblinBrother(bro)) F.fitGoblin(bro,bro.getFlags().get("FH_GoblinBrother"));
});
S.Mod.hook("scripts/entity/tactical/player",function(q)
{
    q.onUpdateInjuryLayer = @(__original) function()
    {
        local ret=__original();
        if (S.isGoblinBrother(this)) F.skinGoblin(this);
        return ret;
    };
});
S.Mod.hook("scripts/items/item_container",function(q)
{
    q.equip = @(__original) function( item )
    {
        if (F.goblinBlocked(this.getActor(),item)) return false;
        return __original(item);
    };
    q.swap = @(__original) function( a,b )
    {
        if (a.isEquipped() && F.goblinBlocked(this.getActor(),b) || b.isEquipped() && F.goblinBlocked(this.getActor(),a)) return false;
        return __original(a,b);
    };
});
F.guardCaptives <- function()
{
    if (!("HumanSlaveCapture" in ::getroottable()) || !("onActorDeath" in ::HumanSlaveCapture)) return;
    local handler=::HumanSlaveCapture.onActorDeath;
    ::HumanSlaveCapture.onActorDeath = function( victim,killer )
    {
        if (victim!=null && !::MSU.isNull(victim))
        {
            local flags=victim.getFlags();
            if (flags.has("FH_NoCapture") || flags.has("FH_Boss") || flags.has("FH_PatrolBoss") ||
                flags.has("FH_Contestant") || flags.has("FH_Summon") || S.isGoblinBrother(victim) ||
                ::isKindOf(victim,"player") && !S.isHumanBrother(victim)) return;
        }
        return handler.call(this,victim,killer);
    };
};

S.Mod.hook("scripts/skills/racial/goblin_ambusher_racial",function(q)
{
    q.onTargetHit = @(__original) function( skill, victim, part, hp, armor )
    {
        local a=this.getContainer().getActor();
        if (S.isGoblinBrother(a) && (skill==null || !skill.isRanged())) return;
        return __original(skill,victim,part,hp,armor);
    };
});
S.Mod.hook("scripts/ui/screens/character/character_screen",function(q)
{
    q.helper_isActionAllowed = @(__original) function( actor, items, bag )
    {
        if (!bag && items!=null && items.len()>0 && items[0]!=null && !items[0].isEquipped() && F.goblinBlocked(actor,items[0]))
            return this.helper_convertErrorToUIData(::Const.CharacterScreen.ErrorCode.FailedToEquipStashItem);
        return __original(actor,items,bag);
    };
});
S.Mod.hook("scripts/ui/screens/tooltip/tooltip_events",function(q)
{
    q.tactical_helper_addHintsToTooltip = @(__original) function( active, actor, item, owner, ignore=false )
    {
        local tip=__original(active,actor,item,owner,ignore);
        if (tip!=null && F.goblinBlocked(actor,item))
            tip.push({ id=195,type="text",icon="ui/icons/warning.png",text="[color="+::Const.UI.Color.NegativeValue+"]地精体型不合，只能穿戴地精轻甲和轻盔。[/color]" });
        return tip;
    };
});
