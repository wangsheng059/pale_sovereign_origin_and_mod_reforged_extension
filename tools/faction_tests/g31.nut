local mod = ::Hooks.register("z_tmp_cavalry_test_g31", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g31",{
        Title="Faction world 31", Kind="world", Scenario="scenario.pale_sovereign", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local D=F.D, h=F.getHub("holy"), W=::World;
            local create=function(role)
            {
                local g=F.prepareBorder(h,role);
                if (g==null) throw "Unable to form "+role+" troops="+S.getCrusaderFaction().getUnits().len()+" available="+F.canDispatch(h,"border",F.localDestination(h))+" staged="+S.crusaderStage();
                return g;
            };
            T.caseRun(311,"test_311_sally",function(c)
            {
                c.eq(F.prepareBorder(h,"grandmaster"),null,"stage 0");
                S.set("CrusaderStage",1);
                D.Day=120;
                foreach (id,g0 in clone F.D.Parties)
                    if (g0.Source=="holy" && "Native" in g0 && g0.Kind=="patrol")
                        F.settleParty(F.getHub("holy"),g0,F.entity(g0.ID));
                foreach (pool,_ in h.Balance) h.Balance[pool]=400;
                local a=create("grandmaster"), b=create("witch_master");
                c.eq(h.Away.len(),2,"two leaders");
                c.eq(F.site(h).getTroops().len(),31,"two away");
                c.eq(F.prepareBorder(h,"grandmaster"),null,"no duplicate");
                foreach (g in [a,b])
                {
                    local p=F.entity(g.ID);
                    c.eq(p.getFlags().get("PaleBossPatrol"),g.PatrolRole,"flag");
                    c.eq(p.getFlags().has("PaleInquisitionSquad"),false,"separate");
                    local n=0;
                    foreach (t in p.getTroops())
                        if (t.FH_Profile.Boss)
                        {
                            ++n;
                            c.eq(t.FH_Profile.PatrolID,g.UID,"patrol id");
                            c.eq(t.FH_Profile.Role,g.PatrolRole,"matching leader");
                        }
                    c.eq(n,1,"one leader");
                    c.eq(g.Members.top().PaidAmount,0,"no mount charge");
                }
                F.recallBorder(h);
                c.eq(h.Away.len(),0,"returned");
                c.eq(F.site(h).getTroops().len(),33,"all home");
                c.eq(F.peekEscape(),null,"no story");
                c.eq(a.UID in D.Parties,false,"despawn");
            });
            T.caseRun(312,"test_312_partial_loss",function(c)
            {
                local a=create("witch_master"), p=F.entity(a.ID);
                local n=p.getTroops().len();
                p.getTroops().pop();
                F.checkOffscreen(a,p);
                c.eq(p.getTroops().len(),n-1,"survivors");
                c.eq(p.getFlags().has("PaleBossPatrol"),false,"loss flag clear");
                c.eq(F.borderState("witch_master").State,"hq","home");
                c.eq(F.borderState("witch_master").Next,140,"cooldown");
                c.eq(F.prepareBorder(h,"witch_master"),null,"no early return");
                c.eq(F.peekEscape(),null,"no story");
                F.partyLost(a);
                c.eq(F.peekEscape(),null,"no late story");
            });
            T.caseRun(313,"test_313_losses",function(c)
            {
                D.Day+=21;
                local a=create("grandmaster"), b=create("witch_master");
                a.Opponent <- "灰狼侍卫";
                a.Battle=F.next("test");
                b.Battle=F.next("test");
                local p=F.entity(a.ID);
                p.getTroops().clear();
                p.onCombatLost();
                c.eq(F.peekEscape().Victor,"灰狼侍卫","rival");
                F.resolveBorderBattle(b,true);
                c.eq(F.borderState("grandmaster").EscapeNotice.len(),1,"one report");
                c.eq(F.borderState("witch_master").EscapeNotice.len(),1,"two reports");
                c.eq(F.endPatrol(b,true,true),false,"duplicate");
                c.eq(F.borderState("witch_master").EscapeNotice[0].Victor,"player","player");
                F.endParty(b);
                S.onCrusaderHQDestroyedSettlement();
                c.eq(F.prepareBorder(h,"grandmaster"),null,"stage 2");
                c.eq(F.borderState("grandmaster").Lost,true,"final");
                c.eq(F.endPatrol(a,true,true),false,"late outcome");
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
