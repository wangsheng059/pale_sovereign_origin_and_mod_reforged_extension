// Candidate-only AI parity diagnostics. No persistent campaign changes.
local mod = ::Hooks.register("z_tmp_cavalry_test_g63units", "1.0.0", "AI parity: units");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});

mod.queue([">mod_msu", ">mod_local_rules", ">mod_modular_vanilla", ">mod_reforged", ">mod_pale_sovereign"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, M = S.Mounts;
    /*ROSTER_HELPERS*/
    local function hostFaction( path )
    {
        foreach (part in ["conscript", "officer", "gunner", "engineer", "mortar", "assassin", "gladiator", "slave", "southern", "desert_", "executioner"])
            if (path.find(part) != null)
                return ::World.FactionManager.getFactionOfType(::Const.FactionType.OrientalCityState).getID();
        return ::World.FactionManager.getFactionOfType(::Const.FactionType.NobleHouse).getID();
    }
    T.registerGroup(mod, "g63units", {
        Title = "AI parity: units",
        Kind = "tactical",
        Scenario = "scenario.pale_sovereign",
        Seed = "AIVSIXTREE",
        Affixes = /*AFFIXES*/false,
        ArenaW = 12,
        ArenaH = 10,
        OnTactical = function( _ts, _arena, _done )
        {
            local scripts = /*SCRIPTS*/[], variants = {}, tasks = [];
            foreach (def in ::Const.World.Spawn.Troops)
                if (typeof def == "table" && "Script" in def && "Variant" in def && def.Variant > 0)
                    variants[def.Script] <- true;
            foreach (path in scripts)
            {
                tasks.push([path, false]);
                if (path in variants) tasks.push([path, true]);
            }
            foreach (id, trait in M.Traits.Registry)
                T.logPair("mount_trait/" + id, { pool = trait.Pool, polarity = trait.Polarity });
            local c = T.newChecker(), at = 0, advance = null;
            /*ROSTER_INIT*/
            advance = function()
            {
                for (local n = 0; n < 6 && at < tasks.len(); ++n, ++at)
                {
                    local path = tasks[at][0], champ = tasks[at][1], unit = null;
                    local fields = { variant = champ ? 1 : 0, stage = "spawn" };
                    ::logInfo("[AI_SCOPE] " + path);
                    try
                    {
                        unit = T.spawnUnit(path, hostFaction(path), _arena.X + 1 + at % 8, _arena.Y + 1 + at % 5, false);
                        fields.stage = "equip";
                        if (champ) unit.makeMiniboss();
                        unit.assignRandomEquipment();
                        unit.setFaction(::Const.Faction.Enemy);
                        fields.stage = "spawned";
                        unit.onSpawned();
                        fields.stage = "read";
                        local agent = unit.getAIAgent(), acts = "", other = "", behaviors = "", gear = "";
                        fields.agent <- "-";
                        if (agent != null && !::MSU.isNull(agent))
                        {
                            fields.agent = agent.ClassName;
                            foreach (b in agent.m.Behaviors)
                                if (b != null) behaviors += b.ClassName + ",";
                        }
                        foreach (sk in unit.getSkills().m.Skills)
                        {
                            if (sk == null || sk.isGarbage()) continue;
                            if (sk.isActive()) acts += sk.getID() + ",";
                            else other += sk.getID() + ",";
                        }
                        foreach (it in unit.getItems().getAllItems())
                            if (it != null) gear += it.getID() + ",";
                        fields.behavior <- behaviors.len() ? behaviors : "-";
                        fields.skills <- acts.len() ? acts : "-";
                        fields.passive <- other.len() ? other : "-";
                        fields.equipment <- gear.len() ? gear : "-";
                        fields.mount <- M.isMounted(unit) ? M.getState(unit).Record.Mount : "-";
                        fields.hp <- unit.getHitpointsMax();
                        fields.ap <- unit.getActionPointsMax();
                        /*ROSTER_RECORD*/
                        fields.stage = "ok";
                    }
                    catch (e) { ::logInfo("[AI_SCOPE] " + path + " " + fields.stage + " " + e); }
                    T.logPair(path, fields);
                    c.eq(fields.stage, "ok", path);
                    // A tail can still receive a skill update on the next spawn.
                    // Remove it while its linked owner is still valid.
                    if (unit != null && !::MSU.isNull(unit))
                    {
                        local tail = null;
                        try { tail = unit.getTail(); } catch (e) {}
                        if (tail == null) try { tail = unit.m.Tail; } catch (e) {}
                        if (tail instanceof ::WeakTableRef) tail = tail.get();
                        if (tail != null && !::MSU.isNull(tail))
                        {
                            local skills = "";
                            foreach (sk in tail.getSkills().query(::Const.SkillType.Active))
                                if (sk != null && !sk.isGarbage()) skills += sk.getID() + ",";
                            T.logPair("linked/" + path, { skills = skills.len() ? skills : "-", variant = fields.variant });
                            T.despawnUnit(tail);
                        }
                    }
                    T.despawnUnit(unit);
                }
                if (at < tasks.len()) { T.waitUntilIdle(advance, 30); return; }
                /*ROSTER_DONE*/
                c.eq(at, tasks.len(), "all units");
                T.finishCase(631, "unit_catalog", c);
                _done();
            };
            advance();
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
