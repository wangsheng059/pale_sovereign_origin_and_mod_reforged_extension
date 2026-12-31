// Noble offers reference existing paid parties. Only IDs and counters cross a save.
local S=::PaleSovereign,F=S.FH;
F.WinterOffers <- [
    ["清剿北境掠夺者",1,1200,1800,"击溃仍在北境活动的野蛮人掠夺队。"],
    ["护送北境军粮",2,1800,2800,"护送军需车队抵达目的地，至少一半行程保持在 4 格以内。"],
    ["解救被掳村民",2,2000,3000,"截住押送村民返回北地的队伍，救出俘虏。"],
    ["摧毁野蛮人前哨",2,2500,3500,"消灭留守前哨的霜鬃部众，解除村庄占领。"],
    ["猎杀猛犸骑兵",3,3500,5000,"击溃带有猛犸骑兵的野蛮人重骑队。"],
    ["保卫贵族领地",3,4000,6000,"在远征军攻陷目标前拦截并击败它。"]
];
F.splitOutpost <- function(c,h,g,p,town)
{
    local key="t"+town.getID(), troops=[];
    foreach (u in g.Members) if (u.Alive && !u.Boss && troops.len()<::Math.min(8,g.Members.len()/3)) troops.push(u);
    g.Prisoners <- key;
    if (troops.len()<2) return;
    local guard=this.newParty(h,p,town,"patrol","霜鬃前哨驻军",troops);
    if (guard==null) return;
    local post=this.entity(guard.ID);
    guard.Post <- key;guard.State="stationed";guard.CrisisEpoch=c.Epoch;
    guard.Ends=this.D.Day+90;
    post.getController().clearOrders();post.setPath(null);
    c.Occupied[key].Guard <- guard.UID;
    g.Members=g.Members.filter(@(_,u) troops.find(u)==null);
    this.writeTroops(g,p);
    g.OriginSize=g.Members.len();
    g.StartPower=this.formationPower(g.Members);
    p.setName("霜鬃押俘队");
};
F.winterPost <- function(g,h,p)
{
    local c=this.campaign("barbarian");
    if (!g.Recall && c!=null && g.Post in c.Occupied && c.Epoch==g.CrisisEpoch && this.entity(c.Occupied[g.Post].ID)!=null)
    {g.LastMove=this.D.Day;return true;}
    delete g.Post;
    this.goHome(g,p);
    return true;
};
F.winterLoss <- function(g,reason)
{
    local c=this.campaign("barbarian");
    if (c!=null && "Post" in g && g.Post in c.Occupied && c.Epoch==g.CrisisEpoch && c.Occupied[g.Post].Guard==g.UID)
    {
        local town=this.entity(c.Occupied[g.Post].ID);
        if (town!=null && town.getFlags().get("FH_WinterOccupation")==c.Epoch)
        {
            town.getFlags().remove("FH_WinterOccupation");
            town.removeSituationByID("situation.fh_barbarian_occupied");
            this.notice(town.getName()+"的霜鬃前哨已被拔除。",g.UID);
        }
        delete c.Occupied[g.Post];
    }
    local m=::World.Contracts.getActiveContract();
    if (m==null || m.getType()!="contract.fh_winter_noble" || m.m.Flags.get("Group")!=g.UID) return;
    local flags=m.m.Flags;
    if (flags.has("Lost")) return;
    local p=this.entity(g.ID);
    local fought=::Tactical.isVisible() && p!=null && p.getTile().getDistanceTo(::World.State.getPlayer().getTile())<=2;
    flags.set("Lost",fought && reason=="combat"?"player":reason);
};
F.winterFits <- function(h,g,k)
{
    local v=this.getHub(g.Source), p=this.entity(g.ID);
    if (v==null || p==null || p.isInCombat() || g.Epoch!=v.Epoch || p.getFlags().get("FH_Group")!=g.UID ||
        g.State=="closing" || this.locked(g.UID) || p.getFlags().has("FH_Focus")) return false;
    if (k==1)
        return g.Kind=="supply" && g.State=="outbound" && g.Cargo in this.D.Shipments && !this.locked(g.Cargo)
            && v.Kind=="north" && v.Owner==h.Original && this.D.Shipments[g.Cargo].State=="outbound";
    if (v.Kind!="barbarian" || this.northNeutral()) return false;
    if (k==2) return "Prisoners" in g && g.State=="returning";
    if (k==3) return "Post" in g && g.State=="stationed" && !g.Recall;
    if (g.State!="outbound" || g.Recall) return false;
    if (k==0) return g.Kind=="raid" || g.Kind=="patrol";
    if (k==4)
    {
        foreach (u in g.Members) if (u.Alive && u.Mount.find("mammoth")!=null && u.Durability>0) return true;
        return false;
    }
    if (k==5 && (g.Kind=="expedition" || g.Kind=="raid"))
    {
        local dest=this.entity(g.Target);
        if (dest==null) return false;
        local victim=this.of(dest);
        if (victim==null) victim=this.getHub(dest.getFlags().get("FH_Parent"));
        return victim!=null && victim.Owner==h.Original && (g.Kind=="expedition" || "FrontTask" in g);
    }
    return false;
};
F.winterChoices <- function(fac)
{
    local options=[];
    if (!this.isCrisis("barbarian") || !fac.isReadyForContract() || fac.getPlayerRelation()<=25 ||
        !::World.Ambitions.getAmbition("ambition.make_nobles_aware").isDone()) return options;
    local h=null;
    foreach (v in this.hubs("north")) if (v.Owner==fac.getID() && v.Original==v.Owner && this.freshHome(v)) {h=v;break;}
    if (h==null) return options;
    local assigned={};
    foreach (m in ::World.Contracts.getOpenContracts()) if (m.getType()=="contract.fh_winter_noble") assigned[m.m.Flags.get("Group")] <- true;
    local active=::World.Contracts.getActiveContract();
    if (active!=null && active.getType()=="contract.fh_winter_noble") assigned[active.m.Flags.get("Group")] <- true;
    foreach (k,spec in this.WinterOffers)
    {
        local best=null, low=999;
        foreach (id,g in this.D.Parties)
        {
            if (id in assigned || !this.winterFits(h,g,k)) continue;
            local d=this.entity(g.ID).getTile().getDistanceTo(this.site(h).getTile());
            if (d<low) {best=g;low=d;}
        }
        if (best!=null) options.push({Key=k,Home=h,Target=best});
    }
    return options;
};
F.issueWinter <- function(fac,choice)
{
    local h=choice.Home,g=choice.Target,k=choice.Key,spec=this.WinterOffers[k];
    if (!this.winterFits(h,g,k) || !fac.isReadyForContract()) return false;
    local m=::new("scripts/contracts/contracts/fh_winter_noble_contract"), f=m.m.Flags;
    local employer=fac.getRandomCharacter();
    if (employer==null) return false;
    m.setFaction(fac.getID());m.setHome(this.site(h));m.setOrigin(this.site(h));m.setEmployerID(employer.getID());
    f.set("Group",g.UID);f.set("Target",g.ID);f.set("Home",h.UID);f.set("Kind",k);f.set("Winter",this.D.Crises.Epoch);
    f.set("Cargo",g.Cargo);f.set("Pay",::Math.rand(spec[2]/10,spec[3]/10)*10);
    m.m.Name=spec[0];m.m.DifficultyMult=[0.0,0.8,1.0,1.25][spec[1]];
    m.m.Payment.Pool=f.getAsInt("Pay");m.m.Payment.Completion=1.0/::Const.Contracts.Settings.PaymentOnCompletionMult;
    m.m.BulletpointsObjectives=[spec[4]];
    m.m.BulletpointsPayment=["结案领取 "+f.getAsInt("Pay")+" 克朗"];
    ::World.Contracts.addContract(m);
    return m.getID()!=0;
};
F.winterValid <- function(m)
{
    if (!this.Enabled || this.Loading || this.Creating || this.D==null) return true;
    local f=m.m.Flags, id=f.get("Group"), h=this.getHub(f.get("Home"));
    return this.isCrisis("barbarian") && f.getAsInt("Winter")==this.D.Crises.Epoch && h!=null && this.freshHome(h)
        && h.Owner==m.getFaction() && id in this.D.Parties && this.D.Parties[id].ID==f.getAsInt("Target")
        && this.winterFits(h,this.D.Parties[id],f.getAsInt("Kind"));
};
F.winterReturn <- function(m)
{
    local fac=::World.FactionManager.getFaction(m.getFaction()), best=null, dist=9999;
    if (fac==null) return null;
    foreach (town in fac.getSettlements())
    {
        if (town==null || ::MSU.isNull(town) || !town.isAlive() || ::Conquest.ownerID(town)!=m.getFaction()) continue;
        local d=town.getTile().getDistanceTo(::World.State.getPlayer().getTile());
        if (d<dist) {best=town;dist=d;}
    }
    return best;
};
F.winterClose <- function(m,pct)
{
    local f=m.m.Flags;
    if (f.has("Paid") || ::World.Contracts.getActiveContract()!=m) return;
    f.set("Paid",true);
    local pay=f.getAsInt("Pay")*pct/100;
    if (pay>0) ::World.Assets.addMoney(pay);
    if (pct==100) this.relate(m.getFaction(),4,"完成北境军务");
    this.notice("《"+m.getName()+"》"+(pct==100?"履约":pct>0?"提前结案":"未能履约")+"，领取 "+pay+" 克朗。",f.get("Group"));
    ::World.Contracts.finishActiveContract(pct==0);
};
F.winterTick <- function()
{
    if (!this.Enabled || this.Loading || this.IsPreSim || this.Creating || ::Tactical.isActive()) return;
    local m=::World.Contracts.getActiveContract();
    if (m==null || m.getType()!="contract.fh_winter_noble") return;
    local f=m.m.Flags, id=f.get("Group"), k=f.getAsInt("Kind"), now=this.fieldHour(), g=id in this.D.Parties?this.D.Parties[id]:null;
    local target=g!=null && g.ID==f.getAsInt("Target")?this.entity(g.ID):null;
    if (target!=null && target.isInCombat()) return;
    if (target!=null && !target.getFlags().has("FH_Focus")) this.trackParty(target,"winter."+m.getID(),m.getName());
    local end=!this.isCrisis("barbarian") || f.getAsInt("Winter")!=this.D.Crises.Epoch ||
        ::World.FactionManager.getGreaterEvil().Strength<=0;
    local pct=f.getAsInt("Result"), near=target!=null && this.travelDist(target)<=4;
    if (pct<0)
    {
        if (k==1)
        {
            local cargo=f.get("Cargo"), sh=cargo in this.D.Shipments?this.D.Shipments[cargo]:null;
            if (target!=null && f.getAsInt("Last")!=now)
            {
                f.set("Last",now);f.increment("Hours");
                if (near) f.increment("Near");
            }
            local good=f.getAsInt("Near")>0 && f.getAsInt("Near")*2>=f.getAsInt("Hours");
            if (sh!=null && sh.State=="delivered") pct=good?100:0;
            else if (end || sh==null || sh.State=="returning" || sh.State=="returned") pct=good?60:25;
            else if (target==null || sh.State!="outbound") pct=good?50:0;
        }
        else if (f.get("Lost")=="player" || f.has("Defeated")) pct=100;
        else if (f.has("Lost") || target==null || end) pct=f.has("Joined")?75:25;
        else if (k!=2 && k!=3 && g.State=="returning") pct=f.has("Joined")?75:25;
        if (pct<0 && this.D.Day>f.getAsInt("End")) pct=0;
        if (pct<0) return;
        f.set("Result",pct);
    }
    local town=this.winterReturn(m);
    if (pct!=100 || town==null || this.travelDist(town)<=1 || end || this.D.Day>f.getAsInt("End")+3)
    {this.winterClose(m,pct);return;}
    if (f.getAsInt("HandIn")!=town.getID())
    {
        m.setHome(town);f.set("HandIn",town.getID());
        m.m.BulletpointsObjectives=["到"+town.getName()+"或同家族的其他据点领取报酬。"];
        ::World.Contracts.updateActiveContract();
        this.notice("军令目标已完成。可前往"+town.getName()+"或同家族其他据点交付。",id);
    }
};
F.Hooks.Hour.push(@() F.winterTick());
S.Mod.hook("scripts/entity/world/entity_manager",function(q)
{
    q.onWorldEntityDestroyed = @(__original) function(_entity,_isLocation)
    {
        local m=F.Enabled && !F.Loading && !F.Creating && !F.IsPreSim?::World.Contracts.getActiveContract():null;
        if (!_isLocation && m!=null && m.getType()=="contract.fh_winter_noble" && m.m.Flags.getAsInt("Target")==_entity.getID()
            && ::Tactical.isVisible() && ::World.State.getPlayer().getTile().getDistanceTo(_entity.getTile())<=2)
            m.m.Flags.set("Defeated",true);
        return __original(_entity,_isLocation);
    };
});

