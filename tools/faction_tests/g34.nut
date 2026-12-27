local mod = ::Hooks.register("z_tmp_cavalry_test_g34", "1.0.0", "Faction live map");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod,"g34",{
        Title="Faction world 34", Kind="world", Scenario="scenario.early_access", Seed="CAVTESTG15", Affixes=false,
        OnWorld=function(world,done)
        {
            local F=S.FH, M=S.Mounts;
            local h=F.getHub("court"), s=F.site(h), W=::World, c0=F.D.Court;
            T.caseRun(341,"test_341_burn",function(c)
            {
                local claim={ Valid=true, Outcome="victory", SourceEpoch=h.Epoch, BattleUID="direct" };
                c.ok(!F.signed() && !F.inviteReady(false) && !F.on("GoblinPaleDiplomacy"),"standard");
                c.ok(F.onLocationVictory(h,claim),"win");
                c.ok(!F.decideCourt(true,claim.BattleUID),"no conversion");
                c.ok(F.decideCourt(false,claim.BattleUID),"burn");
                c.eq(c0.Outcome,"A","A");
                c.ok(h.Destroyed && F.site(h)==null,"gone");
                c.ok(W.Flags.get("IsGoblinCityDestroyed"),"flag");
                c.ok(!F.decideCourt(false,claim.BattleUID),"no second");
                foreach (a in h.Children) c.eq(F.entity(a.ID),null,"no satellite");
                F.rebind();
                c.eq(F.site(h),null,"no rebirth");
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
