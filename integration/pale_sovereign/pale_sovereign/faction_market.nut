local S=::PaleSovereign,F=S.FH,M=S.Mounts;
F.Bazaar <- {
    paste=["剧毒涂膏",320,"misc/wyvern_venom_paste_item",2,"SpiderBrood",4],
    nets=["加强投网",260,"tools/reinforced_throwing_net",2,"Stockpile",4],
    venom=["毒尸弹改良",1600,"",1,"SpiderBrood",16],
    membrane=["吸血巨蝠翼膜",450,"misc/vampiric_bat_membrane_item",2,"BatBrood",8],
    silk=["蛛丝",260,"misc/spider_silk_item",3,"SpiderBrood",4],
    fur=["恐狼毛皮",330,"misc/werewolf_pelt_item",3,"WolfPack",4],
    bat_coffin=["吸血巨蝠棺椁",2200,"VampiricBat",1,"BatBrood",40],
    spider_coffin=["亡灵暗洞巨蛛棺椁",3800,"BGP_wild_giant_spider",1,"SpiderBrood",48],
    wolf_coffin=["亡灵恐狼棺椁",2100,"BGP_direwolf",1,"WolfPack",32],
    blade=["地精名品弯刀",3200,"weapons/named/named_goblin_falchion",1,"Stockpile",32],
    bodies=["防腐尸骸",400,"",1,"Stockpile",8]
};
F.TradeIns <- {
    silk=["蛛丝","misc.spider_silk","SpiderBrood",110,1],
    fur=["恐狼毛皮","misc.werewolf_pelt","WolfPack",135,1],
    membrane=["吸血巨蝠翼膜","misc.vampiric_bat_membrane","BatBrood",200,2],
    gland=["毒腺","misc.poison_gland","SpiderBrood",200,2],
    scale=["飞龙鳞片","misc.wyvern_scales","BatBrood",320,3]
};
F.tradeIncome <- function( h, amount, key )
{
    local receipt="Market."+key;
    if (h==null || h.Kind!="court" || h.Frozen || amount<=0 || receipt in this.D.History) return false;
    local n=::Math.min(8,amount/500);
    if (n>0) this.credit(h,"Stockpile",n*4,"Delivered",false);
    this.D.History[receipt] <- { Amount=amount, Day=this.D.Day, Stock=n };
    return true;
};
F.tradeCandidate <- function( name )
{
    if (!(name in this.TradeIns)) return null;
    foreach (item in ::World.Assets.getStash().getItems())
        if (item!=null && !::MSU.isNull(item) && item.getID()==this.TradeIns[name][1]) return item;
    return null;
};
F.sellMaterial <- function( key, instance, donate=false )
{
    local h=this.getHub("court");
    if (!this.canCourt("market") || !this.freshHome(h) || this.travelDist(this.site(h))>1 || !(key in this.TradeIns)) return false;
    local entry=this.TradeIns[key], it=this.tradeCandidate(key), w=::World.Assets;
    if (it==null || it.getInstanceID()!=instance) return false;
    if (donate && h.Balance[entry[2]]>=h.Cap[entry[2]]) return false;
    local inv=w.getStash();
    inv.remove(it);
    if (inv.getItems().find(it)!=null) return false;
    if (!donate) w.addMoney(entry[3]);
    else
    {
        this.credit(h,entry[2],entry[4]*4,"Delivered",false);
        this.opinion(this.next("feed"),"material");
    }
    return true;
};
F.shelfDay <- function( h, day )
{
    local c=this.D.Court;
    if (c.LastStock>=0 && day<c.SupplyDue) return;
    c.LastStock=day;
    c.SupplyDue <- day+(this.submission()?10:7);
    c.Inventory={};
    foreach (k,t in this.Bazaar)
    {
        local n=t[3];
        if (h.State=="molt" && (k=="nets" || k=="paste")) n*=2;
        if (k=="blade" && h.State!="poison_fair" || k=="bodies" && c.Captives==0) n=0;
        if (k=="membrane" && c.Faction=="bat") n+=2;
        c.Inventory[k] <- n;
    }
};
F.bazaarPrice <- function( key )
{
    local cost=this.Bazaar[key][1], h=this.getHub("court");
    if (key=="paste" || key=="venom")
    {
        if (this.hasAdvisor() || h.State=="poison_fair" || h.Balance.SpiderBrood>=200) cost=(cost*80+99)/100;
    }
    return cost;
};
F.tradeBlock <- function( key )
{
    local h=this.getHub("court"), c=this.D.Court;
    if (!this.canCourt("market") || !this.freshHome(h) || !(key in this.Bazaar) || this.travelDist(this.site(h))>1) return "需在地精王庭附近交易。";
    if (h.Siege || !(key in c.Inventory) || c.Inventory[key]<=0 || this.D.Day>=c.SupplyDue) return "等待黑市补货。";
    if (key=="venom" && (!this.canCourt("monopoly","spider") || S.oath()!=S.Oath.Scourge)) return "仅蛛王派向亡灵天灾提供。";
    if (key=="venom" && "Venom" in c && c.Venom) return "尸弹已改良。";
    if (key=="membrane" && !this.canCourt("monopoly","bat")) return "仅夜蝠派供应。";
    if (key=="spider_coffin" && (!this.canCourt("monopoly","spider") || !this.eligibleGood(h,this.D.Day,3,"giant_spider"))) return "本期巨蛛配额不足，或蛛王派并未掌权。";
    if (key=="bat_coffin" && !S.Flight.isEnabled()) return "飞行未启用。";
    if (key=="bodies" && c.Captives==0) return "没有可交接的俘虏。";
    if (["fur","silk","bat_coffin","wolf_coffin"].find(key)!=null && !this.canCourt("stock")) return "需要 60 点信用度。";
    if (this.bazaarPrice(key)>::World.Assets.getMoney()) return "克朗不足。";
    local info=this.Bazaar[key], cost={};
    cost[info[4]] <- info[5];
    if (key.find("_coffin")!=null)
    {
        if (!(info[2] in ::Const.Companions.TypeList)) return "棺椁暂不可用。";
        cost.Stockpile <- key=="spider_coffin"?20:12;
    }
    if (!this.supplied(h,info[4]) || !this.quote(h,cost)) return "当前兽池或库藏不足。";
    return "";
};
F.makeAnimal <- function( type )
{
    local c=::Const.Companions;
    if (!(type in c.TypeList)) return null;
    local item=::new("scripts/items/accessory/wardog_item");
    item.setType(c.TypeList[type]);
    M.Pets.ensurePetUID(item);
    return item;
};
F.makeRed <- function( path )
{
    local make=function()
    {
        local it=::new("scripts/items/"+path);
        if ("BBFusion" in ::getroottable() && "EnsureBakedOnce" in ::BBFusion) ::BBFusion.EnsureBakedOnce(it,"weapon");
        return it;
    };
    if ("BBFusion" in ::getroottable() && "WithOutdoorRollContext" in ::BBFusion) return ::BBFusion.WithOutdoorRollContext(make);
    return make();
};
F.buyBazaar <- function( key, day )
{
    local h=this.getHub("court"), c=this.D.Court;
    if (this.tradeBlock(key)!="" || c.LastStock!=day) return false;
    local def=this.Bazaar[key], id=this.next("bazaar"), cost={}, item=null;
    cost[def[4]] <- def[5];
    local pet=key.find("_coffin")!=null;
    if (pet) cost.Stockpile <- key=="spider_coffin"?20:12;
    if (!this.reserve(h,id,cost)) return false;
    if (pet) item=this.makeAnimal(def[2]);
    else if (key=="blade") item=this.makeRed(def[2]);
    else if (def[2]!="") item=::new("scripts/items/"+def[2]);
    if (def[2]!="" && (item==null || !this.holdItem(id,[item],false))) {this.cancel(h,id);return false;}
    local price=this.bazaarPrice(key);
    this.commit(h,id,null,id,"Loaded");
    ::World.Assets.addMoney(-price);
    if (item!=null)
    {
        local r=this.D.Rewards[id];
        r.Released=true;this.claimItems(r);
        if (key=="spider_coffin") h.ShopHistory.push({Day=this.D.Day, Key="giant_spider", Tier=3, Lot=id});
    }
    if (key=="venom") c.Venom <- true;
    if (key=="bodies") { --c.Captives;S.changeReserve(5); }
    --c.Inventory[key];
    this.tradeIncome(h,price,id);
    return true;
};
F.southernBarter <- function()
{
    local w=::World.Assets;
    foreach (it in w.getStash().getItems())
    {
        if (it==null || !it.isItemType(::Const.Items.ItemType.Loot) || ["misc.ancient_amber","misc.ancient_gold_coins","misc.ornate_tome","misc.silver_bowl","misc.golden_chalice","misc.jeweled_crown"].find(it.getID())==null) continue;
        return it;
    }
    return null;
};
F.tradeSouthern <- function( h, coin )
{
    if (!S.isActive() || !this.tolerates(h) || h.Kind!="south" || this.travelDist(this.site(h))>1 || !("NightTrade" in h) || h.NightTrade!=h.Epoch ||
        "NextExchange" in h && this.D.Day<h.NextExchange || !this.operating(h,2)) return false;
    local id=this.next("southern"), w=::World.Assets;
    if (!this.reserve(h,id,{AlchemyPowder=20})) return false;
    local ok=coin?w.getMoney()>=900:false;
    if (!coin)
    {
        local it=this.southernBarter();
        if (it!=null)
        {
            w.getStash().remove(it);
            ok=w.getStash().getItems().find(it)==null;
        }
    }
    if (!ok) {this.cancel(h,id);return false;}
    this.commit(h,id,null,id,"Loaded");
    if (coin) w.addMoney(-900);
    h.NextExchange <- this.D.Day+7;
    this.fixedPrize(id+".salt","trade/salt_item",3);
    this.fixedPrize(id+".pitch","tools/fire_bomb_item",2);
    return true;
};
F.nearestTreasure <- function( from=null )
{
    local best=null,distance=99999;
    foreach (s in ::World.EntityManager.getLocations())
    {
        if (s==null || ::MSU.isNull(s) || !s.isAlive() || !s.isLocation() || !s.isAttackable() || s.isAlliedWithPlayer() ||
            s.isLocationType(::Const.World.LocationType.Unique) || this.of(s)!=null || s.getLoot()==null) continue;
        local named=false;
        foreach (it in s.getLoot().getItems()) if (it!=null && it.isItemType(::Const.Items.ItemType.Named)) {named=true;break;}
        if (!named) continue;
        local d=from==null?this.travelDist(s):s.getTile().getDistanceTo(from.getTile());
        if (s.isDiscovered()) d+=1000;
        if (d<distance) { best=s; distance=d; }
    }
    return best;
};
F.saleEntry <- function( auction, title, price, reward="", camp=0 )
{
    local id=reward!=""?reward:this.next("lot");
    local lot={ UID=id, Auction=auction.UID, Title=title, Ask=price, Paid=0, Next=price, Rival=price+::Math.rand(0,5)*100, Step=100,
        Buyer="", Camp=camp, State="open", Carrier="", Receipt="", Epoch=auction.Epoch, Ends=auction.End, Mark=0 };
    auction.Lots.push(id);
    this.D.AuctionLots[id] <- lot;
    return lot;
};
F.auctionAnimal <- function( h )
{
    local options=[["giant_spider","",3],["sky_hunter_bat","",2],["WildWyvernYoung","幼年飞龙",2],["WildEagle","活捉巨鹰",2]];
    local start=::Math.rand(0,options.len()-1);
    for (local i=0;i<options.len();++i)
    {
        local row=options[(start+i)%options.len()], key=row[0], id=this.next("stock");
        if (row[1]=="")
        {
            local lot=this.orderGoods(h,key,true,"auction");
            if (lot==null) continue;
            local item=this.withdrawGood(h,lot);
            if (item==null || !this.holdItem(id,[item],false)) continue;
            lot.Sold=true;lot.Buyer=id;
            delete this.Physical[lot.UID];
            return id;
        }
        if (!S.Flight.isEnabled() || !this.supplied(h,"BatBrood") || !(key in ::Const.Companions.TypeList)) continue;
        local cost=this.priceGood(h,"air"+row[2],"BatBrood");
        if (cost==null || !this.reserve(h,id,cost)) continue;
        local item=this.makeAnimal(key);
        if (item==null || !this.holdItem(id,[item],false)) {this.cancel(h,id);continue;}
        this.commit(h,id,null,id,"Loaded");
        return id;
    }
    return "";
};
F.saleObject <- function( id )
{
    if (!(id in this.D.Rewards)) return null;
    local r=this.D.Rewards[id];
    if (r.State!="reserved_pending" || r.Parts.len()!=1 || !(r.Parts[0].UID in this.Physical)) return null;
    return this.Physical[r.Parts[0].UID];
};
F.openAuction <- function( h )
{
    local c=this.D.Court, day=this.D.Day;
    if (!this.signed() || !this.freshHome(h) || c.Auction!=null || c.NextAuction>day || h.Siege || !this.canCourt("market")) return false;
    local camp=this.nearestTreasure(this.site(h));
    if (camp==null && c.Captives<=0) return false;
    local uid=this.next("sale"), red=this.next("rare");
    if (!this.reserve(h,red,{Stockpile=32})) return false;
    local pet=this.auctionAnimal(h);
    if (pet=="") {this.cancel(h,red);return false;}
    local picks=["named_goblin_falchion","named_goblin_heavy_bow","named_goblin_pike","named_goblin_spear"];
    local weapon=this.makeRed("weapons/named/"+picks[::Math.rand(0,picks.len()-1)]);
    this.holdItem(red,[weapon],false);
    this.commit(h,red,null,red,"Loaded");
    local auction={UID=uid,Day=day,End=day+5,Epoch=c.Epoch,Lots=[]};
    c.Auction=auction;
    c.NextAuction=day+18;
    this.saleEntry(auction,weapon.getName(),2100,red);
    this.saleEntry(auction,this.saleObject(pet).getName(),1600,pet);
    if (camp!=null) this.saleEntry(auction,"藏有名品的营地坐标",850,"",camp.getID());
    else
    {
        --c.Captives;
        local lot=this.saleEntry(auction,"俘虏中的资深猎手",1450);
        lot.Prisoner <- true;
    }
    this.notice("暗洞黑市已开拍，三件拍品将在五天内落槌。",uid);
    return true;
};
F.canBid <- function( lot )
{
    local c=this.D.Court;
    if (!this.canCourt("market") || lot==null || lot.State!="open" || c.Auction==null || c.Epoch!=lot.Epoch || c.Auction.UID!=lot.Auction ||
        this.D.Day>=lot.Ends || this.travelDist(this.site(this.getHub("court")))>1) return false;
    if ("Prisoner" in lot) return ::World.getPlayerRoster().getSize()<::World.Assets.getBrothersMax();
    if (lot.Camp!=0) return this.entity(lot.Camp)!=null;
    return this.saleObject(lot.UID)!=null;
};
F.deliverLot <- function( lot, buyer )
{
    if (lot==null || lot.State!="open" && lot.State!="travelling" || lot.Receipt!="") return false;
    if (lot.Camp!=0)
    {
        local camp=this.entity(lot.Camp);
        if (camp==null) return false;
        camp.setDiscovered(true);
        this.trackParty(camp,lot.UID,"拍得的藏宝图");
        this.notice("卷轴指向"+camp.getName()+"，已在地图标明。",lot.UID);
    }
    else if ("Prisoner" in lot)
    {
        if (::World.getPlayerRoster().getSize()>=::World.Assets.getBrothersMax()) return false;
        local bro=S.spawnBrother("hunter_background",[],-1,false);
        if (bro==null) return false;
        S.castleTrain(bro,::Math.max(0,4-bro.getLevel()));
        ::World.Assets.updateFormation(true);
        lot.Mark=bro.getID();
    }
    else
    {
        local it=this.saleObject(lot.UID);
        if (it==null) return false;
        local r=this.D.Rewards[lot.UID];
        r.Released=true;
        this.claimItems(r);
    }
    lot.Buyer=buyer;
    lot.State="sold";
    lot.Receipt=lot.UID+"."+buyer;
    return true;
};
F.raiseBid <- function( id,expected )
{
    if (!(id in this.D.AuctionLots)) return false;
    local lot=this.D.AuctionLots[id], w=::World.Assets;
    if (!this.canBid(lot) || lot.Next!=expected) return false;
    local pay=lot.Next-lot.Paid;
    if (pay<=0 || w.getMoney()<pay) return false;
    if (lot.Next>lot.Rival && !this.deliverLot(lot,"player")) return false;
    w.addMoney(-pay);
    lot.Paid+=pay;
    if (lot.State=="sold") this.tradeIncome(this.getHub("court"),lot.Paid,id);
    else lot.Next+=2*lot.Step;
    return true;
};
F.expireLot <- function( lot, reason )
{
    if (lot.State=="sold" || lot.Receipt!="") return false;
    if (lot.Paid>0) { ::World.Assets.addMoney(lot.Paid);lot.Paid=0; }
    if (lot.UID in this.D.Rewards)
    {
        local r=this.D.Rewards[lot.UID];
        foreach (part in r.Parts) if (part.UID in this.Physical) delete this.Physical[part.UID];
        r.State="closed";
        r.Receipt=reason;
    }
    lot.Receipt=reason;
    lot.State="closed";
    return true;
};
F.sendBuyer <- function( lot )
{
    if (lot==null || lot.State!="open" || lot.Receipt!="") return false;
    local h=this.getHub("court"), dest=this.garrisonOpponent(h,"north");
    if (!this.signed() || dest==null || !this.freshHome(h)) return false;
    local guards=this.makeFoot(h,5), id=this.next("buyer"), cost=this.listCost(guards,h);
    if (!this.reserve(h,id,cost)) return false;
    local g=this.newParty(h,this.site(h),this.site(dest),"auction","暗洞黑市买主",guards,id);
    if (g==null) {this.cancel(h,id);return false;}
    this.commit(h,id,null,id);
    local p=this.liveGroup(g.UID);
    g.Mission=lot.UID;
    g.Ends=this.D.Day+16;
    p.getFlags().set("FH_AuctionLot",lot.UID);
    p.setVisibleInFogOfWar(true);
    p.setImportant(true);
    this.trackParty(p,lot.UID,"带着拍品离城的买主");
    if (lot.Paid>0) { ::World.Assets.addMoney(lot.Paid); lot.Paid=0; }
    lot.State="travelling";
    lot.Carrier=g.UID;
    lot.Buyer=g.UID;
    this.report("buyer",h,p,g.Ends,p.getID(),"auction",g.UID);
    return true;
};
F.passBid <- function( id, expected )
{
    if (!(id in this.D.AuctionLots)) return false;
    local lot=this.D.AuctionLots[id];
    return this.canBid(lot) && lot.Next==expected && this.sendBuyer(lot);
};
F.closeAuction <- function( send=true )
{
    local c=this.D.Court;
    if (!("Auction" in c) || c.Auction==null) return;
    foreach (id in c.Auction.Lots)
    {
        local lot=this.D.AuctionLots[id];
        if (lot.State=="open" && (!send || !this.sendBuyer(lot))) this.expireLot(lot,"unsold");
    }
    c.Auction=null;
};
F.updateAuction <- function( h,g,p,dest,near )
{
    if (!(g.Mission in this.D.AuctionLots)) {this.endParty(g);return;}
    local lot=this.D.AuctionLots[g.Mission];
    if (lot.State!="travelling" || lot.Carrier!=g.UID || p.getFlags().get("FH_AuctionLot")!=lot.UID)
    {this.endParty(g);return;}
    if (near || this.D.Day>=g.Ends)
    {
        this.expireLot(lot,"exported");
        this.endParty(g);
    }
};
F.marketDay <- function( h,day )
{
    local c=this.D.Court;
    if (!this.signed()) return;
    this.shelfDay(h,day);
    if (c.Auction!=null && day>=c.Auction.End) this.closeAuction();
    if (day>=c.NextAuction) this.openAuction(h);
};
F.Hooks.Init.push(function(h)
{
    if (!("AuctionLots" in F.D)) F.D.AuctionLots <- {};
});
F.auctionLotLost <- function( g, player )
{
    if (g.Kind!="auction" || !(g.Mission in this.D.AuctionLots)) return false;
    local lot=this.D.AuctionLots[g.Mission];
    if (lot.Carrier!=g.UID || lot.State!="travelling") return false;
    if (!player) return this.expireLot(lot,"lost");
    if (!this.deliverLot(lot,"intercepted")) return this.expireLot(lot,"lost");
    this.opinion(lot.UID,"auction");
    this.notice("截获了"+lot.Title+"。王庭信用度降低 15 点。",lot.UID);
    return true;
};
F.sideValid <- function( b,v )
{
    if (!this.sameEnemy(v) || !this.stillOwned(v,"Home") || this.travelDist(this.entity(v.Target))>2) return false;
    local g=this.D.Parties[v.Party];
    if ("SignetContact" in b && !this.signetContact(b.SignetContact,g)) return false;
    if (b.SideAction=="auction")
    {
        if (g.Kind!="auction" || !(g.Mission in this.D.AuctionLots)) return false;
        local lot=this.D.AuctionLots[g.Mission];
        return lot.Carrier==g.UID && lot.State=="travelling" && lot.Receipt=="";
    }
    return true;
};
F.intercept <- function( id, signet="" )
{
    local p=this.liveGroup(id);
    if (p==null || this.travelDist(p)>2 || p.isInCombat() || this.D.Encounter!=null) return false;
    local g=this.D.Parties[id], h=this.getHub(g.Source);
    if (g.Kind=="escort" || g.PatrolRole!="" || h==null || !this.freshHome(h) || this.locked(g.UID)) return false;
    if (signet!="" && !this.signetContact(signet,g)) return false;
    if (p.isAlliedWithPlayer() && g.Kind!="auction" && signet=="") return false;
    if (this.locked(g.Cargo) && !(this.D.Locks[g.Cargo] in this.D.Contacts)) return false;
    local v=this.link("Seize",h,null,p,g);
    v.UID=this.next("seize");
    local b=this.formBattle(v,0);
    b.SideAction <- g.Kind;
    if (signet!="") b.SignetContact <- signet;
    b.Scene="hunt";
    if (!this.sideValid(b,v) || !this.takeCompany(b,p,::Const.Faction.Enemy)) return false;
    this.D.Events[v.UID] <- v;
    if (!this.assemble(b)) return false;
    g.Action <- b.UID;
    return true;
};
F.fieldOutcome <- function( g, won, uid )
{
    if (g==null || uid=="" || ("field."+uid+"."+g.UID) in this.D.History) return;
    this.D.History["field."+uid+"."+g.UID] <- { Won=won, Day=this.D.Day };
    if (won && g.Kind=="purge" && g.Source=="holy" && (this.D.Encounter==null || this.D.Encounter.Key!="E10"))
        this.resolveDuty(g.UID,"rescue");
    if (g.Kind=="auction")
    {
        if (won) this.auctionLotLost(g,true);
        return;
    }
    if (this.signed() && g.Source=="court" && g.Kind!="escort") this.opinion(uid,g.Cargo!=""?"caravan":"ordinary");
    if (this.signed() && g.Kind=="hunt" && g.Source=="holy" && won) this.opinion(uid,"hunt");
    if (!won) return;
    if (g.Cargo!="")
    {
        foreach (id,rec in clone this.D.Contacts)
            if (rec.Cargo==g.Cargo && rec.Target==g.ID && (!("Party" in rec) || rec.Party==g.UID))
                this.closeContact(id,true);
        if (g.Cargo in this.D.Shipments) this.resolveShipment(this.D.Shipments[g.Cargo],"captured");
    }
    if (g.Kind=="hunt" && g.Source=="court")
        foreach (i,material in ["misc/werewolf_pelt_item","misc/spider_silk_item","misc/vampiric_bat_membrane_item"])
            this.fixedPrize(g.UID+".hunt."+i,material);
};
F.closeSideAction <- function( v,b,result )
{
    if (!(v.Party in this.D.Parties)) return;
    local g=this.D.Parties[v.Party];
    if ("Action" in g) delete g.Action;
    if (result=="void") return;
    local won=result=="victory";
    this.fieldOutcome(g,won,b.UID);
    if (won || g.Power<=0) this.partyLost(g,won);
};
local shot=S.placeShot;
S.placeShot=function( tile )
{
    local result=shot.call(this,tile);
    if (!F.Enabled || !this.isActive() || !("Venom" in F.D.Court) || !F.D.Court.Venom || this.oath()!=this.Oath.Scourge || this.Battle==null) return result;
    foreach (t in this.area(tile))
    {
        if (t==null || !t.IsOccupiedByActor) continue;
        local a=t.getEntity();
        if (!a.isAlliedWithPlayer() && !this.isUndeadTarget(a) && !a.getCurrentProperties().IsImmuneToPoison)
            a.getSkills().add(::new("scripts/skills/effects/pale_goblin_court_poison_effect"));
    }
    return result;
};
