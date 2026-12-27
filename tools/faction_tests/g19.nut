local mod = ::Hooks.register("z_tmp_cavalry_test_g19", "1.0.0", "Site provider live checks");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, C = ::Conquest, H = ::Stronghold;
    T.registerGroup(mod, "g19", {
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
            if ("SiteAPIVersion" in H)
            {
                T.caseRun(202, "test_202_isolation", function(c)
                {
                    c.ok(S.FH.Ready, "bound once");
                    local em = ::World.EntityManager.get(), saved = em.getSettlements, count = em.getSettlements().len();
                    local nested = H.withoutBases(em, function()
                    {
                        return H.withoutBases(em, function() { return em.getSettlements().len(); }, [this]);
                    }, [this]);
                    c.ok(nested == count && em.getSettlements == saved, "nested unwind");
                    c.eq(em.getSettlements().len(), count, "enumeration");
                    local caught = false;
                    try
                    {
                        H.withoutBases(em, function()
                        {
                            H.withoutBases(em, function() { throw "nested stop"; }, [this]);
                        }, [this]);
                    }
                    catch (e) { caught = e == "nested stop"; }
                    c.ok(caught && em.getSettlements == saved, "exception restore");
                    local flags = town.getFlags();
                    flags.set("IsPlayerBase", true);
                    flags.set("IsMainBase", false);
                    c.eq(C.describeSite(town).SiteKind, "hamlet", "hamlet first");
                    c.ok(!C.canTarget(town), "exclude player village");
                    flags.remove("IsPlayerBase");
                    flags.remove("IsMainBase");
                    c.eq(H.listBases().len(), 0, "new campaign");
                });
                T.caseRun(203, "test_203_transfer", function(c)
                {
                    local d = C.describeSite(town), old = C.getDefenderFaction(town), civ = town.getFaction();
                    local request = C.makeRequest(town, "ConquestAssault");
                    c.ok(C.matchesRequest(request), "initial window");
                    C.capture(town);
                    c.ok(C.isOwnedByPlayer(town), "captured");
                    c.eq(C.describeSite(town).OwnershipEpoch, d.OwnershipEpoch + 1, "one transfer");
                    c.ok(!C.matchesRequest(request), "stale request");
                    c.eq(town.getFaction(), civ, "civilian first");
                    foreach (a in town.getAttachedLocations()) c.eq(a.getFaction(), civ, "attached");
                    C.capture(town);
                    c.eq(C.describeSite(town).OwnershipEpoch, d.OwnershipEpoch + 1, "reentry");
                    local f = town.getFlags();
                    f.set("PaleConquestMode", 1);
                    f.set("ConquestGarrison", 2);
                    f.set("ConquestProsperity", 6);
                    C.onSiegeLost(town);
                    c.ok(C.isOwnedByPlayer(town) && S.conquestMode(town) == 1, "no empty loss");
                    C.startSiege(town, old);
                    c.ok(C.onSiegeLost(town), "loss committed");
                    c.eq(C.ownerID(town), old.getID(), "restored");
                    c.eq(f.getAsInt("PaleConquestMode"), 0, "governance cleared");
                    c.eq(f.getAsInt("ConquestGarrison"), 0, "garrison cleared");
                    c.eq(f.getAsInt("ConquestProsperity"), 3, "halved once");
                    c.eq(C.describeSite(town).OwnershipEpoch, d.OwnershipEpoch + 2, "second transfer");
                    c.ok(!C.matchesRequest(request), "same owner stale epoch");
                    c.ok(!f.has("FH_TransferStep"), "no pending housekeeping");
                });
            }
            done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
