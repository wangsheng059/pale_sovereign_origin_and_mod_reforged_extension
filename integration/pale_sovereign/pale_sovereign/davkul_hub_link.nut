local S=::PaleSovereign,F=S.FH,C=::Conquest;
F.lampsOn <- function()
{
    return this.on("DavkulLink") && "LocalDavkul" in ::getroottable() && "linkSites" in ::LocalDavkul && !this.IsPreSim && !this.Loading;
};
F.lampHours <- @() this.D.Day*24+::World.getTime().Hours;
F.lantern <- function()
{
    if (!("Lantern" in this.D))
        this.D.Lantern <- { Last=-1, NextRaid=0, NextRoam=0, NextNight=0, Night="", Village={}, Origin={}, Cargo={} };
    return this.D.Lantern;
};
F.lampContract <- function( campID, townID )
{
    local a=::World.Contracts.getActiveContract();
    if (a==null) return "";
    local target=::LocalDavkul.offerTarget(a);
    if (::LocalDavkul.valid(target) && target.getID()==campID) return "original";
    local town=this.entity(townID), camp=this.entity(campID);
    return (town!=null && a.isTileUsed(town.getTile()) || camp!=null && a.isTileUsed(camp.getTile())) ? "other":"";
};
F.lampTown <- function( camp, town, start=false )
{
    if (camp==null || town==null || camp.m.TypeID!="location.cultist_camp" ||
        !::LocalDavkul.live(camp.m.TargetSettlement) || camp.m.TargetSettlement.getID()!=town.getID()) return false;
    if (!town.isActive() || town.isMilitary() || town.isSouthern() || town.isIsolated() || this.of(town)!=null || !C.canTarget(town)) return false;
    local flags=town.getFlags();
    if (flags.get("IsPlayerBase")==true || flags.get("IsPlayerVillage")==true || flags.get("FH_Upgraded")==true ||
        town.hasSituation("situation.besieged") || C.isBesieged(town) || town.isInCombat()) return false;
    if (start && (town.getSize()>::Math.max(1,::Math.floor(::LocalDavkul.faction().getLairs().len()/2)) ||
        flags.has("CultistProtection") && flags.get("CultistProtection")>::Time.getVirtualTimeF())) return false;
    return this.lampContract(camp.getID(),town.getID())!="other";
};
F.lampLimits <- function( day )
{
    return day<=30?[0,0,0]:day<=60?[6,7,1]:day<=100?[8,9,1]:day<=150?[9,11,2]:[11,13,2];
};
F.lampGuard <- function( party, raid )
{
    local n=0;
    foreach (u in party.getTroops())
    {
        if (u.ID==::Const.EntityType.Cultist_Sacrifice) continue;
        if (u.ID==::Const.EntityType.Cultist_Prophet || u.ID==::Const.EntityType.Cultist_High_Priest) return false;
        ++n;
    }
    return n>0 && n<=this.lampLimits(this.D.Day)[raid?1:0];
};
F.lampRecord <- function( party, camp, town, raid, count )
{
    local d=this.D.Day, caps=this.lampLimits(d);
    if (caps[2]==0 || party==null || !this.lampTown(camp,town,true) || !this.lampGuard(party,raid) ||
        (raid && camp.getSize()>=3) || (!raid && (count<=0 || !town.hasSituation("situation.cultist_incursion")))) return null;
    local l=this.lantern(), id=camp.getID(), tid=town.getID(), pid=party.getID(), used=0;
    if (d<(raid?l.NextRaid:l.NextRoam) || id in l.Origin && d<l.Origin[id]) return null;
    foreach (j in this.D.Cases)
    {
        if (j.Stage=="closed") continue;
        if (j.TargetTownUID==tid || j.PartyUID==pid) return null;
        if (j.Outcome=="") ++used;
    }
    if (used>=caps[2]) return null;
    local sites=::LocalDavkul.linkSites(), ally=0, ritual=0;
    if (raid && d>100 && d>=l.NextNight && l.Night=="" && (!(tid in l.Village) || d>=l.Village[tid])
        && !sites.Beaten && sites.Rituals.len()>0 && sites.Camps.find(id)!=null && camp.readyToSpawnRaiders())
    {
        foreach (x in sites.Camps) if (x!=id) {ally=x;break;}
        foreach (x in sites.Rituals)
        {
            local r=this.entity(x);
            if (r!=null && !r.getFlags().get("ContractLocation") && !r.isInCombat()) {ritual=x;break;}
        }
    }
    local uid=this.next("lamp"), night=ally!=0 && ritual!=0;
    local j={ CaseUID=uid, SourceCampUID=id, TargetTownUID=tid, PartyUID=pid, SiteUID=night?ritual:0, Partner=night?ally:0,
        Start=d, DueDay=d+5, WarningEnd=night?d+2:d, Name=town.getName(), Night=night, Network=night, Raid=raid,
        Stage=raid?(night?"warning":"pursuit"):"return", Clues=0, PaidMask=0, Outcome="", RewardUID="", ClosedDay=0,
        Active=false, Announced=false, Receipt=false, Contract=this.lampContract(id,tid)=="original", Witness=0,
        LastSeenHour=-1, WatchHours=0, TailHours=0, LastTail=-1, Sightings=0, LastWatch=-1, CampUntil=-1, MarkUntil=-1,
        LastPoint=null, LastHeading="", Watching=false, Tailing=false, Rescued=0, Taken=count, Arrived=0, Cut=false,
        RouteUntil=0, Branch=null, Patrol="", PatrolEnd=0, Sent=false, Decision="", KnownSite=0, Revealed=false };
    this.D.Cases[uid] <- j;
    if (raid) l.NextRaid=d+::Math.max(3,::Const.CultistConfig.RaiderSpawnCooldownDays);
    else l.NextRoam=d+::Math.max(4,::Const.CultistConfig.RoamerSpawnCooldownDays);
    l.Origin[id] <- d+4+camp.getSize();
    if (night) l.Night=uid;
    party.getFlags().set("FH_Lamp",uid);
    this.lampPrune(d);
    return j;
};
F.lampParty <- function( j )
{
    local p=this.entity(j.PartyUID);
    return p!=null && p.getFlags().get("FH_Lamp")==j.CaseUID ? p:null;
};
F.lampSight <- function( j,p,hour,mark=false )
{
    local t=p.getTile(), q=t.SquareCoords;
    if (j.LastPoint!=null)
    {
        local old=::World.getTileSquare(j.LastPoint.X,j.LastPoint.Y);
        if (old.ID!=t.ID) j.LastHeading=this.lampDirection(old,t);
    }
    j.LastPoint={ X=q.X,Y=q.Y };
    j.LastSeenHour=hour;
    if (mark || j.Clues>=2) j.MarkUntil=hour+24;
};
F.lampDirection <- function( a,b )
{
    local dx=b.Pos.X-a.Pos.X, dy=b.Pos.Y-a.Pos.Y;
    if (dx==0 && dy==0) return "本地";
    return (::Math.abs(dy)>::Math.abs(dx)*0.45?(dy>0?"北":"南"):"")+(::Math.abs(dx)>::Math.abs(dy)*0.45?(dx>0?"东":"西"):"");
};
F.lampClue <- function( j, n, p=null )
{
    j.Clues=::Math.min(3,n);
    if (j.Clues>=2 && p!=null) this.lampSight(j,p,this.lampHours());
    if (j.Clues>=3 && this.entity(j.SourceCampUID)!=null)
    {
        j.CampUntil=this.lampHours()+120;
        j.KnownSite=j.SourceCampUID;
    }
};
F.lampLeaveFork <- function( j, p )
{
    if (j.Branch==null) return;
    if (p!=null)
    {
        local c=p.getController(), a=c.getOrders();
        if (a.len()>0 && a[0].ClassName=="move_order" && a[0].m.TargetTile!=null && a[0].m.TargetTile.ID==j.Branch)
        {
            c.popOrder();
            p.setPath(null);
        }
    }
    j.Branch=null;
};
F.lampFinal <- function( j, result )
{
    if (j.Stage=="closed") return false;
    local d=this.D.Day, l=this.lantern(), p=this.lampParty(j);
    this.lampLeaveFork(j,p);
    if (p!=null) p.getFlags().remove("FH_Lamp");
    if (l.Night==j.CaseUID)
    {
        l.Night="";
        l.NextNight=d+25;
        l.Village[j.TargetTownUID] <- d+20;
    }
    j.Stage="closed";
    if (j.Outcome=="") j.Outcome=result;
    j.Decision=result;
    j.ClosedDay=d;
    this.D.History[j.CaseUID] <- {Day=d, Outcome=j.Outcome, Choice=result, Count=j.Rescued, Paid=j.PaidMask, Reward=j.RewardUID};
    this.lampPrune(d);
    return true;
};
F.lampResult <- function( j, outcome, success )
{
    if (j.Outcome!="" || j.Stage=="closed") return;
    j.Outcome=outcome;
    j.Watching=false;
    j.Tailing=false;
    j.Network=false;
    if (!success) { this.lampFinal(j,outcome); return; }
    j.Stage="testimony";
    j.DueDay=::Math.max(j.DueDay,this.D.Day+5);
    j.Active=true;
};
F.davkulNotice <- function( kind, id, camp, town, n, joined )
{
    if (!this.lampsOn() || this.D.Day<31) return;
    if (kind=="raid" || kind=="roam")
    {
        this.lampRecord(this.entity(id),this.entity(camp),this.entity(town),kind=="raid",n);
        return;
    }
    foreach (j in this.D.Cases)
    {
        if (j.Stage=="closed" || j.Outcome!="") continue;
        if (this.lampContract(j.SourceCampUID,j.TargetTownUID)=="original") j.Contract=true;
        if (kind=="destroyed")
        {
            if (id!=j.SourceCampUID && id!=j.Partner && id!=j.SiteUID) continue;
            if (j.Network && joined && j.Cut && j.Clues>=3)
            {
                j.Witness=id;
                j.Active=true;
                if (j.Taken==0) this.lampResult(j,"disconnected",true);
            }
            j.Network=false;
            if (j.Outcome=="" && id==j.SourceCampUID && j.Taken==0) this.lampResult(j,"source_lost",false);
            continue;
        }
        if (j.PartyUID!=id) continue;
        if (kind=="taken" && town==j.TargetTownUID)
        {
            j.Taken=n;
            j.Stage="return";
            this.lampLeaveFork(j,this.lampParty(j));
        }
        else if (kind=="home")
        {
            j.Arrived=n;
            if (j.TailHours>=6 && j.Sightings>=2 && camp==j.SourceCampUID && this.travelDist(this.entity(camp))<=6)
                this.lampClue(j,3);
            if (j.Night && j.Raid && n>0 && j.Taken>0)
                this.lantern().Cargo[j.TargetTownUID] <- this.D.Day+3;
            this.lampResult(j,j.Witness!=0?"disconnected":"home",j.Witness!=0);
        }
        else if (kind=="lost")
        {
            if (!joined) { this.lampResult(j,"third_party",j.Witness!=0); continue; }
            j.Rescued=n;
            if (n>0 && j.Clues>0) this.lampClue(j,3);
            local bridge=j.Night && j.Raid && j.Taken==0;
            this.lampResult(j,n>0?"rescued":bridge?"held":j.Witness!=0?"disconnected":"no_survivor",n>0 || bridge || j.Witness!=0);
        }
    }
};
F.lampRoute <- function( j,p,town )
{
    if (p==null || p.isInCombat() || town==null || j.Taken!=0 || j.Branch!=null || !j.Raid) return null;
    local order=null;
    foreach (o in p.getController().getOrders())
        if (o.ClassName=="cultist_raid_order" && o.m.OriginID==j.SourceCampUID && o.m.TargetID==j.TargetTownUID && o.m.Start==0.0)
        { order=o;break; }
    if (order==null) return null;
    local from=p.getTile(), dest=town.getTile(), dist=from.getDistanceTo(dest), nav=::World.getNavigator();
    if (dist<2) return null;
    for (local i=0;i<6;++i)
    {
        if (!from.hasNextTile(i)) continue;
        local t=from.getNextTile(i);
        if (!this.land(t) || t.getDistanceTo(dest)!=dist || t.IsOccupied || this.terrainIn(t,["Mountains","Swamp","Hills"])) continue;
        if (nav.findPath(from,t,nav.createSettings(),0).isEmpty() || nav.findPath(t,dest,nav.createSettings(),0).isEmpty()) continue;
        return t;
    }
    return null;
};
F.lampPrayer <- function()
{
    if (::World.Assets.getOrigin().getID()!="scenario.cultists") return false;
    foreach (a in ::World.getPlayerRoster().getAll())
        if (a.isAlive() && (a.getSkills().hasSkill("background.cultist") || a.getSkills().hasSkill("background.converted_cultist"))) return true;
    return false;
};
F.lampLead <- function( j )
{
    local a=this.entity(j.SourceCampUID);
    if (a!=null && a.m.TypeID=="location.cultist_camp") return a;
    foreach (id in [j.Partner,j.SiteUID])
    {
        local s=this.entity(id);
        if (s!=null && s.isDiscovered()) return s;
    }
    return null;
};
F.lampReady <- function()
{
    if (!this.lampsOn()) return false;
    local ws=::World.State;
    return ::World.Flags.getAsInt(::LocalDavkul.RescueFlag)==0 && !ws.m.LocalDavkulCheckRescue && ws.m.LocalDavkulRetry==null
        && !ws.m.IsTriggeringContractUpdatesOnce && ::LocalDavkul.screenReady(ws);
};
F.lampReward <- function( j, choice )
{
    if (j.Stage!="testimony" || j.RewardUID!="" || !j.Receipt || this.D.Day>=j.DueDay) return false;
    local t=this.entity(j.TargetTownUID), info=choice=="lead"?this.lampLead(j):null;
    if (t==null || choice=="lead" && info==null || choice!="home" && choice!="lead" && choice!="pass") return false;
    if (this.lampContract(j.SourceCampUID,j.TargetTownUID)=="original") j.Contract=true;
    if (choice!="pass")
    {
        j.RewardUID=j.CaseUID+".reward";
        if (choice=="home")
        {
            if (!j.Contract)
            {
                ::World.Assets.addMoney(j.Night?500:250);
                this.relate(t.getFaction(),j.Night?5:3,"保护村庄，阻止教团掳人");
            }
            local flags=t.getFlags(), until=::Time.getVirtualTimeF()+14*::World.getTime().SecondsPerDay;
            if (!flags.has("CultistProtection") || flags.get("CultistProtection")<until) flags.set("CultistProtection",until);
        }
        else
        {
            j.KnownSite=info.getID();
            j.CampUntil=this.lampHours()+120;
        }
    }
    return this.lampFinal(j,choice);
};
F.lampChoose <- function( uid, choice )
{
    if (!this.lampsOn() || !(uid in this.D.Cases)) return false;
    local j=this.D.Cases[uid], player=::World.State.getPlayer();
    if (j.Stage=="closed" || this.D.Day>=j.DueDay || player==null || player.isInCombat()) return false;
    if (j.Stage=="testimony") return this.lampReward(j,choice);
    local p=this.lampParty(j), t=this.entity(j.TargetTownUID), camp=this.entity(j.SourceCampUID), now=this.lampHours();
    if (p==null || p.isInCombat() || !this.lampTown(camp,t) || !j.Announced) return false;
    local near=this.travelDist(t)<=2;
    if (choice=="ask" || choice=="dead")
    {
        if (!near || (j.PaidMask & 1)!=0 || j.Clues>=2) return false;
        if (choice=="dead")
        {
            if (!S.isActive() || S.get("Reserve")<2 || (j.PaidMask & 4)!=0) return false;
            S.changeReserve(-2);
            j.PaidMask=j.PaidMask | 4;
        }
        else
        {
            if (::World.Assets.getMoney()<120) return false;
            ::World.Assets.addMoney(-120);
        }
        j.PaidMask=j.PaidMask | 1;
        this.lampClue(j,j.Clues+1,p);
    }
    else if (choice=="watch")
    {
        if (!near || j.Watching || j.WatchHours>=6 || j.Clues>=2) return false;
        j.Watching=true;
        j.LastWatch=now;
    }
    else if (choice=="tail")
    {
        if (this.D.Day<61 || j.Tailing) return false;
        j.Tailing=true;
        j.LastTail=-1;
    }
    else if (choice=="bridge" || choice=="swap" || choice=="prayer")
    {
        if (!j.Night || !j.Network || j.Taken>0 || (j.PaidMask & 2)!=0) return false;
        if (choice!="bridge")
        {
            if (j.Clues<2) return false;
            local fork=this.lampRoute(j,p,t);
            if (fork==null)
            {
                this.notice("没有安全的岔道。向导没有收钱，赶往桥头截击。",uid);
                choice="bridge";
            }
            else
            {
                if (choice=="prayer" && (!this.lampPrayer() || (j.PaidMask & 4)!=0)) return false;
                if (choice=="swap" && ::World.Assets.getMoney()<180) return false;
                local m=::new("scripts/ai/world/orders/move_order");
                m.setDestination(fork);
                p.getController().addOrderInFront(m);
                p.setPath(null);
                j.Branch=fork.ID;
                j.RouteUntil=now+12;
                if (choice=="swap") ::World.Assets.addMoney(-180);
                else j.PaidMask=j.PaidMask | 4;
            }
        }
        j.PaidMask=j.PaidMask | 2;
        this.lampSight(j,p,now,true);
    }
    else if (choice=="cut")
    {
        if (!j.Network || j.Clues<3 || j.Cut) return false;
        local eligible=false;
        foreach (id in [j.SourceCampUID,j.SiteUID,j.Partner])
        {
            local e=this.entity(id);
            if (e!=null && e.isDiscovered()) eligible=true;
        }
        if (!eligible) return false;
        j.Cut=true;
    }
    else if (choice=="pass") { j.Decision="pass"; return true; }
    else return false;
    j.Decision=choice;
    j.Active=true;
    return true;
};
F.lampPatrol <- function( j,t,p,now )
{
    if (j.Sent || t==null || p==null || j.Taken>0) return false;
    foreach (uid,g in this.D.Parties)
    {
        if (g.Kind!="patrol" || g.State!="outbound" || g.Contributors.len()>1 || g.Chase!=null || g.Recall ||
            g.Cargo!="" || g.Ends<this.D.Day+2 || "Lamp" in g || this.locked(uid) || "Native" in g || "Boss" in g) continue;
        local h=this.getHub(g.Source), a=this.liveGroup(uid);
        if (h==null || h.Frozen || a==null || a.isInCombat() || a.getFlags().get("IsQuestEntity") || a.getFlags().get("IsContractParty")) continue;
        if (h.Kind=="north")
        {
            if (C.ownerID(t)!=h.Owner || a.getTile().getDistanceTo(t.getTile())>this.period(this.D.Day)[8]) continue;
        }
        else if (h.Kind!="holy" || !a.isAbleToSee(p)) continue;
        if (!this.route(a,t.getTile())) continue;
        g.Lamp <- j.CaseUID;
        g.PreLamp <- g.Destination;
        g.Destination=t.getID();
        j.Sent=true;
        j.Patrol=uid;
        j.PatrolEnd=now+48;
        return true;
    }
    return false;
};
F.lampPatrolTick <- function( g,p )
{
    if (!("Lamp" in g)) return false;
    local j=g.Lamp in this.D.Cases?this.D.Cases[g.Lamp]:null;
    if (j!=null && j.Stage!="closed" && j.Outcome=="" && j.Taken==0 && !g.Recall && this.lampHours()<j.PatrolEnd)
        return true;
    local target=this.entity(g.PreLamp);
    g.Destination=g.PreLamp;
    delete g.Lamp;
    delete g.PreLamp;
    if (target!=null && !g.Recall) this.route(p,target.getTile());
    else this.goHome(g,p);
    return true;
};
F.lampSupplyReady <- function( tid )
{
    return !this.lampsOn() || !("Lantern" in this.D) || !(tid in this.D.Lantern.Cargo) || this.D.Lantern.Cargo[tid]<=this.D.Day;
};
F.lampStep <- function( j,p,t,home,hour,elapsed,night,camping,visible,dist,near )
{
    if (j.Watching && j.WatchHours<6)
    {
        if (camping && near)
        {
            local n=0;
            for (local m=0;m<::Math.min(elapsed,24);++m)
            {
                local h=(hour-m)%24;
                if (m==0 ? night : h>=20 || h<6) ++n;
            }
            j.WatchHours=::Math.min(6,j.WatchHours+n);
            if (j.WatchHours>=6)
            {
                j.Watching=false;
                this.lampClue(j,::Math.min(2,j.Clues+2),p);
                this.notice(j.Name+"的守灯人终于开口了。押送队的目击点已标出。",j.CaseUID);
            }
        }
        j.LastWatch=hour;
    }
    if (visible)
    {
        if (j.Tailing && dist>=3 && dist<=6)
        {
            if (hour>j.LastTail)
            {
                if (j.LastTail>=0 && j.LastTail==hour-elapsed) j.TailHours=::Math.min(6,j.TailHours+elapsed);
                j.LastTail=hour;
                ++j.Sightings;
            }
            if (j.TailHours>=6 && j.Sightings>=2 && j.Clues<2) this.lampClue(j,2,p);
            if (home!=null && j.TailHours>=6 && j.Sightings>=2 && p.getTile().getDistanceTo(home.getTile())<=2
                && (!j.Raid || j.Taken>0) && j.Clues<3) this.lampClue(j,3,p);
        }
        this.lampSight(j,p,hour);
    }
};
F.lampTick <- function()
{
    if (!this.lampsOn() || this.D.Day<31 || this.D.Cases.len()==0) return;
    local l=this.lantern(), hour=this.lampHours(), player=::World.State.getPlayer(), elapsed=hour-l.Last;
    if (player==null || player.isInCombat()) return;
    if (l.Last<0) elapsed=1;
    local sites=null;
    foreach (uid,j in clone this.D.Cases)
    {
        if (j.Stage=="closed")
        {
            if ((j.Active || j.Announced) && !j.Receipt && this.lampReady())
            {
                this.notice(j.Name+"的灯下点名已有结果。"+this.lampOutcome(j),uid);
                j.Receipt=true;
            }
            if (this.D.Day>j.ClosedDay+25) delete this.D.Cases[uid];
            continue;
        }
        if (this.D.Day>=j.DueDay) { this.lampFinal(j,"expired"); continue; }
        if (j.Stage=="testimony")
        {
            if (!j.Receipt && this.lampReady())
            {
                j.Receipt=true;
                this.notice(j.Name+"的灯重新亮了。"+this.lampOutcome(j)+" 可在战区军情决定如何善后。",uid);
            }
            continue;
        }
        local t=this.entity(j.TargetTownUID);
        if (!j.Announced && t!=null && this.travelDist(t)<=3)
        {
            j.Announced=true;
            local msg=j.Night?"无灯夜。桥头有两拨兜帽人，第一拨牵着空车。":"灯下点名。村口的木碗越摆越多，有人认出了渡口的暗记。";
            this.notice(j.Name+" · "+msg,uid);
        }
        if (elapsed<=0) continue;
        local p=this.lampParty(j), camp=this.entity(j.SourceCampUID), contract=this.lampContract(j.SourceCampUID,j.TargetTownUID);
        if (contract=="original") j.Contract=true;
        if (p==null || t==null || contract=="other" || camp==null && j.Taken==0 || !t.isActive() || C.isBesieged(t))
        { this.lampResult(j,p==null?"disbanded":"invalid",j.Witness!=0); continue; }
        if (p.isInCombat()) continue;
        if (j.Network)
        {
            if (sites==null) sites=::LocalDavkul.linkSites();
            if (sites.Beaten || this.entity(j.Partner)==null || this.entity(j.SiteUID)==null || camp==null) j.Network=false;
        }
        if (j.Branch!=null && hour>=j.RouteUntil) this.lampLeaveFork(j,p);
        if (j.Stage=="warning" && this.D.Day>=j.WarningEnd) j.Stage="pursuit";
        if (j.Stage=="pursuit" && !j.Contract) this.lampPatrol(j,t,p,hour);
        local visible=player.isAbleToSee(p);
        this.lampStep(j,p,t,camp,hour,elapsed,!::World.getTime().IsDaytime,::World.Assets.isCamping(),visible,this.travelDist(p),this.travelDist(t)<=2);
    }
    local prevDay=l.Last<0 ? -1 : (l.Last/24).tointeger();
    l.Last=hour;
    if (prevDay!=this.D.Day) this.lampPrune(this.D.Day);
};
F.LampTile <- -1;
F.lampPrune <- function( d = null )
{
    if (d==null) d=this.D.Day;
    if ("Lantern" in this.D && this.D.Lantern!=null)
    {
        local l=this.D.Lantern;
        foreach (bucket in [l.Origin,l.Village,l.Cargo])
        {
            if (bucket==null) continue;
            local stale=[];
            foreach (k,until in bucket) if (until<=d) stale.push(k);
            foreach (k in stale) delete bucket[k];
        }
    }
    if ("History" in this.D && this.D.History!=null)
    {
        local lamps=[];
        foreach (k,v in this.D.History)
            if (typeof k=="string" && k.find("lamp")==0)
                lamps.push({ Key=k, Day=(typeof v=="table" && "Day" in v) ? v.Day : 0 });
        if (lamps.len()>64)
        {
            lamps.sort(function(a,b)
            {
                if (a.Day!=b.Day) return a.Day<=>b.Day;
                return a.Key<=>b.Key;
            });
            for (local i=0;i<lamps.len()-64;++i) delete this.D.History[lamps[i].Key];
        }
    }
};
F.lampNeedsReceipt <- function()
{
    foreach (uid,j in this.D.Cases)
        if (!j.Receipt && (j.Stage=="testimony" || (j.Stage=="closed" && (j.Active || j.Announced))))
            return true;
    return false;
};
F.lampOutcome <- function( j )
{
    local messages={rescued="救回 "+j.Rescued+" 名村民。",held="桥头守住了，教团没有掳走村民。",disconnected="教团的联络已中断。",
        home="押送队已回营，带回 "+j.Arrived+" 名祭品。",third_party="另一支队伍消灭了押送队。",disbanded="押送队已解散。",
        no_survivor="无人幸存，无法取得口供。",source_lost="源头营地已被摧毁。",expired="追查时限已过。",invalid="这条路线已中断。"};
    return j.Outcome in messages?messages[j.Outcome]:"";
};
F.Hooks.Rebind.push(function() { F.LampTile=-1; });
F.Hooks.Update.push(function()
{
    // Run only on hourly steps, player tile transitions, or pending receipt delivery (no per-12-frame polling).
    if (F.D.Cases.len()==0 || F.D.Day<31 || !F.lampsOn()) return;
    local hour=F.lampHours(), player=::World.State.getPlayer();
    local tile=(player!=null && !::MSU.isNull(player) && player.getTile()!=null) ? player.getTile().ID : -1;
    local hourly=!("Lantern" in F.D) || F.D.Lantern.Last!=hour;
    local moved=tile!=-1 && tile!=F.LampTile;
    if (!hourly && !moved && !(F.lampNeedsReceipt() && F.lampReady())) return;
    F.LampTile=tile;
    F.lampTick();
});
