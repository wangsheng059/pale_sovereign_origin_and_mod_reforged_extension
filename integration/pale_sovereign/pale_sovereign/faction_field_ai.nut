// World decisions keep the destination and the paid roster on the original order.
// Only primitive data is stored on parties. World entities stay in the hourly snapshot.
local S=::PaleSovereign,F=S.FH;
F.Doctrine <- {
    north=[1.15,0.75,8],south=[1.25,0.85,6],holy=[1.05,0.65,10],court=[1.30,0.90,6],
    barbarian=[1.00,0.65,12],orc_bloodfang=[0.90,0.55,10],orc_mirefang=[1.10,0.75,12],
    orc_skullsplitter=[0.95,0.55,14],undead=[1.00,0.50,8]
};
F.fieldHour <- function(){return this.D.Day*24+::World.getTime().Hours;};
F.frontPhase <- function()
{
    if (!this.on("CrisisLink") || !("Live" in this.D.Crises) || this.D.Crises.Live=="none") return -1;
    local pct=::World.FactionManager.getGreaterEvil().Strength*100.0/::Math.maxf(1.0,::Const.Factions.GreaterEvilStartStrength);
    return pct>75?0:pct>50?1:pct>25?2:3;
};
F.invader <- function(h)
{
    local k=h.Kind;
    return this.isCrisis("greenskins") && (k=="court" || this.isTribe(k)) || this.isCrisis(k)
        || this.isCrisis("holy") && k=="south" || this.isCrisis("noble") && h.Kind=="north" && h.Order%2==1;
};
F.strategicChild <- function(h,v)
{
    local best=null, high=-1, k=h.Kind;
    foreach (a in v.Children)
    {
        if (!a.Active || this.entity(a.ID)==null) continue;
        local score=4, role=this.Facilities[v.Kind][a.Index].Role;
        if (role.find("armory")!=null || role.find("levy")!=null || role.find("barrack")!=null) score+=5;
        if (k=="south" || k=="court" || k=="orc_mirefang") score+=this.Facilities[v.Kind][a.Index].Gold>0?5:0;
        if ((k=="holy" || k=="barbarian") && a.Index==0) score+=6;
        foreach (p in this.D.Parties) if (p.Destination==a.ID && p.State!="returning") score-=5;
        if (score>high) {best=a;high=score;}
    }
    return best;
};
F.strategicTarget <- function(h,limit=999,only="")
{
    local origin=this.site(h), best=null, high=-999.0, phase=this.frontPhase(), k=h.Kind;
    if (origin==null) return null;
    local nearby=[], ready=this.battleList(h), strength=0.0;
    foreach (u in ready) strength+=this.measureUnit(u);
    foreach (v in this.hubs())
    {
        if (h==v || only!="" && v.Kind!=only || !this.enemyHub(h,v)) continue;
        local place=this.site(v);
        if (place==null || place.isInCombat()) continue;
        local distance=origin.getTile().getDistanceTo(place.getTile());
        if (distance<=limit) nearby.push({Home=v,Place=place,Range=distance});
    }
    nearby.sort(@(a,b) a.Range<=>b.Range);
    local considered=0;
    foreach (row in nearby)
    {
        local v=row.Home, tile=row.Place.getTile(), travel=this.wildDistance(origin.getTile(),tile);
        if (travel==null) continue;
        if (++considered>6) break;
        local env=this.environment(tile), foes=this.powerScan(this.battleList(v),env,true), allies=this.powerScan(ready,env,false);
        local hunger=v.CutOffSince>0?this.D.Day-v.CutOffSince:0;
        local defense=this.powerScore(foes,allies,env,this.wallFactor(v),hunger,100);
        local attack=this.powerScore(allies,foes,env,1.0,0,100);
        local chance=attack/::Math.maxf(1.0,attack+defense), broken=0, value=0.35, aid=0.0, bias=0.0;
        foreach (a in v.Children)
            if (!a.Active) ++broken;
            else if (this.Facilities[v.Kind][a.Index].Gold>0) value+=0.20;
        foreach (g in this.D.Parties)
        {
            if (g.State=="returning" || g.Cargo!="") continue;
            local side=this.getHub(g.Source);
            if (side==null || !this.allied(h,side)) continue;
            if (g.Target==v.ID) aid=g.Kind=="raid"?1.0:-0.6;
            else foreach (a in v.Children) if (g.Target==a.ID) aid=1.0;
        }
        if (k=="holy" && (v.Kind=="undead" || v.Kind=="court") || k=="barbarian" && v.Kind=="north" ||
            k=="north" && v.Frozen || k=="south" && value>0.5 || k=="undead" && v.Kind=="north" ||
            k=="orc_bloodfang" && defense>strength || k=="orc_skullsplitter" && broken>0 ||
            (k=="court" || k=="orc_mirefang") && (env.Ground=="swamp" || env.Ground=="forest")) bias=1.0;
        local weak=::Math.minf(1.0,(broken+0.0)/::Math.max(1,v.Children.len())+(hunger>0?0.4:0));
        local score=30*chance+20*::Math.minf(1.0,value)+15*24.0/(24+travel)+15*weak+10*aid+10*bias;
        if (phase==2 || phase==3 && !this.invader(h)) score+=8*weak;
        if (phase==3 && this.invader(h)) score-=travel*0.35;
        if ("LastBattle" in v && v.LastBattle>0 && this.D.Day-v.LastBattle<5) score-=9;
        if (score>high) {high=score;best=v;}
    }
    return best;
};
F.bindRaid <- function(plan,dest)
{
    if (plan.Kind!="raid" && plan.Kind!="wing_raid") return;
    local f=dest.getFlags(), h=this.getHub(f.get("FH_Parent"));
    if (h==null || !f.has("FH_FacilityUID")) return;
    local a=this.findChild(h,f.get("FH_FacilityUID"));
    if (a!=null) plan.Aim <- {Home=h.UID,Epoch=h.Epoch,Owner=h.Owner,Ref=a.UID,Damage=a.Damage,ID=a.ID};
};
F.checkRaid <- function(h,obj,active)
{
    if (!("Aim" in obj)) return true;
    local r=obj.Aim,v=this.getHub(r.Home);
    if (v==null || v.Destroyed || v.Epoch!=r.Epoch || v.Owner!=r.Owner || !this.enemyHub(h,v)) return false;
    local a=this.findChild(v,r.Ref);
    if (a!=null && a.Active && a.Damage==r.Damage && a.ID==r.ID && this.entity(r.ID)!=null) return true;
    if ("Treaty" in obj || "RaidSlot" in obj || "FrontTask" in obj || "SpecialOrder" in obj ||
        obj.Kind!="raid" || this.locked(obj.UID) || active && this.fieldBound(obj)) return false;
    a=this.strategicChild(h,v);
    if (a==null || a.UID==r.Ref) return false;
    local dest=this.entity(a.ID);
    if (active && !this.route(this.entity(obj.ID),dest.getTile(),obj)) return false;
    obj.Target=a.ID;
    if (active) {obj.Destination=a.ID;obj.Facility=a.UID;}
    else obj.TargetEpoch=dest.getFlags().getAsInt("FH_Epoch");
    this.bindRaid(obj,dest);
    return true;
};
F.fieldBound <- function(g)
{
    if (this.locked(g.UID) || g.Cargo!="" && this.locked(g.Cargo) || "Guide" in g || "NorthEscort" in g ||
        "Treaty" in g || "Lamp" in g || "PurgeNest" in g || "Rescue" in g || "Native" in g || "SignetRun" in g) return true;
    local p=this.entity(g.ID);
    if (p==null) return true;
    local focus=p.getFlags().get("FH_Focus");
    return typeof focus=="string" && focus!="" && focus.find("winter.")!=0 || p.getFlags().get("IsContractParty")==true || p.getFlags().get("IsQuestParty")==true;
};
F.fieldSeen <- function(p,t,limit)
{
    local vis=t.getVisibilityMult(), d=p.getTile().getDistanceTo(t.getTile());
    return vis>0 && d<=limit && d<=p.getVisionRadius()*vis;
};
F.fieldStep <- function(p,goal,away=false,range=2)
{
    local tile=p.getTile(), high=-9999, best=null, coords=tile.SquareCoords;
    for (local i=0;i<14;++i)
    {
        local x=coords.X+::Math.rand(-range,range), y=coords.Y+::Math.rand(-range,range);
        if (!::World.isValidTileSquare(x,y)) continue;
        local t=::World.getTileSquare(x,y);
        if (!this.land(t) || t.ID==tile.ID || t.getDistanceTo(tile)>range) continue;
        local d=t.getDistanceTo(goal), score=away?d:-d;
        if (score>high) {best=t;high=score;}
    }
    return best;
};
F.trackCompany <- function(h,g,p,user,hunt)
{
    local now=this.fieldHour(), doc=this.Doctrine[h.Kind], here=p.getTile(), distance=here.getDistanceTo(user.getTile());
    local legal=!::World.FactionManager.getFaction(h.Owner).isAlliedWithPlayer()
        && !(h.Kind=="court" && this.signed()) && this.canHunt(h,g,user);
    local seen=legal && user.isAttackable() && user.isAttackableByAI() && this.fieldSeen(p,user,hunt?10:4);
    if (g.Chase!=null && !("Until" in g.Chase)) g.Chase=null;
    if (g.Chase==null)
    {
        if (!hunt && (!seen || p.getStrength()<user.getStrength()*doc[0])) return false;
        if (!legal) {this.goHome(g,p);return true;}
        local at=hunt && "HuntFrom" in g?g.HuntFrom:here.SquareCoords;
        g.Chase={X=here.SquareCoords.X,Y=here.SquareCoords.Y,LastX=at.X,LastY=at.Y,Next=0,
            Until=now+(hunt?::Math.rand(8,12)*24:48),Radius=hunt?::Math.rand(6,10):3};
    }
    local c=g.Chase, anchor=::World.getTileSquare(c.X,c.Y);
    if (!legal || now>=c.Until || !hunt && here.getDistanceTo(anchor)>=doc[2])
    {g.Chase=null;this.goHome(g,p);return true;}
    if (seen)
    {
        if (!hunt && p.getStrength()<doc[1]*user.getStrength()) {g.Chase=null;this.goHome(g,p);return true;}
        c.LastX=user.getTile().SquareCoords.X;c.LastY=user.getTile().SquareCoords.Y;
        c.Next=now+1;
        if (distance<=1 && !user.isInCombat()) ::World.State.startCombat(p.getPos());
        else this.route(p,user.getTile());
        return true;
    }
    if (now>=c.Next)
    {
        local t=::World.getTileSquare(c.LastX,c.LastY);
        if (here.getDistanceTo(t)<=c.Radius)
        {
            for (local i=0;i<12;++i)
            {
                local x=c.LastX+::Math.rand(-c.Radius,c.Radius), y=c.LastY+::Math.rand(-c.Radius,c.Radius);
                if (!::World.isValidTileSquare(x,y)) continue;
                local check=::World.getTileSquare(x,y);
                if (this.land(check) && t.getDistanceTo(check)<=c.Radius) {t=check;break;}
            }
        }
        this.route(p,t);
        c.Next=now+4;
    }
    return true;
};
F.fieldSnapshot <- function(hour)
{
    local rows=[];
    foreach (g in this.D.Parties)
    {
        if (g.State=="closing" || g.Recall || !(g.Kind=="patrol" || g.Kind=="scout" || g.Kind=="expedition" ||
            g.Kind=="joint" || g.Kind=="tide" || g.Kind=="raid" || g.Kind=="supply" || g.Kind=="engineers" || g.Kind=="nest")) continue;
        local h=this.getHub(g.Source), p=this.entity(g.ID);
        if (h==null || h.Frozen || h.Destroyed || h.Epoch!=g.Epoch || !(h.Kind in this.Doctrine) || p==null || p.isInCombat() ||
            g.State!="outbound" || p.getFlags().get("FH_Group")!=g.UID || p.getFaction()!=h.Owner || this.fieldBound(g)) continue;
        rows.push({G=g,H=h,P=p,Tile=p.getTile(),Civil=g.Cargo!="" || g.Kind=="engineers"});
    }
    this.Nearby <- rows;
    this.FieldTime <- hour;
};
F.fieldResume <- function(g,p)
{
    if (!("Detour" in g)) return;
    delete g.Detour;
    local dest=this.entity(g.Destination);
    if (dest!=null && !p.isInCombat()) this.route(p,dest.getTile(),g);
};
F.fieldMove <- function(g,p,tile,now)
{
    if (!("Detour" in g)) g.Detour <- {X=p.getTile().SquareCoords.X,Y=p.getTile().SquareCoords.Y,End=now+12};
    if (tile!=null) this.route(p,tile);
    else {p.getController().clearOrders();p.setPath(null);}
    g.LastMove=this.D.Day;
    g.LastProgress <- now;
};
F.fieldAid <- function(h,g,p,enemy,now,fort)
{
    if (!(g.UID in this.D.Parties) || !(enemy.UID in this.D.Parties) || "CallAfter" in enemy && now<enemy.CallAfter) return;
    p=this.entity(g.ID);
    if (p==null || p.isInCombat()) return;
    local picks=[];
    foreach (r in this.Nearby)
    {
        local u=r.G;
        if (u==g || u.Kind!="patrol" || u.Chase!=null || "Aid" in u || "Detour" in u || r.Civil ||
            !(u.UID in this.D.Parties) || u.State!="outbound" || !this.allied(h,r.H) || this.retreatThreshold(u)) continue;
        local d=r.Tile.getDistanceTo(p.getTile());
        if (d<=(fort?15:10)) picks.push([d,u]);
    }
    if (!picks.len()) return;
    picks.sort(@(a,b) a[0]<=>b[0]);
    local pos=p.getTile().SquareCoords;
    for (local i=0;i<::Math.min(2,picks.len());++i)
        picks[i][1].Aid <- {Call=g.UID,Enemy=enemy.UID,X=pos.X,Y=pos.Y,End=now+12};
    enemy.CallAfter <- now+24;
};
F.fieldClash <- function(h,g,p,r,now)
{
    local other=r.G, stamp="field."+g.UID+"."+other.UID+"."+now;
    // A previous clash may already have deleted the engine entity. Validate the
    // receipt and group identity before calling any native party method.
    if (stamp in this.D.History || !(g.UID in this.D.Parties) || !(other.UID in this.D.Parties) ||
        this.D.Parties[g.UID]!=g || this.D.Parties[other.UID]!=other || this.Active!=null || this.D.Encounter!=null ||
        "FoughtUntil" in g && g.FoughtUntil>now || "FoughtUntil" in other && other.FoughtUntil>now) return false;
    p=this.entity(g.ID);
    local q=this.entity(other.ID);
    if (p==null || q==null || p.isInCombat() || q.isInCombat() || p.getTile().getDistanceTo(q.getTile())>1 ||
        !this.enemyHub(h,r.H) || this.fieldBound(g) || this.fieldBound(other)) return false;
    local all=[g], line=clone g.Members;
    foreach (a in this.Nearby)
    {
        local u=a.G;
        if (!("Aid" in u) || u.Aid.Call!=g.UID || u.Aid.Enemy!=other.UID || u.Aid.End<=now || !(u.UID in this.D.Parties)
            || u.State!="outbound" || this.entity(u.ID)==null || a.P.isInCombat() || a.Tile.getDistanceTo(r.Tile)>1 || !this.allied(h,a.H) || !this.enemyHub(a.H,r.H)) continue;
        all.push(u);line.extend(u.Members);
        if (all.len()==3) break;
    }
    local outcome=this.offscreen(stamp,line,other.Members,this.environment(r.Tile));
    if (!this.commitLoss(outcome,line,other.Members)) return false;
    all.push(other);
    foreach (side in all)
    {
        local home=this.getHub(side.Source), unit=this.entity(side.ID), won=side==other?!outcome.AttackerWins:outcome.AttackerWins;
        side.FoughtUntil <- now+12;
        if ("Aid" in side) delete side.Aid;
        foreach (u in side.Members) if (!u.Alive && u.Boss && u.Role in this.FrontierLeaders) this.frontBossLost(home,u,stamp);
        if (unit==null || side.Members.filter(@(_,u) u.Alive).len()==0)
        {
            this.winterLoss(side,"field");
            this.partyLost(side,false);
            continue;
        }
        this.writeTroops(side,unit);
        this.fieldResume(side,unit);
        if (side.Cargo!="")
        {
            if (!won) this.resolveShipment(this.D.Shipments[side.Cargo],"returning");
        }
        else if (side.Kind=="engineers")
        {
            if (!won) this.partyLost(side,false);
        }
        else if (!won || this.retreatThreshold(side)) this.goHome(side,unit);
    }
    return true;
};
F.fieldTactics <- function(h,g,p,dest)
{
    if (!(g.UID in this.D.Parties) || this.D.Parties[g.UID]!=g || this.entity(g.ID)==null) return false;
    local now=this.FieldTime;
    if (g.State!="outbound" || g.Recall || g.Chase!=null || !(h.Kind in this.Doctrine) || this.fieldBound(g) ||
        g.Mission=="revenge" || g.Mission=="challenge" || "FoughtUntil" in g && now<g.FoughtUntil) return false;
    local own=null;
    foreach (r in this.Nearby) if (r.G==g) {own=r;break;}
    if (own==null || this.retreatThreshold(g) && !own.Civil) return false;
    local doc=this.Doctrine[h.Kind], here=own.Tile, fort=this.site(h), phase=this.frontPhase(), assault=this.invader(h);
    if ("Detour" in g)
    {
        local det=g.Detour;
        if (now>=det.End || ::World.getTileSquare(det.X,det.Y).getDistanceTo(here)>=::Math.min(doc[2],g.Kind=="patrol"?12:4))
        {
            this.fieldResume(g,p);g.FoughtUntil <- now+6;
            if ("Aid" in g) delete g.Aid;
            return true;
        }
    }
    if ("Aid" in g && (now>=g.Aid.End || !(g.Aid.Call in this.D.Parties) || !(g.Aid.Enemy in this.D.Parties))) delete g.Aid;
    if (!("Detour" in g) && !("Aid" in g) && (now+g.ID)%3!=0) return false;
    if (("Detour" in g || "Aid" in g) && "Review" in g && now<g.Review) return true;
    g.Review <- now+3;
    local best=null, bestScore=-999, guard=null, high=-1, defense=fort!=null && here.getDistanceTo(fort.getTile())<=6;
    foreach (r in this.Nearby)
    {
        local u=r.G;
        if (u==g || !(u.UID in this.D.Parties) || u.State!="outbound" || u.Recall || this.entity(u.ID)==null || r.P.isInCombat() ||
            "FoughtUntil" in u && u.FoughtUntil>now) continue;
        local d=here.getDistanceTo(r.Tile);
        if (d>15) continue;
        if (this.allied(h,r.H))
        {
            if (g.Kind!="patrol" || !r.Civil || d>10 || "Aid" in g) continue;
            local weight=(u.Kind=="engineers"?14:10)+(h.Kind=="south"?6:0)+(phase==0 && !assault?4:0)-d;
            if (weight>high) {guard=r;high=weight;}
            continue;
        }
        if (!this.enemyHub(h,r.H) || !this.fieldSeen(p,r.P,g.Kind=="patrol"?9:6) ||
            !r.P.isAttackableByAI() || own.Civil && r.Civil) continue;
        local score=20-d*2+(r.Civil?4:0);
        if (defense || fort!=null && u.Destination==fort.getID()) score+=10;
        if (h.Kind=="holy" && r.H.Kind=="undead" || h.Kind=="orc_bloodfang" && !r.Civil ||
            (h.Kind=="court" || h.Kind=="orc_mirefang" || h.Kind=="barbarian") && r.Civil ||
            h.Kind=="orc_skullsplitter" && u.Members.len()<u.OriginSize) score+=8;
        if (r.Civil && u.Cargo in this.D.Shipments)
            foreach (item in this.D.Shipments[u.Cargo].Items) score+=::Math.min(6,item.Amount/12);
        if ("Aid" in g && g.Aid.Enemy==u.UID) score+=24;
        if (score>bestScore) {bestScore=score;best=r;}
    }
    if (best!=null)
    {
        local env=this.environment(best.Tile), a=this.powerScan(g.Members,env,false), b=this.powerScan(best.G.Members,env,true);
        local ratio=this.powerScore(a,b,env,1.0,0,100)/::Math.maxf(1.0,this.powerScore(b,a,env,1.0,0,100));
        local threshold=doc[0]+(phase==3 && assault?0.15:phase==1 && assault || phase>=2 && !assault?-0.10:0.0);
        if (ratio<1.20 && !("Aid" in g)) this.fieldAid(h,g,p,best.G,now,defense);
        if (own.Civil || ratio<doc[1] && !("Aid" in g))
        {
            local escape=this.fieldStep(p,best.Tile,true,3);
            if (escape!=null) {this.fieldMove(g,p,escape,now);return true;}
        }
        else if (ratio>=1.50 || ratio>=threshold || ratio>=0.95 && (defense || bestScore>=24) || "Aid" in g)
        {
            if (here.getDistanceTo(best.Tile)<=1) return this.fieldClash(h,g,p,best,now);
            if (ratio<1.50 && g.Kind!="patrol" && g.Kind!="scout" && here.getDistanceTo(best.Tile)>3) return false;
            this.fieldMove(g,p,best.Tile,now);
            return true;
        }
        else if ("CallAfter" in best.G && now<best.G.CallAfter-12)
        {this.fieldMove(g,p,null,now);return true;}
    }
    if ("Aid" in g)
    {
        local t=::World.getTileSquare(g.Aid.X,g.Aid.Y);
        this.fieldMove(g,p,here.getDistanceTo(t)<=1?null:t,now);
        return true;
    }
    if (guard!=null && high>0)
    {
        this.fieldMove(g,p,here.getDistanceTo(guard.Tile)>1?guard.Tile:null,now);
        return true;
    }
    this.fieldResume(g,p);
    return false;
};
F.pressureSupply <- function(h,d)
{
    if (d<=100 || h.Frozen || h.Siege || h.Destroyed || d<h.LastPurchase+10 ||
        !(h.CutOffSince>0 || h.Due.Expedition<=d+5)) return;
    local pool=h.Kind=="south"?"SpiceGold":h.Kind=="holy"?"SanctifiedArmory":h.Kind=="north"?"Armory":"";
    if (pool=="" || this.available(h,pool)>=48) return;
    local key=h.Kind=="holy"?"Armory":pool;
    local best=null, amount=0;
    foreach (v in this.hubs())
    {
        if (v==h || !(key in v.Balance) || !this.allied(h,v) || this.available(v,key)<=amount ||
            this.site(h)==null || this.site(v)==null || this.site(h).getTile().getDistanceTo(this.site(v).getTile())>65) continue;
        amount=this.available(v,key);best=v;
    }
    if (best!=null) this.procure(h,best,key,6);
};
F.Hooks.Day.push(@(h,d) F.pressureSupply(h,d));

