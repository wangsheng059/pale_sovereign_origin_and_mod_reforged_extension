local S = ::PaleSovereign, F = S.FH;
F.inRift <- function( factionID )
{
    if (!this.on("CrusaderLink")) return false;
    local key="f"+factionID;
    return key in this.D.Rifts && this.D.Day<this.D.Rifts[key].Until;
};
F.crusaderAlly <- function( faction, original )
{
    if (!this.on("CrusaderLink")) return original;
    local id=faction.getID();
    if (this.inRift(id)) return false;
    foreach (h in this.hubs())
    {
        if (h.Original!=id && h.Owner!=id) continue;
        if (h.Frozen && h.Original==id || h.Kind=="south" || h.Kind=="court") return false;
    }
    return original;
};
F.startRift <- function( h, source )
{
    if (!this.on("CrusaderLink") || h==null || h.Kind!="north" || h.Frozen) return false;
    local key="f"+h.Original, holy=S.getCrusaderFaction(), f=::World.FactionManager.getFaction(h.Original);
    if (this.inRift(h.Original) || holy==null || f==null) return false;
    this.D.Rifts[key] <- { Until=this.D.Day+25, Prior=f.isAlliedWith(holy.getID()), Source=source, Owner=h.Original, Epoch=h.Epoch };
    S.syncCrusaderAlliances(holy);
    this.dropCampaignPlan(h);
    foreach (g in clone this.D.Parties)
        if (g.Source==h.UID && g.Cargo!="" && g.Cargo in this.D.Shipments)
        {
            local sh=this.D.Shipments[g.Cargo];
            if (sh.TargetHubUID=="holy" && sh.State=="outbound") this.resolveShipment(sh,"returning");
        }
    return true;
};
F.crisisName <- function( id )
{
    local t=::Const.World.GreaterEvilType;
    return id==5?"barbarian":id==t.CivilWar?"noble":id==t.Greenskins?"greenskins":id==t.Undead?"undead":id==t.HolyWar?"holy":"none";
};
F.isCrisis <- function( key )
{
    return this.on("CrisisLink") && "Live" in this.D.Crises && this.D.Crises.Live==key;
};
F.crisisDebits <- function( remaining, target, vanilla )
{
    return ::Math.maxf(0.0,::Math.maxf(0.0,remaining)*target/100.0-::Math.maxf(0.0,vanilla));
};
F.milestone <- function( key, kind, before = null, vanilla = 0.0 )
{
    local wild=kind=="pen" || kind=="vanguard" || kind=="siege" || kind=="khan";
    local faction=wild?"barbarian":kind=="obelisk"?"undead":"greenskins";
    if (!this.isCrisis(faction)) return false;
    local fm=::World.FactionManager, ge=fm.getGreaterEvil();
    if (ge.Phase!=::Const.World.GreaterEvilPhase.Live || this.crisisName(ge.Type)!=faction) return false;
    local c=this.D.Crises;
    if (!( "Vanguards" in c)) c.Vanguards <- 0;
    if (kind=="khan") key="BarbarianKhanFallen";
    if (kind=="siege") key="BarbarianVanguardBroken";
    local id="CrisisMilestone."+c.Epoch+"."+key;
    if (id in this.D.History) return false;
    local node=kind=="nest" || kind=="pen";
    local pct=node?(c.Nests==2?4:8):kind=="pivot"?28:kind=="court" || kind=="khan"?40:kind=="tribe"?18:
        kind=="siege"?22:kind=="vanguard" || kind=="obelisk"?12:0;
    if (pct==0 || node && c.Nests>=3 || kind=="vanguard" && c.Vanguards>=2) return false;
    if (kind=="vanguard") ++c.Vanguards;
    local old=before==null ? ge.Strength : before, delta=this.crisisDebits(old,pct,vanilla);
    if (delta>0) fm.addGreaterEvilStrength(-delta);
    if (node) ++c.Nests;
    this.D.History[id] <- { Before=old, TargetPct=pct, Native=vanilla, Paid=delta, Day=this.D.Day };
    return true;
};
F.demobilizeCrisisForces <- function( epoch )
{
    local key="Demobilized."+epoch;
    if (key in this.D.History) return false;
    this.D.History[key] <- { Day=this.D.Day };
    if ("retireFront" in this) this.retireFront(epoch);
    foreach (id,op in clone this.D.Plans) if (op.Crisis) this.cancelPlan(op);
    foreach (g in clone this.D.Parties)
    {
        if (!("CrisisEpoch" in g) || g.CrisisEpoch!=epoch) continue;
        g.Recall=true;
        local party=this.entity(g.ID);
        if (party!=null && !party.isInCombat()) this.goHome(g,party);
    }
    if ("expireContracts" in this) this.expireContracts("crisis");
    return true;
};
F.crisisTick <- function()
{
    if (!this.on("CrisisLink")) return;
    local c=this.D.Crises, ge=::World.FactionManager.getGreaterEvil();
    local counter=::World.Statistics.getFlags().getAsInt("GreaterEvilsDefeated");
    local active=ge.Phase==::Const.World.GreaterEvilPhase.Live;
    local next=active?this.crisisName(ge.Type):"none";
    if (next=="barbarian" && !this.on("BarbarianCrisis")) next="none";
    if (!("Epoch" in c))
    {
        c.Epoch<-0; c.Live<-"none"; c.Defeated<-counter; c.Nests<-0; c.Pivot<-false; c.Warning<-"none";
    }
    if (c.Live!="none" && (!active || c.Live!=next || counter>c.Defeated))
    {
        this.demobilizeCrisisForces(c.Epoch);
        if (counter>c.Defeated && active && next==c.Live) c.Ending <- true;
        c.Live="none";
    }
    if (!active && "Ending" in c) delete c.Ending;
    if (active && !("Ending" in c) && c.Live=="none" && next!="none")
    {
        ++c.Epoch;
        c.Live=next;
        c.Nests=0;
        c.Vanguards<-0;
        c.Pivot=false;
        c.Since<-this.D.Day;
        this.D.CrisisEpoch<-c.Epoch;
        if ("frontCrisis" in this) this.frontCrisis(c);
    }
    c.Warning=ge.Phase==::Const.World.GreaterEvilPhase.Warning?this.crisisName(ge.Type):"none";
    c.Defeated=counter;
};
F.atomicGoblinCrisisPivot <- function( cause )
{
    if (!this.isCrisis("greenskins") || this.D.Crises.Pivot) return false;
    local h=this.getHub("court");
    if (h==null) return false;
    local gob=::World.FactionManager.getFaction(h.Original), orcs=::World.FactionManager.getFactionsOfType(::Const.FactionType.Orcs);
    if (gob==null) return false;
    local actions=[];
    foreach (g in this.D.Parties)
        if (g.Source=="court" && (g.Kind=="tide" || g.Kind=="relief" || g.Kind=="expedition" || g.Kind=="wing_raid")) actions.push(g);
    foreach (orc in orcs)
    {
        local idx=orc.m.Allies.find(gob.getID());
        if (idx!=null) orc.m.Allies.remove(idx);
        idx=gob.m.Allies.find(orc.getID());
        if (idx!=null) gob.m.Allies.remove(idx);
    }
    this.D.Crises.Pivot=true;
    if (this.on("OrcHub")) this.tribalWar(12,"弑龙篡权");
    this.dropCampaignPlan(h);
    foreach (g in actions)
    {
        g.Recall=true;
        local p=this.entity(g.ID);
        if (p!=null && !p.isInCombat()) this.goHome(g,p);
    }
    if ("expireContracts" in this) this.expireContracts("pivot");
    if (cause=="coup") this.milestone("GoblinBetrayal","pivot");
    return true;
};
F.Hooks.Update.push(@() F.crisisTick());
F.Hooks.Rebind.push(@() F.crisisTick());
F.Hooks.Ownership.push(function(h,tx)
{
    F.dropCampaignPlan(h);
    if (F.on("CrusaderLink")) S.syncCrusaderAlliances();
});
F.Hooks.Damage.push(function(h,a,cause)
{
    if (cause=="player" || cause=="sabotage")
    {
        h.RaidedByPlayer[a.Role] <- true;
        if (h.RaidedByPlayer.len()>=2) h.IsAlert=true;
    }
    if (h.Kind=="court" && (cause=="player" || cause=="sabotage")) F.milestone(a.UID,"nest");
    if (a.Index==0 && h.Kind=="north")
        foreach (sh in clone F.D.Shipments)
            if (sh.SourceHubUID==h.UID && sh.TargetHubUID=="holy" && sh.State=="outbound") F.resolveShipment(sh,"returning");
});
