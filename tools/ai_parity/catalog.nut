// Candidate-only AI parity diagnostics. No persistent campaign changes.
local mod = ::Hooks.register("z_tmp_cavalry_test_g63catalog", "1.0.0", "AI parity: catalog");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});

mod.queue([">mod_msu", ">mod_local_rules", ">mod_modular_vanilla", ">mod_reforged", ">mod_pale_sovereign"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, M = S.Mounts;

    T.registerGroup(mod, "g63catalog", {
        Title = "AI parity: catalog",
        Kind = "tactical",
        Scenario = "scenario.pale_sovereign",
        Seed = "AIVSIXTREE",
        Affixes = /*AFFIXES*/false,
        ArenaW = 12,
        ArenaH = 10,
        OnTactical = function( _ts, _arena, _done )
        {
            T.caseRun(630, "catalog", function(c)
            {
                local scripts = /*SCRIPTS*/[];
                local good = 0;
                foreach (p in scripts)
                {
                    local fields = { id = "-", state = "unavailable" };
                    // UC requires a child perk to set the key before its abstract create().
                    if (p == "scripts/skills/perks/uc_perk_stub")
                    {
                        fields.state = "abstract";
                        T.logPair(p, fields);
                        continue;
                    }
                    try
                    {
                        local obj = ::new(p);
                        fields.state = "created";
                        local key = obj.getID();
                        if (key != null && typeof key == "string" && key.len() > 0)
                        {
                            fields.id = key;
                            fields.state = "identified";
                            ++good;
                        }
                        if (p.find("scripts/skills/actives/") == 0)
                        {
                            fields.ap <- obj.m.ActionPointCost;
                            fields.fat <- obj.m.FatigueCost;
                            fields.lo <- obj.m.MinRange;
                            fields.hi <- obj.m.MaxRange;
                            fields.attack <- obj.m.IsAttack ? 1 : 0;
                            fields.ranged <- obj.m.IsRanged ? 1 : 0;
                            fields.target <- obj.m.IsTargeted ? 1 : 0;
                            fields.visible <- obj.m.IsVisibleTileNeeded ? 1 : 0;
                            fields.aoe <- obj.isAOE() ? 1 : 0;
                            fields.active <- obj.isActive() ? 1 : 0;
                        }
                        if (p.find("scripts/items/") == 0)
                        {
                            fields.slot <- obj.getSlotType();
                            fields.type <- obj.getItemType();
                        }
                    }
                    catch (e) { fields.partial <- 1; }
                    T.logPair(p, fields);
                }
                foreach (id, def in M.Mounts)
                    T.logPair("mount/" + id, { family = def.Family, tier = def.Tier, dur = def.Durability });
                foreach (id, def in M.Armors)
                    T.logPair("saddle/" + id, { kind = "saddle" });
                c.ok(good > 0 && good * 10 >= scripts.len() * 8, "live objects have concrete IDs");
                c.ok(M.Mounts.len() > 40, "mount registry loaded");
            });
            _done();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
