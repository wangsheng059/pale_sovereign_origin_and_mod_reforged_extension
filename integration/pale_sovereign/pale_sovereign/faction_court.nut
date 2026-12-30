local S=::PaleSovereign, F=S.FH;
F.Opinions <- {
    mission=[6,2], dangerous=[10,5], rescue=[12,5], purge_rescue=[18,5], dragon=[20,20], hunt=[3,5],
    holy=[10,100], neglect=[-12,-3], cancel=[-15,5], extort=[-8,10], ordinary=[-5,3], caravan=[-20,10],
    material=[1,0], auction=[-15,0]
};
F.CourtRanks <- { market=40, order=40, brother=50, stock=60, tribute=70, aid=70, brood=80, monopoly=80, advisor=90, joint=90, forced=101 };
F.Houses <- { bat="夜蝠派",wolf="狼骑派",spider="蛛王派" };
F.CourtState <- { bat_season="夜蝠繁育季",wolf_season="饿狼出巢季",molt="毒蛛蜕壳季",wing_threat="兽人翼袭压境",poison_fair="毒匠大比",feud="部落内讧",mobilized="战时总动员",ready="三巢休整" };
F.initCourt <- function( h )
{
    if (h.Kind!="court") return;
    local c=this.D.Court;
    foreach (name,value in {
        EverPacted=false, Invited=false, RefuseUntil=0, Proof="", Notice="", AlertUntil=0, OpenDay=0, Patron="",
        Tribute="", NextTribute=0, TributePaid=-1, Duty=null, NextForced=0, Suspension=0, Warned=false, Epoch=0,
        Advisor=false, NextNet=0, Orders={}, Cooldown={}, Captives=0, Auction=null, Intel={}, Ambush=null, Offer=[],
        NextHire=0, Fallen="", Pending=false, Outcome="", Paid={}, LastTalk="", Recruits=[], LastStock=-1, Inventory={},
        Strike="", Raised=-1, NextYield=0, Assisted=false, Alarm=null, Renown=1000, NextAuction=0, Claims=[]
    }) c[name] <- value;
    this.bindCourt(h);
};
F.signed <- function()
{
    return this.on("GoblinPaleDiplomacy") && S.isActive() && "Signed" in this.D.Court && this.D.Court.Signed;
};
F.submission <- @() this.signed() && this.D.Court.Dread>=70 && this.D.Court.Trust<50;
F.canCourt <- function( key, faction="" )
{
    if (!this.signed() || !(key in this.CourtRanks)) return false;
    local c=this.D.Court;
    if (faction!="" && faction!=c.Faction) return false;
    if (key=="forced") return c.Dread>=90;
    if (key=="advisor") return c.Trust>=90 || c.Dread>=90;
    return c.Trust>=this.CourtRanks[key] || c.Dread>=70 && (key=="order" || key=="market");
};
F.hasAdvisor <- function()
{
    return this.canCourt("advisor") && this.D.Court.Advisor;
};
F.refreshCourtFlags <- function()
{
    local c=this.D.Court;
    foreach (key in ["Signed","Trust","Dread","EverPacted","Faction","AlertUntil","Advisor"])
        ::World.Flags.set("GoblinCourt."+key,c[key]);
    local h=this.getHub("court");
    if (h!=null) foreach (key,value in h.Balance) ::World.Flags.set("GoblinCourt."+key,value*0.25);
};
F.inviteReady <- function( wild=true )
{
    if (!this.on("GoblinPaleDiplomacy") || !S.isActive()) return false;
    local h=this.getHub("court"), c=this.D.Court;
    if (h==null || h.Frozen || h.Destroyed || h.Route!="hostile" || c.Signed || c.Invited || this.D.Day<c.RefuseUntil || this.D.Day<c.AlertUntil) return false;
    if (wild && ::World.getTime().IsDaytime) return false;
    return ::World.Assets.getBusinessReputation()>=c.Renown || S.castles().len()>0;
};
F.canRequestAudience <- function()
{
    if (!this.inviteReady(false) || this.D.Encounter!=null || this.Active!=null) return false;
    local court=this.getHub("court"), loc=this.site(court);
    return loc!=null && loc.isDiscovered() && !court.Siege && !loc.isInCombat() && this.travelDist(loc)<=1
        && !::World.State.getPlayer().isInCombat();
};
F.invitation <- function( accept )
{
    if (!this.inviteReady(false)) return false;
    local h=this.getHub("court"), c=this.D.Court;
    if (!accept)
    {
        c.RefuseUntil=this.D.Day+20;
        S.changeReserve(5);
        foreach (bro in S.humans()) bro.improveMood(0.5,"拒绝向地精低头");
        return true;
    }
    c.Invited=true;
    c.Proof="";
    local loc=this.site(h);
    if (loc!=null)
    {
        loc.setDiscovered(true);
        ::World.uncoverFogOfWar(loc.getTile().Pos,550.0);
        ::Time.scheduleEvent(::TimeUnit.Real,350,@(tile) ::World.getCamera().moveToPos(tile.Pos),loc.getTile());
        ::Time.scheduleEvent(::TimeUnit.Real,900,@(label) ::World.State.getEventScreen().m.JSHandle.asyncCall("markPaleSite",label),h.Name);
    }
    this.bindCourt(h);
    return true;
};
F.courtProof <- function( actor, killer )
{
    if (!this.on("GoblinPaleDiplomacy") || this.signed() || killer==null || ::MSU.isNull(killer)) return;
    local c=this.D.Court;
    if (!("Invited" in c) || !c.Invited || c.Proof!="" || actor.getFlags().has("FH_PatrolBoss")) return;
    if (killer.getFaction()!=::Const.Faction.Player && killer.getFaction()!=::Const.Faction.PlayerAnimals) return;
    local key=S.scriptBase(::IO.scriptFilenameByHash(actor.ClassNameHash));
    if (key.find("orc")!=null && key.find("wyvern")!=null ||
        key.find("crusader")!=null && (actor.m.IsMiniboss || key.find("exemplar")!=null || key.find("high_priest")!=null || key.find("captain")!=null))
        c.Proof=actor.getName();
};
F.signPact <- function()
{
    if (!this.on("GoblinPaleDiplomacy") || !S.isActive()) return false;
    local h=this.getHub("court"), c=this.D.Court;
    if (h==null || h.Destroyed || h.Frozen || !c.Invited || c.Proof=="" || c.Signed || h.Route!="hostile" || this.D.Day<c.AlertUntil) return false;
    if (!c.EverPacted) { c.Trust=40; c.Dread=30; }
    if (c.Trust<=0 && c.Dread<50) return false;
    c.Invited=false;
    c.EverPacted=true;
    c.EverSigned=true;
    c.Signed=true;
    ++c.Epoch;
    c.OpenDay=this.D.Day;
    c.NextTribute=::Math.max(c.NextTribute,this.D.Day);

    c.NextNet=this.D.Day+5;
    c.NextAuction=::Math.max(c.NextAuction,this.D.Day+18);
    c.Notice="";
    h.Route="pact";
    if ("shelfDay" in this) this.shelfDay(h,this.D.Day);
    S.markLegend("Goblin",true);
    this.bindCourt(h);
    this.refreshCourtFlags();
    return true;
};
F.breakPact <- function( breach=true )
{
    if (!this.signed()) return false;
    local h=this.getHub("court"), c=this.D.Court;
    c.Signed=false;
    c.Advisor=false;
    c.Tribute="";
    c.Ambush=null;
    c.Exposed=false;
    c.Intel.clear();
    if ("Front" in this.D && this.D.Front!=null && "Scout" in this.D.Front) this.D.Front.Scout.clear();
    c.Duty=null;
    c.Suspension=0;
    c.AlertUntil=breach?this.D.Day+10:0;
    c.Proof="";
    c.Invited=false;
    ++c.Epoch;
    h.Route="hostile";
    if ("withdrawSupport" in this) this.withdrawSupport(h.UID);
    if ("closeAuction" in this) this.closeAuction(false);
    if ("cancelCourtOffers" in this) this.cancelCourtOffers();
    this.bindCourt(h);
    this.refreshCourtFlags();
    return true;
};
F.opinion <- function( id, action, exact=null )
{
    if (!this.signed() || id=="" || exact==null && !(action in this.Opinions)) return false;
    local c=this.D.Court;
    if (id in c.Paid) return false;
    local v=exact!=null?exact:this.Opinions[action];
    c.Paid[id] <- { Day=this.D.Day, Action=action };
    c.Trust=::Math.max(0,::Math.min(100,c.Trust+v[0]));
    c.Dread=::Math.max(0,::Math.min(100,c.Dread+v[1]));
    if (c.Trust==0 && c.Dread<50)
    {
        c.Notice="王庭撕碎了骨牌。未来十日，地精将严守城墙。";
        this.breakPact();
    }
    else
    {
        c.Advisor=this.canCourt("advisor");
        c.Warned=c.Trust<20 && c.Dread<50;
        if (c.Warned) c.Notice="最后通牒！信用度一旦归零，王庭将撕毁暗夜密约。";
        this.refreshCourtFlags();
    }
    return true;
};
F.bindCourt <- function( h, s=null )
{
    if (h==null || h.Destroyed) return;
    if (s==null) s=this.site(h);
    if (s==null) return;
    s.m.OnEnter=null;
    s.m.OnDestroyed=h.Route=="necropolis"?null:"event.fr_goblin_court_fallen";
    s.m.IsAttackable=h.Route=="hostile";
    s.m.IsAttackableByAI=false;
    s.m.OnEnterCallback=null;
    if (h.Route=="pact" || h.Route=="necropolis")
        s.m.OnEnterCallback=function(loc){ F.openPanel(loc,"court"); };
    if (h.Route=="necropolis")
    {
        s.m.Name=h.Name;
        s.m.IsDestructible=false;
        s.getFlags().set("FH_Controlled",true);
        s.getFlags().set("ConquestRole","goblin_necropolis");
    }
};
F.neededForCourt <- function()
{
    if (!S.isActive() || !this.on("GoblinPaleDiplomacy")) return "仅亡灵主宰可改造";
    if (::World.Assets.getMoney()<4000) return "克朗不足，需要 4,000";
    if (S.get("Reserve")<30) return "防腐尸骸不足，需要 30";
    if (S.countItems("misc.pale_jade")<2) return "古代魂玉不足，需要 2 枚";
    return "";
};
F.retireSite <- function( h, s )
{
    if (s==null || h.Destroyed || h.Route=="necropolis") return false;
    this.regionalLoss(h,s);
    h.Destroyed=true;
    h.Frozen=true;
    this.dropCampaignPlan(h);
    foreach (id,hold in clone h.Holds) this.cancel(h,id);
    foreach (id,g in clone this.D.Parties)
        if (g.Source==h.UID || g.Target==h.ID) this.partyLost(g,false);
    foreach (a in h.Children)
    {
        a.Job=null;
        local loc=this.entity(a.ID);
        if (loc==null) continue;
        loc.getFlags().remove("FH_RepairVoucher");
        loc.getFlags().remove("FH_ManagedFacility");
        loc.die();
    }
    s.getFlags().remove("FH_RosterID");
    s.m.IsDestructible=true;
    s.m.IsAttackable=false;
    s.m.Troops.clear();
    s.onCombatLost();
    return true;
};
F.decideCourt <- function( preserve, battle )
{
    local h=this.getHub("court"), c=this.D.Court, s=this.site(h);
    if (s==null || h.Route!="conquered" || c.Outcome!="" || battle=="" || c.LastBattle!=battle) return false;
    if (preserve)
    {
        if (this.neededForCourt()!="") return false;
        local tx={ SiteUID=h.UID, OldOwnerUID=h.Owner, NewOwnerUID=::World.State.getPlayer().getFaction(),
            ExpectedEpoch=h.Epoch, TxID="necropolis."+battle };
        local outcome=this.HubLocationAdapter.transfer(h,tx);
        if (outcome.Status!="committed") return false;
        S.takeItems("misc.pale_jade",2);
        S.changeReserve(-30);
        ::World.Assets.addMoney(-4000);
        h.Route="necropolis";
        h.Name="暗夜骸蝠巢都";
        h.Frozen=true;
        this.bindSite(h,s);
        this.refreshLocation(h);
        c.Outcome="B";
    }
    else
    {
        h.Route="burnt";
        c.Outcome="A";
    }
    ::World.Flags.set("IsGoblinCityDestroyed",true);
    c.Invited=false;
    c.Fallen=c.Outcome;
    c.Pending=false;
    if (!preserve) this.retireSite(h,s);
    return true;
};
F.onLocationVictory <- function( h, result )
{
    if (h==null || h.Destroyed || h.Frozen || !result.Valid || result.Outcome!="victory" || result.SourceEpoch!=h.Epoch) return false;
    local s=this.site(h);
    if (s==null) return false;
    if (this.isFrontier(h.Kind)) return this.frontierVictory(h,s,result);
    if (h.Kind=="holy")
    {
        this.opinion(result.BattleUID,"holy");
        this.shock();
        this.recallBorder(h);
        S.onCrusaderHQDestroyedSettlement();
        h.Route="ruins";
        h.Frozen=true;
        h.FinishSite <- result.BattleUID;
        s.m.IsAttackable=false;
        this.refreshLocation(h);
        return true;
    }
    if (h.Kind!="court" || h.Route!="hostile") return false;
    local c=this.D.Court;
    this.milestone("court","court");
    h.Frozen=true;
    h.Route="conquered";
    c.Pending=true;
    c.LastBattle <- result.BattleUID;
    this.bindCourt(h);
    this.refreshLocation(h);
    this.dropCampaignPlan(h);
    return true;
};
F.postBattle <- function()
{
    if (this.Active!=null || this.Loading || this.IsPreSim) return;
    local c=this.D.Court, holy=this.getHub("holy");
    if (holy!=null && !holy.Destroyed && "FinishSite" in holy)
    {
        if (!::World.Events.canFireEvent(true,true)) return;
        this.retireSite(holy,this.site(holy));
        return;
    }
    if (!("Pending" in c) || !c.Pending && c.Fallen=="") return;
    if (!::World.Events.canFireEvent(true,true)) return;
    if (c.Pending)
    {
        if (!S.isActive() || !this.on("GoblinPaleDiplomacy") || "BurnRequested" in c && c.BurnRequested==c.LastBattle) this.decideCourt(false,c.LastBattle);
        else ::World.Events.fire("event.fr_court_verdict",false);
    }
    else if (c.Fallen!="") ::World.Events.fire("event.fr_goblin_court_fallen",false);
};
F.requestProtection <- function( a, id, enemyID )
{
    if (!this.signed() || a==null || !a.Active || this.D.Court.Duty!=null || id in this.D.Court.Paid) return false;
    this.D.Court.Duty={ UID=id, Target=a.UID, ID=enemyID, Day=this.D.Day, Deadline=this.D.Day+25 };
    this.D.Court.Notice="分巢遭到袭击，守巢人请求战团出兵。";
    return true;
};
F.resolveDuty <- function( key, outcome )
{
    local c=this.D.Court;
    if (!this.signed() || c.Duty==null || c.Duty.UID!=key) return false;
    if (outcome=="waive" && c.TributePaid==this.D.Day) return false;
    c.Duty=null;
    for(local i=this.D.News.len()-1;i>=0;--i)
        if (this.D.News[i].Key=="distress" && this.D.News[i].ActionUID==key) this.D.News.remove(i);
    if (outcome=="rescue" || outcome=="purge_rescue") return this.opinion(key,outcome);
    if (outcome=="waive")
    {
        c.NextTribute=::Math.max(this.D.Day,c.NextTribute)+15;
        c.Paid[key] <- { Day=this.D.Day, Action=outcome };
        return true;
    }
    if (outcome=="invalid") { c.Paid[key] <- { Day=this.D.Day,Action=outcome }; return true; }
    c.Suspension=this.D.Day+15;
    return this.opinion(key,"neglect");
};
F.checkProtection <- function(d)
{
    if (!this.signed() || this.D.Court.Duty==null || this.D.Encounter!=null || this.Active!=null) return;
    local duty=this.D.Court.Duty, id=duty.UID, h=this.getHub("court");
    local a=h==null?null:this.findChild(h,duty.Target), g=id in this.D.Parties?this.D.Parties[id]:null;
    local party=this.liveGroup(id);
    if (party!=null && party.isInCombat() || this.locked(id)) return;
    if (a==null || g==null || g.Facility!=duty.Target || g.ID!=duty.ID || g.State=="returning" || g.Recall || party==null
        || "PurgeNest" in g && !this.validPurgeNest(g))
        this.resolveDuty(id,"invalid");
    else if (!a.Active || d>=duty.Deadline) this.resolveDuty(id,"neglect");
};
F.courtDay <- function( h, d )
{
    local c=this.D.Court;
    if (!this.signed()) return;
    this.checkProtection(d);
    if (this.hasAdvisor() && d>=c.NextNet)
    {
        S.pendingItem("tools/reinforced_throwing_net");
        c.NextNet=d+5;
    }
    if ("marketDay" in this) this.marketDay(h,d);
    this.refreshCourtFlags();
};
F.Hooks.Init.push(@(h) F.initCourt(h));
F.Hooks.Day.push(function(h,d){ if (h.Kind=="court") F.courtDay(h,d); });
F.Hooks.Update.push(@() F.postBattle());
S.Mod.hook("scripts/entity/world/locations/legendary/unique_goblin_city_location",function(q)
{
    q.onEnter = @(__original) function()
    {
        local h=F.of(this);
        if (!F.PassCourt && h!=null && h.Route=="hostile" && F.on("GoblinPaleDiplomacy") && (F.D.Court.Invited || F.canRequestAudience()))
        {
            F.openPanel(this,"audience");
            return false;
        }
        return __original();
    };
    q.isAlliedWithPlayer = @(__original) function()
    {
        local h=F.of(this);
        return h!=null?h.Route=="pact" || h.Route=="necropolis":__original();
    };
});
S.Mod.hook("scripts/entity/world/party",function(q)
{
    q.isAlliedWithPlayer = @(__original) function()
    {
        if (F.signed() && this.getFlags().get("FH_Source")=="court") return true;
        return __original();
    };
    q.isAlliedWith = @(__original) function( other )
    {
        if (F.signed() && (typeof other=="instance" || typeof other=="table"))
        {
            local player=::World.State.getPlayer();
            if (player!=null && (other.getID()==player.getID() && this.getFlags().get("FH_Source")=="court" ||
                this.getID()==player.getID() && other.getFlags().get("FH_Source")=="court")) return true;
        }
        return __original(other);
    };
});
