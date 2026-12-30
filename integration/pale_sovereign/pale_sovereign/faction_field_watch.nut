// Count real campaign traffic. The observation window never creates or culls parties.
local function joinFields(delimiter,items)
{
    local result="";
    foreach(i,v in items) result+=(i==0?"":delimiter)+v;
    return result;
}
local S=::PaleSovereign, F=S.FH;
F.Routes <- {};
F.Track <- null;
F.resetFieldStats <- function()
{
    this.Track={Calls=0,Reused=0,Encounters=0,Managed=0,Elapsed=0.0,Days=0,Shortages={},Last=-1,LastRoads=""};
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
    if (this.Track.LastRoads==key) return;
    this.Routes.clear();
    this.tribalRoads(false);
    this.Track.LastRoads=key;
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
