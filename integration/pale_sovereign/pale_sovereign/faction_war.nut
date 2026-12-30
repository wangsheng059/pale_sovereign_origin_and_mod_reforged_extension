local S = ::PaleSovereign, F = S.FH, C = ::Conquest;
F.nearHub <- function( h, friend, maxDist=999, kind="" )
{
    local own=this.site(h), best=null, dist=maxDist+1;
    if (own==null) return null;
    foreach (other in this.hubs())
    {
        if (other==h || other.Destroyed || (kind!="" && other.Kind!=kind)) continue;
        local site=this.site(other);
        if (site==null || friend!=this.allied(h,other)) continue;
        if (!friend && !this.enemyHub(h,other)) continue;
        local d=site.getTile().getDistanceTo(own.getTile());
        if (d<dist) { dist=d; best=other; }
    }
    return best;
};
F.enemyHub <- function( h, target )
{
    if (target==null || target==h || target.Destroyed || h.Frozen || this.allied(h,target)) return false;
    local side=target.Kind;
    if (target.Frozen)
    {
        local own=::World.FactionManager.getFaction(h.Owner);
        if (!this.occupied(target)) return target.Original==h.Original || own!=null && !own.isAlliedWithPlayer();
        // An occupied citadel fights for its captor, not for the house that lost it.
        if (own==null || h.Owner==target.Owner || own.isAlliedWith(target.Owner)) return false;
        side=this.citadelSide(target);
    }
    if (this.isFrontier(h.Kind) || this.isFrontier(target.Kind)) return this.frontierEnemy(h,target);
    if (h.Kind=="court" || target.Kind=="court")
    {
        if (h.Kind=="holy" && !this.D.Court.Exposed && !this.isCrisis("greenskins")) return false;
        return true;
    }
    if (this.isCrisis("holy")) return (h.Kind=="south")!=(side=="south");
    return this.isCrisis("noble") && h.Kind=="north" && side=="north";
};
// A paid patrol may reinforce one neighbouring citadel. Read-only lookups never recruit units.
F.canWatchCitadel <- function( home,target )
{
    return this.D.Day>100 && home!=null && home.Kind=="holy" && target!=null && target.Kind=="north"
        && this.on("CrusaderLink") && S.isCrusadersEnabled() && !this.inRift(target.Original)
        && this.allied(home,target) && !home.Siege && !target.Frozen && this.site(target)!=null;
};
F.citadelWatch <- function( h )
{
    if (h==null || h.Kind!="north" || !("Watch" in h) || !(h.Watch in this.D.Parties)) return null;
    local g=this.D.Parties[h.Watch], holy=this.getHub(g.Source), p=this.entity(g.ID);
    if (!this.canWatchCitadel(holy,h) || g.State!="stationed" || g.Kind!="patrol" || g.Recall || g.Epoch!=holy.Epoch
        || !("AssistEpoch" in g) || g.AssistEpoch!=h.Epoch || this.D.Day>=g.WatchUntil || g.Destination!=h.ID
        || p==null || p.isInCombat() || p.getFaction()!=holy.Owner || p.getTile().getDistanceTo(this.site(h).getTile())>1) return null;
    return g;
};
F.stationWatch <- function( home,g,p,h )
{
    if (!this.canWatchCitadel(home,h) || g.Kind!="patrol" || g.Source!=home.UID || g.Epoch!=home.Epoch || g.State!="outbound"
        || g.Recall || g.Chase!=null || g.Cargo!="" || "Lamp" in g || "Action" in g || "Native" in g || g.Destination!=h.ID
        || this.citadelWatch(h)!=null || p.getTile().getDistanceTo(this.site(h).getTile())>1 || p.isInCombat()
        || g.Ends<=this.D.Day+1 || this.retreatThreshold(g) || S.findNearbyCrusaderCampForTown(this.site(h))==null) return false;
    g.AssistEpoch <- h.Epoch;
    g.WatchUntil <- ::Math.min(g.Ends-1,this.D.Day+2);
    h.Watch <- g.UID;
    g.State="stationed";
    p.getController().clearOrders();
    p.setPath(null);
    p.setOrders("协防"+h.Name);
    return true;
};
F.updateWatch <- function( g )
{
    if (g==null || !(g.UID in this.D.Parties)) return;
    local p=this.entity(g.ID);
    if (p==null || p.isInCombat()) return;
    local returning=this.retreatThreshold(g);
    if (g.Power<=0) { this.partyLost(g,false); return; }
    this.writeTroops(g,p);
    if (returning) this.goHome(g,p);
};
F.assaultPreview <- function( h )
{
    local guard=this.guardCount(h), watch=this.citadelWatch(h), extra=0;
    if (watch!=null) foreach(u in watch.Members) if (u.Alive) ++extra;
    local plan=this.waveBudget(this.playerCount(),0,0,guard+extra,8,this.gateReady(h)?24:32);
    local waves=1+::Math.max(0,guard+extra-plan.First+11)/12;
    local out="固定守军 "+guard+" 人";
    if (extra>0) out+="，圣廷外援 "+extra+" 人";
    else if (h.Kind=="north") out+="，无驻扎的圣廷外援";
    return out+"。\n首波最多 "+plan.First+" 人，预计 "+waves+" 波。";
};
F.localDestination <- function( h, patrol=false )
{
    local s=this.site(h), radius=this.period(this.D.Day)[8], choices=[], seen={};
    if (s==null) return null;
    if (patrol && h.Kind=="holy" && this.D.Day>100)
    {
        foreach (n in this.hubs("north"))
        {
            local dest=this.site(n);
            if (dest!=null && this.canWatchCitadel(h,n) && this.citadelWatch(n)==null
                && dest.getTile().getDistanceTo(s.getTile())<=radius && S.findNearbyCrusaderCampForTown(dest)!=null)
            { choices.push(dest); seen[dest.getID()] <- true; }
        }
    }
    foreach (a in h.Children)
    {
        local loc=this.entity(a.ID);
        if (loc!=null && loc.getTile().getDistanceTo(s.getTile())<=radius && a.Active && !(loc.getID() in seen))
        { choices.push(loc); seen[loc.getID()] <- true; }
    }
    foreach (other in ::World.EntityManager.getSettlements())
    {
        if (other==null || !other.isAlive() || other.getID()==h.ID || other.getID() in seen || C.ownerID(other)!=h.Owner) continue;
        local dist=s.getTile().getDistanceTo(other.getTile());
        if (dist>1 && dist<=radius) { choices.push(other); seen[other.getID()] <- true; }
    }
    if (this.isFrontier(h.Kind) || h.Kind=="court")
    {
        // Include faction lairs within patrol radius so tribal/frontier patrols roam territory instead of bouncing between adjacent facilities.
        local fac=::World.FactionManager.getFaction(h.Owner);
        if (fac!=null)
            foreach (camp in fac.getSettlements())
            {
                if (camp==null || ::MSU.isNull(camp) || !camp.isAlive() || camp.getID()==h.ID || camp.getID() in seen) continue;
                local cf=camp.getFlags();
                if (cf.has("IsContractLocation") || cf.has("IsQuestLocation") || cf.get("IsPlayerBase")==true) continue;
                local dist=s.getTile().getDistanceTo(camp.getTile());
                if (dist>1 && dist<=radius) { choices.push(camp); seen[camp.getID()] <- true; }
            }
    }
    return choices.len()==0 ? null : choices[::Math.rand(0,choices.len()-1)];
};
F.goHome <- function( g, party )
{
    local h=this.getHub(g.Source), s=this.site(h);
    if (s==null || h.Epoch!=g.Epoch || h.Owner!=g.Owner) { this.partyLost(g,false); return false; }
    g.State="returning";
    g.Destination=s.getID();
    g.LastMove=this.D.Day;
    g.Ends=this.D.Day+24;
    if (party==null || ::MSU.isNull(party)) return false;
    this.markCompany(g,party);
    local ok=this.route(party,s.getTile(),g);
    if (ok) g.Ends=this.journeyLimit(g,24);
    return ok;
};
F.settleParty <- function( h, g, party )
{
    if (g.Committed) return;
    g.Committed=true;
    if (this.isFrontier(h.Kind)) this.frontierReturned(h,g);
    if ("Intel" in g && g.Intel!=null) this.observe(h,g.Intel);
    if ("Plunder" in g && g.Plunder!=null && h.Kind=="court")
    {
        this.credit(h,"Stockpile",g.Plunder*4,"Delivered",false);
        this.credit(h,"SpiderBrood",24,"Delivered",false);
        local c=this.D.Court;
        c.Captives <- ("Captives" in c?c.Captives:0)+1;
        g.Plunder=null;
    }
    foreach (u in g.Members)
    {
        if (u.Boss && u.Role in this.FrontierLeaders) continue;
        if (!u.Alive) { this.refundMount(u,true); continue; }
        local beastBack=false;
        if (u.Role=="spider" || u.Role in this.IndependentPrice)
        {
            beastBack=(u.Role in this.IndependentPrice && u.Allocation=="allocated" && u.PoolID!="" && u.PaidAmount>0);
            u.Allocation="returned";
        }
        else this.refundMount(u,false);
        if (!u.Boss)
        {
            local home=this.getHub(u.SourceHubUID);
            if (home!=null && !home.Destroyed && home.Owner==u.SourceOwnerUID && home.Epoch==u.SourceEpoch)
            {
                if (this.isFrontier(home.Kind) && "Paid" in u)
                {
                    // Return surviving frontier beasts and half of core warband stock via audited Refund flow.
                    if (beastBack) this.credit(home,u.PoolID,u.PaidAmount,"Refund",false);
                    foreach (pool,amount in u.Paid)
                    {
                        if (pool=="StrategicCrowns" || amount<=0) continue;
                        local net=pool==u.PoolID ? amount-u.PaidAmount : amount;
                        if (net>0) this.credit(home,pool,(net+1)/2,"Refund",false);
                    }
                }
                foreach (slot in home.Roster)
                    if (!slot.Alive && slot.Role==u.Role && !slot.Boss && !slot.Champion && slot.Mount=="" && slot.Facility<0)
                    {
                        slot.HP=u.HP;
                        slot.Head=u.Head;
                        slot.Body=u.Body;
                        slot.Alive=true;
                        slot.InService=true;
                        slot.LastHit=this.D.Day;
                        break;
                    }
            }
        }
    }
    if (g.PatrolRole!="" && "endPatrol" in this) this.endPatrol(g,false,false);
    this.endParty(g);
};
F.dropCampaignPlan <- function( h )
{
    foreach (id,row in clone this.D.Plans) if (row.Contributors.find(h.UID)!=null) this.cancelPlan(row);
    h.Plan=null;
};
F.assaultTarget <- function( h, g, p, victim )
{
    if (victim==null || victim.Destroyed || !this.enemyHub(h,victim)) { this.goHome(g,p); return; }
    local site=this.site(victim), id="engage."+g.UID+"."+victim.UID;
    if (site==null || p.isInCombat() || site.isInCombat()) return;
    if (id in this.D.History) { this.goHome(g,p); return; }
    local defenders=this.battleList(victim), hunger=victim.CutOffSince>0?this.D.Day-victim.CutOffSince:0;
    local watch=this.citadelWatch(victim);
    if (watch!=null) foreach (u in watch.Members) if (u.Alive) defenders.push(u);
    local r=this.offscreen(id,g.Members,defenders,this.environment(site.getTile()),this.wallFactor(victim),hunger,true);
    local joined=p.isInCombat() || site.isInCombat() || this.Active!=null && (this.Active.Group==g.UID || this.Active.Hub==victim.UID);
    if (!this.commitLoss(r,g.Members,defenders,joined)) return;
    foreach (u in g.Members) if (!u.Alive && u.Boss && u.Role in this.FrontierLeaders) this.frontBossLost(h,u,id);
    foreach (u in defenders) if (!u.Alive && u.Boss && u.Role in this.FrontierLeaders) this.frontBossLost(victim,u,id);
    if (watch!=null) this.updateWatch(watch);
    victim.LastBattle=this.D.Day;
    if (r.AttackerWins)
    {
        if (this.isTribe(h.Kind) && (this.isTribe(victim.Kind) || victim.Kind=="north")) g.TribeVictory <- true;
        local damaged=false;
        if (g.Facility!="") damaged=this.damageManagedFacility(g.Facility,"raid");
        if (damaged && g.Kind=="purge") this.resolveDuty(g.UID,"neglect");
        if (!damaged && g.Kind!="purge")
            foreach (a in victim.Children)
                if (a.Active && this.damageManagedFacility(a.UID,"raid")) { damaged=true; break; }
        if (g.Kind=="wing_raid") site.getFlags().set("FH_NightPanicUntil",this.D.Day+8);
        this.report("raid",h,site,this.D.Day,0,g.Kind,g.UID);
        if (!this.isLocation(victim) && this.missionClass(g.Kind)>=3 && !this.retreatThreshold(g)
            && (h.Kind=="north" || h.Kind=="south") && this.seizeCitadel(h,g,victim,id)) return;
    }
    if (this.isLocation(victim)) this.refreshLocation(victim);
    if (g.Members.filter(@(_,u) u.Alive).len()==0) { this.partyLost(g,false); return; }
    this.writeTroops(g,p);
    this.goHome(g,p);
};
F.updateMilitary <- function( h, g, p, dest, near )
{
    if ("Lamp" in g && this.lampPatrolTick(g,p)) return;
    if (g.Kind=="auction" && "updateAuction" in this) return this.updateAuction(h,g,p,dest,near);
    if (g.Kind=="escort" && "updateEscort" in this) return this.updateEscort(h,g,p,dest,near);
    if (g.Kind=="reconquest") return this.retakeTick(h,g,p,near);
    if (g.State=="returning") { if (near) this.settleParty(h,g,p); return; }
    if ("PurgeNest" in g && (!this.validPurgeNest(g) || g.Facility!=g.PurgeNest.Slot || g.Destination!=g.Target))
    {
        this.resolveDuty(g.UID,"invalid");
        return this.goHome(g,p);
    }
    if ("Guide" in g) return this.guideTick(h,g,p,dest,near);
    if ("NorthEscort" in g) return this.northEscortTick(h,g,p,dest,near);
    if ("specialMarch" in this && this.specialMarch(h,g,p,dest,near)) return;
    if ("Rescue" in g) return this.reliefTick(g,p,dest,near);
    if ("Treaty" in g && (!this.signed() || g.Treaty!=this.D.Court.Epoch)) return this.goHome(g,p);
    if (g.State=="holding" && "holdParty" in this) return this.holdParty(h,g,p,dest,near);
    if (g.State=="retinue") return;
    if (g.State=="stationed" && "AssistEpoch" in g)
    {
        if (!near || this.citadelWatch(this.of(dest))!=g || this.retreatThreshold(g)) this.goHome(g,p);
        return;
    }
    if (near && h.Kind=="holy" && g.Kind=="patrol" && this.stationWatch(h,g,p,this.of(dest))) return;
    if (g.Recall || this.retreatThreshold(g) || g.Ends<=this.D.Day+1 || g.Kind=="wing_raid" && ::World.getTime().IsDaytime)
    {
        this.goHome(g,p);
        return;
    }
    local user=::World.State.getPlayer(), distance=p.getTile().getDistanceTo(user.getTile());
    local groundWatch=h.Kind=="holy" && g.Kind=="patrol" && this.signed() && !this.D.Court.Exposed
        && (!S.Flight.isEnabled() || !S.Mounts.Enemies.isEnemyMountsEnabled());
    local patrolWatch=g.Kind=="patrol" && this.isFrontier(h.Kind);
    if ((g.Kind=="scout" || groundWatch || patrolWatch) && (!("Intel" in g) || g.Intel==null) && distance<=5 && user.getVisibilityMult()>0.0 && distance<=p.getVisionRadius()*user.getVisibilityMult())
    {
        if (h.Kind=="holy" && this.signed() && !this.D.Court.Exposed)
        {
            local companion=false;
            foreach (bro in ::World.getPlayerRoster().getAll()) if (S.isGoblinBrother(bro)) companion=true;
            foreach (r in this.D.Retinue) if (r.Source=="court") companion=true;
            if (companion)
            {
                this.D.Court.Exposed=true;
                this.notice("圣廷斥候看见了跟在战团旗帜下的地精。暗夜密约已经曝光。",g.UID);
            }
        }
        if (!groundWatch)
        {
            g.Intel <- this.takeSample();
            if (!patrolWatch && g.Intel!=null) { this.goHome(g,p); return; }
        }
    }
    if (g.Kind=="scout" || g.Kind=="patrol" || g.Kind=="border")
    {
        local origin=this.site(h);
        if (origin==null || origin.getTile().getDistanceTo(p.getTile())>this.period(this.D.Day)[8]+1) { this.goHome(g,p); return; }
        if (this.D.Day>100 || h.IsAlert)
        {
            local hostile=this.canHunt(h,g,user) && user.isAttackable() && user.isAttackableByAI() && !::World.FactionManager.getFaction(h.Owner).isAlliedWithPlayer();
            if (hostile && !(h.Kind=="court" && this.signed()) && distance<=4 && user.getVisibilityMult()>0.0 && distance<=p.getVisionRadius()*user.getVisibilityMult() && g.Chase==null && g.Kind!="border")
            {
                g.Chase={ X=p.getTile().SquareCoords.X, Y=p.getTile().SquareCoords.Y, End=this.D.Day+2 };
                this.route(p,user.getTile());
            }
            if (g.Chase!=null)
            {
                local anchor=::World.getTileSquare(g.Chase.X,g.Chase.Y);
                if (anchor.getDistanceTo(p.getTile())>=g.Limit || this.D.Day>=g.Chase.End || !hostile) this.goHome(g,p);
                else if (distance<=1 && !user.isInCombat()) ::World.State.startCombat(p.getPos());
                else if (distance<=4) this.route(p,user.getTile());
                return;
            }
        }
        if (!near) return;
        if (++g.Part>=3) { this.goHome(g,p); return; }
        local next=this.localDestination(h,g.Kind=="patrol");
        if (next==null) { this.goHome(g,p); return; }
        g.Destination=next.getID();
        if (!this.route(p,next.getTile())) this.goHome(g,p);
        return;
    }
    if (!near) return;
    if (g.Kind=="wolves" && dest.getFlags().get("IsCaravan")==true)
    {
        local key="caravan."+dest.getID();
        if (!(key in this.D.History) && !dest.isInCombat() && p.getStrength()>dest.getStrength())
        {
            g.Plunder <- dest.getStrength()>=180?16:10;
            this.D.History[key] <- { Day=this.D.Day, Party=g.UID, Value=g.Plunder };
            dest.onCombatLost();
        }
        this.goHome(g,p);
        return;
    }
    local victim=this.of(dest);
    if (victim==null && dest.getFlags().has("FH_Parent")) victim=this.getHub(dest.getFlags().get("FH_Parent"));
    this.assaultTarget(h,g,p,victim);
};
F.launchOperation <- function( h, kind, target, other=null, crisis=false )
{
    local op=this.buildOperation(h,kind,target,other,crisis);
    if (op==null) return null;
    if (op.Day<=this.D.Day) return this.launchPlan(op);
    return op;
};
F.shock <- function()
{
    this.D.Court.Dread=100;
    foreach (home in this.hubs("north")) { home.Suspended=this.D.Day+10; this.dropCampaignPlan(home); }
};
F.kingdomThreat <- function()
{
    local n=0;
    foreach(h in this.hubs()) if (h.Frozen && !this.isLocation(h) && C.isOwnedByPlayer(this.site(h))) ++n;
    return n>=2 || ("HolyFell" in this.D && this.D.HolyFell);
};
F.prepareTreasury <- function( h, target, at )
{
    if (h.Plan!=null || at<=200 || at-this.D.Day>30 || at<=this.D.Day || target==null || h.Frozen || h.Siege) return false;
    local income=0;
    if (h.Kind!="court")
        foreach (a in h.Children)
            if (a.Active) income+=this.Facilities[h.Kind][a.Index].Gold;
    local cash=this.available(h,"StrategicCrowns");
    if (cash+income*(at-this.D.Day)<8000) return false;
    if (this.template(h,"expedition",this.period(at)[3][0],0)==null) return false;
    h.Plan={ Day=at, Started=this.D.Day, Target=target.UID, Epoch=target.Epoch };
    return true;
};
F.WarExpeditionDays <- [10,12];
F.militaryDay <- function( h, d )
{
    if (this.isFrontier(h.Kind)) return this.frontierDay(h,d);
    this.rotateState(h);
    if (h.Frozen || h.Destroyed || h.Siege || h.Suspended>d || this.IsPreSim) { this.dropCampaignPlan(h); return; }
    if (h.Kind=="holy" && S.crusaderStage()>=2) return;
    local stored="f"+h.Original;
    if (stored in this.D.Rifts && this.D.Rifts[stored].Until<=d)
    {
        delete this.D.Rifts[stored];
        S.syncCrusaderAlliances();
    }
    local p=this.period(d), live="Live" in this.D.Crises && this.D.Crises.Live!="none", own=this.site(h);
    if (own==null) return;
    local target=this.nearHub(h,false,d<=100?24:999);
    if (h.Plan!=null && (d>=h.Plan.Day || h.Plan.Started+30<d || target==null || h.Plan.Target!=target.UID || h.Plan.Epoch!=target.Epoch))
        h.Plan=null;
    foreach (id,plan in clone this.D.Plans)
        if (plan.Source==h.UID && plan.Day<=d) this.launchPlan(plan);
    if (d>=h.Due.Supply && h.Kind!="court")
    {
        h.Due.Supply=d+10;
        local reroute=h.Kind=="south" && "ShortageUntil" in h && d<h.ShortageUntil;
        local mate=this.nearHub(h,true,reroute?80:50,h.Kind);
        if (mate!=null && h.State!="embargo")
        {
            local pool=h.Kind=="north"?"Armory":h.Kind=="south"?"SpiceGold":"SanctifiedArmory";
            if (h.Balance[pool]<h.Floor[pool]+24 && d>100) this.procure(h,mate,pool,6);
            else if (h.Balance[pool]>mate.Balance[pool]+40)
            {
                local cargo={}; cargo[pool]<-24;
                if (h.Kind=="north") cargo.Manpower<-16;
                if (h.Kind=="south") cargo.AlchemyPowder<-d>=60 && this.available(h,"AlchemyPowder")>=80?80:12;
                this.sendCargo(h,mate,cargo,h.Kind=="north"?"军械征兵车队":"黄金商队");
            }
        }
    }
    if (h.Kind=="north" && d>=h.Due.Crusader)
    {
        h.Due.Crusader=d+::Math.rand(14,20);
        local holy=this.getHub("holy");
        if (holy!=null && this.allied(h,holy) && !this.inRift(h.Original) && this.operating(h,0) && S.Flight.isEnabled())
            this.sendCargo(h,holy,{Armory=48,SkyAeriePool=48},"圣廷征调车队");
    }
    if (d>=h.Due.Patrol)
    {
        h.Due.Patrol=d+::Math.rand(8,12);
        local out=this.localDestination(h,true);
        if (out!=null) this.launchOperation(h,"patrol",out);
    }
    if (d>=h.Due.Scout)
    {
        h.Due.Scout=d+(h.State=="eagle_season" || h.State=="bat_season"?8:12);
        local out=this.localDestination(h);
        if (out!=null && S.Flight.isEnabled()) this.launchOperation(h,"scout",out);
    }
    if (target==null) return;
    local objective=this.site(target);
    if (d>=h.Due.Raid && d>=31 && h.Kind!="holy")
    {
        h.Due.Raid=d+::Math.rand(15,21);
        local child=null;
        foreach (a in target.Children)
        {
            if (a.Active && (child==null || a.Index==0)) child=a;
        }
        if (child!=null)
        {
            local dest=this.entity(child.ID);
            if (dest!=null)
            {
                local g=this.launchOperation(h,"raid",dest);
                if (g!=null && "Facility" in g) g.Facility=child.UID;
            }
        }
    }
    if (d>=61 && live && d<=100 && d>=h.Due.Relief && (this.isCrisis("greenskins") || this.isCrisis("holy")))
    {
        h.Due.Relief=d+24;
        this.launchOperation(h,"expedition",objective,null,true);
    }
    if (d<=100) return;
    if (h.Kind=="holy" && this.D.Court.Exposed && d>=h.Due.Raid)
    {
        h.Due.Raid=d+22;
        local court=this.getHub("court");
        if (this.freshHome(court) && this.signed())
        {
            local count=court.Children.len(), offset="LastPurgeNest" in h?h.LastPurgeNest+1:0;
            for (local ix=0;ix<count;++ix)
            {
                local idx=(ix+offset)%count, child=court.Children[idx], loc=this.entity(child.ID);
                if (!child.Active || loc==null || loc.isInCombat()) continue;
                local busy=false;
                foreach (group in this.D.Parties)
                    if (group.Kind=="purge" && group.Target==child.ID && group.State!="returning" && !group.Recall) {busy=true;break;}
                if (busy) continue;
                local op=this.launchOperation(h,"purge",loc);
                if (op!=null) {h.LastPurgeNest <- idx;break;}
            }
        }
    }
    if (d>=h.Due.Coalition && S.isActive() && this.kingdomThreat())
    {
        h.Due.Coalition=d+27;
        local other=this.nearHub(h,true,30);
        if (other!=null && !this.isLocation(h)) this.launchOperation(h,"joint",objective,other,live);
    }
    local kind=h.Kind=="court" && (this.isCrisis("greenskins") || d>=151) ? "tide" : "expedition";
    local war=kind=="expedition" && (this.isCrisis("noble") || this.isCrisis("holy"));
    // Shorten an outstanding peacetime timer once. Never postpone a nearer departure.
    if (war && h.Due.Expedition>d+this.WarExpeditionDays[1])
    {
        h.Due.Expedition=d+::Math.rand(this.WarExpeditionDays[0],this.WarExpeditionDays[1]);
        h.Plan=null;
    }
    if (d>=h.Due.Expedition)
    {
        h.Due.Expedition=d+(war ? ::Math.rand(this.WarExpeditionDays[0],this.WarExpeditionDays[1]) : ::Math.rand(25,34));
        local plan=this.launchOperation(h,kind,objective,null,live);
        if (plan==null) h.Due.Expedition=d+7;
    }
    else if (h.Due.Expedition<=d+30 && h.Due.Expedition>200 && h.Plan==null)
        this.prepareTreasury(h,target,h.Due.Expedition);
};
F.Hooks.Day.push(@(h,d) F.militaryDay(h,d));
F.Hooks.Hour.push(function()
{
    if (::World.getTime().IsDaytime || F.D.Day<45 || !S.Flight.isEnabled()) return;
    local h=F.getHub("court");
    if (h==null || h.Frozen || h.Destroyed || F.D.Day<h.Due.Recon || !F.operating(h,0)) return;
    h.Due.Recon=F.D.Day+(h.State=="bat_season" || F.isCrisis("holy")?10:15);
    local target=F.nearHub(h,false,F.D.Day<=100?24:60,"north");
    if (target==null) return;
    foreach (a in target.Children)
    {
        if (!a.Active || a.Index!=0) continue;
        local g=F.launchOperation(h,"wing_raid",F.entity(a.ID));
        if (g!=null && "Facility" in g) g.Facility=a.UID;
        break;
    }
});
