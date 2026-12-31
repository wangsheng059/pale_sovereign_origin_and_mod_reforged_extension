local S=::PaleSovereign,F=S.FH,M=S.Mounts;
F.Goods <- {
    war_lance=["lance","weapons/pale_war_lance",1400,"军用骑枪"],
    heavy_lance=["heavy_lance","weapons/pale_heavy_lance",2600,"贵族重骑士枪"],
    named_lance=["named_lance","weapons/named/named_pale_heavy_lance",6200,"名品重骑士枪"]
};
F.ArmorCost <- {
    carpet_saddle=["light",1], scale_camel_barding=["medium",1], bone_scale_serpent_armor=["medium",1],
    linen_caparison=["light",1], mail_barding=["medium",1], knight_barding=["heavy",1],
    feathered_caparison=["light",0], raptor_scale_barding=["medium",0], gryphon_mail_barding=["heavy",0],
    gryphon_plate_barding=["wing4",0], giant_spider_chitin_armor=["shell",2], bone_plate_beast_armor=["medium",1],
    bat_leather_harness=["light",0]
};
F.Catalog <- {
    north=["nag","warhorse","knight_warhorse","pegasus","royal_pegasus","tamed_gryphon","royal_gryphon","war_lance","heavy_lance","mail_barding"],
    south=["camel","war_camel","war_lance","raptor_scale_barding"],
    court=["dire_mount_wolf","tamed_direwolf","spider","venomfang_spider","cave_bat","sky_hunter_bat","giant_spider","giant_spider_chitin_armor","bone_plate_beast_armor"]
};
F.StockAssets <- {};
F.ShopCtx <- null;
F.goodInfo <- function( h, key )
{
    if (h==null || h.Destroyed || h.Frozen) return null;
    local kind="", pool=null, n=0, money=0, label="", air=false, type="item";
    if (key in this.Goods)
    {
        local row=this.Goods[key];
        kind=row[0]; money=row[2]; label=row[3];
    }
    else if (key in this.ArmorCost && key in M.Armors)
    {
        type="armor";
        local def=M.Armors[key], row=this.ArmorCost[key];
        kind=row[0];
        label=def.Name;
        money=def.Value;
        if (key=="raptor_scale_barding" && "EagleCoupon" in h && h.EagleCoupon>0) money=(money*75+99)/100;
        local pools=h.Kind=="court"?["BatBrood","WolfPack","SpiderBrood"]:h.Kind=="north"?["SkyAeriePool","WarhorsePool"]:["EaglePool","CamelSerpentPool"];
        if (row[1]>=pools.len()) return null;
        pool=pools[row[1]]; air=row[1]==0;
    }
    else if (key in M.Mounts && key in this.BeastPrice)
    {
        local def=M.Mounts[key];
        type="mount";
        n=def.Tier;
        label=def.Name;
        // Tier multipliers keep faction-shop living mounts >= 2x undead workshop/furnace crown costs
        // without altering def.Value (sell price, bone-binding, wreck repair).
        if (key=="cave_bat") money=4600;
        else
        {
            local mult = n <= 1 ? 7.0 : n == 2 ? 5.5 : 4.0;
            money = ::Math.round(def.Value * mult).tointeger();
        }
        pool=this.beastPool(h,key);
        if (pool==null) return null;
        air=this.AirPools.find(pool)!=null;
        kind=key=="giant_spider"?key:(air?"air":"ground")+n;
        if (h.State=="bat_season" && pool=="BatBrood") money=(money*85+99)/100;
    }
    else return null;
    local cost=this.priceGood(h,kind,pool);
    if (h.Kind=="south" && type!="mount" && "ShortageUntil" in h && this.D.Day<h.ShortageUntil) money=(money*110+99)/100;
    if (cost==null) return null;
    return { Key=key, Label=label, Type=type, Cost=cost, Tier=n, Price=money, Air=air, Pool=pool, Kind=kind };
};
F.supplyBlock <- function( h, info, restock=true, privilege=false )
{
    if (info==null || h==null || h.Destroyed || h.Frozen) return "供货授权已失效";
    if (h.Siege) return "城镇被围困";
    if (info.Air && !S.Flight.isEnabled()) return "飞行未启用";
    if (h.State=="embargo" && (info.Tier>=3 || info.Key=="named_lance")) return "商路已断";
    if (info.Pool!=null && !this.supplied(h,info.Pool)) return "供货设施停产";
    if (h.Kind=="north" && info.Type!="mount" && !this.operating(h,2)) return "军械库停产";
    if (!privilege)
    {
        if (h.Kind=="court")
        {
            if (!this.canCourt(info.Tier>=3?"brood":info.Tier>=2?"stock":"market")) return "王庭信用度不足";
            if ((info.Key=="giant_spider" || info.Key=="giant_spider_chitin_armor") && !this.canCourt("monopoly","spider")) return "须由蛛王派掌权且信用度达到 80";
        }
        else if (::World.Assets.getBusinessReputation()<(info.Tier>=4?1500:info.Tier==3?900:info.Tier==2?400:0)) return "战团声望不足";
    }
    if (restock && !this.eligibleGood(h,this.D.Day,info.Tier,info.Key)) return "高阶坐骑尚未到下个供货期";
    if (restock && !this.quote(h,info.Cost)) return "库存不足或须留作城防";
    return "";
};
F.stockBatch <- function( h, shop )
{
    local k=h.UID+"|"+shop, today=this.D.Day;
    if (!(k in this.D.Shops) || this.D.Shops[k].Due<=today)
    {
        if (k in this.D.Shops)
            foreach (uid,lot in this.D.Shops[k].Lots)
                {
                    if (uid in this.StockAssets) delete this.StockAssets[uid];
                    if (uid in this.Physical && lot.Buyer=="") delete this.Physical[uid];
                }
        this.D.Shops[k] <- { ShopBatchID=this.next("batch"), HubUID=h.UID, Shop=shop, Epoch=h.Epoch, Day=today, Due=today+(h.Kind=="court"?(this.submission()?10:7):3),
            Revoked=false, Opened=false, Lots={}, Offered={}, Rolled={} };
    }
    return this.D.Shops[k];
};
F.newGoodsItem <- function( info )
{
    if (info.Type=="armor") return M.makeArmorItem(M.newArmorRecord(info.Key,{ Source="shop" }));
    if (info.Type=="mount") return M.makeMountItem(M.newRecord(info.Key,{ Source="shop",Champ=false }));
    return ::new("scripts/items/"+this.Goods[info.Key][1]);
};
F.trackGood <- function( h,b,id,info,item,source )
{
    local lot={ UID=id, ShopBatchID=b.ShopBatchID, Key=info.Key, Item=item.getID(), Type=info.Type, Price=info.Price,
        Slot=-1, Source=source, Sold=false, Epoch=h.Epoch, Valid=true, Buyer="", Roll=item.getName(), Day=this.D.Day };
    b.Lots[id] <- lot;
    b.Offered[info.Key] <- id;
    if (info.Tier>=3) h.ShopHistory.push({ Day=this.D.Day, Key=info.Key, Tier=info.Tier, Lot=id });
    item.m.FH_Good <- id;
    if (source=="stash") this.StockAssets[id] <- item;
    else this.Physical[id] <- item;
    return lot;
};
F.authorizeShelf <- function( h, b, key, stash, item )
{
    if (item==null || b.Revoked || b.Epoch!=h.Epoch || key in b.Offered || h.Frozen) return false;
    local info=this.goodInfo(h,key);
    if (this.supplyBlock(h,info,true,true)!="") return false;
    local id=this.next("shelf");
    if (!this.reserve(h,id,info.Cost)) return false;
    if (stash.getItems().find(item)==null) stash.add(item);
    if (stash.getItems().find(item)==null) { this.cancel(h,id); return false; }
    this.trackGood(h,b,id,info,item,"stash");
    this.commit(h,id,null,id);
    return true;
};
F.acceptShelf <- function( stash, key, item )
{
    local ctx=this.ShopCtx;
    if (ctx==null || stash!=ctx.Stash)
    {
        stash.add(item);
        return true;
    }
    return this.authorizeShelf(ctx.Home,ctx.Batch,key,stash,item);
};
F.findStash <- function( h, shop )
{
    local site=this.site(h);
    if (site==null || this.isLocation(h)) return null;
    foreach (building in site.m.Buildings)
        if (building!=null && !::MSU.isNull(building) && building.getID()==shop) return building.getStash();
    return null;
};
F.snapshotShelf <- function( b, stash, load=false )
{
    if (b==null || stash==null) return;
    local contents=stash.getItems();
    foreach (uid,lot in b.Lots)
    {
        if (lot.Source!="stash" || lot.Sold || !lot.Valid) continue;
        if (load)
        {
            local item=lot.Slot>=0 && lot.Slot<contents.len()?contents[lot.Slot]:null;
            if (item!=null && !::MSU.isNull(item) && item.getID()==lot.Item && item.getName()==lot.Roll)
            {
                item.m.FH_Good <- uid;
                this.StockAssets[uid] <- item;
            }
        }
        local slot=uid in this.StockAssets?contents.find(this.StockAssets[uid]):null;
        if (slot!=null) { lot.Slot=slot; continue; }
        lot.Sold=true;
        lot.Buyer="player";
        if (uid in this.StockAssets) delete this.StockAssets[uid];
    }
};
F.syncGoods <- function( load=false )
{
    if (load) this.StockAssets.clear();
    foreach (b in this.D.Shops)
    {
        if (b.Revoked || b.Shop.find("building.")!=0) continue;
        local h=this.getHub(b.HubUID);
        this.snapshotShelf(b,this.findStash(h,b.Shop),load);
    }
};
F.shopBegin <- function( building, stash )
{
    this.ShopCtx=null;
    if (!this.Enabled || this.IsPreSim || this.Loading || building==null || stash==null || stash!=building.getStash()) return;
    local shop=building.getID();
    if (["building.armorsmith","building.armorsmith_oriental","building.weaponsmith","building.weaponsmith_oriental"].find(shop)==null) return;
    local home=this.of(building.getSettlement());
    if (home==null || this.isLocation(home)) return;
    local b=this.stockBatch(home,shop);
    this.snapshotShelf(b,stash);
    this.ShopCtx={ Home=home, Batch=b, Stash=stash };
};
F.fillStrategic <- function( building, stash )
{
    local ctx=this.ShopCtx;
    if (ctx==null || ctx.Stash!=stash) return false;
    local h=ctx.Home, b=ctx.Batch;
    foreach (item in clone stash.getItems())
    {
        if (item==null || ::MSU.isNull(item) || item.getID()!="weapon.named_pale_heavy_lance") continue;
        if (b.Opened || !this.authorizeShelf(h,b,"named_lance",stash,item)) stash.remove(item);
    }
    if (b.Revoked || h.Frozen || b.Epoch!=h.Epoch) return true;
    if (!b.Opened) { b.Opened=true; return false; }
    foreach (uid,lot in b.Lots)
    {
        if (!lot.Sold && lot.Valid && uid in this.StockAssets && stash.getItems().find(this.StockAssets[uid])==null)
            stash.add(this.StockAssets[uid]);
    }
    stash.sort();
    return true;
};
F.Hooks.Rebind.push(@() F.syncGoods(true));
F.Hooks.Ownership.push(function(h,tx)
{
    foreach (b in F.D.Shops)
    {
        if (b.HubUID!=h.UID || b.Revoked || b.Epoch==h.Epoch) continue;
        b.Revoked=true;
        foreach (uid,lot in b.Lots)
        {
            lot.Valid=false;
            if (uid in F.StockAssets) delete F.StockAssets[uid];
            if (uid in F.Physical && lot.Buyer=="") delete F.Physical[uid];
        }
    }
});
F.findGoods <- function( h, key )
{
    foreach (k,b in this.D.Shops)
    {
        if (b.HubUID!=h.UID || b.Epoch!=h.Epoch || b.Revoked || !(key in b.Offered)) continue;
        local lot=b.Lots[b.Offered[key]];
        if (lot.Source=="stash") this.snapshotShelf(b,this.findStash(h,b.Shop));
        if (lot.Valid && !lot.Sold && lot.Buyer=="") return lot;
    }
    return null;
};
F.orderBlock <- function( h, key, privilege=false )
{
    local info=this.goodInfo(h,key);
    if (info==null) return "本地没有这种配货";
    local existing=this.findGoods(h,key);
    if (existing!=null) return this.supplyBlock(h,info,false,privilege);
    local b=this.stockBatch(h,"order");
    if (b.Epoch!=h.Epoch || b.Revoked) return "本轮供货授权已撤销";
    if (key in b.Offered) return "本轮配额已用完";
    return this.supplyBlock(h,info,true,privilege);
};
F.orderGoods <- function( h, key, privilege=false, channel="order" )
{
    if (this.orderBlock(h,key,privilege)!="") return null;
    local previous=this.findGoods(h,key);
    if (previous!=null) return previous;
    local info=this.goodInfo(h,key), b=this.stockBatch(h,channel);
    if (b.Revoked || b.Epoch!=h.Epoch || key in b.Offered) return null;
    local id=this.next("supply"), item=null;
    if (!this.reserve(h,id,info.Cost)) return null;
    try
    {
        item=this.newGoodsItem(info);
        if (item==null || ::MSU.isNull(item)) { this.cancel(h,id); return null; }
    }
    catch (e) { this.cancel(h,id); throw e; }
    if (this.commit(h,id,null,id)==null) return null;
    return this.trackGood(h,b,id,info,item,channel);
};
F.goodObject <- function( lot )
{
    if (lot==null || lot.Sold || !lot.Valid) return null;
    if (lot.UID in this.StockAssets) return this.StockAssets[lot.UID];
    if (lot.UID in this.Physical) return this.Physical[lot.UID];
    return null;
};
F.withdrawGood <- function( h, lot )
{
    if (lot.Source!="stash") return this.goodObject(lot);
    local item=this.goodObject(lot);
    if (item==null) return null;
    foreach (b in this.D.Shops)
    {
        if (b.ShopBatchID!=lot.ShopBatchID) continue;
        local stash=this.findStash(h,b.Shop);
        if (stash==null || stash.getItems().find(item)==null) return null;
        stash.remove(item);
        if (stash.getItems().find(item)!=null) return null;
        delete this.StockAssets[lot.UID];
        this.Physical[lot.UID] <- item;
        lot.Source="order";
        return item;
    }
    return null;
};
F.releaseGood <- function( h, lot, buyer )
{
    if (h==null || lot==null || buyer=="" || lot.Sold || !lot.Valid || (lot.Buyer!="" && lot.Buyer!=buyer)) return false;
    local item=this.withdrawGood(h,lot);
    if (item==null) return false;
    local ok=false, uid=lot.UID;
    if (lot.Type=="mount") ok=this.packMountPrize(uid,item.getRecord());
    else if (lot.Type=="armor")
    {
        local rec=item.getRecord();
        ok=M.storeRecord(rec,true);
        if (!ok) foreach (entry in M.getPending()) if (entry.IsArmor && entry.Record.UID==rec.UID) ok=true;
    }
    else ok=this.holdItem(uid,[item]);
    if (!ok) return false;
    lot.Buyer=buyer;
    lot.Sold=true;
    delete this.Physical[uid];
    return true;
};
F.purchase <- function( h, key, quoteUID, marks=false )
{
    if (h==null || h.Destroyed || h.Frozen || !(h.Kind in this.Catalog)) return false;
    local w=::World.Assets, t=this.D.Tourney;
    if (marks && (h.Kind!="north" || !(key in this.TicketPrice) || this.site(h)==null)) return false;
    if (!marks && this.Catalog[h.Kind].find(key)==null) return false;
    local b=this.stockBatch(h,"order");
    if (b.ShopBatchID!=quoteUID || b.Epoch!=h.Epoch || b.Revoked || this.orderBlock(h,key,marks)!="") return false;
    local info=this.goodInfo(h,key), cost=marks?this.TicketPrice[key]:info.Price;
    if (marks && (t.Marks<cost || key=="royal_gryphon" && t.Claimed) || !marks && w.getMoney()<cost) return false;
    local lot=this.orderGoods(h,key,marks);
    if (lot==null || !this.releaseGood(h,lot,marks?"tourney":"player")) return false;
    if (marks)
    {
        t.Marks-=cost;
        if (key=="royal_gryphon") t.Claimed=true;
    }
    else
    {
        w.addMoney(-cost);
        if (h.Kind=="court") this.tradeIncome(h,cost,lot.UID);
        if (key=="raptor_scale_barding" && "EagleCoupon" in h && h.EagleCoupon>0) --h.EagleCoupon;
    }
    return true;
};
F.TicketPrice <- { war_lance=2,mail_barding=2,knight_warhorse=4,heavy_lance=5,royal_pegasus=6,named_lance=8,tamed_gryphon=10,royal_gryphon=14 };
F.Hooks.Init.push(function(h)
{
    if (!("Marks" in F.D.Tourney)) F.D.Tourney={ Marks=0, Claimed=false, Host="", First=30, Next=30, Cycle=0, Deadline=0, Last=-1, Winner="", Current=null };
});
