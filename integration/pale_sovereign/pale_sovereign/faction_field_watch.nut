// Count real campaign traffic. The observation window never creates or culls parties.
local function joinFields(delimiter,items)
{
    local result="";
    foreach(i,v in items) result+=(i==0?"":delimiter)+v;
    return result;
}
local S=::PaleSovereign, F=S.FH;
F.Outriders <- [
    ["Bandits",["BanditRoamers","BanditRaiders"],"强盗游掠队","figure_bandit_01"],
    ["OrientalBandits",["NomadRoamers","NomadRaiders"],"游牧劫掠队","figure_nomad_01"],
    ["Barbarians",["BarbarianRoamers","Barbarians","BarbarianRaiders"],"野蛮人狩猎队","figure_barbarian_01"],
    ["Orcs",["OrcRoamers","OrcScouts","OrcRaiders"],"兽人游猎队","figure_orc_04"],
    ["Goblins",["GoblinRoamers","GoblinScouts","GoblinRaiders"],"地精巡猎队","figure_goblin_05"],
    ["Zombies",["Zombies","Necromancer"],"游荡尸群","figure_zombie_01"],
    ["Undead",["UndeadArmy","UndeadScourge"],"古代亡灵巡卫","figure_skeleton_01"]
];
F.sendFieldBand <- function(faction,def,tile,origin,day)
{
    local roster=null, spawn=::Const.World.Spawn;
    foreach (key in def[1]) if (key in spawn && spawn[key]!=null) { roster=spawn[key]; break; }
    // Reforged roamers above 160 resources contain only wolves. Let half the
    // local goblin patrols roll the mixed scout table, keeping the same budget.
    if (def[0]=="Goblins" && day>=45 && (origin+day)%2==0 && "GoblinScouts" in spawn && spawn.GoblinScouts!=null)
        roster=spawn.GoblinScouts;
    if (roster==null) return null;
    // These are local patrols, not extra crisis stacks. The normal spawn hook applies
    // the active origin's day curve once, including its preset and veteran rules.
    local budget=::Math.rand(84,134)+::Math.min(65,(day-50)/3);
    local p=faction.spawnEntity(tile,def[2],false,roster,budget);
    if (p==null) return null;
    if (p.getTroops().len()==0) { p.die();return null; }
    local flags=p.getFlags();
    flags.set("IsRandomlySpawned",true);
    flags.set("FH_FieldHome",origin);
    flags.set("FH_FieldDay",day);
    p.setDescription("这支队伍从附近的营地出发，沿途搜寻猎物和落单的旅人。");
    if (::doesBrushExist(def[3])) p.getSprite("body").setBrush(def[3]);
    p.setUsingGlobalVision(false);
    p.setLooting(false);
    p.updateStrength();
    local order=::new("scripts/ai/world/orders/roam_order");
    p.getController().addOrder(order);
    return p;
};
F.Routes <- {};
F.Track <- null;
F.resetFieldStats <- function()
{
    this.Track={Calls=0,Reused=0,Encounters=0,Managed=0,Elapsed=0.0,Days=0,Shortages={},Last=-1,LastRoads="",NextScan=0};
    this.Routes.clear();
};
F.resetFieldStats();
F.invalidateRoads <- function()
{
    this.Routes.clear();
    this.Track.LastRoads="";
};
F.deferredOrder <- function(h,kind,reason)
{
    local k=(h==null?"none":h.Kind)+"."+kind+"."+reason, rec=this.Track.Shortages;
    rec[k] <- (k in rec?rec[k]:0)+1;
    return null;
};
F.countWorldParties <- function()
{
    local seen={};
    foreach(f in ::World.FactionManager.getFactions())
    {
        if (f==null || ::MSU.isNull(f)) continue;
        foreach(p in f.getUnits())
        {
            if (p==null || ::MSU.isNull(p) || !p.isAlive() || !p.isParty()) continue;
            seen[p.getID()] <- true;
        }
    }
    return seen.len();
};
F.fieldWatch <- function(day,hour=0)
{
    if (!this.Enabled || this.Creating || this.IsPreSim || this.Loading || day<=0 || day%10!=0 || this.Track.Last>=day) return;
    local rec=this.Track, lines=[], n=this.countWorldParties(), stocks=[], coins=0;
    foreach(k,qty in rec.Shortages) lines.push(k+"="+qty);
    foreach(h in this.hubs())
    {
        local part=[];
        foreach(k,qty in h.Balance) if (k!="") part.push(k+"="+qty);
        coins+=h.Balance.StrategicCrowns;
        part.sort();
        stocks.push(h.UID+"("+joinFields(",",part)+")");
    }
    lines.sort();stocks.sort();
    local ms=::Math.floor(rec.Elapsed*10000.0/::Math.max(1,rec.Days))*0.1;
    ::logInfo("[FH][DAY] day="+day+" parties="+n+" battles="+rec.Encounters+" managed="+rec.Managed+" routes="+rec.Calls+
        " cached="+rec.Reused+" mean_ms="+ms+" days="+rec.Days+" treasury="+coins+" deferred="+joinFields(",",lines)+" inventory="+joinFields("|",stocks));
    // Keep the last interval in the session for probes. No per-frame graph or actor references are saved.
    this.LastInterval <- {Day=day,Parties=n,Battles=rec.Encounters,Managed=rec.Managed,Routes=rec.Calls,Cached=rec.Reused,
        DayMS=ms,Days=rec.Days,Coins=coins,Deferred=lines,Inventory=stocks};
    rec.Last=day;rec.Shortages.clear();
    rec.Encounters=0;rec.Managed=0;rec.Calls=0;rec.Reused=0;rec.Elapsed=0.0;rec.Days=0;
};
F.syncRoads <- function()
{
    if (!this.on("OrcHub") || !("Front" in this.D) || !this.D.Front.Tribes.len()) return;
    local key="", names=clone this.Tribes;
    names.push("court");
    foreach(k in names)
    {
        local h=this.getHub(k), site=this.site(h);
        key+=site==null?k+".x/":k+"."+h.Epoch+"."+h.Owner+"."+site.getFaction()+"."+this.worldTileKey(site.getTile())+"."+h.Destroyed+"/"+h.Frozen;
    }
    if (this.Track.LastRoads==key && this.Track.NextScan>this.D.Day) return;
    this.Routes.clear();
    this.tribalRoads(false);
    this.Track.LastRoads=key;
    this.Track.NextScan=this.D.Day+10;
};
F.measureDay <- function(day,started)
{
    this.syncRoads();
    ++this.Track.Days;
    this.Track.Elapsed+=::Math.maxf(0.0,::Time.getRealTimeF()-started);
    this.fieldWatch(day);
};
S.Mod.hook("scripts/entity/world/settlements/stronghold_player_base",function(q)
{
    q.buildRoad = @(__original) function(...)
    {
        local args=[this];args.extend(vargv);
        local result=__original.acall(args);
        F.invalidateRoads();
        return result;
    };
});
S.Mod.hook("scripts/states/world_state",function(q)
{
    q.onCombatFinished = @(__original) function()
    {
        if (F.Enabled && !F.Loading && !F.IsPreSim) ++F.Track.Encounters;
        return __original();
    };
});
