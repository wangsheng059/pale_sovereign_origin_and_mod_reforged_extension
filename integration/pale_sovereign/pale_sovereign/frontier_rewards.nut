local S=::PaleSovereign,F=S.FH,M=S.Mounts;
F.UndeadPatrol.mammoth_bones <- ["骸骨猛犸巡逻队","undead_mammoth","bone_warhorse"];
F.UndeadPatrol.frost_wings <- ["寒翼冻原巡逻队","bone_eagle","undead_direwolf"];
F.UndeadPatrol.rock_pit <- ["冥骸重骑队","ironmane_rotten_boar","bone_warhorse"];
F.UndeadPatrol.dragon_bones <- ["腐鳞骨翼巡军","undead_wyvern","rotten_boar"];
F.UndeadPatrol.blood_furnace <- ["铁疤血骑队","rotten_boar","rotten_wolf"];
F.UndeadPatrol.imperial_foundry <- ["古帝铁卫队","bone_warhorse","gilded_necroserpent"];
F.UndeadPatrol.nether_dragon <- ["冥渊巡猎队","undead_gryphon","bone_warhorse"];
foreach (row in F.FrontierLeaders) S.SharedRewardItems.push("weapons/legendary/pale_fh_"+row[5]);
foreach (path in ["armor/legendary/emperors_armor","helmets/legendary/pale_conqueror_crown","misc/mammoth_tusk","misc/mammoth_hide",
    "misc/rock_unhold_core","misc/ancient_obelisk_shard","misc/orc_black_iron_ingot","misc/frost_eagle_plumes_item","misc/wyvern_scales_item",
    "accessory/berserker_mushrooms_item"]) if (S.SharedRewardItems.find(path)==null) S.SharedRewardItems.push(path);
