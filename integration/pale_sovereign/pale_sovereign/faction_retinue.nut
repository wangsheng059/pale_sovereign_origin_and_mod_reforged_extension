local S=::PaleSovereign,F=S.FH,M=S.Mounts;
F.RetinueRegistry <- {
    limit=function()
    {
        return F.Enabled ? ::Math.max(1,S.MSU.ModSettings.getSetting("PaleRetinueLimit").getValue().tointeger()) : 1;
    },
    list=function( active=true )
    {
        local entries=[], units=S.getPlayerStrongholdUnits(), seen={};
        if (units!=null)
            foreach (p in units)
            {
                if (p==null || ::MSU.isNull(p) || !p.isAlive() || p.getID() in seen) continue;
                if (active && !S.isPaleRetinueParty(p)) continue;
                entries.push(p);
                seen[p.getID()] <- true;
            }
        if (F.Enabled)
            foreach (uid,r in F.D.Retinue)
            {
                local p=F.entity(r.ID);
                if (p==null || p.getID() in seen || !(uid in F.D.Parties) || active && r.Mode=="local") continue;
                entries.push(p);
                seen[p.getID()] <- true;
            }
        return entries;
    },
    full=function(){ return this.list().len()>=this.limit(); }
};
F.Detachment <- {
    wolf=["狼骑突击队",["rider","dire_mount_wolf",4],["ambusher","",2],["skirmisher","",2]],
    spider=["蛛骑封锁队",["rider","venomfang_spider",3],["spider","wild_giant_spider",1],["ambusher","",3]],
    bat=["猎空协防队",["hunter","sky_hunter_bat",2],["bat_rider","cave_bat",2],["ambusher","",2]]
};
F.UndeadPatrol <- {
    bat=["血翼猎空队","vampiric_bat_mount","vampiric_bat_mount"],
    spider=["骸骨巨蛛封锁队","undead_giant_spider","undead_spider"],
    wolf=["冥狼先锋队","undead_direwolf","hellhound"],
    death_forge=["死亡骑士巡逻队","bone_warhorse","bone_warhorse"],
    sky_altar=["骸骨飞马巡逻队","bone_pegasus","bone_pegasus"],
    eagle_altar=["骸骨巨鹰巡逻队","bone_eagle","ash_vulture"],
    salt_works=["墓地骑士巡逻队","gilded_necroserpent","necroserpent"]
};
F.followPlayer <- function( r, p )
{
    local flags=p.getFlags();
    flags.set("FH_Retinue",r.UID);
    flags.set("PalePatrolFollowing",r.Mode!="local");
    flags.set("PaleFollowPaidDay",r.Paid);
    flags.set("PaleReturning",false);
    local ctrl=p.getController();
    if (ctrl==null) return;
    ctrl.clearOrders();
    if (r.Mode=="local") return;
    local path=::new("scripts/ai/world/orders/stronghold_follow_order");
    path.setDuration(9999);
    ctrl.addOrder(path);
    p.setMovementSpeed(165);
};
F.releaseEscort <- function( uid, lost=false )
{
    if (!(uid in this.D.Retinue)) return false;
    local r=this.D.Retinue[uid], p=this.entity(r.ID);
    delete this.D.Retinue[uid];
    if (p!=null)
    {
        p.getFlags().remove("FH_Retinue");
        p.getFlags().remove("PalePatrolFollowing");
    }
    if (!(uid in this.D.Parties)) return true;
    local g=this.D.Parties[uid], h=this.getHub(g.Source);
    if (p!=null && !lost) this.checkOffscreen(g,p);
    if (r.Treaty && !lost && h!=null && h.Epoch==g.Epoch && !h.Destroyed)
        foreach (u in g.Members) if (u.Alive && u.Role!="spider") this.refundMount(u);
    this.endParty(g);
    return true;
};
F.withdrawSupport <- function( source )
{
    foreach (uid,r in clone this.D.Retinue)
        if (r.Source==source) this.releaseEscort(uid);
};
F.retinueQuote <- function( key, free )
{
    if (!this.signed() || !(key in this.Detachment)) return "暗夜密约未生效。";
    if (key=="vanguard" && (free || !this.canCourt("monopoly","wolf"))) return "仅限当权的狼骑派雇佣。";
    if (free && !this.canCourt("tribute")) return "军事贡赋需要信用度达到 70。";
    if (!free && !this.canCourt("market")) return "王庭暂不接受雇佣。";
    if (free && this.RetinueRegistry.full()) return "全团随军名额已满。";
    if (!free)
    {
        local state=S.retinueHireStatus();
        if (state.Block!="") return state.Block;
    }
    if (!free && (S.get("Reserve")<1 || ::World.Assets.getMoney()<300)) return "首日需 1 点防腐尸骸和 300 克朗。";
    if (key=="bat" && !S.Flight.isEnabled()) return "飞行未启用。";
    local h=this.getHub("court"), index=key=="bat"?0:key=="wolf" || key=="vanguard"?1:2;
    if (!this.operating(h,index)) return "对应分巢尚未运作。";
    local cost={};
    foreach (i,row in this.Detachment[key])
    {
        if (i==0) continue;
        for (local j=0;j<row[2];++j) this.plus(cost,this.priceUnit(h,row[0],row[1]).Cost);
    }
    if (!this.quote(h,cost)) return "王庭库存不足，须保留守军底线。";
    return "";
};
F.createEscort <- function( h, members, label, mode, key )
{
    local player=::World.State.getPlayer(), home=this.site(h);
    if (player==null || home==null || mode!="local" && player.getTile().getDistanceTo(home.getTile())>1) return null;
    if (mode=="paid" && (S.retinueHireStatus().Block!="" || S.get("Reserve")<1 || ::World.Assets.getMoney()<300)) return null;
    local id=this.next("escort");
    foreach (u in members) u.Friendly <- true;
    local price=mode=="local"?{}:this.listCost(members,h);
    if (price==null || price.len()!=0 && !this.reserve(h,id,price)) return null;
    local group=null;
    try { group=this.newParty(h,home,mode=="local"?home:player,"escort",label,members,id); }
    catch (e) { this.cancel(h,id); throw e; }
    if (group==null) { this.cancel(h,id); return null; }
    if (price.len()!=0) this.commit(h,id,null,id);
    local d=this.D.Day, p=this.entity(group.ID);
    local r={ UID=id, ID=group.ID, Source=h.UID, Epoch=h.Epoch, Mode=mode, Kind=key, Treaty=mode!="local",
        Paid=d, Started=d, Until=mode=="tribute"?d+7:0, Next=d+1, Battle="" };
    this.D.Retinue[id] <- r;
    group.State="escort";
    if (mode=="paid") { S.changeReserve(-1); ::World.Assets.addMoney(-300); }
    if (mode=="local")
    {
        p.getFlags().set("PaleUndeadParty",true);
        this.markCompany(group,p);
    }
    this.followPlayer(r,p);
    if (mode=="paid") r.Until=S.recordRetinueHire(p);
    return group;
};
F.hireEscort <- function( key, free=false )
{
    if (this.retinueQuote(key,free)!="") return null;
    local h=this.getHub("court"), members=[];
    foreach (i,row in this.Detachment[key])
    {
        if (i==0) continue;
        for (local j=0;j<row[2];++j) members.push(this.unit(h,row[0],row[1]));
    }
    return this.createEscort(h,members,this.Detachment[key][0],free?"tribute":"paid",key);
};
F.sendUndeadPatrol <- function( town, key )
{
    local h=this.of(town);
    if (h==null || !S.isActive() || !S.conquestSpec(town).Capital || !(key in this.UndeadPatrol)) return null;
    foreach (uid,r in clone this.D.Retinue)
        if (r.Source==h.UID && r.Mode=="local")
        {
            if (r.Kind==key && this.entity(r.ID)!=null) return null;
            this.releaseEscort(uid);
        }
    local names=this.UndeadPatrol[key], members=[];
    foreach (i,mid in [names[1],names[1],names[2],names[2],"",""])
    {
        if (mid!="" && (!(mid in M.Mounts) || S.Flight.isFlyingMount(mid) && !S.Flight.isEnabled())) return null;
        local u=this.unit(h,this.supplyRole[h.Kind],mid);
        u.BaseScript <- i<2?"scripts/entity/tactical/enemies/rf_skeleton_heavy_elite":"scripts/entity/tactical/enemies/skeleton_heavy";
        u.BasePower <- i<2?42:26;
        members.push(u);
    }
    return this.createEscort(h,members,names[0],"local",key);
};
F.activateEscort <- function( p )
{
    local id=p.getFlags().get("FH_Retinue");
    if (!(id in this.D.Retinue) || !S.isActive() || S.retinueHireStatus().Block!="") return false;
    local r=this.D.Retinue[id], player=::World.State.getPlayer();
    local h=this.getHub(r.Source);
    if (h==null || r.ID!=p.getID() || h.Epoch!=r.Epoch || h.Destroyed || !S.conquestSpec(this.site(h)).Capital) return false;
    if (r.Mode!="local" || p.getTile().getDistanceTo(player.getTile())>2 || ::World.Assets.getMoney()<300 || !S.changeReserve(-1)) return false;
    ::World.Assets.addMoney(-300);
    r.Mode="paid";
    r.Paid=this.D.Day;
    this.followPlayer(r,p);
    r.Until=S.recordRetinueHire(p);
    return true;
};
F.upkeepEscort <- function( r, d )
{
    local p=this.entity(r.ID), h=this.getHub(r.Source);
    if (p!=null && p.isInCombat() && r.Until>0 && d>=r.Until) return true;
    if (p==null || h==null || h.Destroyed || h.Epoch!=r.Epoch || r.Treaty && !this.signed() ||
        !r.Treaty && (this.site(h)==null || !S.conquestSpec(this.site(h)).Capital) || r.Until>0 && d>=r.Until)
    {
        this.releaseEscort(r.UID,p==null);
        return false;
    }
    if (r.Mode=="local")
    {
        if (!p.isInCombat() && d>=r.Next)
        {
            local dest=this.localDestination(h);
            if (dest==null || dest.getTile().getDistanceTo(p.getTile())<2 || p.getTile().getDistanceTo(this.site(h).getTile())>5) dest=this.site(h);
            this.route(p,dest.getTile());
            p.setMovementSpeed(r.Kind=="wolf"?115:100);
            r.Next=d+1;
        }
        return true;
    }
    if (r.Mode=="tribute" || r.Paid>=d) return true;
    if (::World.Assets.getMoney()<300 || !S.changeReserve(-1))
    {
        this.releaseEscort(r.UID);
        return false;
    }
    ::World.Assets.addMoney(-300);
    r.Paid=d;
    p.getFlags().set("PaleFollowPaidDay",d);
    return true;
};
F.Hooks.Day.push(function(h,d)
{
    foreach (uid,r in clone F.D.Retinue) if (r.Source==h.UID) F.upkeepEscort(r,d);
});
F.Hooks.Ownership.push(@(h,tx) F.withdrawSupport(h.UID));
F.Hooks.Rebind.push(function()
{
    foreach (uid,r in clone F.D.Retinue)
    {
        local p=F.entity(r.ID);
        if (p==null || !(uid in F.D.Parties)) { F.releaseEscort(uid,true); continue; }
        F.followPlayer(r,p);
    }
});
F.loseFollowers <- function( g, intercepted )
{
    if (g.UID in this.D.Retinue) delete this.D.Retinue[g.UID];
};
F.tribute <- function( kind, key="", force=false )
{
    if (!this.signed() || ["poison","beast","military"].find(kind)==null) return false;
    local c=this.D.Court, h=this.getHub("court"), d=this.D.Day, id="tribute."+c.Epoch+"."+d;
    if (c.Suspension>d || c.TributePaid==d || !force && c.NextTribute>d || force && (("NextForced" in c && d<c.NextForced) || !this.canCourt("forced") || c.NextTribute<=d || kind=="military")) return false;
    if (kind=="military")
    {
        if (this.hireEscort(key,true)==null) return false;
    }
    else if (kind=="poison")
    {
        if (!this.debit(h,id,{ Stockpile=8,SpiderBrood=4 })) return false;
        S.pendingItem("tools/reinforced_throwing_net");
        S.pendingItem("misc/wyvern_venom_paste_item");
    }
    else
    {
        local selection=[];
        foreach (mid in ["dire_mount_wolf","tamed_direwolf","spider","venomfang_spider","cave_bat"])
        {
            if (!(mid in M.Mounts) || M.Mounts[mid].Tier>2 || mid=="cave_bat" && !S.Flight.isEnabled()) continue;
            local pool=this.beastPool(h,mid);
            local cost=this.priceGood(h,mid=="cave_bat"?"air2":"ground"+M.Mounts[mid].Tier,pool);
            if (cost!=null && this.supplied(h,pool) && this.quote(h,cost)) selection.push({ Mount=mid, Cost=cost });
        }
        if (selection.len()==0) return false;
        local chosen=selection[::Math.rand(0,selection.len()-1)];
        if (!this.reserve(h,id,chosen.Cost)) return false;
        local rec=M.newRecord(chosen.Mount,{ Source="tribute",FactoryGiven=true,Champ=false });
        if (!this.packMountPrize(id,rec)) { this.cancel(h,id); return false; }
        this.commit(h,id,null,rec.UID);
        S.pendingItem("misc/spider_silk_item");
    }
    c.TributePaid=d;
    c.Tribute=kind;
    if (!force) c.NextTribute=d+15;
    else { c.NextForced <- d+15; this.opinion(id,"extort"); }
    return true;
};
