local mod = ::Hooks.register("z_tmp_cavalry_test_g158", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g158",{
        Title="Faction world 158", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=true,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local d=F.D,h=F.getHub("court"),n=F.hubs("north")[0],p=d.Court;
            T.caseRun(1580,"test_1580_name",function(c)
            {
                local u=M.UI, rec=M.newRecord("pegasus",{Source="loot"});
                M.storeRecord(rec);
                c.ok(u.renameMount({epoch=u.TxEpoch,uid=rec.UID,name="风铃"}).ok,"rename");
                local r=M.Traits.owned(rec.UID).Record;
                c.eq(M.unpack(M.pack(r)).GivenName,"风铃","persistent");
                c.ok(M.nameOf(r).find("风铃")!=null && u.careerSummary(r).len()>=3,"display");
                c.ok(!u.renameMount({epoch=u.TxEpoch,uid=rec.UID,name="[x]"}).ok,"markup");
                c.eq(M.deriveMount(r,"royal_pegasus","forge").GivenName,"风铃","upgrade");
            });
            T.caseRun(1581,"test_1581_court",function(c)
            {
                p.Signed=true; p.Trust=50; p.Dread=90;
                local a=h.Children[2], holy=F.getHub("holy");
                local g=F.newParty(holy,F.site(holy),F.entity(a.ID),"purge","圣廷焚巢队",F.makeFoot(holy,4));
                if (g==null) throw "no holy expedition";
                g.Facility=a.UID;
                F.requestRelief(h,a,g);
                local count=d.News.len();
                F.requestRelief(h,a,g);
                c.eq(count,d.News.len(),"dedup");
                c.eq(d.News.top().Until,p.Duty.Deadline,"deadline");
                F.fieldOutcome(g,true,"won");
                c.ok(p.Duty==null && p.Trust==62 && p.Dread==95,"relief");
                F.requestRelief(h,a,g);
                c.ok(p.Duty==null,"no duplicate");
                F.settleParty(holy,g,F.liveGroup(g.UID));
                p.NextTribute=d.Day+12;
                c.ok(F.tribute("poison","",true),"force");
                ++d.Day;
                c.ok(!F.tribute("poison","",true),"forced wait");
                d.Day+=11;
                c.ok(F.tribute("poison"),"ordinary");
                d.Day+=3;
                c.ok(F.tribute("poison","",true),"15 days");
                local actor=world.getPlayer(), flags=actor.getFlags(), saved=p.Trust;
                g={ID=actor.getID(),UID="",State="outbound",Recall=false,Facility=a.UID};
                foreach(id in ["recalled","due"])
                {
                    g.UID=id;
                    flags.set("FH_Group",id);
                    d.Parties[id] <- g;
                    c.ok(F.requestProtection(a,id,g.ID),"request");
                    F.checkProtection(d.Day+24);
                    c.ok(p.Duty!=null,"not overdue");
                    g.Recall=id=="recalled";
                    F.checkProtection(d.Day+25);
                    c.ok(p.Duty==null && (g.Recall?p.Trust==saved:p.Trust<saved),"settled "+id);
                    delete d.Parties[id];
                    g.Recall=false;
                }
                flags.remove("FH_Group");
            });
            T.caseRun(1582,"test_1582_history",function(c)
            {
                d.Day=160;
                d.Receipts.old <- {Day=1,Hub="court",Paid={Stockpile=4},Product="",Reason="Spent"};
                d.Shipments.old <- {State="returned", End=2,PartyUID="old_group",Payment="x"};
                d.Shipments.open <- {State="returning",End=-1,PartyUID="other",Payment="current"};
                d.History["field.tmp"] <- {Day=15,Won=true};
                d.History["C2.1"] <- {Day=1,Job="quest"};
                h.ShopHistory.push({Day=145,Key="old",Tier=4,Lot="z"});
                h.ShopHistory.push({Day=146,Key="keep",Tier=4,Lot="y"});
                d.Captured.voided <- {Day=10,Shipment="voided",Outcome="salvaged"};
                F.archiveOrders(160);
                c.ok(!("voided" in d.Captured) && h.ShopHistory.top().Key=="keep" && !F.eligibleGood(h,160,4,"keep"),"shop limits");
                c.ok(!("old" in d.Receipts) && !("old" in d.Shipments) && "open" in d.Shipments,"shipment bounds");
                c.ok("C2.1" in d.History && !("field.tmp" in d.History) && d.Archive.Totals["court.Spent"].Stockpile>=4,"history");
                local u=F.unit(n,"scout","pegasus",true);
                c.ok(!F.royalScout(n,u,{},41) && F.royalScout(n,u,{},40),"royal");
                n.Profile={Ready=150, Seen=140, Ratios={armor=55,pets=53}};
                c.eq(F.counterChoices(n,160).len(),2,"counter");
                c.eq(F.counterChoices(n,171).len(),0,"expires");
                local role="goblin_king_boss", b={UID="B",Enlisted={u=true},Outcomes={u={Source="court",Role=role,Dead=false,Boss=true,Fallen="Jimmy",Name="king"}}};
                F.rememberCommanders(b,{Outcome="defeat"}); F.rememberCommanders(b,{Outcome="retreat"});
                c.ok(F.commanderRecord(h,role).Title!="","title");
                b.Outcomes.u.Dead=true; b.Outcomes.u.PlayerKill <- true;
                F.rememberCommanders(b,{Outcome="victory"});
                c.ok(F.commanderRecord(h,role).Avenged,"revenge");
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
