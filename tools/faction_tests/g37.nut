local mod = ::Hooks.register("z_tmp_cavalry_test_g37", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g37",{
        Title="Faction world 37", Kind="world", Scenario="scenario.early_access", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local W=::World, D=F.D, h=F.hubs("north")[0], town=F.site(h), MC=M.Content;
            D.Day=150;
            W.Assets.addMoney(25000);
            W.Assets.addBusinessReputation(2500);
            foreach (pool,value in h.Cap) F.credit(h,pool,value-h.Balance[pool]);
            T.caseRun(371,"test_371_equipment_shop",function(c)
            {
                local counts=0, sites=0;
                foreach (home in F.hubs())
                {
                    if (F.isLocation(home)) continue;
                    local t=F.site(home);
                    t.resetShop();
                    t.updateShop(true);
                    local old=clone home.Balance, oldID=[];
                    foreach (b in D.Shops)
                    {
                        if (b.HubUID!=home.UID || b.Shop.find("building.")!=0) continue;
                        ++sites;
                        foreach (id,lot in b.Lots)
                        {
                            ++counts;
                            c.ok(id in D.Receipts,"paid");
                            oldID.push(id);
                        }
                    }
                    t.resetShop();
                    t.updateShop(true);
                    foreach (k,v in old) c.eq(home.Balance[k],v,"one debit "+k);
                    foreach (id in oldID)
                    {
                        c.ok(id in F.StockAssets,"reused");
                        local item=F.StockAssets[id];
                        c.eq(item.m.FH_Good,id,"tag");
                    }
                    c.ok(F.reconcile(home),"balanced");
                }
                c.ok(sites>0 && counts>0,"actual stores "+sites+"/"+counts);
            });
            T.caseRun(372,"test_372_quartermaster",function(c)
            {
                local b=F.stockBatch(h,"order"), uid=b.ShopBatchID, purse=W.Assets.getMoney();
                local old=h.Balance.WarhorsePool, armory=h.Balance.Armory;
                local lot=F.orderGoods(h,"knight_warhorse");
                if (lot==null) throw F.orderBlock(h,"knight_warhorse");
                local rec=F.goodObject(lot).getRecord();
                c.eq(h.Balance.WarhorsePool,old-40,"T3 horse");
                c.eq(h.Balance.Armory,armory-16,"T3 common");
                c.eq(F.orderGoods(h,"knight_warhorse").UID,lot.UID,"same issue");
                D.Tourney.Marks=16;
                c.ok(F.purchase(h,"knight_warhorse",uid,true),"redeem");
                c.eq(D.Tourney.Marks,12,"ticket");
                c.eq(h.Balance.WarhorsePool,old-40,"no repurchase");
                c.eq(W.Assets.getMoney(),purse,"not cash");
                c.ok(!F.purchase(h,"knight_warhorse",uid,true),"sold");
                c.ok(F.purchase(h,"royal_gryphon",uid,false),"T4");
                c.ok(F.orderBlock(h,"royal_pegasus",true)!="","two in week");
                D.Day+=7;
                c.ok(F.orderBlock(h,"royal_gryphon",true)!="","T4 cap");
                c.eq(F.orderBlock(h,"royal_pegasus",true),"","T3 ready");
                c.ok(!F.purchase(h,"royal_pegasus",uid,true),"old batch");
                c.eq(D.Tourney.Marks,12,"no marks lost");
                D.Day+=8;
                F.credit(h,"SkyAeriePool",100);
                F.credit(h,"Armory",100);
                D.Tourney.Marks=30;
                c.ok(F.purchase(h,"royal_gryphon",F.stockBatch(h,"order").ShopBatchID,true),"royal token");
                c.ok(D.Tourney.Claimed,"once");
                D.Day+=16;
                c.ok(!F.purchase(h,"royal_gryphon",F.stockBatch(h,"order").ShopBatchID,true),"no second token");
                c.ok(F.reconcile(h),"ledger");
            });
            T.caseRun(373,"test_373_sold",function(c)
            {
                local visits=0;
                foreach (b in D.Shops)
                {
                    if (b.Shop.find("building.")!=0) continue;
                    local home=F.getHub(b.HubUID), t=F.site(home), stash=F.findStash(home,b.Shop);
                    local key="";
                    foreach (uid,lot in b.Lots)
                    {
                        if (!(uid in F.StockAssets) || lot.Sold) continue;
                        local obj=F.StockAssets[uid];
                        stash.remove(obj);
                        F.snapshotShelf(b,stash);
                        c.ok(lot.Sold && !(uid in F.StockAssets),"sold");
                        key=uid;
                        break;
                    }
                    if (key=="") continue;
                    ++visits;
                    if (visits>=2) break;
                }
                c.ok(visits>0,"seen");
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
