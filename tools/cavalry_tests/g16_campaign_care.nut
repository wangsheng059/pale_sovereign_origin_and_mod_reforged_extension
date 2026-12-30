// Conditional rolling-clock check. Never advance a live save or skip time
// with setVirtualTime. The runner creates a fresh, non-saving campaign.
local mod = ::Hooks.register("z_tmp_cavalry_test_g16", "1.0.0", "Cavalry Test Group G16");

mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});

mod.queue([">mod_msu", ">mod_local_rules", ">mod_modular_vanilla", ">mod_reforged", ">mod_pale_sovereign"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, M = S.Mounts;

    T.registerGroup(mod, "g16", {
        Title = "Campaign rollover, active mount and pet supplies over 15 days",
        Kind = "world",
        Scenario = "scenario.pale_sovereign",
        Seed = "CAVTESTG15",
        OnWorld = function( world, done )
        {
            local a = ::World.Assets, stash = a.getStash(), C = M.Coffins, P = M.Pets;
            local c = T.newChecker();
            local chief = S.chief(), first = ::World.getTime().Days, startHour = ::World.getTime().Hours;
            c.ok(S.isActive() && chief != null, "Pale Sovereign started");
            c.eq(::World.getPlayerRoster().getAll().len(), 3, "mentor and two grave robbers");
            c.eq(chief.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand).getID(), "weapon.pale_staff", "starting staff");
            c.ok(S.mainPet() != null && S.isCoffin(S.mainPet()), "starter coffin");
            c.eq(S.countItems("misc.pale_chain"), 2, "starting chains");

            local careScope = null;
            local runAll = careScope == null;
            local wants = @(key) runAll || careScope.Kinds.find(key) != null;
            local horse = null, bones = null, pet = null, coffin = null, extra = [], loose = [];
            local addMount = function(rec)
            {
                local item = M.makeMountItem(rec);
                stash.add(item);
                if (stash.getItems().find(item)==null) throw "no space for " + rec.Mount;
                return item;
            };
            local addCompanion = function(type)
            {
                local item = ::new("scripts/items/accessory/wardog_item");
                item.setType(type);
                stash.add(item);
                if (stash.getItems().find(item)==null) throw "no space for companion " + type;
                return item;
            };
            if (wants("living"))
            {
                local living = M.newRecord("warhorse", { SkipTraits = true, Dur = 12, Source = "test" });
                M.putArmor(living, M.newArmorRecord("linen_caparison", { Val = 5, Source = "test" }));
                horse = addMount(living);
            }
            if (wants("undead"))
            {
                local undead = M.newRecord("bone_warhorse", { SkipTraits = true, Dur = 9, Source = "test" });
                M.putArmor(undead, M.newArmorRecord("bone_barding", { Val = 14, Source = "test" }));
                bones = addMount(undead);
            }
            if (wants("pet"))
            {
                local animal = ::new("scripts/items/accessory/wardog_item");
                animal.setType(::Const.Companions.TypeList.WildGryphon);
                animal.m.Wounds = 50;
                local map = P.getSaddleMapping(animal);
                pet = addMount(P.packPetItem(animal, map.MountID, map.Tier));
            }
            if (wants("coffin"))
            {
                coffin = addCompanion(::BGP.NecroPet.Types["scripts/entity/tactical/bgp_undead/bgp_undead_skeleton_medium"]);
                local data = C.readData(coffin);
                data.Mode = "self";
                data.SelfRec = M.pack(M.newRecord("undead_gryphon", { SkipTraits = true, Dur = 17 }));
                data.Rides = true;
                C.writeData(coffin, data);
            }
            if (!runAll)
            {
                local types = ::Const.Companions.TypeList, library = ::Const.Companions.Library, chosen = {};
                foreach (key in careScope.Mounts)
                {
                    local rec = M.newRecord(key, { SkipTraits = true, Source = "test" });
                    rec.Dur = ::Math.max(1, rec.DurMax - 5);
                    extra.push(addMount(rec));
                }
                foreach (key in careScope.Pets)
                {
                    if (!(key in types)) throw "unregistered companion " + key;
                    chosen[types[key]] <- key;
                }
                foreach (path in careScope.Scripts)
                {
                    local match = false;
                    foreach (id, def in library)
                    {
                        if (def == null || !("Script" in def) || def.Script != path) continue;
                        chosen[def.Type] <- path;
                        match = true;
                    }
                    if (!match) throw "unregistered companion script " + path;
                }
                foreach (id, key in chosen)
                {
                    local item = addCompanion(id);
                    item.m.Wounds = 12;
                    loose.push({Item = item, Key = key, Type = id});
                }
                c.ok(extra.len() + loose.len() + careScope.Kinds.len() > 0, "nonempty care selection");
                T.logPair("care_selection", {mounts=extra.len(),pets=loose.len(),reference=careScope.Kinds.len()});
            }

            // Isolate the cost of upkeep from starvation and payroll.
            a.addMoney(6500);
            a.m.ArmorParts = 45.0;
            S.changeReserve(runAll ? 40 : 40 + 30 * extra.len());
            local initial = S.get("Reserve"), parts = a.m.ArmorParts;
            local initialOwed = S.get("MountCorpseQuarterOwed"), quarters = M.getUndeadDailyQuarterUnits();
            local rate = a.m.ArmorPartsPerArmor;
            if (runAll) c.eq(quarters, 6, "one light and one tier-3 undead mount");
            local repair = C.repairAllUndead, hourly = P.hourlyPetAndArmorTick, daily = P.dailyLivingMaintenance;
            local undeadTicks = 0, livingTicks = 0, hours = 0, spent = 0, waived = 0;
            C.repairAllUndead = function( free = false, day = null )
            {
                local report = repair.call(this, free, day);
                ++undeadTicks;
                spent += report.CorpsesSpent;
                if ("CorpsesWaived" in report) waived += report.CorpsesWaived;
                return report;
            };
            // A suite can open this campaign part-way through day one. The
            // engine may still owe a pass for the hour visible at entry.
            local firstTick = null, previousTick = null, missed = 0, duplicate = 0;
            P.hourlyPetAndArmorTick = function( n = 1 )
            {
                local tm = ::World.getTime(), tick = tm.Days * 24 + tm.Hours;
                if (previousTick != null)
                {
                    if (tick <= previousTick) ++duplicate;
                    else if (previousTick + n != tick) ++missed;
                }
                else firstTick = tick;
                previousTick = tick;
                hours += n;
                return hourly.call(this, n);
            };
            P.dailyLivingMaintenance = function( day = null ) { ++livingTicks; return daily.call(this, day); };

            local pendingFrames = 0;
            local finish = function()
            {
                world.setPause(true);
                C.repairAllUndead = repair;
                P.hourlyPetAndArmorTick = hourly;
                P.dailyLivingMaintenance = daily;
                c.note("pendingFrames=" + pendingFrames + " hours=" + hours + " first=" + firstTick + " last=" + previousTick + " living=" + livingTicks + " undead=" + undeadTicks + " spent=" + spent + " waived=" + waived);
                T.finishCase(188, "test_188_campaign_rollover_and_upkeep", c);
                done();
            };
            local previous = first - 1, idle = 0, current = first * 24 + startHour;
            local intro = "";
            local watch = null;
            watch = function( tag )
            {
                try
                {
                    local tm = ::World.getTime(), day = tm.Days, tick = day * 24 + tm.Hours;
                    idle = tick == current ? idle + 1 : 0;
                    current = tick;
                    if (day != previous)
                    {
                        previous = day;
                        ::logInfo("[CAV_TEST][INFO] G16 day=" + day + " hour=" + tm.Hours + " maintained=" + hours);
                        if (a.getFood() < 55)
                            for (local n = 0; n < 6; ++n) stash.add(::new("scripts/items/supplies/ground_grains_item"));
                    }
                    if (idle > 150 || world.m.CombatProperties != null)
                        throw "world clock interrupted day=" + day + " hour=" + tm.Hours + " paused=" + world.isPaused()
                            + " speed=" + ::World.getSpeedMult() + " menu=" + world.m.MenuStack.hasBacksteps()
                            + " event=" + (::World.Events.m.ActiveEvent==null ? "-" : ::World.Events.m.ActiveEvent.getID());
                    if (world.isPaused() || ::World.getSpeedMult() <= 0)
                    {
                        local ev = ::World.Events.m.ActiveEvent;
                        if (ev != null && ev.m.ActiveScreen != null && !world.m.EventScreen.isAnimating() && world.m.EventScreen.isVisible())
                        {
                            local screen = ev.m.ActiveScreen;
                            if (ev.getID() == "event.pale_sovereign_intro") intro += screen.ID;
                            if (screen.Options.len() > 0) ::World.Events.processInput(0);
                        }
                        if (!world.m.MenuStack.hasBacksteps())
                        {
                            world.setAutoPause(false);
                            world.quicker_setWorldSpeed(16.0);
                        }
                    }
                    if (day >= first + 15 && tm.Hours >= 12)
                    {
                        // The real-time poll may see the new clock hour one frame
                        // before World.Assets updates. Wait for the actual callback;
                        // a missing, repeated or skipped hour must still fail.
                        if (previousTick == current - 1 && missed == 0 && duplicate == 0 && pendingFrames < 8)
                        {
                            ++pendingFrames;
                            ::Time.scheduleEvent(::TimeUnit.Real, 35, watch, null);
                            return;
                        }
                        local days = day - first;
                        c.eq(intro, "AB", "both intro pages reached");
                        c.eq(days, 15, "fifteen actual day changes");
                        local entered = first * 24 + startHour;
                        c.ok(firstTick == entered || firstTick == entered + 1, "hourly maintenance starts at entry or next hour");
                        c.eq(duplicate, 0, "never run twice for the same hour");
                        c.eq(missed, 0, "no skipped hourly work");
                        c.eq(previousTick, current, "last hour processed");
                        if (firstTick != null)
                            c.eq(hours, current - firstTick + 1, "one maintenance pass per charged hour");
                        c.eq(livingTicks, days, "living pass once daily");
                        c.eq(undeadTicks, days, "undead pass once daily");
                        if (horse != null)
                        {
                            local live = horse.getRecord();
                            c.eq(live.Dur, live.DurMax, "living mount");
                            c.eq(live.ArmorVal, M.Armors[live.Armor].Armor, "saddle armor");
                            c.approx(parts - a.m.ArmorParts, (live.ArmorVal - 5) * rate, 0.01, "tools used only for non-bone armor");
                        }
                        if (bones != null)
                        {
                            local dead = bones.getRecord();
                            c.eq(dead.Dur, dead.DurMax, "undead mount");
                            c.eq(dead.ArmorVal, M.Armors[dead.Armor].Armor, "bone armor");
                        }
                        if (pet != null)
                        {
                            local beast = pet.getRecord();
                            c.eq(beast.Dur, beast.DurMax, "saddled flying pet");
                            c.eq(beast.PetWounds, 0, "pet wounds cleared");
                        }
                        if (coffin != null)
                        {
                            local bound = C.getActiveRecord(C.readData(coffin));
                            c.eq(bound.Dur, bound.DurMax, "mounted coffin");
                        }
                        if (runAll) c.eq(spent + waived, 6, "armor and mount repaired in the same charge");
                        foreach (item in extra)
                        {
                            local value = item.getRecord();
                            c.eq(value.Dur, value.DurMax, "mount recovery " + value.Mount);
                            T.logPair("care_mount", {kind=value.Mount,hp=value.Dur,maximum=value.DurMax});
                        }
                        foreach (row in loose)
                        {
                            c.eq(row.Item.getType(), row.Type, "pet identity " + row.Key);
                            c.eq(row.Item.m.Wounds, 0, "pet recovery " + row.Key);
                            T.logPair("care_pet", {kind=row.Key,wounds=row.Item.m.Wounds});
                        }
                        local owed = initialOwed + days * quarters;
                        c.eq(S.get("MountCorpseQuarterOwed"), owed % 4, "fraction carried forward");
                        c.eq(S.get("Reserve"), initial - spent - owed / 4, "daily upkeep and repair match the reserve");
                        finish();
                        return;
                    }
                    ::Time.scheduleEvent(::TimeUnit.Real, 150, watch, null);
                }
                catch (e)
                {
                    c.ok(false, "campaign exception: " + e);
                    finish();
                }
            };
            // The suite suppresses random events. Exercise the actual introduction
            // through the event manager before continuing an accelerated clock.
            if (::World.Events.m.ActiveEvent == null && ::World.Events.fire("event.pale_sovereign_intro", false))
                S.set("IntroPending", 0);
            ::Time.scheduleEvent(::TimeUnit.Real, 150, watch, null);
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
