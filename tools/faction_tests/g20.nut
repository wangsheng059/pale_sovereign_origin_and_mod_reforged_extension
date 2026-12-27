local mod = ::Hooks.register("z_tmp_cavalry_test_g20", "1.0.0", "Site provider live checks");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod, "g20", {
        Title = "Settlement ownership and Stronghold isolation",
        Kind = "world", Scenario = "scenario.pale_sovereign", Seed = "CAVTESTG15",
        OnWorld = function( world, done )
        {
            local town = null;
            foreach (s in ::World.EntityManager.getSettlements())
                if (C.canTarget(s) && !s.isMilitary() && s.getOwner() != null && !s.getOwner().isNull()
                    && s.getFactionOfType(::Const.FactionType.Settlement) != null) { town = s; break; }
            T.caseRun(201, "test_201_baseline", function(c)
            {
                c.eq(C.Version, "1.1.0", "Conquest");
                c.eq(H.Version, "2.18.1", "Stronghold");
                c.ok(town != null, "ordinary town");
                c.eq(C.getEventFor(town), "event.conquest_assault", "assault");
                c.eq(C.Garrison[3].HoldChance, 75, "base garrison");
                c.eq(C.getRepairCost(town), C.getRuined(town).len() * 400, "repair");
                c.ok(C.getDefenderFaction(town).getID() != town.getFaction(), "owner and civilian");
                c.Notes.push("town=" + town.getID() + " settlements=" + ::World.EntityManager.getSettlements().len()
                    + " faction=" + town.getFaction() + " owner=" + C.getDefenderFaction(town).getID());
            });
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
