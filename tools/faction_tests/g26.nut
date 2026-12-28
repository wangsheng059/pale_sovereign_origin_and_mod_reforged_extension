local mod = ::Hooks.register("z_tmp_cavalry_test_g26", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g26",{
        Title="Faction world 26", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local enemy = ::Const.Faction.Enemy, pale = S.isActive(), h = F.getHub("court"), stash=::World.Assets.getStash(), capacity=stash.getCapacity();
            T.caseRun(260,"test_260_ledger",function(c)
            {
                c.eq(pale,true,"origin");
                c.ok(h!=null && h.Roster.len()==42,"guard");
                local initial=S.get("Legend.Goblin");
                S.markLegend("Goblin");
                c.eq(S.get("Legend.Goblin"),initial,"no false positive");
                S.recordLegend(F.site(h));
                c.eq(S.get("Legend.Goblin"),initial,"no combat");
                local loot=[];
                F.site(h).onDropLootForPlayer(loot);
                foreach (it in loot) c.ok(it==null || !("ClassNameHash" in it) || S.scriptBase(::IO.scriptFilenameByHash(it.ClassNameHash))!="emperors_countenance","face blocked");
                c.ok(loot.len()>0,"ordinary loot retained");
                foreach (row in F.hubs())
                {
                    if (row.Kind=="holy") continue;
                    foreach (u in row.Roster) if (u.Boss) row.FirstKills[u.Role] <- "won";
                    local receipt={Valid=true,Outcome="victory"}, battle=F.battleSession("won",row,row.Kind=="court"?"location":"assault",enemy);
                    F.rewardBattle(row,battle,receipt);
                    F.rewardBattle(row,battle,receipt);
                }
                local n=0,j=0;
                foreach (k,r in F.D.Rewards)
                {
                    if (k.find("FirstLoot.")==0 && r.Kind=="asset") ++n;
                    if (k.find("FirstJade.")==0) ++j;
                }
                c.eq(n,3+2*F.hubs("north").len()+2*F.hubs("south").len(),"all weapons");
                c.eq(j,pale?7:0,"jade count");
                c.eq(S.get("Legend.Goblin"),pale?1:0,"legend");
                c.ok(F.D.Rewards["FirstMount.goblin_marshal_boss"].RollResolved,"one roll");
                c.eq(F.D.Rewards["FirstMount.goblin_king_boss"].Path,pale?"undead_giant_spider":"giant_spider","origin mount");
            });
            T.caseRun(261,"test_261_raid_awards",function(c)
            {
                local town=F.hubs("north")[0], a=town.Children[0], before=town.Balance.SkyAeriePool;
                a.Active=false; a.Damage=1;
                c.ok(!F.raidPrize(town,a,false),"AI no reward");
                c.ok(F.raidPrize(town,a,true),"claim first");
                c.ok(!F.raidPrize(town,a,true),"siege duplicate");
                c.eq(town.Balance.SkyAeriePool,before,"free initial stock");
                foreach(pair in [[60,2,0],[25,1,0],[24,0,24]])
                {
                    a.Damage++; town.Balance.SkyAeriePool=pair[0]*4;
                    c.ok(F.raidPrize(town,a,true),"repeat");
                    c.eq(town.Balance.SkyAeriePool,pair[2]*4,"exact cost");
                    c.eq(F.D.Rewards["Raid."+town.UID+"."+a.Slot+"."+a.Damage].Count,pair[1],"yield");
                }
            });
            T.caseRun(262,"test_262_claim",function(c)
            {
                stash.clear();
                for (local i=0;i<capacity+4 && stash.hasEmptySlot();i++) stash.add(::new("scripts/items/weapons/dagger"));
                c.ok(!stash.hasEmptySlot(),"full");
                local w=F.legend("sun_bow");
                w.setCondition(42);
                c.ok(F.holdItem("pending.test",[w]),"stored exact");
                local r=F.D.Rewards["pending.test"];
                c.eq(r.State,"reserved_pending","deferred");
                c.ok(F.mountPrize("pending.mount","giant_spider"),"mount queued");
                c.eq(F.D.Rewards["pending.mount"].State,"reserved_pending","mount pending");
                stash.clear();
                c.eq(F.claimItems(r),1,"delivered");
                c.ok(stash.getItems().find(w)!=null && w.getCondition()==42,"same item");
                c.eq(F.claimItems(r),0,"no reissue");
                c.ok(M.claimPending()>0,"mount claimed");
                c.eq(F.D.Rewards["pending.mount"].State,"delivered","mark uid");

                local saved=::MSU.Class.SerializationEmulator(::MSU.System.Serialization.SerializationMetaData);
                F.save(saved);
                c.ok(F.load(::MSU.Class.DeserializationEmulator(saved.getMetaData(),saved.getData())),"serialized rewards");
                c.ok(!F.mountPrize("pending.mount","giant_spider"),"no replay");
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
