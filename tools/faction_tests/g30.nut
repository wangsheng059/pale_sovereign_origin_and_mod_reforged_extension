local mod = ::Hooks.register("z_tmp_cavalry_test_g30", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g30",{
        Title="Faction world 30", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local D=F.D, start=D.Day, cases=0;
            T.caseRun(301,"test_301_day_curve",function(c)
            {
                local north=F.hubs("north")[0], court=F.getHub("court"), fired=0;
                local seedBalances={};
                foreach (h in F.hubs()) seedBalances[h.UID] <- h.Balance.StrategicCrowns;
                F.crisisTick();
                for (local n=1;n<=205;n++)
                {
                    D.Day=start+n;
                    foreach (home in F.hubs())
                    {
                        F.facilityDay(home);
                        foreach (fn in F.Hooks.Day) fn(home,D.Day);
                        home.LastDay=D.Day;
                        c.ok(F.reconcile(home),"ledger "+home.UID+" "+D.Day);
                        c.ok(home.Balance.StrategicCrowns>=0 && home.Balance.StrategicCrowns<=10000,"crowns "+home.UID);
                    }
                    foreach (id,g in clone D.Parties)
                    {
                        if (!(id in D.Parties)) continue;
                        local h=F.getHub(g.Source), p=F.entity(g.ID);
                        if (p==null) { F.partyLost(g); continue; }
                        if (D.Day<=g.Start) continue;
                        if (g.Cargo!="")
                        {
                            F.resolveShipment(D.Shipments[g.Cargo],g.State=="returning"?"returned":"delivered");
                            continue;
                        }
                        if (g.Kind=="engineers")
                        {
                            if (!F.arriveRepair(g,h)) F.partyLost(g,false);
                            continue;
                        }
                        if ("Native" in g)
                        {
                            c.eq(g.Tier,0,"native does not use treasury mobilization");
                            F.nativeDay(g,h,p);
                            if (g.Recall) F.settleParty(h,g,p);
                            continue;
                        }
                        if (g.Kind=="border" || g.Kind=="retinue" || g.Kind=="auction") { F.goHome(g,p); F.settleParty(h,g,p); continue; }
                        if (g.State=="returning") { F.settleParty(h,g,p); continue; }
                        local k=F.missionClass(g.Kind);
                        c.ok(k!=4 || g.Start>=101,"no early coalition");
                        c.ok(k<3 || g.Start>=101 || g.CrisisEpoch>0,"no early expedition");
                        c.ok(g.Tier==0 || g.Start>=101,"no early mobilization");
                        if (k>=3) ++fired;
                        local dest=F.entity(g.Destination);
                        if (dest==null) F.partyLost(g,false);
                        else if (k>=2) F.updateMilitary(h,g,p,dest,true);
                        else F.goHome(g,p);
                        ++cases;
                    }
                    if (n%10==0)
                    {
                        local amount=0;
                        foreach (h in F.hubs()) amount+=h.Balance.StrategicCrowns;
                        T.logPair("day_"+n,{coins=amount,operations=cases,large=fired,parties=D.Parties.len()});
                    }
                    if (n==70 || n==150)
                    {
                        D.LastDay=D.Day;

                        local saved=::MSU.Class.SerializationEmulator(::MSU.System.Serialization.SerializationMetaData);
                        F.save(saved);
                        c.ok(F.load(::MSU.Class.DeserializationEmulator(saved.getMetaData(),saved.getData())),"day snapshot");
                        F.rebind();
                        D=F.D;
                    }
                }
                c.ok(cases>0,"orders sent");
                c.ok(fired>0,"large armies");
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
