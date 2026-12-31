// Player-side benchmark for the real Plan A dispatcher and autonomous coffin riders.
// These formations do not need a Plan B server. Store each result separately from the solver benchmark.
local mod = ::Hooks.register("z_tmp_cavalry_test_g17", "1.0.0", "Controlled Plan A mixed formations");
if (!("CavTestFastUIRegistered" in ::getroottable()))
{
    ::CavTestFastUIRegistered <- true;
    ::Hooks.registerJS("ui/mods/z_tmp_cavalry_fast_ui.js");
}
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});

mod.queue([">mod_msu", ">mod_local_rules", ">mod_modular_vanilla", ">mod_reforged", ">mod_pale_sovereign"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, M = S.Mounts, F = S.Flight;
    local AI = M.AI, PF = ::BGP.Autopilot.Frontline;
    local player = ::Const.Faction.Player, pet = ::Const.Faction.PlayerAnimals, enemy = ::Const.Faction.Enemy;
    local bench = { Active = false, Score = null, Pets = [], Units = {}, Start = 0, Played = {}, RawRound = null };
    local jobs = [];
    local formations = [
        { ID = "hunter", Mount = "undead_gryphon", PetMount = "bone_warhorse",
          Foes = ["goblin_sky_hunter", "goblin_bat_rider", "orc_sky_raider", "goblin_sky_hunter", "orc_shaman"] },
        { ID = "lances", Mount = "bone_warhorse", PetMount = "undead_gryphon",
          Foes = ["noble_pegasus_knight", "noble_gryphon_knight", "horse", "billman", "crossbow"] },
        { ID = "flame", Mount = "bone_dragon", PetMount = "bone_warhorse",
          Foes = ["bp_flamewing_wyvern_boss", "orc_shaman", "wild_wyvern_young", "goblin_sky_hunter", "orc_sky_raider"] }
    ];
    foreach (i, form in formations)
        for (local sd = 1; sd <= 3; ++sd)
            jobs.push({ Form = form, Seed = 37000 + 100 * i + sd });

    mod.hook("scripts/states/tactical_state", function(q)
    {
        q.onUpdate = @(__original) function()
        {
            __original();
            if (bench.Active)
            {
                ::Time.setVirtualSpeed(50.0);
            }
        };
    });

    mod.hook("scripts/entity/tactical/tactical_entity_manager", function(q)
    {
        q.checkCombatFinished = @(__original) function( _forceFinish = false )
        {
            if (T.CombatActive && T.CombatLockEnd)
            {
                this.m.IsCombatFinished = false;
                return false;
            }
            return __original(_forceFinish);
        };
        if ("isCombatFinished" in q)
            q.isCombatFinished = @(__original) function()
            {
                return T.CombatActive && T.CombatLockEnd ? false : __original();
            };
    });

    mod.hook("scripts/entity/tactical/actor", function(q)
    {
        // When the previous leg ends with an empty turn queue, the engine
        // can advance the raw round twice during setup. Start the clock on
        // the first real participant, not on the request to open the round.
        q.onTurnStart = @(__original) function()
        {
            if (bench.Active && this.getID() in bench.Units)
            {
                if (bench.Played.len() == 0) bench.Start = bench.RawRound();
                local current = ::Time.getRound();
                if (current <= 6) bench.Played[current] <- true;
            }
            return __original();
        };
        q.onDamageReceived = @(__original) function( _attacker, _skill, _hitInfo )
        {
            if (!bench.Active || !(this.getID() in bench.Units))
                return __original(_attacker, _skill, _hitInfo);
            local ourTarget = bench.Units[this.getID()];
            local hp = this.getHitpoints(), armor = this.getArmor(0) + this.getArmor(1);
            local result = __original(_attacker, _skill, _hitInfo);
            local loss = ::Math.max(0, hp - ::Math.max(0, this.getHitpoints())) + ::Math.max(0, armor - this.getArmor(0) - this.getArmor(1));
            if (ourTarget) bench.Score.taken += loss;
            else bench.Score.dealt += loss;
            return result;
        };
    });
    mod.hook("scripts/skills/skill", function(q)
    {
        q.use = @(__original) function( _targetTile, _forFree = false )
        {
            if (!bench.Active || _forFree || this.getContainer() == null)
                return __original(_targetTile, _forFree);
            local actor = AI.unwrap(this.getContainer().getActor());
            if (actor == null || !(actor.getID() in bench.Units))
                return __original(_targetTile, _forFree);
            local id = this.getID(), own = bench.Units[actor.getID()];
            local bolted = id == "actives.throw_net", airborne = false;
            if (bolted && _targetTile != null && _targetTile.IsOccupiedByActor)
                airborne = F.isAirborne(_targetTile.getEntity());
            // An offhand-trained miss returns false and spends no AP. The
            // consumed item still proves that the attempt actually occurred.
            local prev = bolted ? actor.getItems().getItemAtSlot(::Const.ItemSlot.Offhand) : null;
            local hadNet = prev != null && prev != -1
                && (prev.getID() == "tool.throwing_net" || prev.getID() == "tool.reinforced_throwing_net");
            local before = actor.getActionPoints(), result = __original(_targetTile, _forFree);
            local paid = T.isOnField(actor) && actor.getActionPoints() < before;
            local freeMiss = hadNet && !paid && !result && T.isOnField(actor)
                && actor.getItems().hasEmptySlot(::Const.ItemSlot.Offhand);
            if (result || paid || freeMiss)
            {
                local s = bench.Score;
                if (::Time.getRound() > 6) ++s.lateActions;
                if (own)
                {
                    ++s.actions;
                    if (id == M.ChargeID) ++s.charge;
                    if (id == "actives.pale_mount_bone_dragon_breath") ++s.breath;
                    if (actor.getFaction() == pet) ++s.petActions;
                    if (bolted)
                    {
                        ++s.net;
                        if (airborne) ++s.antiAir;
                        if (freeMiss) ++s.freeNetMiss;
                        if (actor.getFaction() == pet) ++s.petNets;
                    }
                }
                else if (bolted && airborne)
                    ++s.foeNet;
            }
            return result;
        };
    });

    local function quiet( u )
    {
        u.VSE_removeSpriteIfExists <- function( id, delay = true, dirty = false )
        {
            if (!::MSU.isNull(this) && this.isPlacedOnMap() && this.hasSprite(id))
            {
                this.removeSprite(id);
                if (dirty) this.setDirty(true);
            }
            if ("VSE_SpriteIDs" in this)
            {
                local ix = this.VSE_SpriteIDs.find(id);
                if (ix != null) this.VSE_SpriteIDs.remove(ix);
            }
        };
    }

    local function ready( u, manual = false )
    {
        u.getSkills().update();
        u.setHitpoints(u.getHitpointsMax());
        u.setActionPoints(u.getActionPointsMax());
        u.setFatigue(0);
        if (manual)
        {
            u.m.IsControlledByPlayer = true;
            u.enableAIControl();
        }
        local ag = u.getAIAgent();
        if (ag != null)
        {
            AI.ensureAgentBehavior(ag, true);
            ag.onTurnStarted();
        }
        bench.Units[u.getID()] <- AI.isPlayerAlliedFaction(u);
        local tsb = ::Tactical.TurnSequenceBar;
        if (tsb.findEntityByID(tsb.m.AllEntities, u.getID()) == null) tsb.addEntity(u);
        return u;
    }

    local function fly( u )
    {
        F.grantFlightSkills(u);
        F.enterAirborne(u, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
    }

    local function brother( role, mid, x, y )
    {
        local u = T.spawnUnit("scripts/entity/tactical/player", player, x, y);
        quiet(u);
        local branch = role == "rider" ? "barrow_knight" : (role == "bow" ? "crypt_longbow" : "grave_guard");
        u.setStartValuesEx(["pale_" + branch + "_background"], false);
        u.m.Level = 9;
        local flags = u.getFlags();
        flags.set("PalePermanentUndead", true);
        flags.set("PaleUndeadKind", role == "bow" ? "archer" : "skeleton");
        flags.set("PaleMiddleBranch", branch);
        flags.set("PaleAPv3", 1);
        flags.set("undead", true);
        u.m.MoraleState = ::Const.MoraleState.Ignore;
        local bp = u.getBaseProperties();
        bp.Hitpoints = 100;
        bp.MeleeSkill = role == "bow" ? 64 : 88;
        bp.RangedSkill = role == "bow" ? 90 : 53;
        bp.MeleeDefense = role == "bow" ? 11 : 27;
        bp.RangedDefense = 14;
        bp.Stamina = 135;
        bp.Initiative = 112;
        bp.Bravery = 80;
        bp.ActionPoints = 9;

        local items = u.getItems();
        for (local i = 0; i < items.getUnlockedBagSlots(); ++i)
        {
            local item = items.getItemAtBagSlot(i);
            if (item != null && item != -1) items.removeFromBag(item);
        }
        local perks = ["perk_underdog", "perk_quick_hands", "perk_recover"];
        if (role == "rider")
        {
            T.equipLoadout(u, "scripts/items/weapons/pale_heavy_lance", "scripts/items/shields/heater_shield",
                "scripts/items/armor/coat_of_scales", "scripts/items/helmets/full_helm");
            items.addToBag(::new("scripts/items/weapons/arming_sword"));
            perks.extend(["perk_pale_mounted_combat", "perk_pale_iron_hooves", "perk_battle_forged"]);
        }
        else if (role == "bow")
        {
            T.equipLoadout(u, "scripts/items/weapons/war_bow", "scripts/items/ammo/quiver_of_arrows",
                "scripts/items/armor/padded_leather", "scripts/items/helmets/aketon_cap");
            items.addToBag(::new("scripts/items/weapons/shortsword"));
            perks.extend(["perk_mastery_bow", "perk_bullseye", "perk_nimble"]);
        }
        else
        {
            T.equipLoadout(u, "scripts/items/weapons/fighting_spear", "scripts/items/tools/throwing_net",
                "scripts/items/armor/mail_hauberk", "scripts/items/helmets/nasal_helmet_with_mail");
            items.addToBag(::new("scripts/items/shields/heater_shield"));
            perks.extend(["perk_mastery_spear", "perk_shield_expert", "perk_battle_forged"]);
        }
        foreach (p in perks) T.givePerk(u, "scripts/skills/perks/" + p);
        if (mid != null)
        {
            M.attach(u, M.newRecord(mid, { SkipTraits = true }));
            if (mid != "bone_warhorse") fly(u);
        }
        return ready(u, true);
    }

    local function companion( name, mid, x, y )
    {
        local it = ::new("scripts/items/accessory/wardog_item");
        // Capture the real raised unit. setType alone leaves the generic 60 HP,
        // zero ranged skill defaults and an empty equipment record.
        local path = "scripts/entity/tactical/bgp_undead/bgp_undead_" + name;
        local raised = T.spawnUnit(path, pet, x, y);
        quiet(raised);
        if (name == "goblin_sky_hunter") raised.m.LoadoutRollOverride = 10;
        raised.assignRandomEquipment();
        raised.getSkills().update();
        raised.setHitpoints(raised.getHitpointsMax());
        it.setType(::BGP.NecroPet.Types[path]);
        ::BGP.NecroPet.fillFromEntity(it, raised);
        local ranged = raised.getBaseProperties().RangedSkill;
        ::Tactical.TurnSequenceBar.removeEntity(raised);
        T.despawnUnit(raised);
        local data = M.Coffins.readData(it);
        data.Mode = "self";
        data.Rides = true;
        data.SelfRec = M.pack(M.newRecord(mid, { SkipTraits = true }));
        M.Coffins.writeData(it, data);
        bench.Pets.push(it);
        local u = T.spawnUnit("scripts/entity/tactical/bgp_pet/bgp_pet_" + name, pet, x, y);
        quiet(u);
        u.m.IsControlledByPlayer = false;
        u.setItem(it);
        u.applyCompanionScaling();
        if (u.getBaseProperties().RangedSkill != ranged || it.m.BGP_Gear == null || it.m.BGP_Gear == "")
            throw "coffin attributes or gear missing " + name;
        if (!M.isMounted(u))
            throw "coffin attach failed " + name + " " + mid;
        if (mid != "bone_warhorse") fly(u);
        return ready(u);
    }

    local function opponent( name, x, y )
    {
        local path = "enemies/" + name;
        if (name == "horse") path = "mounted/pale_mounted_knight_knight_warhorse";
        if (name == "billman") path = "humans/noble_billman";
        if (name == "crossbow") path = "humans/noble_arbalester";
        local fac = ::World.FactionManager.getFactionOfType(::Const.FactionType.NobleHouse).getID();
        local u = T.spawnUnit("scripts/entity/tactical/" + path, fac, x, y);
        quiet(u);
        u.assignRandomEquipment();
        u.setFaction(enemy);
        u.onSpawned();
        if (name == "horse" && !M.isMounted(u)) M.Enemies.activateActor(u);
        u.getSkills().onCombatStarted();
        return ready(u);
    }

    F.on("crash", function( ctx )
    {
        if (!bench.Active || ctx.Actor == null || !(ctx.Actor.getID() in bench.Units)) return;
        local ours = bench.Units[ctx.Actor.getID()];
        if (ours) ++bench.Score.ourFalls;
        else ++bench.Score.foeFalls;
        if (ctx.Reason != "net") return;
        if (ours) ++bench.Score.ourNetted;
        else ++bench.Score.foeNetted;
    });
    F.on("dive_start", function( ctx )
    {
        if (!bench.Active || ctx.Actor == null || !(ctx.Actor.getID() in bench.Units)) return;
        if (bench.Units[ctx.Actor.getID()]) ++bench.Score.ourDives;
        else ++bench.Score.foeDives;
    });

    // Check that each paired run actually started with the same rolled stats and equipment.
    local function lineup( side )
    {
        local key = 17;
        foreach (u in side)
        {
            local p = u.getCurrentProperties(), items = u.getItems();
            local text = u.ClassName + "/" + u.getHitpoints() + "/" + u.getArmor(0) + "/" + u.getArmor(1)
                + "/" + p.getMeleeSkill() + "/" + p.RangedSkill + "/" + p.getMeleeDefense() + "/" + p.getRangedDefense()
                + "/" + u.getFatigueMax() + "/" + u.getActionPointsMax() + "/" + u.getTurnOrderInitiative();
            if (M.isMounted(u))
            {
                local mount = M.getState(u).Record;
                text += "/" + mount.Mount + "/" + mount.Dur + "/" + mount.Armor + "/" + mount.ArmorVal;
            }
            foreach (slot in [::Const.ItemSlot.Mainhand, ::Const.ItemSlot.Offhand, ::Const.ItemSlot.Head, ::Const.ItemSlot.Body])
            {
                local it = items.getItemAtSlot(slot);
                text += "/" + (it == null || it == -1 ? "-" : it.getID());
            }
            foreach (it in items.getAllItemsAtSlot(::Const.ItemSlot.Bag))
                if (it != null && it != -1) text += "/" + it.getID();
            local ids = [];
            foreach (s in u.getSkills().getAllSkillsOfType(::Const.SkillType.Active))
                ids.push(s.getID());
            ids.sort();
            foreach (sid in ids) text += "/" + sid;
            for (local i = 0; i < text.len(); ++i) key = (31 * key + text[i]) % 16777213;
        }
        return key;
    }

    local function status( side )
    {
        local st = { hp = 0, alive = 0, mount = 0, rides = 0 };
        foreach (u in side)
        {
            if (!T.isOnField(u)) continue;
            st.hp += u.getHitpoints();
            ++st.alive;
            if (!M.isMounted(u)) continue;
            st.mount += M.getState(u).Record.Dur;
            ++st.rides;
        }
        return st;
    }

    local function runTrials( _ts, done )
    {
        T.enableTurbo50(_ts);
        local previousEval = AI.evaluateActor;
        AI.evaluateActor = function( behavior, entity, failed = null )
        {
            local actor = AI.unwrap(entity);
            if (!bench.Active || actor == null || !(actor.getID() in bench.Units) || !bench.Units[actor.getID()])
                return previousEval.call(this, behavior, entity, failed);
            local start = ::clock();
            local pick = previousEval.call(this, behavior, entity, failed);
            ++bench.Score.decisions;
            bench.Score.decisionMS += ::Math.round(1000 * (::clock() - start));
            return pick;
        };
        local c = T.newChecker(), tsb = ::Tactical.TurnSequenceBar;
        local origRound = ::Time.getRound;
        bench.RawRound = origRound;
        local function trial( job, advance )
        {
            // Park and retire the actual previous roster, including enemy summons.
            local old = [];
            foreach (u in ::Tactical.Entities.getAllInstancesAsArray())
                if (T.isOnField(u)) old.push(u);
            local arena = T.prepareFlatArena(14, 9);
            for (local x = arena.X - T.Margin; x < arena.X + arena.W + T.Margin; ++x)
                for (local y = arena.Y - T.Margin; y < arena.Y + arena.H + T.Margin; ++y)
                {
                    local tile = ::Tactical.getTileSquare(x, y);
                    if (tile == null) continue;
                    tile.Properties.Effect = null;
                    if (tile.Properties.has("Corpse")) tile.Properties.remove("Corpse");
                }
            bench.Units = {};
            bench.Pets = [];
            T.beginMirrorLeg();
            F.resetBattleState();
            M.Battle = M.newBattle();
            M.Coffins.BattleStates = {};
            PF.resetState();
            PF.resetPerfStats();
            ::Math.seedRandom(job.Seed);
            bench.Start = origRound() + 1;
            ::Time.getRound = @() ::Math.max(1, origRound() - bench.Start + 1);
            local sx = arena.X + 3, sy = arena.Y + 2;
            local us = [
                brother("rider", job.Form.Mount, sx, sy + 1),
                brother("guard", null, sx, sy + 2),
                brother("bow", null, sx - 1, sy + 2),
                companion("skeleton_medium", job.Form.PetMount, sx, sy + 3),
                companion("goblin_sky_hunter", "vampiric_bat_mount", sx - 1, sy + 1)
            ], them = [];
            foreach (j, foe in job.Form.Foes)
                them.push(opponent(foe, sx + 6 + (j >= 3 ? 1 : 0), sy + 1 + j % 3));
            local st = status(us), opp = status(them);
            c.eq(st.alive, 5, "five undead allies");
            c.eq(st.rides, 3, "three mounted allies");
            c.eq(opp.alive, 5, "five hostiles");
            c.eq(opp.rides, job.Form.ID == "hunter" ? 4 : (job.Form.ID == "lances" ? 3 : 2), "hostile mounts were activated");
            foreach (u in us)
                c.ok(AI.isFriendlyAIRider(u) && AI.isPlayerAlliedFaction(u), "autonomous player faction");
            foreach (k in [3, 4])
                c.ok(M.getState(us[k]).IsCoffinPet, "coffin durability rules active");
            local hunter = us[4];
            c.ok(hunter.getCurrentProperties().RangedSkill > 0 && hunter.getSkills().hasSkill("actives.throw_net"),
                "captured net and ranged skill are both present");
            local bagNets = 0;
            foreach (it in hunter.getItems().getAllItemsAtSlot(::Const.ItemSlot.Bag))
                if (it != null && it.getID() == "tool.throwing_net") ++bagNets;
            c.eq(bagNets, 1, "no duplicate nets from rolling gear twice");
            foreach (u in them)
                c.ok(!AI.isPlayerAlliedFaction(u), "enemy controller unchanged");

            // A shaman may take another unit with it during onRemovedFromMap.
            // Collect IDs up front, then remove only actors still registered.
            local retired = {};
            foreach (u in old)
                if (u != null && !::MSU.isNull(u)) retired[u.getID()] <- true;
            foreach (u in old)
            {
                if (!T.isOnField(u)) continue;
                if ("_autopilot" in u.m) u.cancelAIControl();
                M.detach(u);
                if (tsb.findEntityByID(tsb.m.AllEntities, u.getID()) != null)
                {
                    try { tsb.removeEntity(u); }
                    catch (error)
                    {
                        // The native bar can lose its active index after a linked death.
                        // The explicit queue scrub below must still remove every old ID.
                        if (error != "idx out of range") throw error;
                        ::logInfo("[CAV_TEST][INFO] retired a linked turn slot for " + u.getID());
                    }
                }
                if (T.isOnField(u)) u.removeFromMap();
            }
            foreach (slot in ["AllEntities", "CurrentEntities", "NextRound"])
            {
                if (!(slot in tsb.m) || tsb.m[slot] == null) continue;
                local arr = tsb.m[slot];
                for (local k = arr.len() - 1; k >= 0; --k)
                {
                    local u = arr[k];
                    if (typeof u == "table" && "entity" in u) u = u.entity;
                    if (u == null || ::MSU.isNull(u) || u.getID() in retired || !T.isOnField(u)) arr.remove(k);
                }
            }
            // This is a new encounter. initNextRound calls onTurnEnd on every
            // slot still in CurrentEntities, including dead links and new
            // insertions which have never had a turn. Rebuild from AllEntities.
            tsb.m.CurrentEntities.clear();
            foreach (side in [us, them])
                foreach (unit in side)
                    c.ok(tsb.findEntityByID(tsb.m.AllEntities, unit.getID()) != null,
                        "fresh trial actor queued before its first round");
            ::Tactical.Entities.m.IsCombatFinished = false;
            tsb.m.IsLocked = false;
            tsb.m.IsSkippingRound = false;
            tsb.m.IsWaitingRound = false;
            tsb.m.IsOnAI = true;
            T.revealArena(sx + 3, sy + 2, 12);
            local stats = {
                seed = job.Seed, lateActions = 0, decisions = 0, decisionMS = 0, actions = 0, petActions = 0, breath = 0, charge = 0, net = 0,
                ourNetted = 0, foeNetted = 0, ourFalls = 0, foeFalls = 0, ourDives = 0, foeDives = 0,
                teamKey = lineup(us), foeKey = lineup(them),
                antiAir = 0, freeNetMiss = 0, petNets = 0, foeNet = 0, dealt = 0, taken = 0, mountMax = st.mount, hpMax = st.hp,
                foeMax = opp.hp, foeMountMax = opp.mount
            };
            bench.Played = {};
            bench.Score = stats;
            bench.Active = true;
            tsb.initNextRound();
            PF.resetState();

            local checks = 0, idle = 0, last = "", watch = null;
            watch = function( _tag )
            {
                ++checks;
                local p = status(us), e = status(them), r = ::Time.getRound();
                local actor = tsb.getActiveEntity();
                local stamp = r + "/" + (T.isOnField(actor) ? actor.getID() + "/" + actor.getActionPoints() : "-");
                idle = stamp == last ? idle + 1 : 0;
                last = stamp;
                if (p.alive > 0 && e.alive > 0 && r <= 6 && idle < 160 && checks < 1500)
                {
                    ::Time.scheduleEvent(::TimeUnit.Real, 120, watch, null);
                    return;
                }
                bench.Active = false;
                tsb.m.IsOnAI = false;
                stats.rounds <- bench.Played.len();
                local sequential = stats.rounds > 0;
                for (local i = 1; i <= stats.rounds; ++i)
                    if (!(i in bench.Played)) sequential = false;
                c.ok(sequential && (stats.rounds == 6 || p.alive == 0 || e.alive == 0),
                    "six real rounds or elimination, without an empty opening round");
                stats.allies <- p.alive;
                stats.foes <- e.alive;
                stats.rides <- p.rides;
                stats.hp <- p.hp;
                stats.foeHP <- e.hp;
                stats.mount <- p.mount;
                stats.foeMount <- e.mount;
                stats.pbCalls <- ("PlanB" in PF || "shouldQueryPlanB" in PF) ? 1 : 0;
                stats.stall <- p.alive > 0 && e.alive > 0 && r <= 6 ? 1 : 0;
                c.eq(stats.lateActions, 0, "no extra actions after the round cap");
                c.eq(stats.stall, 0, "no watchdog stop");
                c.eq(stats.pbCalls, 0, "strictly Plan A");
                c.ok(stats.decisions > 0 && stats.actions > 0 && stats.taken + stats.dealt > 0, "actual decisions and hits");
                T.logPair("plan_a_" + job.Form.ID, stats);
                T.waitUntilIdle(function()
                {
                    ::Time.scheduleEvent(::TimeUnit.Real, 150, function( _t ) { advance(); }, null);
                });
            };
            ::Time.scheduleEvent(::TimeUnit.Real, 120, watch, null);
        }

        local steps = [];
        local function stepFor( job ) { return function( next ) { trial(job, next); }; }
        foreach (job in jobs) steps.push(stepFor(job));
        T.runSeq(steps, function()
        {
            AI.evaluateActor = previousEval;
            ::Time.getRound = origRound;
            bench.Active = false;
            T.disableTurbo50(_ts);
            T.finishCase(189, "plan_a_mixed_undead_rider_battles", c);
            T.CombatLockEnd = false;
            done(_ts);
        });
    }

    T.registerGroup(mod, "g17", {
        Title = "Plan A: mounted undead, walking guards and coffin riders versus air and ground formations",
        Kind = "world",
        Scenario = "scenario.pale_sovereign",
        Seed = "CAVTESTG17",
        OnWorld = function( _ws, _done )
        {
            T.CombatLockEnd = true;
            local dummy = clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- enemy;
            dummy.Variant <- 0;
            T.startFlatCombat(_ws, "CavPlanA_G17", [dummy], function( _ts ) { runTrials(_ts, _done); });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