// Change the next legal sortie once per quarter of the live crisis. All actual
// dispatches still pass the normal quota, supply, siege and warning checks.
F.stageOrders <- function(h,d)
{
    if (this.IsPreSim || h.Frozen || h.Destroyed || h.Siege || h.Suspended>d || !(h.Kind in this.Doctrine)) return;
    local phase=this.frontPhase();
    if (phase<0) return;
    local key=this.D.Crises.Epoch+"."+phase;
    if ("StageOrders" in h && h.StageOrders==key) return;
    h.StageOrders <- key;
    local attack=this.invader(h), due=h.Due;
    if (phase==0)
    {
        if (attack) due.Raid=::Math.min(due.Raid,d+1+h.Order%3);
        else due.Patrol=::Math.min(due.Patrol,d+1);
        if ("Scout" in due) due.Scout=::Math.min(due.Scout,d+1);
        if (!attack) due.Supply=::Math.min(due.Supply,d+1);
    }
    else if (phase==1 || phase==2)
    {
        if (attack && phase==1 || !attack && phase==2)
        {
            due.Expedition=::Math.min(due.Expedition,d+2+h.Order%3);
            if (this.isFrontier(h.Kind)) due.Raid=::Math.min(due.Raid,due.Expedition);
        }
        else due.Patrol=::Math.min(due.Patrol,d+2);
    }
    else if (attack)
    {
        due.Patrol=::Math.min(due.Patrol,d+1);
        foreach (g in this.D.Parties)
            if (g.Source==h.UID && g.Kind=="patrol" && g.State=="outbound" && !this.fieldBound(g) && !("FrontTask" in g)) g.Recall=true;
    }
    else due.Raid=::Math.min(due.Raid,d+1+h.Order%2);
};