// Reweight only native noble contract actions which have already passed their own
// cooldown, relationship, crisis and target checks. Never reroll the other AI actions.
F.BidClasses <- [
    ["patrol","big_game_hunt","barbarian_king","destroy_goblin_camp","destroy_orc_camp","drive_away_bandits","drive_away_barbarians","drive_away_nomads","discover_location","marauding_greenskins","defend_settlement_bandits","defend_settlement_greenskins","roaming_beasts","roaming_beasts_desert","investigate_cemetery","hunting_alps","hunting_lindwurms","hunting_sand_golems","hunting_schrats","hunting_serpents","hunting_unholds","hunting_webknechts"],
    ["escort_envoy","escort_caravan","item_delivery","obtain_item","return_item","restore_location"],
    ["raid_caravan","raze_attached_location"],
    ["break_siege","confront_warlord","conquer_holy_site","decisive_battle","defend_holy_site","find_artifact","free_greenskin_prisoners","hold_chokepoint","intercept_raiding_parties","last_stand","privateering","root_out_undead","siege_fortification"]
];
F.nobleClass <- function(a)
{
    local name=a.ClassName;
    if (name.len()<=7 || name.slice(-7)!="_action") return -1;
    name=name.slice(0,-7);
    foreach (i,list in this.BidClasses) if (list.find(name)!=null) return i;
    return -1;
};
F.noblePick <- function(pools,live,roll)
{
    local weights=live?[25,20,15,40]:[50,25,25,0], total=0;
    foreach (i,pool in pools) if (pool.len()) total+=weights[i];
    if (total<=0) return -1;
    local ticket=roll%total;
    foreach (i,pool in pools) if (pool.len()) {ticket-=weights[i];if (ticket<0) return i;}
    return -1;
};
F.nobleDraw <- function(fac,current)
{
    local pools=[[],[],[],[]], winter=this.winterChoices(fac);
    foreach (a in fac.m.Deck)
    {
        local k=this.nobleClass(a);
        if (k>=0 && a.getScore()>0) pools[k].push(a);
    }
    foreach (option in winter) pools[3].push(option);
    local pick=this.noblePick(pools,::World.FactionManager.isGreaterEvil(),::Math.rand(0,59999));
    if (pick<0) return current;
    local pool=pools[pick];
    return pool[::Math.rand(0,pool.len()-1)];
};
F.ChoosingNoble <- false;
S.Mod.hook("scripts/factions/faction_action",function(q)
{
    q.execute = @(__original) function(_isNewCampaign=false)
    {
        if (_isNewCampaign || F.ChoosingNoble || !F.Enabled || F.D==null || F.Loading || F.Creating || F.IsPreSim ||
            !F.on("CrisisLink") || F.nobleClass(this)<0) return __original(_isNewCampaign);
        local fac=this.getFaction();
        if (fac==null || ::MSU.isNull(fac) || fac.getType()!=::Const.FactionType.NobleHouse || !fac.isReadyForContract()) return __original(_isNewCampaign);
        local chosen=F.nobleDraw(fac,this);
        if ("Target" in chosen)
        {
            if (F.issueWinter(fac,chosen)) return;
        }
        else if (chosen!=this)
        {
            F.ChoosingNoble=true;
            try {chosen.execute(_isNewCampaign);} catch (error) {F.ChoosingNoble=false;throw error;}
            F.ChoosingNoble=false;
            return;
        }
        return __original(_isNewCampaign);
    };
});
// A house with no eligible vanilla contract may still advertise a real winter target.
F.Hooks.Day.push(function(h,d)
{
    if (h.Kind!="north" || !F.isCrisis("barbarian") || F.IsPreSim || h.Owner!=h.Original || !F.freshHome(h)) return;
    local fac=::World.FactionManager.getFaction(h.Owner);
    if (fac==null || !fac.isReadyForContract()) return;
    foreach (a in fac.m.Deck) if (F.nobleClass(a)>=0 && a.getScore()>0) return;
    local options=F.winterChoices(fac);
    if (options.len()) F.issueWinter(fac,options[::Math.rand(0,options.len()-1)]);
});
