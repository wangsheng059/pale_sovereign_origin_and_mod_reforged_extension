// Test only affected units supplied by the deployment diff.
// A human type without a head sprite once made kill() throw: the unit stayed on the map with 0 HP and could not die.
// Item #65: normal units, #66: champions of every troop type that can become one.

local mod = ::Hooks.register("z_tmp_cavalry_test_g9", "1.0.0", "Cavalry Test Group G9");

// Hard Redline: explicitly nullify autosave & saveCampaign in every test script.
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});

mod.queue([">mod_msu", ">mod_local_rules", ">mod_modular_vanilla", ">mod_reforged", ">mod_pale_sovereign"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest;
    local Root = "scripts/entity/tactical/";
    local F = ::Const.FatalityType;
    local Deaths = [["plain", F.None], ["decapitated", F.Decapitated], ["disemboweled", F.Disemboweled], ["smashed", F.Smashed],
        // The corpse then also gets arrows or javelins, named after the armor or body: a missing brush stops onDeath.
        ["shot", F.None, "shoot_bolt"], ["speared", F.None, "throw_javelin"]];

    local Changed = [];
    local Southern = ["conscript", "officer", "gunner", "engineer", "mortar", "assassin", "gladiator", "slave", "southern", "desert_", "executioner"];

    local function unitName( path )
    {
        return path.find(Root) == 0 ? path.slice(Root.len()) : path;
    }

    local function hostFaction( _script )
    {
        // Nobles and city states draw a banner from their house while equipping.
        foreach (part in Southern)
            if (_script.find(part) != null)
                return ::World.FactionManager.getFactionOfType(::Const.FactionType.OrientalCityState).getID();
        return ::World.FactionManager.getFactionOfType(::Const.FactionType.NobleHouse).getID();
    }

    local function killOnce( _script, _arena, _at, _how, _champion )
    {
        local note = "", unit = null, stage = "spawn";
        try
        {
            unit = T.spawnUnit(_script, hostFaction(_script), _arena.X + 1 + _at % 8, _arena.Y + 1 + _at % 5, false);
            if (_champion)
            {
                stage = "champion";
                unit.makeMiniboss();
            }
            stage = "equip";
            unit.assignRandomEquipment();
            unit.setFaction(::Const.Faction.Enemy);
            stage = "spawned";
            unit.onSpawned();
            if (_champion && unit.m.IsMiniboss && "ChampionNames" in ::PaleSovereign)
            {
                local registry=::PaleSovereign.ChampionNames;
                if (!registry.fixed(_script) && !registry.skip(unit) && !registry.valid(unit.getNameOnly(),unit.getType()))
                    note+=" missing champion name "+unit.getNameOnly();
            }
            if (::isKindOf(unit, "human") && !unit.getSprite("head").HasBrush)
                note += " no head";
            stage = _how[0];
            unit.kill(null, _how.len() > 2 ? ::new("scripts/skills/actives/" + _how[2]) : null, _how[1], true);
            if (unit.isAlive() && !unit.isDying())
                note += " alive after " + stage;
        }
        catch (e) { note += " " + stage + ": " + e; }
        // Successful deaths own their removal. Querying a retiring native actor again
        // can crash the client before the next test starts. Clean up only live failures.
        if (note != "")
        {
            try { if (T.isOnField(unit)) T.despawnUnit(unit); }
            catch (e2) { note += " cleanup: " + e2; }
        }
        return note;
    }

    // _jobs: [script, champion]. A few per frame: effects and textures of the dead need time to go.
    local function runJobs( _num, _name, _jobs, _arena, _next )
    {
        local c = T.newChecker(), at = 0, step = null;
        step = function()
        {
            for (local n = 0; n < 6 && at < _jobs.len(); ++n)
            {
                local job = _jobs[at];
                foreach (i, how in Deaths)
                {
                    // Use 36 distinct tiles per batch on the 8 by 5 grid. A new spawn
                    // must not evict a previous death before the next idle callback.
                    local note = killOnce(job[0], _arena, at * Deaths.len() + i, how, job[1]);
                    c.ok(note == "", unitName(job[0]) + ":" + note);
                    if (note != "") { ::logInfo("[CAV_TEST][UNIT] " + unitName(job[0]) + (job[1] ? " (champion)" : "") + ":" + note); break; }
                }
                ++at;
            }
            if (at < _jobs.len())
            {
                if (at % 60 == 0) ::logInfo("[CAV_TEST][INFO] " + at + "/" + _jobs.len());
                T.waitUntilIdle(step, 20);
                return;
            }
            c.note("units=" + _jobs.len() + " deaths=" + Deaths.len());
            T.finishCase(_num, _name, c);
            _next();
        };
        step();
    }

    local function test_65_changed_units_can_die( _arena, _next )
    {
        local jobs = [];
        foreach (path in Changed) jobs.push([path,false]);
        if (!jobs.len()) throw "Missing deployment unit scope";
        ::logInfo("[CAV_TEST][INFO] units listed " + jobs.len());
        runJobs(65, "test_65_changed_units_can_die", jobs, _arena, _next);
    }

    local function test_66_changed_champions_can_die( _arena, _next )
    {
        local jobs = [], seen = {};
        foreach (def in ::Const.World.Spawn.Troops)
        {
            if (typeof def != "table" || !("Variant" in def) || def.Variant <= 0 || !("Script" in def) || Changed.find(def.Script)==null || def.Script in seen) continue;
            seen[def.Script] <- true;
            jobs.push([def.Script, true]);
        }
        if (!jobs.len())
        {
            T.pass(66, "test_66_changed_champions_can_die", "checks=0 units=0 deaths=6 no champion variants");
            _next();
            return;
        }
        runJobs(66, "test_66_changed_champions_can_die", jobs, _arena, _next);
    }

    T.registerGroup(mod, "g9", {
        Title = "Changed units and their champion variants",
        Kind = "tactical",
        Scenario = "scenario.pale_sovereign",
        Seed = "CAVTESTG9",
        ArenaW = 10,
        ArenaH = 7,
        OnTactical = function( _ts, _arena, _done )
        {
            T.enableTurbo50(_ts);
            T.runSeq([
                function(next) { test_65_changed_units_can_die(_arena, next); },
                function(next) { test_66_changed_champions_can_die(_arena, next); }
            ], function()
            {
                T.disableTurbo50(_ts);
                _done();
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
