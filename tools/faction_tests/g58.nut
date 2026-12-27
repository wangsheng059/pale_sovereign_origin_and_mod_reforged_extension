local mod = ::Hooks.register("z_tmp_cavalry_test_g58", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g58",{
        Title="Faction world 58", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local D=F.D,h=F.getHub("court"),w=::World.Assets,api=::World.Contracts;
            D.Day=160;
            w.addMoney(9000);
            w.addBusinessReputation(2000);
            D.Court.Proof="头目";D.Court.Invited=true;
            F.signPact();
            F.opinion("fixture","trust",[50,10]);
            local player=world.getPlayer(), court=D.Court;
            player.setPos(F.site(h).getPos());
            w.addMoney(30000);
            foreach (key,n in h.Cap) F.credit(h,key,n-h.Balance[key]);
            T.caseRun(581,"test_581_shelf",function(c)
            {
                c.ok(court.LastStock==D.Day && court.Inventory.len()==F.Bazaar.len(),"cycle");
                c.eq(F.bazaarPrice("paste"),256,"joint discount once");
                local start=w.getMoney(), n=court.Inventory.paste;
                c.ok(F.buyBazaar("paste",court.LastStock),"buy");
                c.eq(w.getMoney()-start,-256,"paid");
                F.shelfDay(h,D.Day);
                c.eq(court.Inventory.paste,n-1,"same stock");
                local stamp=court.LastStock;
                D.Day+=7;
                F.shelfDay(h,D.Day);
                c.ok(!F.buyBazaar("paste",stamp),"stale");
                local silk=::new("scripts/items/misc/spider_silk_item"), stash=w.getStash();
                stash.add(silk);
                local it=F.tradeCandidate("silk"), i=it.getInstanceID();
                c.ok(F.sellMaterial("silk",i),"sell");
                c.ok(!F.sellMaterial("silk",i,true),"not resold");
                c.ok(F.tradeBlock("spider_coffin")=="","brood");
                c.ok(F.buyBazaar("spider_coffin",D.Day),"coffin");
                c.ok(F.tradeBlock("spider_coffin")!="","limited");
                c.ok(F.makeAnimal("BGP_direwolf")!=null && F.makeAnimal("VampiricBat")!=null,"companions");
                c.ok(F.reconcile(h),"fees");
            });
            T.caseRun(582,"test_582_auction",function(c)
            {
                D.Day=court.NextAuction;
                court.Captives=2;
                F.marketDay(h,D.Day);
                local sale=court.Auction;
                c.ok(sale!=null && sale.Lots.len()==3,"three lots");
                c.eq(sale.End-D.Day,5,"window");
                c.eq(court.NextAuction-D.Day,18,"cycle");
                local id=sale.Lots[0], lot=D.AuctionLots[id], weapon=F.saleObject(id), start=w.getMoney();
                c.ok(weapon!=null && weapon.isItemType(::Const.Items.ItemType.Named),"named");
                local first=lot.Next;
                c.ok(F.raiseBid(id,first),"bid");
                c.ok(!F.raiseBid(id,first),"stale");
                c.eq(w.getMoney(),start-first,"charged");
                c.ok(F.saleObject(id)==weapon,"same");
                while (lot.State=="open") if(!F.raiseBid(id,lot.Next)) throw "cannot bid";
                c.eq(w.getMoney(),start-lot.Paid,"difference");
                c.ok(F.saleObject(id)==null && D.Rewards[id].State=="delivered","delivered");
                c.ok(!F.deliverLot(lot,"other") && w.getStash().getItems().find(weapon)!=null,"original item");
                id=sale.Lots[1];lot=D.AuctionLots[id];
                local animal=F.saleObject(id), before=w.getMoney(),trust=court.Trust;
                c.ok(F.raiseBid(id,lot.Next) && F.passBid(id,lot.Next),"withdraw");
                c.eq(w.getMoney(),before,"refund");
                local g=D.Parties[lot.Carrier], p=F.liveGroup(g.UID);
                c.ok(F.saleObject(id)==animal && p.getFlags().get("FH_AuctionLot")==id,"same item travels");
                c.ok(!F.raiseBid(id,lot.Next),"closed");
                c.ok(F.auctionLotLost(g,true),"taken");
                c.eq(court.Trust,trust-15,"trust");
                c.ok(w.getStash().getItems().find(animal)!=null,"same real item");
                c.ok(!F.auctionLotLost(g,true),"no duplicate");
                F.endParty(g);
                D.Day+=5;
                F.marketDay(h,D.Day);
                c.eq(court.Auction,null,"closed");
                c.ok(F.reconcile(h),"balanced");
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
