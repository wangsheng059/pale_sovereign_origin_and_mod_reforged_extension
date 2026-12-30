local S=::PaleSovereign,F=S.FH,M=S.Mounts,N=::NorthMod;
F.BarbarianCampAdapter <- {Camps=F.NorthCamps};
F.HubLocationAdapter.BarbarianCampAdapter <- F.BarbarianCampAdapter;
F.BarbarianCampAdapter.canUse <- function(site,relation=15)
{
    return F.northService(site,relation,relation<15);
};
F.BarbarianCampAdapter.open <- function(site)
{
    if (!this.canUse(site,0)) return false;
    return F.openPanel(null,"northCamp","camp",site.getID().tostring());
};
F.NorthGoods <- {
    fur=["猛犸厚绒皮",30,"item","misc/mammoth_hide",460,"MammothHerd",3,5],
    tusk=["冻原猛犸象牙",30,"item","misc/mammoth_tusk",680,"MammothHerd",4,5],
    harness=["冻原兽皮战鞍",30,"armor","mammoth_hide_war_harness",2350,"MammothHerd",6,8],
    barding=["铁棘战象铠",50,"armor","mammoth_iron_spiked_barding",3750,"MammothHerd",10,12],
    ointment=["寒羽冰霜膏",30,"item","misc/fh_oil_ice",420,"FrostEaglePool",4,4],
    frost=["驯化寒岭巨鹰",50,"mount","frost_eagle_mount",4200,"FrostEaglePool",14,14],
    elephant=["冻原猛犸",50,"mount","tundra_mammoth",5800,"MammothHerd",22,20],
    veteran=["战争猛犸",85,"mount","war_mammoth",9500,"MammothHerd",32,25],
    named=["北地名器",70,"named","",6200,"TribalWarband",18,20]
};
F.NorthHearth <- {
    thrall=["北地奴仆",30,"hire","slave_barbarian_background",450,"TribalWarband",2,3,"thrall"],
    marauder=["野蛮人掠夺者",30,"hire","barbarian_background",1150,"TribalWarband",3,4,""],
    skald=["战歌者",50,"hire","wildman_skald_background",650,"TribalWarband",3,8,"skald",950,14],
    wolf=["恐狼掠夺者",50,"hire","fh_wolf_marauder_background",900,"TribalWarband",4,8,"wolfmaster",1350,18],
    iron=["北地破铁者",50,"hire","fh_ironbreaker_background",2900,"TribalWarband",4,9,""],
    firstborn=["野蛮人先裔",50,"hire","fh_firstborn_background",2200,"TribalWarband",5,9,"",3200,28],
    chosen=["野蛮人神选者",50,"hire","barbarian_chosen_background",4200,"TribalWarband",5,12,"chosen"]
};
F.northPrice <- function(row)
{
    local raw=row[4];
    if (row[2]=="hire" && row.len()>10)
    {
        local z=this.frontierState();
        if (!(row[3] in z.HearthPrices)) z.HearthPrices[row[3]] <- ::Math.rand(row[4],row[9]);
        raw=z.HearthPrices[row[3]];
    }
    else if ("Warning" in this.D.Crises && this.D.Crises.Warning=="barbarian")
        raw=::Math.ceil(row[4]*1.35).tointeger();
    return this.bloodStewardDiscount(raw);
};
F.northCraftPrice <- function(bp)
{
    return bp==null ? 0 : this.bloodStewardDiscount(bp.getCost());
};
F.northInkPrice <- function()
{
    return this.bloodStewardDiscount(30);
};
F.NorthCapitalOnly <- { veteran=true, barding=true, named=true };
F.isNorthCapital <- function(site)
{
    local h=this.getHub("barbarian");
    return h!=null && site!=null && !::MSU.isNull(site) && site.getID()==h.ID;
};
F.northStockKey <- function(site,key)
{
    if (key in this.NorthCapitalOnly || site==null || ::MSU.isNull(site)) return "shelf."+key;
    return "shelf."+site.getID()+"."+key;
};
F.northBlock <- function(site,key,row)
{
    local h=this.getHub("barbarian"), z=this.frontierState(), stamp=this.northStockKey(site,key);
    if (!this.northService(site,row[1])) return "需靠近营地，北地关系至少 "+row[1]+"。";
    if (key in this.NorthCapitalOnly && !this.isNorthCapital(site)) return "仅限霜鬃大帐换购。";
    if (!this.freshHome(h) || h.Siege) return "霜鬃大帐无法供货。";
    if (stamp in z.Stocks && z.Stocks[stamp]>this.D.Day) return "第 "+z.Stocks[stamp]+" 天补货。";
    if (row[5]!="TribalWarband" && !this.supplied(h,row[5])) return row[5]=="MammothHerd"?"猛犸围栏停产。":"巨鹰峭壁停产。";
    if (this.available(h,row[5])<row[6]) return "库存不足，还缺 "+(row[6]-this.available(h,row[5]))+"。";
    if (row[2]=="mount" && !(row[3] in M.Mounts) || row[2]=="armor" && !(row[3] in M.Armors)) return "该货物暂时缺货。";
    if (key=="frost" && !S.Flight.isEnabled()) return "未启用飞行，无法换购寒岭巨鹰。";
    if (row[2]=="hire" && ::World.getPlayerRoster().getSize()>=::World.Assets.getBrothersMax()) return "战团名册已满。";
    if (::World.Assets.getMoney()<this.northPrice(row)) return "克朗不足。";
    return "";
};
F.hireNorth <- function(row,site)
{
    local a=S.spawnBrother(row[3],null);
    if (a==null || ::MSU.isNull(a)) return false;
    a.getFlags().set("FH_NorthOrigin",site.getID());
    a.getFlags().set("FH_Recruit",row[0]);
    if (row.len()>10 && a.getBackground()!=null)
    {
        a.getBackground().m.DailyCost=row[10];
        a.getBackground().m.DailyCostMult=1.0;
    }
    if (row[8]!="") this.giveSkill(a,"traits/"+row[8]+"_trait");
    if (row[3]=="fh_ironbreaker_background") {a.getFlags().set("FH_FormerUnit","rr_barbarian_ironbreaker");this.giveSkill(a,"perks/perk_mastery_hammer");}
    if (row[3]=="fh_firstborn_background") this.giveSkill(a,"racial/fh_barbarian_ancestor");
    if (row[8]=="wolfmaster") this.giveSkill(a,"racial/fh_barbarian_pack");
    a.getSkills().update();
    return true;
};
F.northTrade <- function(site,key,hiring,amount)
{
    local stock=hiring?this.NorthHearth:this.NorthGoods;
    if (!(key in stock)) return false;
    local row=stock[key], z=this.frontierState(), h=this.getHub("barbarian");
    if (amount!=this.northPrice(row) || this.northBlock(site,key,row)!="") return false;
    local id=this.next("north.market"), price={};
    price[row[5]] <- row[6];
    if (!this.reserve(h,id,price)) return false;
    local ok=false;
    try
    {
        if (row[2]=="hire") ok=this.hireNorth(row,site);
        if (row[2]=="named") ok=this.frontNamed(id);
        if (row[2]=="item") ok=this.fixedPrize(id,row[3]);
        if (row[2]=="mount") ok=this.packMountPrize(id,M.newRecord(row[3],{Source="north",FactoryGiven=true}));
        if (row[2]=="armor")
        {
            local rec=M.newArmorRecord(row[3],{Source="north"});
            ok=M.storeRecord(rec,true);
            if (!ok) foreach (r in M.getPending()) if (r.IsArmor && r.Record.UID==rec.UID) ok=true;
        }
    }
    catch (e) {this.cancel(h,id);throw e;}
    if (!ok) {this.cancel(h,id);return false;}
    this.commit(h,id,null,id);
    ::World.Assets.addMoney(-amount);
    this.credit(h,"StrategicCrowns",amount);
    z.Stocks[this.northStockKey(site,key)] <- this.D.Day+row[7];
    if (hiring && row[3] in z.HearthPrices) delete z.HearthPrices[row[3]];
    return true;
};
F.northCraft <- function(site,key,cost)
{
    if (!this.northService(site,30) || ::World.Assets.getMoney()<cost) return false;
    local bp=::World.Crafting.getBlueprint(key);
    if (bp==null || this.northCraftPrice(bp)!=cost || !bp.isQualified() || !bp.isCraftable()) return false;
    bp.craft();
    ::World.Assets.addMoney(-cost);
    ::World.Statistics.getFlags().increment("ItemsCrafted");
    ::World.Ambitions.updateUI();
    return true;
};
F.northInk <- function(site,id,pattern)
{
    local fee=this.northInkPrice();
    if (!this.northService(site,30) || ::World.Assets.getMoney()<fee) return false;
    foreach (a in ::World.getPlayerRoster().getAll())
    {
        if (a.getID()!=id || !a.isAlive() || !a.hasSprite("tattoo_head") || !a.hasSprite("tattoo_body") || S.isUndead(a) || S.isSoulbound(a)) continue;
        local brush="tattoo_0"+pattern, body=brush+"_"+a.getSprite("body").getBrush().Name;
        if (pattern!=0 && (!::doesBrushExist(brush+"_head") || !::doesBrushExist(body))) return false;
        foreach (key in ["tattoo_head","tattoo_body"])
        {
            local spr=a.getSprite(key);
            if (pattern==0) spr.resetBrush();
            else spr.setBrush(key=="tattoo_head"?brush+"_head":body);
            spr.Visible=pattern!=0;
        }
        a.getFlags().set("FH_Ink",pattern);
        a.setDirty(true);
        ::World.Assets.addMoney(-fee);
        return true;
    }
    return false;
};
// Regular town-shop supply for the six elemental weapon oils (B3).
// Stocks alchemist & marketplace shelves without altering Soul Furnace pale_jade tempering.
F.shopOilCount <- function(stash,itemID)
{
    local n=0;
    foreach (entry in stash.getItems())
    {
        if (entry==null) continue;
        local it=typeof entry=="table" && !("m" in entry) && ("item" in entry) ? entry.item : entry;
        if (it!=null && !::MSU.isNull(it) && it.getID()==itemID) ++n;
    }
    return n;
};
F.tryAddShopOil <- function(stash,key,chance,cap=2)
{
    if (!::Elemental.enabled() || stash==null) return false;
    local canAccept=false;
    try { canAccept=stash.isResizable() || stash.hasEmptySlot(); }
    catch (e) { try { canAccept=stash.hasEmptySlot(); } catch (e2) {} }
    if (!canAccept || this.shopOilCount(stash,"misc.fh_oil_"+key)>=cap) return false;
    if (chance<100 && ::Math.rand(1,100)>chance) return false;
    stash.add(::new("scripts/items/misc/fh_oil_"+key));
    return true;
};
F.populateOilShop <- function(building,stash)
{
    if (building==null || stash==null || !::Elemental.enabled()) return 0;
    local own=null, bid="";
    try { own=building.m.Stash; } catch (e) {}
    if (own!=stash) return 0;
    try { bid=building.getID(); } catch (e) { return 0; }
    if (bid!="building.alchemist" && bid!="building.marketplace" && bid!="building.marketplace_oriental") return 0;
    local settlement=null, hasTemple=false, isMilitary=false, size=1;
    try { settlement=building.getSettlement(); } catch (e) {}
    if (settlement!=null)
    {
        try { hasTemple=settlement.hasBuilding("building.temple"); } catch (e) {}
        try { isMilitary=settlement.isMilitary(); } catch (e) {}
        try { size=settlement.getSize(); } catch (e) {}
    }
    local added=0;
    if (bid=="building.alchemist")
    {
        if (this.tryAddShopOil(stash,"fire",85)) ++added;
        if (this.tryAddShopOil(stash,"fire",35)) ++added;
        if (this.tryAddShopOil(stash,"thunder",75,1)) ++added;
        if (this.tryAddShopOil(stash,"acid",65,1)) ++added;
        if (this.tryAddShopOil(stash,"ice",50,1)) ++added;
        if (this.tryAddShopOil(stash,"necro",45,1)) ++added;
    }
    else if (bid=="building.marketplace")
    {
        if (hasTemple)
        {
            if (this.tryAddShopOil(stash,"holy",80)) ++added;
            if (this.tryAddShopOil(stash,"holy",35)) ++added;
        }
        if (isMilitary)
        {
            if (this.tryAddShopOil(stash,"fire",60,1)) ++added;
            if (this.tryAddShopOil(stash,"thunder",50,1)) ++added;
        }
        if (size>=2 && this.tryAddShopOil(stash,"ice",40,1)) ++added;
    }
    else if (bid=="building.marketplace_oriental")
    {
        if (this.tryAddShopOil(stash,"fire",65,1)) ++added;
        if (this.tryAddShopOil(stash,"acid",45,1)) ++added;
    }
    if (added>0) try { stash.sort(); } catch (e) {}
    return added;
};
S.Mod.hook("scripts/entity/world/settlements/buildings/building",function(q)
{
    q.fillStash = @(__original) function(...)
    {
        local args=[this];
        args.extend(vargv);
        local ret=__original.acall(args);
        local stash=vargv.len()>1 ? vargv[1] : null;
        if (stash!=null && ::Elemental.enabled()) F.populateOilShop(this,stash);
        return ret;
    };
});
// Northern Blood-Pact (85+) endgame paid escort detachments (C2).
F.BloodPactSquads <- {
    blood_mammoth={Name="血盟猛犸重骑协防队",Fee=3500,Days=7,Cooldown=12,Facility=0,Air=false,
        Desc="征召 1 名冻原猛犸骑手、2 名北地破铁者、2 名野蛮人神选者与 1 名战歌者随军协防 7 天（可跨天灾生效，阵亡不补，到期归建）。",
        Rows=[["chosen","tundra_mammoth",1],["ironbreaker","",2],["chosen","",2],["skald","",1]]},
    blood_eagle={Name="血盟寒岭鹰骑协防队",Fee=3000,Days=7,Cooldown=12,Facility=1,Air=true,
        Desc="征召 2 名寒岭巨鹰骑手、2 名恐狼掠夺者与 2 名野蛮人先裔随军协防 7 天（需启用飞行，可跨天灾生效，阵亡不补，到期归建）。",
        Rows=[["eagle_rider","frost_eagle_mount",2],["wolf_marauder","tamed_direwolf",2],["firstborn","",2]]}
};
F.bloodAidFee <- function(key)
{
    if (!(key in this.BloodPactSquads)) return 0;
    return this.bloodStewardDiscount(this.BloodPactSquads[key].Fee);
};
F.bloodAidActive <- function()
{
    if (!this.Enabled || this.D==null || !("Front" in this.D) || !("BloodAid" in this.D.Front) || this.D.Front.BloodAid==null) return null;
    local r=this.D.Front.BloodAid;
    if (!(r.UID in this.D.Parties) || this.entity(r.ID)==null) { this.D.Front.BloodAid=null; return null; }
    return r;
};
F.bloodAidBlock <- function(site,key)
{
    if (!(key in this.BloodPactSquads)) return "未知的血盟编制。";
    local spec=this.BloodPactSquads[key], fee=this.bloodAidFee(key), z=this.frontierState(), h=this.getHub("barbarian");
    if (!this.northService(site,85)) return "需靠近北地营地，且北地关系达到 85（血盟）。";
    if (!this.freshHome(h) || h.Siege) return "霜鬃大帐正受围困或已陷落。";
    if (this.bloodAidActive()!=null) return "已有血盟协防队正在随军。";
    if ("blood_aid" in z.Cooldowns && z.Cooldowns.blood_aid>this.D.Day) return "第 "+z.Cooldowns.blood_aid+" 天后可再次征召。";
    if (spec.Air && !S.Flight.isEnabled()) return "未启用飞行，无法征召寒岭鹰骑。";
    if (!this.operating(h,spec.Facility)) return spec.Facility==0?"冻原猛犸围栏停产。":"寒岭巨鹰峭壁停产。";
    if (::World.Assets.getMoney()<fee) return "克朗不足（需要 "+fee+" 克朗）。";
    local members=[];
    foreach (row in spec.Rows)
        for (local i=0;i<row[2];++i) members.push(this.unit(h,row[0],row[1]));
    local cost=this.listCost(members,h);
    if (cost==null || !this.quote(h,cost)) return "霜鬃大帐兵员或坐骑库存不足。";
    return "";
};
F.attachBloodAidOrder <- function(p)
{
    if (p==null || ::MSU.isNull(p) || !p.isAlive()) return;
    p.m.IsAttackableByAI=false;
    local ctrl=p.getController();
    if (ctrl==null) return;
    ctrl.clearOrders();
    local follow=::new("scripts/ai/world/orders/stronghold_follow_order");
    follow.setDuration(9999);
    ctrl.addOrder(follow);
    p.setMovementSpeed(165);
};
F.releaseBloodAid <- function(lost=false)
{
    if (!this.Enabled || this.D==null || !("Front" in this.D) || !("BloodAid" in this.D.Front) || this.D.Front.BloodAid==null) return false;
    local r=this.D.Front.BloodAid, p=this.entity(r.ID);
    this.D.Front.BloodAid=null;
    if (r.UID in this.D.Parties)
    {
        local g=this.D.Parties[r.UID], h=this.getHub(g.Source);
        if (p!=null && !lost) this.checkOffscreen(g,p);
        if (!lost && h!=null && h.Epoch==g.Epoch && !h.Destroyed)
            foreach (u in g.Members) if (u.Alive) this.refundMount(u);
        this.endParty(g);
    }
    else if (p!=null && !p.isInCombat()) p.die();
    return true;
};
F.summonBloodPactAid <- function(site,key)
{
    if (this.bloodAidBlock(site,key)!="") return false;
    local spec=this.BloodPactSquads[key], h=this.getHub("barbarian"), z=this.frontierState();
    local members=[], player=::World.State.getPlayer();
    if (player==null) return false;
    foreach (row in spec.Rows)
        for (local i=0;i<row[2];++i)
        {
            local u=this.unit(h,row[0],row[1]);
            u.Friendly <- true;
            members.push(u);
        }
    local id=this.next("bloodaid"), cost=this.listCost(members,h);
    if (cost==null || !this.reserve(h,id,cost)) return false;
    local group=null;
    try { group=this.newParty(h,site,player,"escort",spec.Name,members,id); }
    catch (e) { this.cancel(h,id); throw e; }
    if (group==null) { this.cancel(h,id); return false; }
    this.commit(h,id,null,id);
    group.State="escort";
    group.Mission="blood_aid";
    local p=this.entity(group.ID);
    p.getFlags().set("FH_BloodAid",id);
    this.attachBloodAidOrder(p);
    local fee=this.bloodAidFee(key);
    ::World.Assets.addMoney(-fee);
    this.credit(h,"StrategicCrowns",fee);
    z.BloodAid <- {UID=id,ID=group.ID,Key=key,Name=spec.Name,Source=h.UID,Epoch=h.Epoch,Until=this.D.Day+spec.Days};
    z.Cooldowns.blood_aid <- this.D.Day+spec.Cooldown;
    this.notice("已征召"+spec.Name+"随军协防，持续至第 "+z.BloodAid.Until+" 天。",id);
    return true;
};
F.Hooks.Day.push(function(h,d)
{
    if (h.Kind!="barbarian" || !("Front" in F.D) || !("BloodAid" in F.D.Front) || F.D.Front.BloodAid==null) return;
    local r=F.D.Front.BloodAid, p=F.entity(r.ID), z=F.D.Front;
    if (p!=null && p.isInCombat() && d>=r.Until) return;
    local broken=!F.freshHome(h) || h.Epoch!=r.Epoch || z.NorthRelation<85 || (z.War && !z.BloodPact);
    if (p==null || !(r.UID in F.D.Parties) || broken || d>=r.Until) F.releaseBloodAid(p==null);
});
F.Hooks.Ownership.push(function(h,tx)
{
    if (h.Kind=="barbarian") F.releaseBloodAid(false);
});
F.Hooks.Rebind.push(function()
{
    if (!("Front" in F.D) || !("BloodAid" in F.D.Front) || F.D.Front.BloodAid==null) return;
    local r=F.D.Front.BloodAid, p=F.entity(r.ID);
    if (p==null || !(r.UID in F.D.Parties)) { F.releaseBloodAid(true); return; }
    F.attachBloodAidOrder(p);
});