F.frontierAsset <- function(id,path)
{
    if (id in this.D.Rewards) return false;
    local a=::new("scripts/items/"+path);
    a.m.NoSoulInheritClone <- true;
    a.m.IsDroppedAsLoot=false;
    a.m.FH_Protected <- false;
    return this.holdItem(id,[a]);
};
F.frontierDeath <- function(h,b,o,win)
{
    local z=this.frontierState(), id=o.Role;
    if (!(id in this.FrontierLeaders) || id in z.Bosses) return;
    z.Bosses[id] <- { Home=h.UID,Battle=b.UID,Day=this.D.Day,Player=true,Victory=win,State="unclaimed" };
    if (id in h.Away) delete h.Away[id];
    foreach (u in h.Roster) if (u.Role==id) {u.Alive=false;u.InService=false;u.HP=0;}
    if (this.isTribe(h.Kind))
    {
        foreach (k in this.Tribes) this.tribeChange(k,"chief."+id,k==h.Kind?30:5,this.FrontierLeaders[id][0]+"阵亡",k==h.Kind);
        this.tribeCollapse(h);
    }
    if (id=="barbarian_khan_boss" && "sackKhan" in this) this.sackKhan(h,"khan");
};
F.frontierPrize <- function(h,role,battle)
{
    local z=this.frontierState();
    if (!(role in z.Bosses)) return false;
    local dead=z.Bosses[role];
    if (dead.Home!=h.UID || !dead.Player) return false;
    local data=this.FrontierLeaders[role], key="FirstLoot."+data[4];
    if (role=="skeleton_boss")
    {
        if (key in this.D.Rewards) return false;
        local items=[];
        foreach (path in ["armor/legendary/emperors_armor","weapons/legendary/pale_fh_conqueror_blade","helmets/legendary/pale_conqueror_crown"])
        {
            local obj=::new("scripts/items/"+path);
            obj.m.NoSoulInheritClone <- true;
            obj.m.FH_Protected <- false;
            obj.m.IsDroppedAsLoot=false;
            items.push(obj);
        }
        if (!this.holdItem(key,items)) return false;
    }
    else
    {
        this.frontierAsset(key,"weapons/legendary/pale_fh_"+data[5]);
        if (role=="barbarian_khan_boss") this.mountPrize("FirstLoot.WarMammoth","war_mammoth",true);
    }
    if (key in this.D.Rewards)
    {
        dead.Victory=true;dead.State=this.D.Rewards[key].State;dead.DeliveredAt <- battle;
        return true;
    }
    return false;
};
F.rewardFrontier <- function(h,b,result)
{
    if (!result.Valid || result.Outcome!="victory" || b.Unresolved || b.PendingWaves.len()>0) return;
    local siege=(b.Kind=="location" || b.Kind=="assault");
    foreach (key,dead in this.frontierState().Bosses)
    {
        if (key=="skeleton_boss" && (!siege || h.Kind!="undead")) continue;
        if (dead.Battle==b.UID || siege && h.UID==dead.Home) this.frontierPrize(this.getHub(dead.Home),key,b.UID);
    }
    if (!siege || "Transient" in h) return;
    if (h.Kind=="undead" && S.isActive())
    {
        local already=S.get("Legend.Monolith")!=0;
        S.markLegend("Monolith",true);
        if (!already) this.fixedPrize("FirstJade.BlackMonolith","misc/pale_jade_item",1,true);
        S.set("FH.ImperialThrone",1);
        if ("skeleton_boss" in this.frontierState().Bosses && this.D.Front.Bosses.skeleton_boss.Player)
            this.queueFrontStory("veteran","veteran");
    }
    h.FirstKills.clear();
};
F.frontierSpoils <- function(h,a,won)
{
    if (!won || a.Active || a.Damage<=0) return false;
    local key="spoils."+a.UID+"."+a.Damage;
    if (h.Kind=="barbarian")
    {
        if (a.Index==0)
        {
            this.mountPrize("FirstLoot.TundraPen","tundra_mammoth",true);
            return this.fixedPrize(key,"misc/mammoth_tusk");
        }
        if (a.Index==1) return this.fixedPrize(key,"misc/frost_eagle_plumes_item",2);
    }
    if (h.Kind=="orc_bloodfang" && a.Index==2) return this.fixedPrize(key,"misc/orc_black_iron_ingot");
    if (h.Kind=="orc_mirefang" && a.Index==0) return this.fixedPrize(key,"misc/wyvern_scales_item");
    if (h.Kind=="orc_skullsplitter" && a.Index==0) return this.fixedPrize(key,"accessory/berserker_mushrooms_item");
    if (h.Kind=="undead" && a.Index!=0) return this.fixedPrize(key,"misc/ancient_obelisk_shard");
    return false;
};
F.frontierVictory <- function(h,s,result)
{
    if (!result.Valid || result.Outcome!="victory" || result.SourceEpoch!=h.Epoch || h.Frozen || h.Destroyed || "Continuation" in h) return false;
    if ("Transient" in h)
    {
        this.clearFrontPost(h);
        this.finishFallback(h.Kind);
        return true;
    }
    h.Route="conquered";
    h.Frozen=true;
    h.Verdict <- result.BattleUID;
    this.dropCampaignPlan(h);
    this.recallOrders(h);
    this.refreshLocation(h);
    s.m.IsAttackable=false;
    if (h.Kind=="undead") ::World.Flags.set("IsMonolithDestroyed",true);
    if (h.Kind=="barbarian" && "sackKhan" in this) this.sackKhan(h,"camp");
    if (!S.isActive()) return this.decideFrontier(h.UID,result.BattleUID,false);
    if (S.followerLevel("gravekeeper")>=5 && this.isFrontier(h.Kind))
        this.gravekeeperFrontierBonus("gk.lv5.hub."+h.UID+"."+h.Epoch,h.Name);
    return true;
};
F.pendingFrontier <- function()
{
    foreach (uid in this.D.Order)
    {
        local h=this.getHub(uid);
        if (this.isFrontier(h.Kind) && h.Route=="conquered" && "Verdict" in h && h.Verdict!="" && this.site(h)!=null) return h;
    }
    return null;
};
F.decideFrontier <- function(uid,battle,preserve)
{
    local h=this.getHub(uid), site=this.site(h);
    if (site==null || !this.isFrontier(h.Kind) || h.Route!="conquered" || !("Verdict" in h) || h.Verdict!=battle || battle=="") return false;
    if (preserve)
    {
        if (!S.isActive()) return false;
        local tx={ SiteUID=h.UID,OldOwnerUID=h.Owner,NewOwnerUID=::World.State.getPlayer().getFaction(),ExpectedEpoch=h.Epoch,TxID="necropolis."+battle };
        if (this.HubLocationAdapter.transfer(h,tx).Status!="committed") return false;
        local key=this.Frontiers[h.Kind][6], flags=site.getFlags();
        h.Route="necropolis"; h.Name=S.ConquestSpecs[key].Label;h.Verdict=""; h.Frozen=true;
        if (this.isTribe(h.Kind)) h.Name+=" · "+this.SideNames[h.Kind];
        site.m.Name=h.Name;
        flags.set("ConquestRole",key);flags.set("FH_Controlled",true);
        if (!flags.has("FH_Converted")) flags.set("FH_Converted",++this.D.Serial);
        if (!flags.has("FH_StableFrom")) flags.set("FH_StableFrom",this.D.Day);
        if (this.isTribe(h.Kind)) this.setUpgrade(site,({orc_bloodfang="rock_pit",orc_mirefang="dragon_bones",orc_skullsplitter="blood_furnace"})[h.Kind]);
        this.bindSite(h,site);
        this.refreshLocation(h);
        this.notice(h.Name+"已经改造。战区军情可查看工坊与驻军。",battle);
        return true;
    }
    h.Route="ruins"; h.Verdict="";
    local flags=site.getFlags(), money=this.prize("sack."+h.UID+"."+h.Epoch,"supply");
    if (money.State=="unclaimed")
    {
        money.Crowns <- ::Math.min(h.Balance.StrategicCrowns,1500);
        if (this.debit(h,"sack."+battle,{StrategicCrowns=money.Crowns},true,"Withdrawn"))
        { ::World.Assets.addMoney(money.Crowns);money.State="delivered"; }
    }
    flags.set("FH_Controlled",false);
    foreach (a in h.Children)
    {
        a.Active=false; a.Job=null;
        local loc=this.entity(a.ID);
        if (loc!=null) this.paintFacility(h,a,loc);
    }
    this.withdrawSupport(h.UID);
    site.m.IsAttackable=false;site.m.IsShowingDefenders=false;
    site.m.Name=h.Name+"废墟";
    site.m.Description="最后的守军已经倒下，熏黑的断壁间只剩寒风。";
    site.m.Troops.clear();
    site.getSprite("body").setBrush("fh_"+h.Kind+"_hub_ruins");
    this.scaleBuilding(site);
    this.layer(site,"fh_war_banner","");
    this.frontierState().Landmarks["s"+site.getID()] <- {ID=site.getID(),Name=site.m.Name,Role="ruins",Brush="fh_"+h.Kind+"_hub_ruins"};
    h.Destroyed=true;
    return true;
};
F.Hooks.Ownership.push(function(h,tx)
{
    if (!F.isFrontier(h.Kind)) return;
    local s=F.site(h);
    if (s==null || h.Owner==::Const.Faction.Player) return;
    s.getFlags().set("FH_Controlled",false);
    F.withdrawSupport(h.UID);F.dropCampaignPlan(h);
    h.Route="hostile";h.Name=F.Frontiers[h.Kind][0];
    F.bindSite(h,s);
    F.refreshLocation(h);
});
// Gravekeeper Lv 3 deterministic facility-role & faction-fallback rare material tables.
F.GravekeeperRoleMats <- {
    bloodfang_rock_pit = ["misc/rock_unhold_core", "结晶巨魔岩核"],
    bloodfang_forge = ["misc/orc_black_iron_ingot", "黑铁粗铸锭"],
    barbarian_frost_aerie = ["misc/frost_eagle_plumes_item", "寒岭巨鹰羽毛"],
    southern_serpent_menagerie = ["misc/serpent_skin_item", "大蛇皮"]
};
F.GravekeeperFacilityMats <- {
    north = ["misc/gryphon_feathers_item", "狮鹫羽毛"],
    south = ["misc/eagle_feathers_item", "巨鹰羽毛"],
    court = ["misc/vampiric_bat_membrane_item", "巨蝠翼膜"],
    holy = ["misc/pale_jade_item", "古代魂玉"],
    barbarian = ["misc/mammoth_tusk", "冻原猛犸象牙"],
    orc_bloodfang = ["misc/orc_black_iron_ingot", "黑铁粗铸锭"],
    orc_mirefang = ["misc/wyvern_venom_gland_item", "飞龙毒腺"],
    orc_skullsplitter = ["accessory/berserker_mushrooms_item", "狂战赤菇"],
    undead = ["misc/ancient_obelisk_shard", "黑石冥金残片"]
};
F.gravekeeperFacilityMat <- function(h,a)
{
    if (a!=null && "Role" in a && a.Role in this.GravekeeperRoleMats)
        return this.GravekeeperRoleMats[a.Role];
    if (h!=null && "Kind" in h && h.Kind in this.GravekeeperFacilityMats)
        return this.GravekeeperFacilityMats[h.Kind];
    return null;
};
// Gravekeeper Lv 5 extra antique/named reward for frontier facilities & holds (full-stash safe via fixedPrize).
F.gravekeeperFrontierBonus <- function(key,label)
{
    if (key in this.D.Rewards && this.D.Rewards[key].State!="unclaimed") return false;
    if (::Math.rand(1,100)<=25 && "frontNamed" in this && this.frontNamed(key))
    {
        this.notice("掘墓人首领在"+label+"的瓦砾深处另起出一件名器（行囊满时已暂存）。",key);
        return true;
    }
    local pool=("AncientHighTreasurePool" in S && S.AncientHighTreasurePool.len()>0)
        ? S.AncientHighTreasurePool : [["loot/golden_chalice_item","黄金圣杯"],["loot/ancient_gold_coins_item","古代金币"]];
    local pick=pool[::Math.rand(0,pool.len()-1)];
    if (this.fixedPrize(key,pick[0],1))
    {
        this.notice("掘墓人首领在"+label+"的废墟中另搜出一件"+pick[1]+"（行囊满时已暂存）。",key);
        return true;
    }
    return false;
};
F.Hooks.Damage.push(function(h,a,cause)
{
    if ((cause!="player" && cause!="sabotage") || !S.isActive() || h==null || a==null) return;
    local gkLv=S.followerLevel("gravekeeper");
    if (gkLv>=3)
    {
        local mat=F.gravekeeperFacilityMat(h,a);
        if (mat!=null)
        {
            local key="gk.fac."+a.UID+"."+a.Damage;
            if (F.fixedPrize(key,mat[0],1))
                F.notice("掘墓人首领在"+h.Name+"的受损设施中另掘出 1 份"+mat[1]+"。",key);
        }
    }
    if (gkLv>=5 && F.isFrontier(h.Kind))
        F.gravekeeperFrontierBonus("gk.lv5."+a.UID+"."+a.Damage,h.Name);
});
F.Hooks.Update.push(function()
{
    if (!S.isActive() || F.Active!=null || F.IsPreSim || F.Loading || F.D.Encounter!=null) return;
    local h=F.pendingFrontier();
    if (h!=null && ::World.Events.canFireEvent(true,true)) ::World.Events.fire("event.fh_frontier_verdict",false);
});
