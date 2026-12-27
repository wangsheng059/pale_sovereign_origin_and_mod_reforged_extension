// World handoff after a real cultist loss, with and without a contract.
// No saved games, external input or player settings. Exercise the UI callbacks in order.
local mod = ::Hooks.register("z_tmp_cavalry_test_g18", "1.0.0", "Davkul post-battle interactions");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});

mod.queue([">mod_msu", ">mod_local_rules", ">mod_reforged", ">mod_pale_sovereign", ">mod_davkul_rising"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, D = ::LocalDavkul;
    local info = @( s ) ::logInfo("[CAV_TEST][INFO] Davkul " + s);

    local function createCamp( c, fac )
    {
        local action = ::new("scripts/factions/actions/spawn_cultist_camp_action");
        action.setFaction(fac);
        // Exercise location destruction independently of random wilderness spawn density.
        local point = null;
        foreach (town in ::World.EntityManager.getSettlements())
        {
            if (!D.live(town) || town.isMilitary() || town.isSouthern() || town.isIsolated()
                || !town.isEnterable() || D.findLair(town) != null
                || town.getFactionOfType(::Const.FactionType.NobleHouse) == null) continue;
            local tile = action.getTileToSpawnLocation(250, [::Const.World.TerrainType.Mountains,
                ::Const.World.TerrainType.Swamp], 4, 20, 1000, 1, 1, town.getTile());
            if (tile != null) { point = { Tile = tile, Settlement = town }; break; }
        }
        if (point == null || point.Tile == null) throw "no valid camp location";
        local camp = ::World.spawnLocation("scripts/entity/world/locations/cultist_camp_location", point.Tile.Coords);
        camp.setTargetSettlement(point.Settlement);
        camp.onSpawned();
        fac.addSettlement(camp, false);
        camp.m.SacrificeCount = ::Const.CultistConfig.SacrificeForLvl3;
        camp.setSize();
        camp.updateName();
        camp.updateSprite();
        fac.reskinAllUnitsWithCurrentBanner();
        c.eq(camp.getSize(), 3, "level three site");
        c.ok(D.findLair(point.Settlement) != null, "town is linked to its camp");
        return camp;
    }

    local function attachContract( c, town, camp, mode )
    {
        local prisoner = mode >= 2;
        local faction = prisoner ? town.getFactionOfType(::Const.FactionType.NobleHouse)
            : ::World.FactionManager.getFaction(town.getFaction());
        local name = prisoner ? "free_cultist_prisoner" : "drive_away_cultists";
        local contract = ::new("scripts/contracts/contracts/" + name + "_contract");
        contract.setFaction(faction.getID());
        contract.setHome(town);
        contract.setOrigin(town);
        contract.setEmployerID(faction.getRandomCharacter().getID());
        local found = prisoner ? contract.setDestination(faction) : contract.setDestination();
        if (!found) throw "no contract destination";
        c.eq((prisoner ? contract.m.CultistLair : contract.m.Destination).getID(), camp.getID(), "the actual camp");
        ::World.Contracts.addContract(contract);
        contract.start();
        contract.setState("Running");
        c.ok(contract.isActive() && camp.getFlags().get("ContractLocation"), "real offer accepted");
        if (prisoner) contract.m.Flags.set("TurnedCultist", mode == 2);
        return contract;
    }

    local function run( world, mode, next )
    {
        local c = T.newChecker(), fac = D.faction(), contract = null, camp = null, town = null;
        local finished = false, stale = null;
        local function finish()
        {
            if (finished) return;
            finished = true;
            if (mode == 0)
                T.finishCase(203, "davkul_three_star_town_and_camp", c);
            else if (mode == 1)
                T.finishCase(204, "davkul_drive_away_return_and_payment", c);
            else if (mode == 2)
                T.finishCase(205, "davkul_prisoner_resolution_and_payment", c);
            else
                T.finishCase(208, "davkul_pursuit_save_reference_and_return", c);
            next();
        }

        local phase = "victory", ticks = 0, rescues = 0, offers = 0, settlements = 0;
        local manual = 0, payment = 0, paid = 0, reward = 0, quiet = 0, throttled = 0;
        local watch = null;
        local function poll()
        {
            local screen = world.m.EventScreen;
            if (++ticks > 250) throw "timeout in " + phase + " after " + rescues + " rewards and " + offers + " choices";
            if (throttled-- > 0) return;
            if (phase == "town" && world.m.WorldTownScreen.isVisible() && !world.m.WorldTownScreen.isAnimating())
            {
                c.eq(world.getCurrentTown().getID(), town.getID(), "correct settlement is visible");
                world.getMenuStack().pop(true);
                phase = "leave";
                return;
            }

            if (screen.isVisible() && !screen.isAnimating())
            {
                local ev = ::World.Events.m.ActiveEvent;
                if (ev != null)
                {
                    local page = ev.m.ActiveScreen, id = ev.getID();
                    if (id == D.RescueEvent)
                    {
                        ++rescues;
                        c.eq(ev.m.SlavesFreed, 1, "one rescue from a real sacrifice");
                        c.ok(!world.m.WorldScreen.isVisible(), "world is hidden while the rescue is open");
                        local before = ::World.Assets.getMoney();
                        reward = ev.m.Reward;
                        screen.onButtonPressed(0);
                        c.eq(::World.Assets.getMoney() - before, reward, "exact rescue reward");
                        c.inRange(reward, 50, 150, "rescue amount");
                    }
                    else
                    {
                        if (id == S.CurrentEvent && page.ID == "camp" && phase == "manual") ++manual;
                        screen.onButtonPressed(page.Options.len() - 1);
                    }
                }
                else if (contract != null && ::World.Contracts.m.IsEventVisible)
                {
                    local page = contract.m.ActiveScreen.ID;
                    info("mode " + mode + " contract " + page);
                    if (page == "Volunteer1" || page == "Battlesite2" || page == "Battlesite1") ++offers;
                    if (page == "Success1" || page == "SuccessTurnedCultist")
                    {
                        c.eq(page, mode == 2 ? "SuccessTurnedCultist" : "Success1", "one matching return branch");
                        ++settlements;
                        local before = ::World.Assets.getMoney();
                        payment = contract.m.Payment.getOnCompletion();
                        screen.onButtonPressed(0);
                        paid = ::World.Assets.getMoney() - before;
                        c.eq(paid, payment, "one complete contract payment");
                    }
                    else screen.onButtonPressed(page == "Volunteer1" ? 1 : 0);
                }
                else throw "screen has no owner";
                quiet = 0;
                throttled = 2;
                return;
            }
            if (!D.screenReady(world) || ++quiet < 4) return;
            quiet = 0;
            if (phase == "victory")
            {
                if (mode == 3 && contract.m.ActiveState.ID == "Pursuit")
                {
                    local target = contract.m.Target;
                    if (D.live(target))
                    {
                        c.ok(contract.m.UnitsSpawned.find(target.getID()) != null, "pursuit stored as a world ID");
                        local stream = T.newMemStream();
                        contract.onSerialize(stream);
                        c.ok(stream.Buf.len() > 4, "contract with a living pursuit can be saved");
                        target.die();
                    }
                    ::World.Contracts.update(true);
                    return;
                }
                if (rescues == 0 || (contract != null && contract.m.ActiveState.ID != "Return")) return;
                c.ok(!D.live(camp) && D.findLair(town) == null, "dead but still referenced camp removed");
                if (stale != null)
                {
                    c.ok(::World.Contracts.getOpenContracts().find(stale) == null && town.getContracts().find(stale) == null,
                        "unaccepted offer removed before Reforged visits the town");
                }
                c.eq(::World.Flags.getAsInt(D.RescueFlag), 0, "rescue ledger consumed");
                c.eq(offers, mode == 0 ? 0 : 1, "post-battle contract choice count");
                c.ok(S.canOpenManualEvent() && S.openEvent("camp", true), "open the Pale camp through its real entry point");
                phase = "manual";
                return;
            }
            if (phase == "manual")
            {
                if (manual == 0) return;
                if (contract != null)
                {
                    world.getPlayer().setPos(town.getPos());
                    ::World.Contracts.update(true);
                    phase = "paid";
                    return;
                }
                phase = "paid";
            }
            if (phase == "paid")
            {
                if (contract != null && ::World.Contracts.getActiveContract() != null) return;
                c.eq(settlements, mode == 0 ? 0 : 1, "contract closed exactly once");
                c.ok(world.enterLocation(town), "enter the town after the event");
                phase = "town";
                return;
            }
            if (phase == "leave")
            {
                c.eq(rescues, 1, "rescue displayed once");
                c.eq(manual, 1, "Pale camp displayed once");
                c.ok(!world.getMenuStack().hasBacksteps() && !world.isInputLocked()
                    && !::World.Contracts.m.IsEventVisible && S.canOpenManualEvent(), "map accepts input again");
                info("mode " + mode + " rescues=" + rescues + " reward=" + reward + " paid=" + paid + " camp=1 town=1");
                finish();
            }
        }
        watch = function( tag )
        {
            try { poll(); }
            catch (err) { c.ok(false, "in " + phase + ": " + err); finish(); }
            if (!finished) ::Time.scheduleEvent(::TimeUnit.Real, 130, watch, null);
        };

        try
        {
            if (fac == null) { ::World.Assets.update(world); fac = D.faction(); }
            camp = createCamp(c, fac);
            town = camp.m.TargetSettlement;
            if (mode == 0 || mode == 1)
            {
                local owner = ::World.FactionManager.getFaction(town.getFaction());
                stale = ::new("scripts/contracts/contracts/drive_away_cultists_contract");
                stale.setHome(town);
                stale.setFaction(owner.getID());
                stale.setEmployerID(owner.getRandomCharacter().getID());
                stale.setDestination();
                ::World.Contracts.addContract(stale);
                c.ok(::World.Contracts.getOpenContracts().find(stale) != null, "real unopened offer");
            }
            if (mode != 0) contract = attachContract(c, town, camp, mode);
            if (mode == 3 && !D.live(contract.m.Destination))
                contract.m.Destination = ::WeakTableRef(createCamp(c, fac));
            camp.clearTroops();
            local enemies = [];
            foreach (key in ["Cultist_Acolyte", "Cultist_Sacrifice"])
            {
                ::Const.World.Common.addTroop(camp, { Type = ::Const.World.Spawn.Troops[key] }, false);
                local tr = camp.getTroops().top();
                tr.Faction <- fac.getID();
                tr.Party <- ::WeakTableRef(camp);
                enemies.push(tr);
            }
            T.startFlatCombat(world, "CavDavkul_" + mode, enemies, function(ts)
            {
                try
                {
                    world.m.PartiesInCombat.push(camp);
                    local victim = null, rescuer = null;
                    foreach (u in ::Tactical.Entities.getAllInstancesAsArray())
                    {
                        if (u.ClassName == "mod_cultist_sacrifice") victim = u;
                        if (u.ClassName == "mod_cultist_acolyte") rescuer = u;
                    }
                    if (victim == null || rescuer == null) throw "missing cultist actors";
                    // Simulate release when the controlling cultist dies (skill == null).
                    victim.kill(rescuer, null, ::Const.FatalityType.None, true);
                    c.eq(camp.getFlags().getAsInt("SlavesFreed"), 1, "tactical rescue registered on the world party");
                }
                catch (err) { c.ok(false, "battle setup: " + err); }
                T.finishCombatAndContinue(ts);
            }, function() { ::Time.scheduleEvent(::TimeUnit.Real, 160, watch, null); });
        }
        catch (err) { c.ok(false, "prepare campaign: " + err); finish(); }
    }

    T.registerGroup(mod, "g18", {
        Title = "Davkul Rising: three-star site, village and noble contracts, camp and town UI",
        Kind = "world", Scenario = "scenario.pale_sovereign", Seed = "CAVTESTG11",
        OnWorld = function( ws, done )
        {
            run(ws, 0, function() {
                run(ws, 1, function() {
                    run(ws, 2, function() {
                        run(ws, 3, function() { done(); });
                    });
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
