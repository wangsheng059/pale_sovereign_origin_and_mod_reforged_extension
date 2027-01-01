local S=::PaleSovereign,F=S.FH,M=S.Mounts;
F.notice <- function( message, action="" )
{
    this.D.MissionLog.push({ Day=this.D.Day, Action=action, Message=message });
    while (this.D.MissionLog.len()>40) this.D.MissionLog.remove(0);
    if ("notify" in this) this.notify(message);
};
F.relate <- function( owner, change, cause )
{
    if (change==0 || owner<=0) return;
    local f=::World.FactionManager.getFaction(owner);
    if (f!=null) f.addPlayerRelation(change,cause);
};
F.postItem <- function( v, id, path, n=1 )
{
    if (n<=0 || id=="" || v.UID=="") return false;
    return this.fixedPrize(v.UID+"."+id,path,n);
};
F.clockBonus <- function( d )
{
    return d<=100?100:d<=150?110:d<=200?120:d<=300?130:140;
};
F.wage <- function( job, pct=100 )
{
    return ::Math.floor(job.Base*0.01*job.Rate*0.01*pct*(job.Honor?1.15:1.0)+0.5).tointeger();
};
F.expeditionPayment <- function( job, pct )
{
    return ::Math.max(0,this.wage(job,pct)-job.Advance-job.Final);
};
F.altTerrain <- function( tile )
{
    if (tile==null) return null;
    if (this.forest(tile) && this.land(tile)) return tile;
    for (local i=0;i<6;++i)
        if (tile.hasNextTile(i) && this.forest(tile.getNextTile(i)) && this.land(tile.getNextTile(i))) return tile.getNextTile(i);
    return null;
};
F.raidPool <- @(h) h.Kind=="north"?"SkyAeriePool":h.Kind=="holy"?"SanctumAerie":"EaglePool";
F.raidQuote <- function( h, a, count, uid )
{
    if (this.isFrontier(h.Kind) || !this.freshHome(h) || a==null || !a.Active || a.Index!=0 || h.Kind=="court" || !S.Flight.isEnabled() || this.locked(a.UID,uid)) return null;
    local first="FirstRaidWreck."+h.UID+"."+a.Slot, free=first in this.D.Rewards?0:a.InitialAwards;
    local missing=::Math.max(0,count-free), cost=missing==0?0:missing==1?100:240, pool=this.raidPool(h);
    local id="raidHold."+uid;
    if (!(id in h.Holds) && this.available(h,pool,true)<cost) return null;
    return { Hold=id, First=first, Free=free, Cost=cost, Pool=pool, Need=count, Slot=a.UID, Hub=h.UID, Epoch=h.Epoch, Damage=a.Damage };
};
F.pledgeRaid <- function( v, h, a, count )
{
    local auth=this.raidQuote(h,a,count,v.UID);
    if (auth==null) return false;
    if (auth.Cost>0)
    {
        local charge={}; charge[auth.Pool] <- auth.Cost;
        if (!this.reserve(h,auth.Hold,charge,true)) return false;
    }
    this.D.Locks[a.UID] <- v.UID;
    v.Raid <- auth;
    return true;
};
F.unlockAction <- function( v )
{
    if (v==null) return;
    foreach (key,id in clone this.D.Locks) if (id==v.UID) delete this.D.Locks[key];
    if ("Raid" in v)
    {
        local h=this.getHub(v.Raid.Hub);
        if (h!=null) this.cancel(h,v.Raid.Hold);
    }
};
F.claimRaid <- function( v, mounts )
{
    if (!("Raid" in v) || mounts.len()!=v.Raid.Need) return false;
    local auth=v.Raid, h=this.getHub(auth.Hub), a=this.findChild(h,auth.Slot);
    if (!this.freshHome(h) || h.Epoch!=auth.Epoch || this.locked(auth.Slot,v.UID) || a==null || !a.Active ||
        a.Damage!=auth.Damage || auth.Cost>0 && !(auth.Hold in h.Holds)) return false;
    if (!this.damageManagedFacility(a.UID,"player")) return false;
    if (auth.Cost>0) this.commit(h,auth.Hold,null,v.UID);
    if (!(auth.First in this.D.Rewards))
    {
        local first=this.prize(auth.First,"initial");
        first.Count <- a.InitialAwards;
        first.State="delivered";
    }
    local key="Raid."+h.UID+"."+a.Slot+"."+a.Damage;
    local bundle=this.prize(key,"bundle");
    if (bundle.State!="unclaimed") return false;
    foreach(i,mount in mounts) this.mountPrize(key+"."+i,mount);
    bundle.Count <- mounts.len();
    bundle.State="delivered";
    this.unlockAction(v);
    return true;
};
F.thirdParty <- function( id )
{
    local owner=::World.FactionManager.getFaction(id);
    if (owner==null || owner.isAlliedWithPlayer()) return 0;
    return owner.getID();
};
F.addSide <- function( battle, h, faction, rows, allies=false )
{
    if (!this.freshHome(h) || faction<=0) return false;
    local units=[];
    foreach (row in rows)
    {
        local key=row[0], mount=row.len()>2?row[2]:"";
        if (mount!="" && mount!="wild_giant_spider" && (!M.Enemies.isEnemyMountsEnabled() || !S.Flight.isEnabled() && S.Flight.isFlyingMount(mount))) return false;
        if (mount!="" && !this.supplied(h,this.beastPool(h,mount))) return false;
        for (local i=0;i<row[1];++i)
        {
            local u=this.unit(h,key,mount);
            if (allies) u.Friendly <- true;
            u.Team <- faction;
            units.push(u);
        }
    }
    local id=battle.UID+"."+battle.Holds.len(), cost=this.listCost(units,h);
    if (cost==null || !this.reserve(h,id,cost)) return false;
    battle.Holds.push({ UID=id, Home=h.UID, Owner=h.Owner, Epoch=h.Epoch });
    battle.Units.extend(units);
    return true;
};
F.addFree <- function( battle, troop, count, faction, side="", friendly=false )
{
    if (!(troop in ::Const.World.Spawn.Troops) || faction<=0) return false;
    for (local i=0;i<count;++i)
        battle.Units.push({ UID=this.next("unit"), Fixed=troop, Team=faction, Name=side, Support=friendly });
    return true;
};
F.takeCompany <- function( b, p, faction, limit=0, roles=null, friendly=false )
{
    if (p==null || p.isInCombat() || p.getTroops().len()==0) return false;
    local id=p.getFlags().get("FH_Group"), count=0;
    if (id!=null && id in this.D.Parties)
    {
        local g=this.D.Parties[id];
        foreach (u in g.Members)
        {
            if (!u.Alive || u.Boss || roles!=null && roles.find(u.Role)==null) continue;
            local ref={ UID=u.UID, Party=id, SourceHubUID=u.SourceHubUID, Team=faction, Support=friendly };
            b.Units.push(ref);
            ++count;
            if (limit>0 && count>=limit) break;
        }
    }
    else
    {
        foreach (index,t in p.getTroops())
        {
            if (!("Script" in t) || t.Script=="") continue;
            local ref={ UID=this.next("member"), ExternalID=p.getID(), Index=index, TroopID="ID" in t?t.ID:0, Script=t.Script, Team=faction, Variant="Variant" in t?t.Variant:0,
                Name="Name" in t?t.Name:"", Power="Strength" in t?t.Strength:20, Support=friendly };
            t.FH_ActionID <- ref.UID;
            b.Units.push(ref);
            ++count;
            if (limit>0 && count>=limit) break;
        }
    }
    return count>0;
};
F.formBattle <- function( v, choice )
{
    return { UID=this.next("encounter"), Key=v.Key, Link=v.UID, Job=v.Job, Choice=choice, Target=v.Target, Child=v.Child,
        Stage="queued", Units=[], Holds=[], CostsPaid=false, Entered={}, Deaths={}, Evacuated={}, Survived={}, Seen={},
        Victory=false, Scene="", Night=false, ThreeWay=false, Percent=100, Armor=100, C8Wave=false, Round=0, Temp=false,
        Terrain="", Resolution="", Lock="", Heavy=false, Mark=0, Created=this.D.Day, Started=false };
};
F.cancelUnspent <- function( b )
{
    if (b==null) return;
    foreach (r in b.Holds)
    {
        local h=this.getHub(r.Home);
        if (h!=null) this.cancel(h,r.UID);
    }
};
F.payEncounter <- function( b )
{
    if (b.CostsPaid) return true;
    foreach (r in b.Holds)
    {
        local h=this.getHub(r.Home);
        if (!this.freshHome(h) || h.Owner!=r.Owner || h.Epoch!=r.Epoch || !(r.UID in h.Holds)) return false;
    }
    foreach (r in b.Holds) if (!("Wave" in r)) this.commit(this.getHub(r.Home),r.UID,null,b.UID);
    b.CostsPaid=true;
    return true;
};
F.storyUnit <- function( b,u )
{
    local t=null, team=u.Team;
    if ("Fixed" in u)
    {
        if (!(u.Fixed in ::Const.World.Spawn.Troops)) return null;
        t=clone ::Const.World.Spawn.Troops[u.Fixed];
        t.Name <- u.Name;
        t.Variant <- "Variant" in u?u.Variant:0;
        t.Party <- null;
    }
    else if ("ExternalID" in u)
    {
        local p=this.entity(u.ExternalID);
        if (p==null) return null;
        local list=p.getTroops();
        foreach (row in list)
            if ("FH_ActionID" in row && row.FH_ActionID==u.UID) { t=clone row; break; }
        if (t==null && u.Index<list.len())
        {
            local row=list[u.Index];
            if (row.Script!=u.Script || "ID" in row && row.ID!=u.TroopID) return null;
            row.FH_ActionID <- u.UID;
            t=clone row;
        }
        if (t==null) return null;
        t.Party <- null;
    }
    else
    {
        local h=this.getHub(u.SourceHubUID);
        if (h==null) return null;
        local member="Party" in u?this.findUnit(u.SourceHubUID,u.UID,u.Party):u;
        if (member==null || !member.Alive) return null;
        t=this.troop(h,member,team);
    }
    t.Faction <- team;
    t.FH_TaskUnit <- u.UID;
    t.PaleMountDecided <- true;
    t.FH_Internal <- true;
    if ("Support" in u && u.Support) t.FH_Ally <- true;
    return t;
};
F.encounterProps <- function( b )
{
    local tile=::World.State.getPlayer().getTile();
    if ("AtX" in b) tile=::World.getTileSquare(b.AtX,b.AtY);
    local p=::Const.Tactical.CombatInfo.getClone();
    p.IsAutoAssigningBases=false;
    p.IsAttackingLocation=false;
    p.InCombatAlready=false;
    p.LocationTemplate=null;
    p.Tile=tile;
    p.CombatID="FH."+b.UID;
    p.TerrainTemplate=b.Terrain!=""?b.Terrain: ::Const.World.TerrainTacticalTemplate[tile.TacticalType];
    p.Entities=[];
    p.Parties=[];
    p.PaleNight <- b.Night || !::World.getTime().IsDaytime;
    p.FH_Encounter <- b.UID;
    p.FH_ThreeWay <- b.ThreeWay;
    if (b.Scene!="") p.FH_Scene <- b.Scene;
    if ("AtX" in b && b.Job in this.D.Contracts && this.D.Contracts[b.Job].Ambush)
        p.FH_Bid <- this.D.Contracts[b.Job].Bid;
    foreach (u in b.Units)
    {
        if ("Wave" in u && u.Wave>0) continue;
        local t=this.storyUnit(b,u);
        if (t==null) return null;
        p.Entities.push(t);
    }
    if (p.Entities.len()==0) return null;
    if (b.ThreeWay)
    {
        local sides=this.actionSides(b);
        if (sides.len()<2) return null;
        b.Sides <- {};
        foreach (id,_ in sides) b.Sides["f"+id] <- true;
    }
    if (b.Key=="C7" && b.Choice==1)
    {
        p.IsUsingSetPlayers=true;
        p.Players=this.lightRiders();
        if (p.Players.len()==0) return null;
    }
    if ("Duel" in b && !this.duelProps(b,p)) return null;
    if (b.Temp && !this.contestProps(b,p)) return null;
    return p;
};
F.assemble <- function( b )
{
    if (this.D.Encounter!=null || b.Units.len()==0) { this.cancelUnspent(b); return false; }
    this.D.Encounter=b;
    if (b.Link in this.D.Events) this.D.Events[b.Link].Battle=b.UID;
    if (b.Job in this.D.Contracts) this.D.Contracts[b.Job].Battle=b.UID;
    return true;
};
F.prepareAction <- function( v, choice )
{
    local k=v.Key, h=this.getHub(v.Home), a=this.findChild(h,v.Child), b=this.formBattle(v,choice);
    local holy=this.getHub("holy"), court=this.getHub("court"), enemy=::Const.Faction.Enemy, allied=::Const.Faction.PlayerAnimals;
    local ok=false;
    b.Heavy=choice==0;
    switch (k)
    {
        case "E2":
            b.Scene="hunt"; b.Armor=85;
            ok=this.addFree(b,"WildGiantSpider",1+v.Seed%2,enemy) && this.addFree(b,"Spider",3,enemy);
            break;
        case "E5":
            b.Scene="aerie"; b.Night=true;
            if (choice==1 && !this.pledgeRaid(v,h,a,1)) return false;
            ok=this.addSide(b,court,court.Owner,[["hunter",2,"sky_hunter_bat"],["bat_rider",3,"cave_bat"],["ambusher",3]]);
            if (ok && choice==1)
            {
                b.ThreeWay=true;
                ok=this.addSide(b,h,h.Owner,[["pegasus",2,"royal_pegasus"],["squire",2],["arbalest",2]]);
            }
            else if (ok) ok=this.addSide(b,h,allied,[["squire",2],["arbalest",1]],true);
            break;
        case "E7":
            b.Night=true;
            ok=this.takeCompany(b,this.liveGroup(v.Party),enemy) && this.addSide(b,holy,enemy,[["hunter",2],["oath",1]]);
            break;
        case "E10":
        {
            if (choice!=0 || !this.samePurge(v)) return false;
            b.Night=true;
            ok=this.takeCompany(b,this.liveGroup(v.Party),enemy);
            if (!ok) return false;
            // A bankrupt or grounded court can still ask the player for help.
            // Never mint unpriced reinforcements or require the bat facility.
            local wing=a.Index==0 && S.Flight.isEnabled() && M.Enemies.isEnemyMountsEnabled();
            if (!wing || !this.addSide(b,court,allied,[["bat_rider",2,"cave_bat"],["hunter",1,"sky_hunter_bat"]],true))
                this.addSide(b,court,allied,[["skirmisher",2],["ambusher",1]],true);
            this.D.Locks[v.Party] <- v.UID;
            break;
        }
        case "E11":
            b.Percent=75; b.Armor=70;
            ok=this.addSide(b,h,enemy,[["foot",3],["scout",1,"pegasus"]]) &&
                this.addSide(b,this.getHub(v.Rival),enemy,[["conscript",3],["eagle",1,"desert_eagle"]]);
            break;
        case "E12":
            b.ThreeWay=true; b.Percent=65; b.Armor=65;
            ok=this.addFree(b,"SkeletonHeavy",5,v.OtherFaction) && this.addFree(b,"SkeletonPriest",1,v.OtherFaction) &&
                this.addFree(b,"RF_SkeletonLegatus",1,v.OtherFaction) && this.addSide(b,holy,holy.Owner,[["judge",1],["templar",3],["oath",2],["priest",1]]);
            break;
        case "Raid":
            b.Night=true; b.Scene="aerie";
            ok=this.facilityDefense(b,h,a);
            break;
        default:
            if ("jobBattle" in this) ok=this.jobBattle(v,b);
    }
    if (ok && k=="Raid" && "HSC_Raid" in a && !::World.getTime().IsDaytime) this.reduceNightGuard(b,a);
    if (!ok || !this.assemble(b))
    {
        this.cancelUnspent(b);
        this.unlockAction(v);
        return false;
    }
    return true;
};
F.facilityDefense <- function( b,h,a )
{
    if (a==null || !a.Active || !this.freshHome(h)) return false;
    local enemy=::Const.Faction.Enemy, wing=a.Index==0 && S.Flight.isEnabled() && M.Enemies.isEnemyMountsEnabled();
    if (this.isFrontier(h.Kind)) return this.frontierGuards(b,h,a,enemy);
        local n=h.Kind=="north"?[["foot",4],["arbalest",2],["bill",2]]:h.Kind=="south"?[["conscript",4],["gunner",2],["polearm",2]]:
        h.Kind=="court"?[["ambusher",3],["skirmisher",5]]:[["monk",3],["hunter",2],["priest",1],["oath",2]];
    if (wing)
    {
        if (h.Kind=="north") n.push(["scout",2,"pegasus"]);
        if (h.Kind=="south") n.push(["eagle",2,"desert_eagle"]);
        if (h.Kind=="holy") n.push(["templar",2,"sanctum_pegasus"]);
        if (h.Kind=="court") n.push(["bat_rider",2,"cave_bat"]);
    }
    if (h.Kind=="court" && a.Index==2) n.push(["spider",1,"wild_giant_spider"]);
    if (h.Kind=="south" && "WeakWatch" in h && h.WeakWatch==h.Epoch)
        n[0][1]=::Math.max(1,n[0][1]-::Math.round((n[0][1]+n[1][1]+n[2][1])*0.15));
    if (this.addSide(b,h,enemy,n)) return true;
    return this.addSide(b,h,enemy,[[this.supplyRole[h.Kind],4]]);
};
F.startRaid <- function( uid )
{
    if (!this.Enabled || this.D.Encounter!=null || typeof uid!="string") return false;
    local h=this.getHub(::split(uid,"/")[0]), a=this.findChild(h,uid);
    if (!this.freshHome(h) || a==null || !a.Active || this.locked(uid) || !this.atBuilding(this.entity(a.ID)) || h.Kind=="court" && this.signed()) return false;
    if (h.Kind=="holy" && !this.holyAlive()) return false;
    if (h.Kind!="court" && !this.isFrontier(h.Kind) && a.Index==0 && (!S.isActive() || ::World.getTime().IsDaytime)) return false;
    local v=this.link("Raid",h,a);
    v.UID=this.next("raid");
    this.D.Events[v.UID] <- v;
    this.D.Locks[uid] <- v.UID;
    if (this.prepareAction(v,0)) return true;
    this.unlockAction(v);
    delete this.D.Events[v.UID];
    return false;
};
F.expeditionValid <- function( b )
{
    if ("CaptiveConvoy" in b) return this.rescueValid(b);
    if ("Duel" in b) return this.duelValid(this.D.Front.Duel,true) && this.D.Front.Duel.Battle==b.UID;
    if (b.Temp) return this.validateContest(b);
    if (!(b.Link in this.D.Events)) return false;
    local v=this.D.Events[b.Link];
    if (b.Key=="FrontWell" || b.Key=="TwinSiege") return this.validWellBattle(b,v);
    if (b.Key=="E10") return this.samePurge(v) && b.Target==v.Target && b.Child==v.Child;
    if (b.Key=="Raid") return this.stillOwned(v,"Home") && this.sameFacility(v);
    if ("SideAction" in b) return this.sideValid(b,v);
    if (b.Job!="" && (!(b.Job in this.D.Contracts) || this.D.Contracts[b.Job].State!="active")) return false;
    if (v.Home!="" && !this.stillOwned(v,"Home")) return false;
    if (v.Child!="" && b.Key!="C3" && b.Key!="C1" && !this.sameFacility(v,b.Key=="C6" || b.Key=="C8"?this.getHub(v.Rival):null)) return false;
    if (v.Party!="" && this.liveGroup(v.Party)==null) return false;
    if (b.Job!="" && this.jobState(this.D.Contracts[b.Job],v)!="") return false;
    return true;
};
F.startEncounter <- function( b )
{
    if (b.Stage!="queued") return false;
    if (!this.expeditionValid(b)) { this.finishEncounter(b,"void"); return false; }
    local p=this.encounterProps(b);
    if (p==null) { this.finishEncounter(b,"void"); return false; }
    b.Stage="starting";
    b.Started=false;
    local success=::World.State.startScriptedCombat(p,false,false,false);
    if (!success) { this.finishEncounter(b,"void"); return false; }
    return true;
};
F.actionBattle <- function()
{
    if (!this.Enabled || this.D==null || this.D.Encounter==null || !("Tactical" in ::getroottable()) || !::Tactical.isActive()) return null;
    local p=::Tactical.State.getStrategicProperties();
    return p!=null && "FH_Encounter" in p && p.FH_Encounter==this.D.Encounter.UID ? this.D.Encounter:null;
};
F.encounterActor <- function( a, t )
{
    if (!this.Enabled || !("FH_TaskUnit" in t) || this.D.Encounter==null) return;
    local b=this.D.Encounter, id=t.FH_TaskUnit, flags=a.getFlags();
    if (id in b.Entered) return;
    flags.set("FH_TaskUnit",id);
    flags.set("FH_Combat",b.UID);
    b.Entered[id] <- a.getID();
    b.Started=true;
    if ("RaidIntel" in b)
    {
        local a=this.findChild(this.getHub(b.RaidIntel.Home),b.Child);
        if (a!=null && "HSC_Raid" in a && a.HSC_Raid==b.RaidIntel.ID) delete a.HSC_Raid;
    }
    if ("CaptiveConvoy" in b) {flags.set("FH_NoCapture",true);flags.set("NoCapture",true);}
    if ("Duel" in b)
    {
        foreach (key in ["FH_DuelMirror","FH_NoCapture","FH_NoCredit","FH_NoSoul","PaleNoResurrection","FH_FootDuel"]) flags.set(key,true);
        a.m.XP=0;
        foreach (item in a.getItems().getAllItems()) item.m.IsDroppedAsLoot=false;
    }
    if ("PitRaid" in b && !a.isAlliedWithPlayer()) this.frontStatus(a,"ambush",2);
    if (b.Key=="C2" && b.Choice==0) flags.set("FH_FirstRoundGround",true);
    if (b.Percent<100) a.setHitpoints(::Math.max(1,a.getHitpoints()*b.Percent/100));
    if (b.Armor<100)
    {
        foreach (slot in [::Const.ItemSlot.Head,::Const.ItemSlot.Body])
        {
            local it=a.getItems().getItemAtSlot(slot);
            if (it!=null) it.setCondition(::Math.round(it.getCondition()*b.Armor*0.01));
            else
            {
                local section=slot==::Const.ItemSlot.Head?::Const.BodyPart.Head: ::Const.BodyPart.Body;
                local props=a.getBaseProperties();
                props.Armor[section]=::Math.round(props.Armor[section]*b.Armor*0.01);
            }
        }
    }
    if ("FH_Ally" in t || b.Temp)
    {
        S.lockAllyLoot(a);
        flags.set("FH_NoCapture",true);
        flags.set("FH_NoSoul",true);
    }
    if (b.Temp) flags.set("FH_Contestant",true);
    if (b.Key=="C1" && t.Script.find("wild_giant_spider")!=null)
    {
        flags.set("FH_BroodMother",b.Job);
        flags.set("FH_NoCapture",true);
    }
    if (["C1","C3","C5","C7","C8","E5","E10","E11"].find(b.Key)!=null)
    {
        local state=M.getState(a);
        if (state!=null && state.Record!=null) state.Record.FH_NoCapture <- true;
    }
    if (b.Key=="C9" && b.Choice==1 || b.Key=="E12" && b.Choice==0) flags.set("FH_AncientClaim",true);
    a.getSkills().update();
};
F.actionGear <- function( a )
{
    if (!this.Enabled || a==null || ::MSU.isNull(a) || !a.isAlive()) return;
    local flags=a.getFlags(), b=this.D.Encounter;
    if (b!=null && flags.get("FH_Combat")==b.UID && !flags.has("FH_ActionGear"))
    {
        flags.set("FH_ActionGear",true);
        local st=M.getState(a);
        if (st!=null && st.Record!=null && (b.Temp || flags.has("FH_NoCapture") || ["C1","C3","C5","C7","C8","E5","E10","E11"].find(b.Key)!=null))
            st.Record.FH_NoCapture <- true;
    }
    this.poisonColumn(a);
    if ("applyAmbush" in this) this.applyAmbush(a);
};
F.reinforceTenth <- function( b )
{
    if (b==null || b.Key!="C8" || b.Choice!=0 || b.C8Wave || ::Time.getRound()<10 || ::Tactical.Entities.isCombatFinished()
        || ::Tactical.Entities.getHostilesNum()==0 || ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player).len()==0) return 0;
    b.C8Wave=true;
    foreach (r in b.Holds)
        if ("Wave" in r && this.commit(this.getHub(r.Home),r.UID,null,b.UID)==null) return 0;
    local free=this.edgeSlots(true), sent=0;
    foreach (u in b.Units)
    {
        if (!("Wave" in u) || u.Wave!=10 || free.len()==0 || !this.optionalSeat()) continue;
        local tile=free.remove(0);
        if (!this.openTile(tile)) continue;
        local t=this.storyUnit(b,u);
        if (t==null) continue;
        local a=::Tactical.spawnEntity(t.Script,tile.Coords.X,tile.Coords.Y);
        if (a==null || ::MSU.isNull(a)) continue;
        ::Tactical.Entities.setupEntity(a,t);
        a.getSkills().onCombatStarted();
        a.setActionPoints(0);
        a.setDirty(true);
        ++sent;
    }
    return sent;
};
F.actorResult <- function( a, dead )
{
    if (!this.Enabled || this.D.Encounter==null || a==null || ::MSU.isNull(a)) return;
    local b=this.D.Encounter, id=a.getFlags().get("FH_TaskUnit");
    if (id==null || !(id in b.Entered) || b.Entered[id]!=a.getID()) return;
    if (dead) { b.Deaths[id] <- true; if (b.Key=="C1") this.releaseMother(b); }
    else if (a.isAlive()) b.Survived[id] <- ::Math.max(1,::Math.round(a.getHitpoints()*1000.0/a.getHitpointsMax()));
};
F.commitCasualties <- function( b )
{
    local changed={}, outside={};
    foreach (u in b.Units)
    {
        if (!(u.UID in b.Entered)) continue;
        if ("ExternalID" in u)
        {
            if (!(u.UID in b.Deaths)) continue;
            local p=this.entity(u.ExternalID);
            if (p==null) continue;
            local troops=p.getTroops();
            for (local i=troops.len()-1;i>=0;--i)
            {
                local t=troops[i];
                if ("FH_ActionID" in t && t.FH_ActionID==u.UID) { troops.remove(i); break; }
            }
            outside[p.getID()] <- p;
            continue;
        }
        if (!("Party" in u) || !(u.Party in this.D.Parties)) continue;
        local g=this.D.Parties[u.Party], slot=this.findUnit(u.SourceHubUID,u.UID,u.Party);
        if (slot==null) continue;
        if (u.UID in b.Deaths)
        {
            slot.Alive=false;
            slot.InService=false;
            this.refundMount(slot,true);
        }
        else if (u.UID in b.Survived) slot.HP=b.Survived[u.UID];
        changed[g.UID] <- g;
    }
    foreach (id,p in outside) { p.updateStrength(); if (p.getTroops().len()==0) p.onCombatLost(); }
    foreach (id,g in changed)
    {
        local p=this.liveGroup(id);
        if (p==null) continue;
        g.Power=this.formationPower(g.Members);
        this.writeTroops(g,p);
        if (g.Power<=0 && g.Cargo=="" && b.Key!="C4" && !("SideAction" in b)) this.partyLost(g);
    }
};
F.finishEncounter <- function( b, result )
{
    if (b==null || b!=this.D.Encounter || b.UID in this.D.History) return false;
    local v=b.Link in this.D.Events?this.D.Events[b.Link]:null;
    if (!b.Started && result!="void") result="void";
    local won=result=="victory";
    this.cancelUnspent(b);
    this.D.History[b.UID] <- { Day=this.D.Day, Key=b.Key, Choice=b.Choice, Outcome=result, Entered=b.Entered.len(), Killed=b.Deaths.len() };
    this.D.Encounter=null;
    if (b.Started && !b.Temp) this.commitCasualties(b);
    if ("CaptiveConvoy" in b) this.finishRescue(b,won);
    else if ("Duel" in b) this.finishFootRound(b,won);
    else if (b.Temp) this.closeContest(b,won);
    else if (v!=null)
    {
        if (b.Key=="FrontWell" || b.Key=="TwinSiege") this.finishWellBattle(b,v,result);
        else if ("SideAction" in b) this.closeSideAction(v,b,result);
        else if (b.Job!="") this.finishJobBattle(v,b,result);
        else if (b.Key=="Raid" && won && this.sameFacility(v))
        {
            local h=this.getHub(v.Home), a=this.findChild(h,v.Child);
            if (this.damageManagedFacility(a.UID,"player"))
            {
                this.raidPrize(h,a,true);
                if (h.Kind=="north" || h.Kind=="south") this.relate(h.Owner,-20,"袭击领地");
                this.notice(this.Facilities[h.Kind][a.Index].Name+"已被摧毁。",b.UID);
            }
        }
        else if (b.Key.slice(0,1)=="E") this.finishStoryFight(v,b,won);
        if (!(v.Job in this.D.Contracts) || this.D.Contracts[v.Job].State!="active") this.unlockAction(v);
        v.Claimed=true;
    }
    if ("Battle" in this.D.Court && this.D.Court.Battle==b.UID) this.D.Court.Battle="";
    return true;
};
F.EncounterCooldown <- 0.0;
F.Hooks.Update.push(function()
{
    local b=F.D.Encounter;
    if (b==null || F.IsPreSim || F.Loading || F.Creating || ::Tactical.isActive()) return;
    if (b.Stage=="finished") { F.finishEncounter(b,b.Resolution); return; }
    if (b.Stage!="queued") return;
    if (::Time.getRealTimeF()<F.EncounterCooldown) return;
    local ws=::World.State;
    if (ws==null || ws.m.CombatProperties!=null || ws.isInLoadingScreen() || ws.getMenuStack().hasBacksteps()) return;
    if (::LoadingScreen!=null && (::LoadingScreen.isVisible() || ::LoadingScreen.isAnimating())) return;
    if (ws.m.WorldScreen==null || !ws.m.WorldScreen.isVisible() || ws.m.WorldScreen.isAnimating()) return;
    if (ws.m.WorldTownScreen!=null && (ws.m.WorldTownScreen.isVisible() || ws.m.WorldTownScreen.isAnimating())) return;
    if (ws.m.EventScreen!=null && (ws.m.EventScreen.isAnimating() || ws.m.EventScreen.isVisible())) return;
    if (::World.Events!=null && ::World.Events.m.ActiveEvent!=null) return;
    F.startEncounter(b);
});
F.Hooks.Rebind.push(function()
{
    local b=F.D.Encounter;
    if (b!=null && (b.Stage=="starting" || b.Stage=="running"))
    {
        b.Stage="queued";
        b.Entered.clear();
        b.Deaths.clear();
        b.Started=false;
    }
});
S.Mod.hook("scripts/entity/tactical/actor",function(q)
{
    q.onRoundStart = @(__original) function()
    {
        if (F.Enabled && F.D.Encounter!=null) F.reinforceTenth(F.D.Encounter);
        return __original();
    };
});
S.Mod.hook("scripts/states/tactical_state",function(q)
{
    q.onUpdate = @(__original) function()
    {
        local b=F.Enabled && F.D!=null?F.D.Encounter:null;
        if (b!=null && b.Started && b.Stage=="running" && !this.isInLoadingScreen())
        {
            if (b.Key=="C8" && b.Choice==0 && !b.C8Wave && ::Time.getRound()>=10) F.reinforceTenth(b);
            if (b.Key=="C2" && b.Choice==0 && !("Opening" in b))
            {
                // Round one in the engine can bypass the actor's round transition.
                foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
                {
                    if (a==null || ::MSU.isNull(a) || !a.isAlive() || !a.getFlags().has("FH_FirstRoundGround") || !S.Flight.isFlyingRider(a)) continue;
                    M.addMountFatigue(a,25);
                    a.getFlags().set("FH_ChainFatigue",true);
                }
                b.Opening <- true;
            }
        }
        return __original();
    };
    q.onBattleEnded = @(__original) function( ... )
    {
        local b=F.actionBattle();
        if (b!=null && b.Stage!="finished")
        {
            foreach (a in ::Tactical.Entities.getAllInstancesAsArray()) F.actorResult(a,false);
            local r=::Tactical.Entities.getCombatResult();
            b.Round=::Time.getRound();
            b.Victory=r==::Const.Tactical.CombatResult.EnemyDestroyed || r==::Const.Tactical.CombatResult.EnemyRetreated;
            b.Resolution=b.Victory?"victory":"loss";
            foreach (u in b.Units)
                if (!("Wave" in u) && !(u.UID in b.Entered)) b.Resolution="void";
            b.Stage="finished";
            if (b.Temp) F.restoreContest(b);
        }
        local args=[this];args.extend(vargv);
        return __original.acall(args);
    };
});
F.actionSides <- function( b )
{
    local sides={};
    foreach (u in b.Units)
        if (u.Team!=::Const.Faction.Player && u.Team!=::Const.Faction.PlayerAnimals) sides[u.Team] <- true;
    return sides;
};
F.hostileSide <- function( id )
{
    if (!this.Enabled || this.D.Encounter==null) return false;
    local b=this.D.Encounter;
    return b.ThreeWay && b.Stage=="running" && "Sides" in b && ("f"+id) in b.Sides && ::Tactical.isActive();
};
S.Mod.hook("scripts/factions/faction_manager",function(q)
{
    q.isAllied = @(__original) function( a,b )
    {
        if (a==b && F.hostileSide(a)) return true;
        if (F.hostileSide(a) && (F.hostileSide(b) || b==1 || b==2) || F.hostileSide(b) && (a==1 || a==2)) return false;
        return __original(a,b);
    };
    q.isAlliedWithPlayer = @(__original) function( id )
    {
        return !F.hostileSide(id) && __original(id);
    };
    q.getAlliedFactions = @(__original) function( id )
    {
        if (F.hostileSide(id)) return [id];
        local result=__original(id);
        if (F.Enabled && F.D.Encounter!=null && F.D.Encounter.ThreeWay && (id==1 || id==2))
            return result.filter(@(_,x) !F.hostileSide(x));
        return result;
    };
});
