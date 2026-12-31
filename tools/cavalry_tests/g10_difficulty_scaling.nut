// Cavalry Test Group G10: origin difficulty scaling (pale_sovereign/difficulty_scaling.nut) in the real game,
// together with the champion multiplier mod (mus_choice_champion) and the beast champion cap that share its spawn functions.

local mod = ::Hooks.register("z_tmp_cavalry_test_g10", "1.0.0", "Cavalry Test Group G10");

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
    local S = ::PaleSovereign;
    local D = S.Difficulty;
    local Common = ::Const.World.Common;
    local Troops = ::Const.World.Spawn.Troops;
    local realTime = ::World.getTime;
    local info = @( _text ) ::logInfo("[CAV_TEST][INFO] " + _text);

    local function setDay( _day )
    {
        ::World.getTime = function()
        {
            local t = realTime.call(::World), copy = {};
            foreach (k in ["Days", "Hours", "Minutes", "Seconds", "TimeOfDay", "IsDaytime", "Time", "SecondsPerDay", "SecondsPerHour"])
                try { copy[k] <- t[k]; } catch (e) {}
            copy.Days <- _day;
            return copy;
        };
    }

    local function setChampionMod( _mult, _add )
    {
        ::MsuChoiceChampion.Mod.ModSettings.getSetting("ChampionVariant").set(_mult);
        ::MsuChoiceChampion.Mod.ModSettings.getSetting("ChampionChanceAdditional").set(_add);
    }

    local function factionOf( _type ) { return ::World.FactionManager.getFactionOfType(_type); }

    local function makeParty( _faction )
    {
        local party = ::World.spawnEntity("scripts/entity/world/party", ::World.State.getPlayer().getTile().Coords);
        party.setFaction(_faction.getID());
        return party;
    }

    local function championShare( _list )
    {
        local champs = 0;
        foreach (t in _list) if (("Variant" in t) && t.Variant > 0) ++champs;
        return _list.len() == 0 ? 0.0 : champs.tofloat() / _list.len();
    }


    // #67: the growth curve, its settings and the origin gate.
    local function test_67_curve_and_gates( _next )
    {
        T.caseRun(67, "test_67_curve_and_gates", function(c)
        {
            c.ok(S.isActive(), "origin active");
            foreach (row in [[1, 1.0, 1.0], [30, 1.0, 1.0], [49,1.08143,1.06107], [50,1.09846,1.07384], [65,1.35392,1.26544], [100,1.95,1.7125], [200,2.33,1.9975], [350,2.64,2.23], [900,2.64,2.23]])
            {
                setDay(row[0]);
                c.eq(::World.getTime().Days, row[0], "test day " + row[0]);
                c.approx(D.getExtraMult("camp"), row[1], 0.001, "camp multiplier on day " + row[0]);
                c.approx(D.getExtraMult("contract"), row[2], 0.001, "contract multiplier on day " + row[0]);
            }
            local real = S.isActive;
            S.isActive = @() false;
            c.eq(D.getExtraMult("camp", 350), 1.0, "other origins are not scaled");
            foreach (row in [[30,1.0],[100,1.95],[200,2.33],[350,2.64]])
                c.approx(D.getArmyMult(row[0]), row[1], 0.001, "hub army curve outside the origin on day " + row[0]);
            c.eq(D.fieldPressure(100), 1.0, "hub army pressure outside the origin");
            S.isActive = real;
            local preset = S.MSU.ModSettings.getSetting("PaleDiff_Preset");
            foreach (row in [["关闭", 1.0], ["温和", 2.066], ["高难灾厄", 3.46], ["标准强化", 2.64]])
            {
                preset.set(row[0]);
                c.approx(D.getExtraMult("camp", 350), row[1], 0.001, "preset " + row[0]);
            }
        });
        _next();
    }

    // #68: chance = base Variant x multiplier + extra chance + overflow bonus, nothing counted twice; beasts stay at their base chance.
    local function test_68_champion_chances_add_up( _next )
    {
        T.caseRun(68, "test_68_champion_chances_add_up", function(c)
        {
            setDay(350);
            local bandits = makeParty(factionOf(::Const.FactionType.Bandits)), oldRand = ::Math.rand;
            local human = null, beast = null;
            setChampionMod(1, 0);
            foreach (key, def in Troops)
            {
                if (typeof def != "table" || !("Variant" in def) || def.Variant <= 0 || "DieRoll" in def) continue;
                if (::AC_PH_Compat.isBeastTroopDef(def)) { if (beast == null && def.Variant < 5) beast = key; }
                else if (human == null && def.Variant < 5 && def.Script.find("bandit") != null) human = key;
            }
            c.ok(human != null && beast != null, "sample units " + human + " / " + beast);
            local humanBase = Troops[human].Variant, beastBase = Troops[beast].Variant;
            info("sample " + human + " base " + humanBase + "%, " + beast + " base " + beastBase + "%");
            foreach (row in [[1, 0, 0], [1, 0, 24], [5, 0, 0], [5, 10, 0], [5, 10, 24], [50, 0, 24], [1, 100, 24], [3, 5, 12]])
            {
                setChampionMod(row[0], row[1]);
                // Loading a save applies the settings again: the result has to stay the same.
                setChampionMod(row[0], row[1]);
                D.ActiveBonusChamp = row[2];
                bandits.getTroops().clear();
                local threshold=::Math.min(100,humanBase*row[0]+row[1]+row[2]);
                c.eq(Troops[beast].Variant,beastBase,"beast chance outside champion multiplier");
                foreach (profile in [[human,threshold],[beast,beastBase]])
                foreach (fixed in [profile[1],::Math.min(100,profile[1]+1)])
                {
                    local failure=null;
                    bandits.getTroops().clear();
                    ::Math.rand <- function(lo,hi) {return lo==1 && hi==100 ? fixed : oldRand(lo,hi);};
                    try { Common.addTroop(bandits,{Type=Troops[profile[0]]},false); }
                    catch(err) {failure=err;}
                    ::Math.rand <- oldRand;
                    if (failure!=null) throw failure;
                    c.eq(bandits.getTroops().len(),1,"one troop per roll");
                    c.eq(championShare(bandits.getTroops())>0,fixed<=profile[1],profile[0]+" roll "+fixed+" threshold "+profile[1]);
                }
            }
            D.ActiveBonusChamp = 0;
            setChampionMod(1, 0);
            bandits.die();
        });
        _next();
    }

    // #69: camps, roaming parties and scripted fights through the real spawn functions, with and without scaling.
    local function test_69_spawns_scale_once( _next )
    {
        T.caseRun(69, "test_69_spawns_scale_once", function(c)
        {
            local preset = S.MSU.ModSettings.getSetting("PaleDiff_Preset"), camp = null, best = 0;
            foreach (loc in ::World.EntityManager.getLocations())
                if (D.isEligibleScalingCamp(loc) && !D.isCrusaderWorldEntity(loc) && loc.getFaction() == factionOf(::Const.FactionType.Bandits).getID() && loc.m.Resources > best) { camp = loc; best = loc.m.Resources; }
            c.ok(camp != null, "a bandit camp to test");
            local list = ::Const.World.Spawn.BanditRoamers, bandits = factionOf(::Const.FactionType.Bandits);
            foreach (row in [[0,0],[29,0],[30,1],[119,3],[120,4],[719,23],[720,24],[721,24],[5000,24]])
                c.eq(D.calcBonusChamp(row[0]),row[1],"overflow boundary "+row[0]);
            setChampionMod(1,0);
            foreach (day in [100,350])
            {
                setDay(day);
                foreach (kind in ["camp","party","fight"])
                foreach (enabled in [false,true])
                {
                    preset.set(enabled?"标准强化":"关闭");
                    local res=camp.m.Resources, original=D.applySoftCap, calls=[], failed=null, party=null;
                    D.applySoftCap=function(b,raw,category="camp",days=null)
                    {
                        calls.push([b,raw,category]);
                        return original.call(this,b,raw,category,days);
                    };
                    try
                    {
                        if (kind=="camp") {camp.m.LastSpawnTime=-10000.0;camp.createDefenders();}
                        else if (kind=="party") {party=makeParty(bandits);Common.assignTroops(party,list,500);}
                        else Common.addUnitsToCombat([],list,500,bandits.getID());
                    }
                    catch(err) {failed=err;}
                    D.applySoftCap=original;
                    if (party!=null) party.die();
                    if (failed!=null) throw failed;
                    c.eq(calls.len(),enabled?1:0,kind+" soft cap invocation count "+day);
                    foreach (call in calls)
                    {
                        local expected=kind=="camp"?"camp":"roamer";
                        c.eq(call[2],expected,"budget category "+kind);
                        c.approx(call[1]/call[0],D.getExtraMult(expected),0.001,"single multiplier "+kind);
                    }
                    c.eq(camp.m.Resources,res,"camp resources restored");
                    c.eq(D.ActiveBonusChamp,0,"bonus cleared after "+kind);
                    c.eq(D.BypassDepth+D.InContractDepth+D.InCreateDefendersDepth,0,"guards back to zero after "+kind);
                }
            }
            setChampionMod(1, 0);

            // Units of a spawn list that can become champions take the bonus; beasts among them keep their own chance.
            preset.set("标准强化");
            setDay(350);
            local chances = {}, mixed = 0;
            foreach (def in Troops)
                if (typeof def == "table" && ("Script" in def) && ("Variant" in def)) chances[def.Script] <- def.Variant;
            // Sub-parties and static garrisons have no independent world figure.
            // Test their combat composition but never fabricate a roaming party for them.
            local combatOnly = {
                SpiderBodyguards = true, DirewolfBodyguards = true, RF_DraugrShamanBodyguards = true,
                MortarEngineers = true, RF_DraugrCrypt = true, RF_DraugrFane = true, RF_DraugrBarrows = true
            };
            local supportChecks = 0;
            foreach (key, partyList in ::Const.World.Spawn)
            {
                if (typeof partyList != "array" || D.isExemptSpawnList(partyList) || D.isBeastPartyList(partyList)) continue;
                local modes = key in combatOnly ? ["Fight"] : ["Party", "Fight"];
                foreach (kind in modes)
                    {
                        local troops = [], party = null, hasBeast = false;
                        try
                        {
                            if (kind == "Party") { party = makeParty(bandits); Common.assignTroops(party, partyList, 1500); troops = party.getTroops(); }
                            else Common.addUnitsToCombat(troops, partyList, 1500, bandits.getID());
                        }
                        catch (e) { c.ok(false, kind + " failed for " + key + ": " + e); }
                        if (key in combatOnly)
                        {
                            ++supportChecks;
                            c.ok(troops.len() > 0, key + " produces combat troops without requiring a world figure");
                        }
                        foreach (t in troops)
                        {
                            if (!(t.Script in chances) || chances[t.Script] <= 0) continue;
                            if (::AC_PH_Compat.isBeastScript(t.Script)) hasBeast = true;
                        }
                        if (hasBeast) { ++mixed; info("beasts with a champion chance in list " + key); }
                        if (party != null) party.die();
                    }
            }
            c.note("supportFights=" + supportChecks);
            // The bonus is one number per party or fight, so a list that mixes such beasts with other troops would need it split up.
            c.eq(mixed, 0, "no list mixes beasts that can be champions with other troops");
            local hint = "";
            foreach (row in camp.getTooltip()) if (("text" in row) && typeof row.text == "string" && row.text.find("天数资源增幅") != null) hint = row.text;
            info("camp hint: " + hint);
            c.ok(hint != "", "camp tooltip names the growth");
        });
        _next();
    }

    // #70: contract code that spawns enemies runs under the contract rate.
    local function test_70_contract_scope( _next )
    {
        T.caseRun(70, "test_70_contract_scope", function(c)
        {
            setDay(350);
            local seen = [], contract = ::new("scripts/contracts/contracts/drive_away_bandits_contract");
            foreach (name in ["start", "update", "setScreen", "processInput", "setState"])
                info("contract." + name + " " + (name in contract || "contract" in contract ? "present" : "missing"));
            contract.m.ActiveScreen <- { ID = "Test", Options = [{ Text = "x", function getResult() { seen.push(::PaleSovereign.Difficulty.InContractDepth); return 0; } }] };
            try { contract.processInput(0); } catch (e) { info("processInput: " + e); }
            c.ok(seen.len() == 1, "option ran");
            c.ok(seen.len() == 1 && seen[0] > 0, "a fight chosen in a contract dialog counts as contract (depth " + (seen.len() > 0 ? seen[0] : "-") + ")");
            c.eq(D.InContractDepth, 0, "scope closed");
        });
        _next();
    }

    // #71: tempered enemies in a real battle: the bonus is applied once, on top of the champion bonus, and never to allies.
    local function test_71_temper_in_battle( _ts, _next )
    {
        T.caseRun(71, "test_71_temper_in_battle", function(c)
        {
            local tempered = 0, champions = 0, plain = 0;
            foreach (side in ::Tactical.Entities.getAllInstances())
                foreach (a in side)
                {
                    local eff = a.getSkills().getSkillByID("effects.pale_diff_temper");
                    if (a.isAlliedWithPlayer()) { c.ok(eff == null, "ally " + a.getName() + " is not tempered"); ++plain; continue; }
                    c.ok(eff != null, a.getName() + " is tempered");
                    if (eff == null) continue;
                    ++tempered;
                    if (a.m.IsMiniboss) ++champions;
                    local withHp = a.getHitpointsMax(), withSkill = a.getCurrentProperties().getMeleeSkill();
                    c.eq(a.getHitpoints(), withHp, a.getName() + " starts at full health");
                    c.eq(eff.m.Tier, 5, "tier");
                    a.getSkills().removeByID("effects.pale_diff_temper");
                    c.approx(withHp / a.getHitpointsMax().tofloat(), 1.15, 0.02, a.getName() + " health bonus");
                    c.ok(withSkill > a.getCurrentProperties().getMeleeSkill(), a.getName() + " skill bonus");
                }
            info("tempered " + tempered + ", champions among them " + champions + ", allies " + plain);
            c.ok(tempered >= 4 && champions >= 1 && plain >= 1, "both sides present");
        });
        _next();
    }

    // Use the real manager, including a garrison actor sharing the enemy mummy script.
    local function test_202_black_pyramid_spawn_boundary()
    {
        T.caseRun(202, "black_pyramid_spawn_boundary", function(c)
        {
            local tm = ::Tactical.Entities, bp = ::LocalBlackPyramid;
            local oldBeasts = tm.m.AC_BeastChampionCount, oldBP = tm.m.BPChampionTotal;
            local arena = T.prepareFlatArena(14, 10), actors = [], callbacks = 0;
            local enemy = factionOf(::Const.FactionType.Beasts).getID();
            local profiles = [
                ["Vampire", "isChampionMummy_confirmed", 0],
                ["GhoulHIGH", "isChampionGhoul", 0],
                ["GhoulHIGH", "isChampionGhoul", 420],
                ["Spider", "isChampionSpider", 320],
                ["Serpent", "isChampionSerpent", 260],
                ["Lindwurm", "isChampionLindwurm", 1280],
                ["DirewolfHIGH", "isChampionDirewolf", 390],
                ["Vampire", "isChampionMummy_confirmed", 620],
                ["GhoulHIGH", "isChampionGhoul", 420],
                ["Spider", "isChampionSpider", 320],
                ["GhoulHIGH", "isChampionGhoul", 0],
                ["BanditThug", "isChampionGhoul", 0]
            ];
            local function setup( i, row )
            {
                local tr = clone Troops[row[0]];
                tr.Faction <- i == 0 ? ::Const.Faction.PlayerAnimals : enemy;
                if (i == 0) { tr.PaleAlly <- true; tr.PaleProfile <- "mummy_guard"; }
                tr.Variant <- i == 11 ? 0 : 1;
                tr.Name <- "Pyramid_" + i;
                tr.Tag <- i;
                tr.Callback <- function(a, tag) { ++callbacks; c.eq(tag, i, "callback tag"); };
                local unit = T.spawnUnit(tr.Script, tr.Faction, arena.X + 1 + 2 * (i % 5), arena.Y + 1 + (i / 5) * 2);
                actors.push(unit);
                tm.setupEntity(unit, tr);
                return unit;
            }
            try
            {
                foreach (i, row in profiles)
                {
                    if (i <= 8) { tm.m.AC_BeastChampionCount = 0; tm.m.BPChampionTotal = 0; }
                    setDay(i == 1 ? 99 : 100);
                    local u = setup(i, row);
                    c.eq(u.getFlags().has(row[1]), row[2] != 0, row[0] + " champion eligibility");
                    c.eq(u.m.IsMiniboss, i != 10 && i != 11, "ordinary champion and battle cap");
                    c.eq(u.getFlags().has("FH_ElemRolled"), i != 0, "enemy-only gear pass");
                    if (row[2]) c.eq(u.getBaseProperties().Hitpoints, row[2], row[0] + " final champion health");
                    if (i != 10) c.eq(u.getName(), "Pyramid_" + i, "name assigned by original setup");
                    if (i == 0 || i == 1) c.eq(tm.m.BPChampionTotal, 0, "do not use a boss slot");
                    if (i == 2 || i == 3)
                    {
                        local ag = u.getAIAgent(), skin = i == 2 ? u.m.BossVariant : 5;
                        if (i == 2) bp.setupGhoul(u, true); else bp.setupSpider(u, true);
                        c.ok(::MSU.isEqual(ag, u.getAIAgent()), "idempotent restore preserves agent");
                        c.eq(u.getSprite("body").getBrush().Name, (i == 2 ? "bust_ghoul_body_0" : "bust_spider_body_0") + skin, "skin restored");
                    }
                    if (i == 7) c.eq(u.getMainhandItem().getID(), "weapon.named_khopesh", "profile precedes equipment");
                    if (i == 10) c.eq(u.getWorldTroop().Variant, 1, "world troop data preserved");
                }
                c.eq(callbacks, profiles.len(), "one callback per actor");
                c.eq(tm.m.AC_BeastChampionCount, 2, "beast cap");
                c.eq(tm.m.BPChampionTotal, 2, "boss cap");
                c.ok(bp.Pending == null, "no pending promotion");
            }
            catch (err) { c.ok(false, "manager setup failed at " + actors.len() + ": " + err); }
            // The detached tail delegates HP, gear and stats to the body.
            // Removing only the body leaves combat cleanup with a dangling weak reference.
            foreach (u in actors)
            {
                if (!::MSU.isNull(u) && u.getFlags().has("isChampionLindwurm"))
                {
                    local tail = u.getTail();
                    if (tail != null && !::MSU.isNull(tail))
                    {
                        T.despawnUnit(tail);
                        c.ok(::MSU.isNull(tail) || !tail.isPlacedOnMap(), "tail removed before its owner");
                    }
                }
                T.despawnUnit(u);
            }
            tm.m.AC_BeastChampionCount = oldBeasts;
            tm.m.BPChampionTotal = oldBP;
        });
    }

    T.registerGroup(mod, "g10", {
        Title = "Origin Difficulty Scaling & Champion Multiplier",
        Kind = "world",
        Scenario = "scenario.pale_sovereign",
        Seed = "CAVTESTG10",
        OnWorld = function( _ws, _done )
        {
            // MSU writes every changed setting into the player's own settings file. Never from a test.
            foreach (id in ["PreChampionVariant", "ChampionVariant", "ChampionChanceAdditional"])
                ::MsuChoiceChampion.Mod.ModSettings.getSetting(id).setPersistence(false);
            S.MSU.ModSettings.getSetting("PaleDiff_Preset").setPersistence(false);
            info("player's champion settings: x" + ::MsuChoiceChampion.Mod.ModSettings.getSetting("ChampionVariant").getValue() + " +" + ::MsuChoiceChampion.Mod.ModSettings.getSetting("ChampionChanceAdditional").getValue() + "%");
            T.runSeq([
                test_67_curve_and_gates,
                test_68_champion_chances_add_up,
                test_69_spawns_scale_once,
                test_70_contract_scope
            ], function()
            {
                setDay(350);
                local units = [];
                foreach (i, key in ["BanditRaider", "BanditRaider", "BanditThug", "BanditLeader", "BanditMarksman"])
                {
                    local u = clone Troops[key];
                    u.Faction <- factionOf(::Const.FactionType.Bandits).getID();
                    u.Variant <- key == "BanditLeader" ? 1 : 0;
                    u.Name <- key == "BanditLeader" ? "Test Champion" : "";
                    units.push(u);
                }
                // What a scripted fight leaves behind when its resources overflow the soft cap.
                D.PendingScriptedOverflow = 900;
                D.PendingScriptedTime = ::Time.getRealTimeF() + 30.0;
                T.startFlatCombat(_ws, "CavTest_G10", units, function( _ts )
                {
                    test_71_temper_in_battle(_ts, function()
                    {
                        test_202_black_pyramid_spawn_boundary();
                        ::World.getTime = realTime;
                        D.PendingScriptedOverflow = 0;
                        D.PendingScriptedTime = 0.0;
                        _done(_ts);
                    });
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
