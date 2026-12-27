local S=::PaleSovereign,F=S.FH;
F.BidMothers <- ["contract.raid_caravan","contract.escort_caravan","contract.escort_envoy","contract.siege_fortification"];
F.bidScene <- function( m )
{
    if (m==null || !this.on("CrisisLink") || !m.isActive() || m.getActiveState()==null || m.getActiveState().ID.find("Running")!=0 ||
        m.getDifficultyMult()<0.9 || this.Active!=null || this.D.Encounter!=null) return null;
    local j=this.jobActive(), p=null, bidder=0, flexible=true, fm=::World.FactionManager;
    if (j!=null)
    {
        if (this.nativeJob(j)!=m || j.Battle!="" || j.Progress>0 || ["G3","C3","C4","C6","C7","C8"].find(j.Key)==null ||
            j.Skulls<2 || this.jobState(j,this.D.Events[j.Link])!="") return null;
        local v=this.D.Events[j.Link];
        p=this.entity(v.Target);
        if (j.Key=="C3") bidder=v.RivalOwner;
        else if (j.Key=="G3") bidder=this.holyAlive()?this.getHub("holy").Owner:0;
        else bidder=v.TargetFaction;
        flexible=j.Key!="C6" && j.Key!="C8" && j.Key!="G3";
    }
    else
    {
        if (this.BidMothers.find(m.getType())==null) return null;
        switch (m.getType())
        {
            case "contract.raid_caravan": p=m.m.Target;break;
            case "contract.escort_caravan": p=m.m.Caravan;break;
            case "contract.escort_envoy": p=m.m.Destination;flexible=false;break;
            case "contract.siege_fortification":
                p=m.getOrigin();flexible=false;
                if (p!=null && !::MSU.isNull(p) && (S.isCastle(p) || p.getFlags().has("FH_Defense"))) return null;
                break;
        }
        if (p==null || ::MSU.isNull(p) || !p.isAlive()) return null;
        if (p instanceof ::WeakTableRef) p=p.get();
        bidder=p.getFaction();
        if (bidder==m.getFaction() || fm.isAllied(bidder,m.getFaction()))
        {
            bidder=0;
            foreach (fac in fm.getFactions())
            {
                if (fac==null || ::MSU.isNull(fac) || fac.getID()<=2 || fm.isAllied(fac.getID(),m.getFaction())) continue;
                foreach (group in fac.getUnits())
                {
                    if (group!=null && !::MSU.isNull(group) && group.isAlive() && group.getTile().getDistanceTo(p.getTile())<=6)
                    { bidder=fac.getID(); break; }
                }
                if (bidder!=0) break;
            }
        }
    }
    if (p==null || bidder<=2 || bidder==m.getFaction() || fm.isAllied(bidder,m.getFaction()) || this.travelDist(p)>4 ||
        p.isParty() && p.isInCombat()) return null;
    return { Target=p, Bidder=bidder, Flexible=flexible, Job=j };
};
F.offerBid <- function( m, snapshot )
{
    if (snapshot==null || m.m.Flags.has("FH_Bid") || m.m.Flags.has("FH_BidRoll")) return false;
    local r=::Math.rand(1,100);
    m.m.Flags.set("FH_BidRoll",r);
    if (r>25) return false;
    local v=this.link("C10",null,null,snapshot.Target);
    v.UID=this.next("bid"); v.Seed=r;v.Person=m.getID();
    v.Employer <- m.getFaction();
    v.OtherFaction=snapshot.Bidder;
    v.Flexible <- snapshot.Flexible;
    v.Ambush <- false; v.Honor <- false; v.Fought <- false;
    v.Combat <- ""; v.PaidOut <- false;v.Closed <- false;
    this.D.Events[v.UID] <- v;
    m.m.Flags.set("FH_Bid",v.UID);
    if (snapshot.Job!=null)
    {
        snapshot.Job.Bid=v.UID;
        v.Job=snapshot.Job.UID;
    }
    return true;
};
F.bidOf <- function( m )
{
    if (!this.Enabled || m==null || !m.m.Flags.has("FH_Bid")) return null;
    local id=m.m.Flags.get("FH_Bid");
    if (!(id in this.D.Events)) return null;
    local v=this.D.Events[id];
    if (v.Closed || v.Person!=m.getID() || v.Employer!=m.getFaction()) return null;
    return v;
};
F.validBid <- function( v )
{
    local m=::World.Contracts.getActiveContract();
    if (v==null || this.bidOf(m)!=v || v.Claimed || !this.sameEnemy(v)) return false;
    local s=this.bidScene(m);
    return s!=null && s.Target.getID()==v.Target && !::World.FactionManager.isAllied(v.OtherFaction,v.Employer);
};
F.biddingLink <- function()
{
    local v=this.bidOf(::World.Contracts.getActiveContract());
    return this.validBid(v)?v:null;
};
F.askBid <- function( j=null, task=null )
{
    local m=::World.Contracts.getActiveContract();
    if (m==null) return false;
    if (!m.m.Flags.has("FH_BidRoll") && !this.offerBid(m,this.bidScene(m))) return false;
    return this.biddingLink()!=null && this.triggerEvent("C10");
};
F.bidBlock <- function( v,choice )
{
    if (choice!=2) return "";
    if (!S.isActive() || !this.signed() || !v.Flexible) return "hidden";
    local p=this.entity(v.Target);
    return p==null || this.altTerrain(p.getTile())==null?"hidden":"";
};
F.bidChoice <- function( v,choice )
{
    if (!this.validBid(v) || this.bidBlock(v,choice)!="") return this.storyGone("C10");
    local m=::World.Contracts.getActiveContract(),j=this.jobActive();
    v.Claimed=true;
    if (choice==1)
    {
        v.Closed=true;
        if (j!=null) this.closeAgreement(j,"betray",0,-20,false,1800);
        else
        {
            local f=::World.FactionManager.getFaction(v.Employer), old=f.getPlayerRelation();
            ::World.Contracts.removeContract(m);
            if (::World.Contracts.getActiveContract()!=null) return this.storyGone("C10");
            local gap=f.getPlayerRelation()-(old-20);
            if (gap>0) this.relate(v.Employer,-gap,"背弃合同");
            ::World.Assets.addMoney(1800);
        }
        v.PaidOut=true;
        return "一千八百克朗收进钱箱，原合同已判败。";
    }
    if (choice==0)
    {
        v.Honor=true;
        this.addMood(1.0,"守住战团的信誉");
        if (j!=null)
        {
            j.Honor=true;
            this.tagAgreement(m,j);
            ::World.Contracts.updateActiveContract();
        }
        return "活人弟兄的士气振作起来。履约后额外增加 6 点关系，酬劳提高 15%。";
    }
    local t=this.altTerrain(this.entity(v.Target).getTile());
    v.AtX <- t.SquareCoords.X;
    v.AtY <- t.SquareCoords.Y;
    v.Ambush=true;
    if (j!=null) {j.Ambush=true; j.AtX <- v.AtX; j.AtY <- v.AtY;}
    return "斥候已引敌进入林沼。胜后另得 800 克朗和 10 点防腐尸骸。";
};
F.nativeBidEnd <- function( m,failed )
{
    local v=this.bidOf(m);
    if (v==null) return;
    v.Closed=true;
    if (v.Job!="" || failed || !v.Honor || v.PaidOut) return;
    local paid=m.m.Payment.getInAdvance()+m.m.Payment.getOnCompletion();
    if (m.m.Flags.has("HeadsCollected")) paid+=m.m.Payment.getPerCount()*m.m.Flags.getAsInt("HeadsCollected");
    local bonus=::Math.round(paid*0.15);
    v.PaidOut=true;
    if (bonus>0) ::World.Assets.addMoney(bonus);
    this.relate(v.Employer,6,"守约拒贿");
    this.notice("履约加付 "+bonus+" 克朗，雇主关系提高 6 点。",v.UID);
};
F.bidTerrain <- function( props )
{
    if (props==null || !this.Enabled || !this.on("CrisisLink") || this.D.Encounter!=null || props.LocationTemplate!=null ||
        props.IsAttackingLocation || this.Active!=null || props.IsArenaMode) return;
    local v=this.bidOf(::World.Contracts.getActiveContract());
    if (v==null || !v.Ambush || v.Fought || v.Job!="" || !this.sameEnemy(v)) return;
    local found=false;
    foreach (p in props.Parties) if (p!=null && !::MSU.isNull(p) && p.getID()==v.Target) found=true;
    if (!found) return;
    local t=::World.getTileSquare(v.AtX,v.AtY);
    if (!this.land(t) || !this.forest(t) || t.getDistanceTo(this.entity(v.Target).getTile())>2) return;
    props.Tile=t;
    props.TerrainTemplate=::Const.World.TerrainTacticalTemplate[t.TacticalType];
    props.FH_Bid <- v.UID;
};
F.bonusSpoils <- function()
{
    if (!this.Enabled || !::Tactical.isActive() || ::Tactical.State==null) return false;
    local p=::Tactical.State.getStrategicProperties();
    return p!=null && "FH_Bid" in p;
};
S.Mod.hook("scripts/contracts/contract_manager",function(q)
{
    q.finishActiveContract = @(__original) function( failed=false )
    {
        if (F.Enabled) F.nativeBidEnd(this.getActiveContract(),failed);
        return __original(failed);
    };
});
S.Mod.hook("scripts/states/world_state",function(q)
{
    q.getLocalCombatProperties = @(__original) function(pos,ignore=false)
    {
        local p=__original(pos,ignore);
        F.bidTerrain(p);
        return p;
    };
});
S.Mod.hook("scripts/states/tactical_state",function(q)
{
    q.onBattleEnded = @(__original) function(...)
    {
        if (F.Enabled)
        {
            local p=this.getStrategicProperties();
            if (p!=null && "FH_Bid" in p && p.FH_Bid in F.D.Events)
            {
                local v=F.D.Events[p.FH_Bid], r=::Tactical.Entities.getCombatResult();
                v.Fought=true;
                if (v.Job=="" && !v.Closed && !v.PaidOut && (r==::Const.Tactical.CombatResult.EnemyDestroyed || r==::Const.Tactical.CombatResult.EnemyRetreated))
                {
                    v.PaidOut=true;
                    ::World.Assets.addMoney(800);
                    S.changeReserve(10);
                }
            }
        }
        local args=[this]; args.extend(vargv);
        return __original.acall(args);
    };
});
foreach (script in ["weapons/weapon","helmets/helmet"])
S.Mod.hook("scripts/items/"+script,function(q)
{
    q.isDroppedAsLoot = @(__original) function()
    {
        if (__original()) return true;
        if (!F.bonusSpoils() || !this.m.IsDroppedAsLoot || this.m.LastEquippedByFaction<=2 ||
            this.isItemType(::Const.Items.ItemType.Named) || this.isItemType(::Const.Items.ItemType.Legendary)) return false;
        if (this.isItemType(::Const.Items.ItemType.Helmet)) return this.m.Condition>30 && this.m.Condition>=0.25*this.m.ConditionMax && ::Math.rand(1,100)<=35;
        return this.m.AmmoMax==0 && this.m.Condition>=12 && ::Math.rand(1,100)<=35;
    };
});
F.Hooks.Update.push(function()
{
    if (!F.IsPreSim && !F.Creating && !F.Loading && F.on("CrisisLink") && F.jobActive()==null &&
        ::Time.getFrame()%25==0 && S.canOpenManualEvent()) F.askBid();
});
