local N=::NorthMod;
N.stone <- function()
{
    foreach (s in ::World.EntityManager.getLocations())
        if (s!=null && s.isAlive() && s.getTypeID()=="location.nem_stone_heroes") return s;
    return null;
};
N.duelCircle <- function(site)
{
    if (site==null || !site.isAlive()) return null;
    if (this.Circle!=null && !::MSU.isNull(this.Circle.m.Settlement) && this.Circle.m.Settlement.getID()==site.getID())
    {
        if (!this.Circle.isClosed()) this.Circle.findChampion();
        return this.Circle;
    }
    local c=::new("scripts/entity/world/settlements/buildings/barbarian_duel_building"), flags=site.getFlags();
    c.m.Settlement=::WeakTableRef(site);
    c.m.CooldownUntil=flags.getAsInt("NEM_duel_cooldown");
    c.m.Level=::Math.max(1,::Math.min(4,flags.getAsInt("NEM_duel_level")));
    c.m.LastUpdate=flags.has("NEM_duel_lastUpdate")?flags.getAsInt("NEM_duel_lastUpdate"):-1;
    local level=flags.getAsInt("NEM_duel_champion");
    if (level>0 && level<=this.Const.DuelChampions.len()) c.m.Champion=this.Const.DuelChampions[level-1];
    c.m.ChampionName=flags.get("NEM_duel_champion_name");
    if (!c.isClosed()) c.findChampion();
    this.Circle=c;
    return c;
};
N.openCircle <- function(site)
{
    local f=::PaleSovereign.FH;
    if (!f.northService(site,70) || !::World.getTime().IsDaytime) return false;
    local c=this.duelCircle(site);
    if (c==null) return false;
    local screen=this.Screens.DuelCircleScreen;
    screen.setDuelingCircle(c);
    screen.show(c.prepareScreenData());
    return true;
};
N.duelSafe <- function(a)
{
    return a!=null && !::MSU.isNull(a) && a.isAlive() && !a.getFlags().has("FH_FootDuel")
        && !a.getFlags().has("FH_NoDuel") && ::World.getPlayerRoster().getAll().find(a)!=null;
};
N.beginFoot <- function(a,id)
{
    if (!this.duelSafe(a)) return false;
    local m=::PaleSovereign.Mounts, r=m.getBoundRecord(a), flags=a.getFlags();
    flags.set("FH_FootDuel",id);
    flags.set("FH_DuelActor",a.getID());
    local equipment="";
    foreach (it in a.getItems().getAllItems())
    {
        local token=null;
        try { token=it.getInstanceID(); } catch(e) {token=it.getID();}
        equipment+=(equipment==""?"":",")+token;
    }
    flags.set("FH_DuelEquipment",equipment);
    if (r!=null && r.Rides)
    {
        flags.set("FH_DuelMount",r.UID);
        flags.set("FH_DuelArmor",r.ArmorUID);
        m.setRiding(a,false);
    }
    return true;
};
N.endFoot <- function()
{
    local m=::PaleSovereign.Mounts;
    foreach (a in ::World.getPlayerRoster().getAll())
    {
        local f=a.getFlags();
        if (!f.has("FH_FootDuel")) continue;
        f.remove("FH_FootDuel");
        f.remove("FH_DuelEquipment");f.remove("FH_DuelActor");
        if (f.has("FH_DuelMount"))
        {
            local bound=m.getBoundRecord(a);
            if (a.isAlive() && bound!=null && !bound.Wreck && bound.Dur>0 && bound.UID==f.get("FH_DuelMount") && bound.ArmorUID==f.get("FH_DuelArmor")) m.setRiding(a,true);
            f.remove("FH_DuelMount");
            f.remove("FH_DuelArmor");
        }
    }
};
N.holdFoot <- function()
{
    if (!("PaleSovereign" in ::getroottable()) || !("FH" in ::PaleSovereign)) return false;
    local f=::PaleSovereign.FH;
    if (!f.Enabled || f.D==null || !("Front" in f.D)) return false;
    local z=f.D.Front;
    return ("Duel" in z && z.Duel!=null && !z.Duel.Done) || ("HSCFoot" in z && z.HSCFoot);
};
N.inFoot <- function(a=null)
{
    if (a!=null && !::MSU.isNull(a) && a.getFlags().has("FH_FootDuel")) return true;
    if (!::Tactical.isActive()) return false;
    local p=::Tactical.State.getStrategicProperties();
    return p!=null && (("FH_FootDuel" in p && p.FH_FootDuel) || ("CombatID" in p && (p.CombatID=="NEM_DuelingCircle" || p.CombatID=="Duel")));
};
N.stoneVictory <- function()
{
    if (::World.Flags.get("NEM_StoneHeroesCleared")==true) return;
    local s=this.stone();
    if (s!=null) { s.m.Name="石之英雄（已征服）";s.m.IsVisited=true;s.m.OnEnter=null; }
    ::World.Flags.set("NEM_StoneHeroesCleared",true);
    ::World.Flags.set("NEM_StoneHeroesRewardPending",true);
    this.Fixes.PendingStoneHeroesReward=true;
};
N.pollReward <- function()
{
    if (!this.Fixes.RetirePending && !this.Fixes.PendingStoneHeroesReward && ::World.Flags.get("NEM_StoneHeroesRewardPending")!=true) return;
    local state=::World.State;
    if (::World.Events==null || ::World.Events.m.ActiveEvent!=null || state.getMenuStack().hasBacksteps()
        || state.m.EventScreen.isVisible() || state.m.EventScreen.isAnimating()) return;
    if (this.Fixes.RetirePending) { this.Fixes.RetirePending=false;state.showGameFinishScreen(true);return; }
    ::World.Events.fire("event.nem_stone_heroes_reward",false);
};
N.HooksMod.hook("scripts/events/event_manager",function(q)
{
    q.onCombatVictory = @(__original) function(_combatID)
    {
        local ret=__original(_combatID);
        if (N.Fixes.DuelPending && _combatID=="Duel")
        {
            N.Fixes.DuelPending=false;
            N.stoneVictory();
        }
        return ret;
    }
    q.onRetreatedFromCombat = @(__original) function(_combatID)
    {
        if (N.Fixes.DuelPending) { N.Fixes.DuelPending=false;N.Fixes.DuelBro=null;N.Fixes.resetStoneHeroesVisit(); }
        return __original(_combatID);
    }
});
N.HooksMod.hook("scripts/states/world_state",function(q)
{
    q.onCombatFinished = @(__original) function()
    {
        local ret=__original();
        if (!N.holdFoot()) N.endFoot();
        return ret;
    }
});
