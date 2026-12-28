// Cavalry Test Group G12: V4.0 Flight Phase P2 Heuristic Flight AI, Anti-Air AI, Mirror Battles & Old-Engine Fallback (§7.4, §7.6 & §8.2 P2).
// Covers #112..#118:
//   #112: PaleFlight_Enabled default false check; Solo flyers (wild, tamed, soulbound) NEVER wait & end turn cleanly with 0 targets; flying riders & coffin pets can wait.
//   #113: Solo flyer 2-turn anti-kite rule (NoMeleeTurns -> MustMeleeThisTurn: dive/land-melee/air-melee if reachable, move closer & never retreat if out of reach; tamed pet parity; Southern Arena Round-1 charge lock exemption).
//   #114: Flying rider AI (Round-1 airborne productive opening, takeoff >= takeOff + 2*hover gate, pre-exhaustion dive / safe land / fire-avoidance step, 2T post-takeoff land lock compliance, Wing Injury early descent & no re-takeoff, head-stunned rider aloft innate mount skill & safe land, F.executeFlyOver obstacle vaulting without IsTravelling race, air-to-air intercept & 2-tile obstacle-vaulting airborne Wheel About).
//   #115: Tamed solo flying pets (Eagle Mark, wounded Vulture land + Scavenge) & mounted undead flying coffin pets (Faction.PlayerAnimals vision + AI.isSquadHolding + leash state persistence).
//   #116: Ground unit anti-air & anti-stall (ground melee 0-stall when only airborne enemies remain, bag ranged/net swap_antiair, archer no panic switch-to-melee vs adjacent overhead flyer, chokepoint actives.pale_pass_under, archer/Flaming Arrows/net/spider-web anti-air priority & strict Reach >= 9 giant net immunity).
//   #117: Live multi-round AI-vs-AI + side-swapped mirror battles (AB & BA) across all 3 P2 placeholder formations (light flying cav, heavy flying cav, solo flyers) -> 0 deadlocks, 0 stalls, 0 solo-flyer waits, 0 3-turn reachable kiting violations.
//   #118: Plan B §7.6 non-flight1 old-engine fallback & live CoherentUI #bgp-noble-hud DOM banner ("有单位在空中，暂用基础自动战斗") + immediate resume on landing & flight1-capable query parity.

local mod = ::Hooks.register("z_tmp_cavalry_test_g12", "1.0.0", "Cavalry Test Group G12 Flight P2 AI");
if (!("CavTestFastUIRegistered" in ::getroottable()))
{
    ::CavTestFastUIRegistered <- true;
    ::Hooks.registerJS("ui/mods/z_tmp_cavalry_fast_ui.js");
}

// Hard Redline: explicitly nullify autosave & saveCampaign in every test script.
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});

mod.hook("scripts/ui/screens/tactical/tactical_screen", function(q)
{
    q.onCavTestPlanBHudResult <- function( _report )
    {
        if ("CavTest" in ::getroottable())
            ::CavTest.LastPlanBHudReport <- _report;
    };
});

mod.queue([">mod_msu", ">mod_local_rules", ">mod_modular_vanilla", ">mod_reforged", ">mod_pale_sovereign"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest;
    local S = ::PaleSovereign;
    local M = S.Mounts;
    local F = S.Flight;
    local AI = M.AI;

    local G12 = {
        AddedFamilies = [],
        AddedMounts = [],
        AddedArmors = [],
        AddedRaiseKeys = [],
        MirrorActive = false,
        SoloWaitCalls = 0,
        SoloKiteViolations = 0,
        TotalMirrorDamage = 0
    };

    mod.hook("scripts/entity/tactical/actor", function(q)
    {
        q.isPlayerControlled = @(__original) function()
        {
            if (G12.MirrorActive && !("_autopilot" in this.m))
                return false;
            return __original();
        };

        q.onDamageReceived = @(__original) function( _attacker, _skill, _hitInfo )
        {
            local preHP = this.getHitpoints();
            local preArm = this.getArmor(::Const.BodyPart.Body) + this.getArmor(::Const.BodyPart.Head);
            local ret = __original(_attacker, _skill, _hitInfo);
            if (G12.MirrorActive)
            {
                local dmg = ::Math.max(0, preHP - ::Math.max(0, this.getHitpoints()))
                    + ::Math.max(0, preArm - (this.getArmor(::Const.BodyPart.Body) + this.getArmor(::Const.BodyPart.Head)));
                G12.TotalMirrorDamage += dmg;
            }
            return ret;
        };

        q.onTurnEnd = @(__original) function()
        {
            if (G12.MirrorActive && F.isEnabled() && this.isAlive() && F.isSoloFlyer(this))
            {
                local st = F.getState(this);
                // If MustMeleeThisTurn was true at turn start, check whether a close-quarters target was reachable at end of turn without meleeing.
                if (st != null && ("MustMeleeThisTurn" in st) && st.MustMeleeThisTurn && !(("DidMeleeThisRound" in st) && st.DidMeleeThisRound))
                {
                    local origin = this.getTile();
                    if (origin != null)
                    {
                        foreach (fac, list in ::Tactical.Entities.getAllInstances())
                        {
                            if (list == null)
                                continue;
                            foreach (foe in list)
                            {
                                if (foe != null && !::MSU.isNull(foe) && foe.isAlive() && !foe.isDying() && foe.isPlacedOnMap() && !foe.isAlliedWith(this))
                                {
                                    if (F.sameLayer(this, foe) && origin.getDistanceTo(foe.getTile()) == 1 && ::Math.abs(origin.Level - foe.getTile().Level) <= 1)
                                        G12.SoloKiteViolations += 1;
                                }
                            }
                        }
                    }
                }
            }
            __original();
        };
    });

    mod.hook("scripts/ui/screens/tactical/modules/turn_sequence_bar/turn_sequence_bar", function(q)
    {
        q.isHumanControlled = @(__original) function( _entity = null )
        {
            if (G12.MirrorActive)
                return false;
            return __original(_entity);
        };
        q.canAuto = @(__original) function( _entity = null )
        {
            if (G12.MirrorActive)
                return false;
            return __original(_entity);
        };
        q.entityWaitTurn = @(__original) function( _entity )
        {
            local ret = __original(_entity);
            if (G12.MirrorActive && ret && _entity != null && F.isWildFlyer(_entity))
                G12.SoloWaitCalls += 1;
            return ret;
        };
    });

    mod.hook("scripts/states/tactical_state", function(q)
    {
        q.onUpdate = @(__original) function()
        {
            __original();
            if (G12.MirrorActive)
            {
                try { ::Time.setVirtualSpeed(60.0); } catch (eSpd) {}
            }
        };
    });

    local function disableAsyncVSE( _actor )
    {
        if (_actor == null)
            return;
        _actor.VSE_removeSpriteIfExists <- function( _sprite, _delay = true, _setDirty = false )
        {
            if (::MSU.isNull(this) || !this.isPlacedOnMap())
                return;
            if (this.hasSprite(_sprite))
            {
                this.removeSprite(_sprite);
                if (_setDirty)
                    this.setDirty(true);
            }
            if ("VSE_SpriteIDs" in this)
            {
                local idx = this.VSE_SpriteIDs.find(_sprite);
                if (idx != null)
                    this.VSE_SpriteIDs.remove(idx);
            }
        };
    }

    local function setFlightSettingInMemory( _id, _val )
    {
        local setting = S.MSU.ModSettings.getSetting(_id);
        setting.setPersistence(false);
        setting.set(_val);
    }

    local function installFlightTestPlaceholders()
    {
        local famDefs = [
            ["giant_bat", {
                Name = "巨蝠", Reach = 0, Share = 30, Initiative = 35, Light = "always", LimitWeight = true,
                MountFatMax = 76, MountFatRec = 14, IsFlying = true, SizeClass = 3,
                Charge = { AP = 5, Fatigue = 25, Ram = [0, 0, 6, 11, 16], Max = 4, Turn = "any", Forest = true, Swamp = true }
            }],
            ["vulture", {
                Name = "腐鹫", Reach = 1, Share = 35, Initiative = 25, Light = "armor", LimitWeight = false,
                MountFatMax = 82, MountFatRec = 14, IsFlying = true, SizeClass = 5,
                Charge = { AP = 5, Fatigue = 25, Ram = [0, 0, 6, 11, 16], Max = 4, Turn = "any", Forest = true, Swamp = true }
            }],
            ["raptor", {
                Name = "巨鹰", Reach = 1, Share = 35, Initiative = 40, Light = "always", LimitWeight = true,
                MountFatMax = 86, MountFatRec = 16, IsFlying = true, SizeClass = 7,
                Charge = { AP = 5, Fatigue = 25, Ram = [0, 0, 6, 11, 16], Max = 4, Turn = "any", Forest = true, Swamp = true }
            }],
            ["pegasus", {
                Name = "飞马", Reach = 2, Share = 40, Initiative = 30, Light = "armor", LimitWeight = false, IsHorse = true,
                MountFatMax = 96, MountFatRec = 15, IsFlying = true, SizeClass = 7,
                Charge = { AP = 5, Fatigue = 25, Ram = [0, 0, 6, 11, 16, 20], Max = 4, Turn = "last", TurnDowngrades = true, Stagger = true, Push = 1 }
            }],
            ["wyvern", {
                Name = "飞龙", Reach = 2, Share = 45, Initiative = 20, Light = "armor", LimitWeight = false,
                MountFatMax = 96, MountFatRec = 13, IsFlying = true, SizeClass = 9,
                Charge = { AP = 6, Fatigue = 29, Ram = [0, 0, 6, 11, 16], Max = 4, Turn = "last", TurnDowngrades = true, Forest = true, Swamp = true, ArmorDamageMult = 1.2 }
            }],
            ["gryphon", {
                Name = "狮鹫", Reach = 2, Share = 45, Initiative = 25, Light = "never", LimitWeight = false,
                MountFatMax = 108, MountFatRec = 12, IsFlying = true, SizeClass = 9,
                Charge = { AP = 6, Fatigue = 29, Ram = [0, 0, 6, 11, 16], Max = 4, Turn = "last", TurnDowngrades = true, Stagger = true, Push = 1 }
            }]
        ];
        foreach (pair in famDefs)
        {
            if (!(pair[0] in M.Families))
            {
                M.registerFamily(pair[0], pair[1]);
                G12.AddedFamilies.push(pair[0]);
            }
        }

        local allFlyFams = ["giant_bat", "vulture", "raptor", "pegasus", "wyvern", "gryphon"];
        local mountDefs = [
            ["test_fly_light", {
                Name = "测试轻型巨蝠", Family = "giant_bat", Tier = 1, Undead = false, Durability = 60,
                Value = 400, Icon = "mounts/pale_mount_test_fly_light_70x70.png", IsFlying = true, SizeClass = 3
            }],
            ["test_fly_medium", {
                Name = "测试中型飞马", Family = "pegasus", Tier = 2, Undead = false, Durability = 85,
                Value = 900, Icon = "mounts/pale_mount_test_fly_medium_70x70.png", IsFlying = true, SizeClass = 7
            }],
            ["test_fly_heavy", {
                Name = "测试重型狮鹫", Family = "gryphon", Tier = 4, Undead = false, Durability = 130,
                Value = 2200, Icon = "mounts/pale_mount_test_fly_heavy_70x70.png", IsFlying = true, SizeClass = 9
            }],
            ["test_fly_raptor", {
                Name = "测试三阶金雕", Family = "raptor", Tier = 3, Undead = false, Durability = 80,
                Value = 1200, Icon = "mounts/pale_mount_test_fly_light_70x70.png", IsFlying = true, SizeClass = 7
            }],
            ["test_fly_vulture", {
                Name = "测试食腐腐鹫", Family = "vulture", Tier = 2, Undead = false, Durability = 80,
                Value = 750, Icon = "mounts/pale_mount_test_fly_medium_70x70.png", IsFlying = true, SizeClass = 5
            }],
            ["test_fly_undead", {
                Name = "测试骸骨飞龙", Family = "wyvern", Tier = 3, Undead = true, Durability = 90,
                SkeletalPiercingResist = true, FireLossMult = ("UndeadFireMult" in M ? M.UndeadFireMult : 1.5),
                Value = 1400, Icon = "mounts/pale_mount_test_fly_heavy_70x70.png", IsFlying = true, SizeClass = 9
            }]
        ];
        foreach (pair in mountDefs)
        {
            if (!(pair[0] in M.Mounts))
            {
                M.registerMount(pair[0], pair[1]);
                G12.AddedMounts.push(pair[0]);
            }
        }

        if ("Raise" in M && M.Raise != null)
        {
            foreach (liveID in ["test_fly_light", "test_fly_medium", "test_fly_heavy", "test_fly_raptor", "test_fly_vulture"])
            {
                if (!(liveID in M.Raise.LivingToUndead))
                {
                    M.Raise.LivingToUndead[liveID] <- "test_fly_undead";
                    G12.AddedRaiseKeys.push(liveID);
                }
            }
        }

        local armorDefs = [
            ["test_wing_barding_light", {
                Name = "测试轻型翼甲", Families = allFlyFams, Class = "light", Armor = 45, MinTier = 1,
                IsWingArmor = true, Value = 350, Icon = "mounts/armor/pale_marmor_test_wing_barding_light.png"
            }],
            ["test_wing_barding_medium", {
                Name = "测试中型翼甲", Families = allFlyFams, Class = "medium", Armor = 75, MinTier = 2,
                IsWingArmor = true, Value = 750, Icon = "mounts/armor/pale_marmor_test_wing_barding_medium.png"
            }],
            ["test_wing_barding_heavy", {
                Name = "测试重型翼铠", Families = ["pegasus", "wyvern", "gryphon"], Class = "heavy", Armor = 115, MinTier = 3,
                IsWingArmor = true, Value = 1400, Icon = "mounts/armor/pale_marmor_test_wing_barding_heavy.png"
            }]
        ];
        foreach (pair in armorDefs)
        {
            if (!(pair[0] in M.Armors))
            {
                M.registerArmor(pair[0], pair[1]);
                G12.AddedArmors.push(pair[0]);
            }
        }
    }

    local function cleanupFlightTestPlaceholders()
    {
        G12.MirrorActive = false;
        try { ::Time.setVirtualSpeed(1.0); } catch (eSpd) {}
        if ("Raise" in M && M.Raise != null)
        {
            foreach (rk in G12.AddedRaiseKeys)
                if (rk in M.Raise.LivingToUndead)
                    delete M.Raise.LivingToUndead[rk];
        }
        G12.AddedRaiseKeys.clear();

        foreach (aid in G12.AddedArmors)
            if (aid in M.Armors)
                delete M.Armors[aid];
        G12.AddedArmors.clear();

        foreach (mid in G12.AddedMounts)
            if (mid in M.Mounts)
                delete M.Mounts[mid];
        G12.AddedMounts.clear();

        foreach (fid in G12.AddedFamilies)
            if (fid in M.Families)
                delete M.Families[fid];
        G12.AddedFamilies.clear();

        F.ForceEnabled = null;
        setFlightSettingInMemory("PaleFlight_Enabled", true);
        F.resetBattleState();
    }

    local function prepareAIAgent( _unit, _isRanged = false )
    {
        disableAsyncVSE(_unit);
        local agent = _unit.getAIAgent();
        if (agent == null || agent.ClassName == "player_agent")
        {
            agent = ::new(_isRanged ? "scripts/ai/tactical/agents/military_ranged_agent" : "scripts/ai/tactical/agents/military_melee_agent");
            agent.removeBehavior(::Const.AI.Behavior.ID.Retreat);
            AI.ensureAgentBehavior(agent, false);
            agent.finalizeBehaviors();
            agent.setActor(_unit);
            _unit.setAIAgent(agent);
        }
        else
        {
            agent.removeBehavior(::Const.AI.Behavior.ID.Retreat);
            AI.ensureAgentBehavior(agent, true);
        }
        _unit.setActionPoints(_unit.getActionPointsMax());
        _unit.setFatigue(0);
        _unit.getSkills().update();
        T.lightArena();
        try { agent.onTurnStarted(); } catch (eTS) {}
        return agent.getBehavior(::Const.AI.Behavior.ID.PaleMountedCharge);
    }

    local function spawnSoloPlaceholder( _key, _faction, _x, _y, _airborne = true, _extraOpts = null )
    {
        local ent = T.spawnUnit("scripts/entity/tactical/enemies/direwolf", _faction, _x, _y, false);
        disableAsyncVSE(ent);
        local spec = F.SoloFlyerSpecs[_key];
        local opts = {
            SoloKey = _key,
            SizeClass = spec.Size,
            SelfWeight = spec.SelfWeight,
            FamilyID = spec.Family,
            WingBuffet = spec.WingBuffet
        };
        if (_extraOpts != null)
            foreach (k, v in _extraOpts)
                opts[k] <- v;
        local brushKey = (_key in { pale_test_flyer_small = true, pale_test_flyer_medium = true, pale_test_flyer_large = true })
            ? _key
            : (spec.Size >= 9 ? "pale_test_flyer_large" : (spec.Size >= 5 ? "pale_test_flyer_medium" : "pale_test_flyer_small"));
        ent.m.PaleSoloFlyerKey <- _key;
        ent.m.PaleFlightBrush <- brushKey;
        if (ent.hasSprite("body") && ::doesBrushExist(brushKey))
            ent.getSprite("body").setBrush(brushKey);
        F.setupSoloFlyer(ent, opts);
        if (F.isEnabled() && _airborne)
            F.enterAirborne(ent, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
        else
            F.landActor(ent, "reset", null, 0);
        if ("Visuals" in F && F.Visuals != null && "refreshActor" in F.Visuals)
            F.Visuals.refreshActor(ent, true);
        prepareAIAgent(ent, false);
        return ent;
    }

    local function spawnMountedFlyer( _mountID, _armorID, _faction, _x, _y, _airborne = true, _dur = null, _isRanged = false )
    {
        local rider = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", _faction, _x, _y, false);
        disableAsyncVSE(rider);
        if (_isRanged)
        {
            T.equipLoadout(rider, "scripts/items/weapons/hunting_bow", "scripts/items/ammo/quiver_of_arrows", "scripts/items/armor/linen_tunic", "scripts/items/helmets/aketon_cap");
            try { rider.getItems().addToBag(::new("scripts/items/weapons/shortsword")); } catch (eB) {}
            T.givePerk(rider, "scripts/skills/perks/perk_pale_mounted_archery");
        }
        else
        {
            T.equipLoadout(rider, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            T.givePerk(rider, "scripts/skills/perks/perk_pale_mounted_combat");
        }
        T.setExactArmorWeight(rider, 10);
        local recOpts = { Source = "test" };
        if (_dur != null)
            recOpts.Dur <- _dur;
        recOpts.SkipTraits <- true;
        local rec = M.newRecord(_mountID, recOpts);
        if (_armorID != null && _armorID != "")
        {
            rec.Armor = _armorID;
            rec.ArmorVal = M.Armors[_armorID].Armor;
            rec.ArmorUID = "g12_arm_" + _armorID;
        }
        M.attach(rider, rec);
        F.grantFlightSkills(rider);
        F.ensureState(rider);
        if (F.isEnabled() && _airborne && !F.hasWingInjury(rider))
            F.enterAirborne(rider, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
        else
            F.landActor(rider, "reset", null, 0);
        if ("Visuals" in F && F.Visuals != null && "refreshActor" in F.Visuals)
            F.Visuals.refreshActor(rider, true);
        prepareAIAgent(rider, _isRanged);
        return rider;
    }

    // Sweep any leftover non-parked test units (X > 2) between cases so an earlier failure can never pollute later arena geometry.
    local function sweepArenaUnits()
    {
        foreach (u in ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (u != null && !::MSU.isNull(u) && u.isPlacedOnMap() && u.getTile().SquareCoords.X > 2)
            {
                try { M.detach(u); } catch (eD) {}
                T.despawnUnit(u);
            }
        }
        F.resetBattleState();
    }

    // -------------------------------------------------------------------------
    // #112: Default-off P2 check, Solo Flyer No-Wait (wild, tamed, soulbound), Riders/Coffins can wait, & 0-target clean turn end
    // -------------------------------------------------------------------------
    local function test_112_default_off_and_solo_flyer_no_wait_and_clean_end( _arena, _defaultWasTrue, _next )
    {
        sweepArenaUnits();
        T.caseRun(112, "test_112_default_off_and_solo_flyer_no_wait_and_clean_end", function(c)
        {
            c.eq(_defaultWasTrue, true, "PaleFlight_Enabled defaults to true in P3+");
            c.eq(F.isEnabled(), true, "F.isEnabled() active in memory for G12");
            c.ok("FlightAI" in S && S.FlightAI != null && F.AI == S.FlightAI, "S.FlightAI / F.AI loaded");

            local ox = _arena.X + 1, oy = _arena.Y + 1;
            local tsb = ::Tactical.TurnSequenceBar;

            local wildSolo = spawnSoloPlaceholder("pale_test_flyer_small", ::Const.Faction.Enemy, ox, oy);
            local tamedSolo = spawnSoloPlaceholder("pale_test_flyer_medium", ::Const.Faction.PlayerAnimals, ox + 2, oy);
            local soulSolo = spawnSoloPlaceholder("pale_test_flyer_large", ::Const.Faction.PlayerAnimals, ox + 4, oy);
            soulSolo.getFlags().set("PaleSoulbound", "wyvern");

            local flyRider = spawnMountedFlyer("test_fly_medium", null, ::Const.Faction.Enemy, ox + 6, oy, true);
            local coffinRider = spawnMountedFlyer("test_fly_undead", null, ::Const.Faction.PlayerAnimals, ox + 8, oy, true);
            coffinRider.getFlags().set("undead", true);

            foreach (pair in [
                ["wild solo flyer", wildSolo],
                ["tamed solo flying pet", tamedSolo],
                ["soulbound solo flyer", soulSolo]
            ])
            {
                local lbl = pair[0], u = pair[1];
                u.m.IsWaitActionSpent = false;
                c.eq(F.isWildFlyer(u), true, lbl + " is flagged as wild/solo flyer");
                c.eq(tsb.canEntityWait(u), false, lbl + " TurnSequenceBar.canEntityWait == false");
                c.eq(tsb.entityWaitTurn(u), false, lbl + " TurnSequenceBar.entityWaitTurn == false");
            }

            foreach (pair in [
                ["flying rider", flyRider],
                ["flying undead coffin pet", coffinRider]
            ])
            {
                local lbl = pair[0], u = pair[1];
                u.m.IsWaitActionSpent = false;
                c.eq(F.isWildFlyer(u), false, lbl + " is NOT flagged as wild beast flyer");
                c.eq(tsb.canEntityWait(u), true, lbl + " retains normal tactical Wait capability");
            }

            // Verify a solo flyer with zero visible/known hostile targets evaluates & finishes its turn cleanly without stalling!
            T.despawnUnit(wildSolo);
            try { M.detach(flyRider); } catch (eDF) {}
            T.despawnUnit(flyRider);
            local ag = tamedSolo.getAIAgent();
            ag.getKnownOpponents().clear();
            local beh = ag.getBehavior(::Const.AI.Behavior.ID.PaleMountedCharge);
            // Temporarily hide any parked enemy dummy by evaluating against empty visible/known opponents.
            local savedFacs = [];
            foreach (u in ::Tactical.Entities.getAllInstancesAsArray())
            {
                if (u != null && !::MSU.isNull(u) && u.isAlive() && !u.isAlliedWith(tamedSolo))
                {
                    savedFacs.push({ Unit = u, Fac = u.getFaction() });
                    u.setFaction(::Const.Faction.PlayerAnimals);
                }
            }
            local optNoTarget = AI.evaluateActor(beh, tamedSolo, {});
            ag.setFinished(false);
            ag.evaluate(tamedSolo);
            local picked = ag.pickBehavior();
            foreach (sf in savedFacs)
                sf.Unit.setFaction(sf.Fac);

            c.eq(optNoTarget, null, "solo flyer with 0 targets produces null PaleMountedCharge plan");
            c.ok(picked == null || picked.ClassName == "ai_idle" || picked.getScore() <= ::Const.AI.Behavior.Score.Zero + 5,
                "solo flyer with 0 targets falls through cleanly to idle / turn end without hanging");

            T.despawnUnit(tamedSolo);
            T.despawnUnit(soulSolo);
            try { M.detach(coffinRider); } catch (eDC) {}
            T.despawnUnit(coffinRider);
        });
        sweepArenaUnits();
        _next();
    }

    // -------------------------------------------------------------------------
    // #113: Solo Flyer 2-Turn Anti-Kite (NoMeleeTurns -> MustMeleeThisTurn), Out-of-Reach Advance, Tamed Pet & Arena R1 Exemption
    // -------------------------------------------------------------------------
    local function test_113_solo_flyer_2turn_anti_kite_and_arena_round1_exemption( _arena, _next )
    {
        sweepArenaUnits();
        local c = T.newChecker();
        local ox = _arena.X + 1, oy = _arena.Y + 2;
        local origGetRound = ::Time.getRound;
        local origArenaLock = M.isArenaChargeLocked;

        local solo = spawnSoloPlaceholder("pale_test_flyer_medium", ::Const.Faction.Enemy, ox, oy, true);
        local allyArcher = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, ox, oy + 2, false);
        T.equipLoadout(allyArcher, "scripts/items/weapons/hunting_bow", "scripts/items/ammo/quiver_of_arrows", "scripts/items/armor/linen_tunic", null);
        local grdFoe = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, ox + 6, oy, false);
        T.equipLoadout(grdFoe, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/mail_hauberk", null);
        grdFoe.getBaseProperties().Hitpoints = 350;
        grdFoe.getSkills().update();
        grdFoe.setHitpoints(350);
        T.ensureVisible(solo, grdFoe.getTile());

        // 1. Arena Round-1 Lock Exemption: Round 1 in Southern Arena MUST NOT increment NoMeleeTurns or trigger MustMeleeThisTurn.
        local st = F.getState(solo);
        st.NoMeleeTurns = 2;
        ::Time.getRound = @() 1;
        M.isArenaChargeLocked = @() true;
        solo.onTurnStart();
        c.eq(st.MustMeleeThisTurn, false, "Arena Round-1 lock suppresses MustMeleeThisTurn even if NoMeleeTurns was 2");
        st.NoMeleeTurns = 0;
        solo.onTurnEnd();
        c.eq(st.NoMeleeTurns, 0, "Arena Round-1 lock does NOT increment NoMeleeTurns");
        M.isArenaChargeLocked = origArenaLock;
        ::Time.getRound = origGetRound;

        // 2. Two consecutive turns using non-melee harass (pale_eagle_mark at distance 6, pounce on cooldown) increments NoMeleeTurns to 2.
        local baseR = origGetRound();
        st.NoMeleeTurns = 0;
        st.BeastChargeRound = baseR;
        ::Time.getRound = @() baseR + 1;
        solo.onTurnStart();
        c.eq(st.MustMeleeThisTurn, false, "Turn 1: MustMeleeThisTurn == false at NoMeleeTurns == 0");
        local beh = prepareAIAgent(solo, false);
        st.BeastChargeRound = baseR + 1; // keep pounce on cooldown on Turn 1 & 2 while at distance 6
        local optT1 = AI.evaluateActor(beh, solo, {});
        c.ok(optT1 != null && optT1.Mode == "eagle_mark", "Turn 1: raptor solo flyer uses pale_eagle_mark when pounce unavailable (got " + (optT1 == null ? "null" : optT1.Mode) + ")");
        local markSk = solo.getSkills().getSkillByID(F.EagleMarkID);
        c.eq(markSk.use(grdFoe.getTile()), true, "Turn 1: pale_eagle_mark executes");
        c.eq(st.DidMeleeThisRound, false, "non-melee harass skill does NOT count as close-quarters melee");
        solo.onTurnEnd();
        c.eq(st.NoMeleeTurns, 1, "after 1 non-melee turn, NoMeleeTurns == 1");

        ::Time.getRound = @() baseR + 2;
        solo.onTurnStart();
        c.eq(st.MustMeleeThisTurn, false, "Turn 2: MustMeleeThisTurn == false at NoMeleeTurns == 1");
        solo.onTurnEnd();
        c.eq(st.NoMeleeTurns, 2, "after 2 consecutive non-melee turns, NoMeleeTurns == 2");

        // 3. Turn 3 (NoMeleeTurns == 2 -> MustMeleeThisTurn == true):
        // Subcase A: Out of pounce reach (distance 8) -> MUST move closer and NEVER retreat or cast eagle_mark!
        ::Time.getRound = @() baseR + 3;
        F.clearEagleMarkOfCaster(solo, "test");
        T.placeAt(solo, ox, oy);
        T.placeAt(grdFoe, ox + 8, oy);
        T.ensureVisible(solo, grdFoe.getTile());
        solo.onTurnStart();
        c.eq(st.MustMeleeThisTurn, true, "Turn 3: MustMeleeThisTurn == true after 2 non-melee turns");
        beh = prepareAIAgent(solo, false);
        local distBeforeFar = solo.getTile().getDistanceTo(grdFoe.getTile());
        local optFar = AI.evaluateActor(beh, solo, {});
        c.ok(optFar != null && (optFar.Mode == "fly_over" || optFar.Mode == "move_only"),
            "Turn 3 out-of-reach: solo flyer advances via fly_over/move_only instead of kiting/marking (got " + (optFar == null ? "null" : optFar.Mode) + ")");
        if (optFar != null && optFar.TargetTile != null)
        {
            local distAfterFar = optFar.TargetTile.getDistanceTo(grdFoe.getTile());
            c.ok(distAfterFar < distBeforeFar, "Turn 3 out-of-reach: destination strictly closes distance (" + distAfterFar + " < " + distBeforeFar + ", never retreats)");
        }

        // Subcase B: Reachable target (distance 3, pounce ready, unmarked foe so eagle_mark would normally tempt!) -> MUST dive pounce!
        st.BeastChargeRound = -10;
        F.clearEagleMarkOfCaster(solo, "test");
        T.placeAt(grdFoe, ox + 3, oy);
        T.ensureVisible(solo, grdFoe.getTile());
        beh = prepareAIAgent(solo, false);
        local optReach = AI.evaluateActor(beh, solo, {});
        c.ok(optReach != null && (optReach.Mode == "beast_charge" || optReach.Mode == "move_beast_charge"),
            "Turn 3 reachable: MustMelee forces pale_beast_charge dive instead of kiting (got " + (optReach == null ? "null" : optReach.Mode) + ")");

        // Subcase C: Adjacent grounded target (distance 1) while pounce is on cooldown -> MUST land to melee (`land:melee_engage`), then strike!
        st.BeastChargeRound = baseR + 3;
        st.StanceCooldownUntil = 0;
        st.TakeOffRound = -10;
        T.placeAt(grdFoe, ox + 1, oy);
        T.ensureVisible(solo, grdFoe.getTile());
        beh = prepareAIAgent(solo, false);
        local optAdjLand = AI.evaluateActor(beh, solo, {});
        c.ok(optAdjLand != null && optAdjLand.Mode == "land",
            "Turn 3 adjacent grounded w/ pounce on CD: MustMelee forces pale_land to bite (got " + (optAdjLand == null ? "null" : optAdjLand.Mode) + ")");

        // Subcase D: Tamed flying pet (Const.Faction.PlayerAnimals) obeys the exact same 2-turn anti-kite rule and resets NoMeleeTurns on pounce!
        local petFlyer = spawnSoloPlaceholder("pale_test_flyer_medium", ::Const.Faction.PlayerAnimals, ox, oy + 3, true);
        local enemyTgt = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, ox + 3, oy + 3, false);
        T.equipLoadout(enemyTgt, "scripts/items/weapons/wooden_stick", null, "scripts/items/armor/linen_tunic", null);
        enemyTgt.getBaseProperties().Hitpoints = 300;
        enemyTgt.getSkills().update();
        enemyTgt.setHitpoints(300);
        T.ensureVisible(petFlyer, enemyTgt.getTile());
        local pst = F.getState(petFlyer);
        pst.NoMeleeTurns = 2;
        pst.BeastChargeRound = -10;
        petFlyer.onTurnStart();
        c.eq(pst.MustMeleeThisTurn, true, "tamed flying pet activates MustMeleeThisTurn after 2 non-melee turns");
        local petBeh = prepareAIAgent(petFlyer, false);
        local petOpt = AI.evaluateActor(petBeh, petFlyer, {});
        c.ok(petOpt != null && (petOpt.Mode == "beast_charge" || petOpt.Mode == "move_beast_charge"),
            "tamed flying pet chooses pale_beast_charge on Turn 3 (got " + (petOpt == null ? "null" : petOpt.Mode) + ")");

        local bcSk = petFlyer.getSkills().getSkillByID(F.BeastChargeID);
        c.eq(bcSk.use(enemyTgt.getTile()), true, "tamed flying pet executes pale_beast_charge dive");
        T.waitUntilIdle(function()
        {
            ::Time.getRound = origGetRound;
            c.eq(pst.NoMeleeTurns, 0, "executing close-quarters pale_beast_charge resets NoMeleeTurns to 0");
            c.eq(pst.DidMeleeThisRound, true, "DidMeleeThisRound recorded true after pounce");
            c.eq(F.isAirborne(petFlyer), false, "tamed pet lands after air-to-ground pounce");
            T.despawnUnit(solo);
            T.despawnUnit(allyArcher);
            T.despawnUnit(grdFoe);
            T.despawnUnit(petFlyer);
            T.despawnUnit(enemyTgt);
            sweepArenaUnits();
            T.finishCase(113, "test_113_solo_flyer_2turn_anti_kite_and_arena_round1_exemption", c);
            _next();
        });
    }

    // -------------------------------------------------------------------------
    // #114: Flying Rider AI (R1 Opening, Takeoff Gate, Anti-Forced-Landing, 2T Land Lock, Wing Injury, Head-Stun Aloft, FlyOver & Airborne Wheel About)
    // -------------------------------------------------------------------------
    local function test_114_flying_rider_hover_safety_land_lock_wing_injury_stun_and_flyover( _arena, _next )
    {
        sweepArenaUnits();
        local c = T.newChecker();
        local ox = _arena.X + 1, oy = _arena.Y + 1;

        // 1. Round-1 Airborne Productive Opening (no idle HoverFatigue burn!)
        local rider = spawnMountedFlyer("test_fly_medium", null, ::Const.Faction.Enemy, ox, oy, true);
        local foe = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, ox + 7, oy, false);
        T.equipLoadout(foe, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/mail_hauberk", null);
        foe.getBaseProperties().Hitpoints = 300;
        foe.getSkills().update();
        foe.setHitpoints(300);
        T.ensureVisible(rider, foe.getTile());

        local beh = prepareAIAgent(rider, false);
        local r1Opt = AI.evaluateActor(beh, rider, {});
        c.ok(r1Opt != null && (r1Opt.Mode == "fly_over" || r1Opt.Mode == "move_only" || r1Opt.Mode == "move_charge" || r1Opt.Mode == "charge"),
            "Round-1 airborne rider picks productive approach/dive instead of idling (got " + (r1Opt == null ? "null" : r1Opt.Mode) + ")");

        // 2. Grounded Takeoff Fatigue Pre-Check (`mountAvail >= takeOff + 2 * hover`)
        F.landActor(rider, "reset", null, 0);
        F.getState(rider).StanceCooldownUntil = 0;
        local mState = M.getState(rider);
        local hoverCost = F.getHoverFatigue(rider);
        local takeOffFat = F.getTakeOffFatigue(rider);
        local minNeed = takeOffFat + 2 * hoverCost;

        mState.MountFat = ::Math.max(0, mState.MountFatMax - (minNeed - 1));
        beh = prepareAIAgent(rider, false);
        local lowFatOpt = AI.evaluateActor(beh, rider, {});
        c.ok(lowFatOpt == null || lowFatOpt.Mode != "take_off",
            "grounded rider refuses pale_take_off when mountAvail == takeOff + 2*hover - 1");

        mState.MountFat = ::Math.max(0, mState.MountFatMax - minNeed);
        beh = prepareAIAgent(rider, false);
        local okFatOpt = AI.evaluateActor(beh, rider, {});
        c.ok(okFatOpt != null && okFatOpt.Mode == "take_off",
            "grounded rider takes off when mountAvail == takeOff + 2*hover (got " + (okFatOpt == null ? "null" : okFatOpt.Mode) + ")");

        // 3. Hover Anti-Forced-Landing: Dive if target in range -> Safe pale_land -> Step off burning fire -> 2T post-takeoff lock compliance!
        F.enterAirborne(rider, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
        F.getState(rider).StanceCooldownUntil = 0;
        F.getState(rider).TakeOffRound = -10;
        mState.ChargeRound = -10;
        mState.MountFat = mState.MountFatMax - 2; // turnsLeft == 0 (< hoverCost), unaffordable for dive too -> must land safely!
        T.placeAt(foe, ox + 8, oy);
        T.ensureVisible(rider, foe.getTile());
        beh = prepareAIAgent(rider, false);
        local landOpt = AI.evaluateActor(beh, rider, {});
        c.ok(landOpt != null && landOpt.Mode == "land" && landOpt.Priority == "anti_forced_landing",
            "airborne rider at 0 hover turns left chooses safe 2-AP pale_land (got " + (landOpt == null ? "null" : landOpt.Mode) + ")");

        // If enough mount fatigue for 1 dive (`chargeCost.MountFatigue`), but after diving/hovering `turnsLeft == 0`, converts descent into dive!
        local chgCost = M.chargeCost(mState, rider);
        if (chgCost.MountFatigue < hoverCost)
        {
            mState.MountFat = mState.MountFatMax - chgCost.MountFatigue;
        }
        else
        {
            // Temporarily give Wing Injury (+5 hover) or test dive conversion when turnsLeft <= 1 under Wing Injury!
            mState.MountFat = ::Math.max(0, mState.MountFatMax - chgCost.MountFatigue);
        }
        // Put burning fire on rider's current tile while turnsLeft == 0 and no dive target: must step off fire BEFORE landing!
        mState.MountFat = mState.MountFatMax - 4; // >= 3 for 1 air step, < hoverCost so turnsLeft == 0!
        T.placeAt(foe, ox + 8, oy);
        rider.getTile().Properties.Effect = {
            Type = "fire",
            Timeout = F.getRound() + 3,
            IsAppliedAtTurnEnd = true,
            Callback = function( _t, _tag ) {}
        };
        beh = prepareAIAgent(rider, false);
        local fireStepOpt = AI.evaluateActor(beh, rider, {});
        c.ok(fireStepOpt != null && fireStepOpt.Mode == "move_only" && fireStepOpt.SkillID == "move_avoid_fire_land",
            "airborne rider over burning fire steps 1 tile off fire before landing (got " + (fireStepOpt == null ? "null" : (fireStepOpt.Mode + "/" + fireStepOpt.SkillID)) + ")");
        rider.getTile().Properties.Effect = null;

        // 2-Turn Post-Takeoff Land Lock Compliance: within 2 rounds of takeoff, pale_land is locked -> AI MUST NOT select illegal pale_land!
        F.getState(rider).TakeOffRound = F.getRound();
        F.getState(rider).StanceCooldownUntil = F.getRound() + 2;
        c.ok(F.getLandBlock(rider) != null, "2T post-takeoff land lock active");
        mState.MountFat = mState.MountFatMax - 2;
        beh = prepareAIAgent(rider, false);
        local lockedOpt = AI.evaluateActor(beh, rider, {});
        c.ok(lockedOpt == null || lockedOpt.Mode != "land",
            "airborne rider respects 2T post-takeoff land lock and never selects locked pale_land");

        // 4. Wing Injury (`<= 35%` mount Dur): lands early when hover tight (`turnsLeft <= 1`) and NEVER re-takes off!
        F.getState(rider).TakeOffRound = -10;
        F.getState(rider).StanceCooldownUntil = 0;
        mState.Record.Dur = 20; // 20 / 85 = 23.5% <= 35% -> Wing Injury!
        F.refreshWingInjury(rider, true);
        c.eq(F.hasWingInjury(rider), true, "mount Dur <= 35% applies effects.pale_wing_injury");
        local hoverWing = F.getHoverFatigue(rider);
        mState.MountFat = ::Math.max(0, mState.MountFatMax - hoverWing); // turnsLeft == 1 (tight under Wing Injury!)
        beh = prepareAIAgent(rider, false);
        local wingLandOpt = AI.evaluateActor(beh, rider, {});
        c.ok(wingLandOpt != null && wingLandOpt.Mode == "land",
            "wing-injured rider with <= 1 hover turn left lands early before forced landing (got " + (wingLandOpt == null ? "null" : wingLandOpt.Mode) + ")");

        // Land and verify wing-injured grounded rider NEVER attempts pale_take_off even at 0 MountFat!
        F.landActor(rider, "active", null, 0);
        F.getState(rider).StanceCooldownUntil = 0;
        mState.MountFat = 0;
        beh = prepareAIAgent(rider, false);
        local wingGroundedOpt = AI.evaluateActor(beh, rider, {});
        c.ok(wingGroundedOpt == null || wingGroundedOpt.Mode != "take_off",
            "wing-injured grounded rider NEVER attempts pale_take_off");

        // Also test dive conversion when turnsLeft == 1 under Wing Injury & dive target on a straight 3-tile hex line!
        F.enterAirborne(rider, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "test" });
        F.getState(rider).TakeOffRound = -10;
        F.getState(rider).StanceCooldownUntil = 0;
        mState.ChargeRound = -10;
        local diveLine = T.findStraightLine(_arena, 3);
        if (diveLine != null)
        {
            T.placeAt(rider, diveLine.Tiles[0].SquareCoords.X, diveLine.Tiles[0].SquareCoords.Y);
            T.placeAt(foe, diveLine.Tiles[2].SquareCoords.X, diveLine.Tiles[2].SquareCoords.Y);
            T.ensureVisible(rider, foe.getTile());
            local diveCostW = M.chargeCost(mState, rider).MountFatigue;
            local hoverWingNow = F.getHoverFatigue(rider);
            // Set mountAvail == max(diveCostW, hoverWingNow) (< 2 * hoverWingNow -> turnsLeft == 1, yet >= diveCostW -> dive affordable!).
            local wantAvail = ::Math.max(diveCostW, hoverWingNow);
            mState.MountFat = ::Math.max(0, mState.MountFatMax - wantAvail);
            beh = prepareAIAgent(rider, false);
            local wingDiveOpt = AI.evaluateActor(beh, rider, {});
            c.ok(wingDiveOpt != null && (wingDiveOpt.Mode == "charge" || wingDiveOpt.Mode == "move_charge"),
                "wing-injured rider with diveable foe converts descent into air-to-ground dive (got " + (wingDiveOpt == null ? "null" : wingDiveOpt.Mode) + ")");
        }
        try { M.detach(rider); } catch (eDR) {}
        T.despawnUnit(rider);

        // 5. Head-Stunned Rider Aloft (`effects.pale_rider_stunned_aloft`): uses innate mount skill (pale_eagle_mark), or lands when hover unaffordable!
        local stunRider = spawnMountedFlyer("test_fly_raptor", null, ::Const.Faction.Enemy, ox, oy + 2, true);
        local stunAllyArcher = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, ox, oy + 4, false);
        T.equipLoadout(stunAllyArcher, "scripts/items/weapons/hunting_bow", "scripts/items/ammo/quiver_of_arrows", "scripts/items/armor/linen_tunic", null);
        T.placeAt(foe, ox + 4, oy + 2);
        F.clearEagleMarkOfCaster(stunRider, "test");
        foe.getSkills().removeByID(F.EagleMarkedID);
        T.ensureVisible(stunRider, foe.getTile());

        F.LastHitBodyPart[stunRider.getID()] <- ::Const.BodyPart.Head;
        stunRider.getSkills().add(::new("scripts/skills/effects/stunned_effect"));
        if (stunRider.getID() in F.LastHitBodyPart)
            delete F.LastHitBodyPart[stunRider.getID()];
        c.eq(stunRider.getSkills().hasSkill(F.RiderStunnedAloftID), true, "stunRider has pale_rider_stunned_aloft");

        local stunBeh = stunRider.getAIAgent().getBehavior(::Const.AI.Behavior.ID.PaleMountedCharge);
        stunRider.setActionPoints(9);
        M.getState(stunRider).MountFat = 0;
        local stunMarkOpt = AI.evaluateActor(stunBeh, stunRider, {});
        c.ok(stunMarkOpt != null && stunMarkOpt.Mode == "eagle_mark",
            "head-stunned rider aloft selects whitelisted mount skill pale_eagle_mark (got " + (stunMarkOpt == null ? "null" : stunMarkOpt.Mode) + ")");

        // When next hover is unaffordable, head-stunned rider aloft lands safely via pale_land!
        foe.getSkills().add(::new("scripts/skills/effects/pale_eagle_marked_effect")); // already marked -> goes straight to safe land
        F.getState(stunRider).StanceCooldownUntil = 0;
        M.getState(stunRider).MountFat = M.getState(stunRider).MountFatMax - 1;
        local stunLandOpt = AI.evaluateActor(stunBeh, stunRider, {});
        c.ok(stunLandOpt != null && stunLandOpt.Mode == "land",
            "head-stunned rider aloft with unaffordable next hover selects pale_land (got " + (stunLandOpt == null ? "null" : stunLandOpt.Mode) + ")");
        foe.getSkills().removeByID(F.EagleMarkedID);
        T.despawnUnit(stunRider);
        T.despawnUnit(stunAllyArcher);

        // 6. Airborne `pale_wheel_about` 2-tile obstacle bypass & Air-to-Air Intercept + `F.executeFlyOver` obstacle vaulting!
        local airDuelist = spawnMountedFlyer("test_fly_light", null, ::Const.Faction.Enemy, ox + 2, oy + 2, true);
        T.givePerk(airDuelist, "scripts/skills/perks/perk_pale_wheel_about");
        airDuelist.getSkills().update();
        local airFoe = spawnSoloPlaceholder("pale_test_flyer_medium", ::Const.Faction.Player, ox + 3, oy + 2, true);
        T.placeAt(foe, ox + 9, oy + 5);
        T.ensureVisible(airDuelist, airFoe.getTile());

        // Block 1-tile retreat behind airDuelist with an Impassable wall, leaving 2-tile behind empty -> airborne Wheel About vaults over it!
        local behind1 = ::Tactical.getTileSquare(ox + 1, oy + 2);
        local behind2 = ::Tactical.getTileSquare(ox, oy + 2);
        if (behind1 != null && behind2 != null && behind2.IsEmpty)
        {
            behind1.Type = ::Const.Tactical.TerrainType.Impassable;
            local duelBeh = prepareAIAgent(airDuelist, false);
            airDuelist.setActionPoints(3); // 3 AP -> can Wheel About (3 AP) out of air melee!
            AI.openCache(duelBeh, airDuelist, [airFoe]);
            local roleD = AI.getRoleProfile(airDuelist);
            local wheelOpt = AI.findBestWheelAboutOption(duelBeh, airDuelist, roleD, AI.getMasterContext(airDuelist, roleD, [airFoe]), AI.estimateNormalBaseline(duelBeh, airDuelist, roleD, [airFoe]), [airFoe], {}, { CandidatesCount = 0, RejectedReasons = [] });
            AI.closeCache();
            c.ok("WheelTiles" in AI.cacheFor(airDuelist) || wheelOpt != null || airDuelist.getSkills().getSkillByID(M.WheelID).isUsableOn(behind2),
                "2-tile airborne pale_wheel_about vaults over Impassable midpoint");
            behind1.Type = ::Const.Tactical.TerrainType.FlatGround;
        }

        // Air-to-air intercept: at 9 AP adjacent to airborne enemy, airborne melee rider strikes same-layer airborne enemy!
        local duelBeh9 = prepareAIAgent(airDuelist, false);
        local airInterceptOpt = AI.evaluateActor(duelBeh9, airDuelist, {});
        c.ok(airInterceptOpt != null && airInterceptOpt.TargetID == airFoe.getID(),
            "airborne melee rider prioritizes air-to-air intercept on adjacent airborne enemy");
        T.despawnUnit(airFoe);

        // Obstacle vaulting (`F.executeFlyOver`): pick a straight 4-tile hex ray, seal its midpoint column with an Impassable north-south wall, and vault across!
        local foLine = T.findStraightLine(_arena, 4);
        c.ok(foLine != null, "found 5-tile straight hex line for fly_over obstacle vault");
        local wallTiles = [];
        local flyOverDest = null;
        if (foLine != null)
        {
            T.placeAt(airDuelist, foLine.Tiles[0].SquareCoords.X, foLine.Tiles[0].SquareCoords.Y);
            T.placeAt(foe, foLine.Tiles[4].SquareCoords.X, foLine.Tiles[4].SquareCoords.Y);
            local wallX = foLine.Tiles[1].SquareCoords.X;
            for (local wy = _arena.Y - T.Margin; wy < _arena.Y + _arena.H + T.Margin; ++wy)
            {
                local wt = ::Tactical.getTileSquare(wallX, wy);
                if (wt != null && !wt.IsOccupiedByActor)
                {
                    wt.Type = ::Const.Tactical.TerrainType.Impassable;
                    wallTiles.push(wt);
                }
            }
            // Ensure foLine.Tiles[2] and [3] are flat hoverable landing tiles on the far side of wallX (and make Charge on cooldown so rider approaches via fly_over).
            foLine.Tiles[2].Type = ::Const.Tactical.TerrainType.FlatGround;
            foLine.Tiles[3].Type = ::Const.Tactical.TerrainType.FlatGround;
            M.getState(airDuelist).ChargeRound = F.getRound();
            T.ensureVisible(airDuelist, foe.getTile());
            local vaultBeh = prepareAIAgent(airDuelist, false);
            M.getState(airDuelist).ChargeRound = F.getRound();
            local vaultOpt = AI.evaluateActor(vaultBeh, airDuelist, {});
            c.ok(vaultOpt != null && vaultOpt.Mode == "fly_over",
                "airborne rider sealed behind Impassable wall selects Mode == fly_over (got " + (vaultOpt == null ? "null" : vaultOpt.Mode) + ")");
            flyOverDest = (vaultOpt != null && vaultOpt.Mode == "fly_over" && vaultOpt.TargetTile != null && F.traceFlyOverPath(airDuelist.getTile(), vaultOpt.TargetTile, airDuelist) != null)
                ? vaultOpt.TargetTile
                : foLine.Tiles[2];
            local foOk = F.executeFlyOver(airDuelist, flyOverDest, true);
            c.eq(foOk, true, "F.executeFlyOver vaults across Impassable wall");
        }

        T.waitUntilIdle(function()
        {
            foreach (wt in wallTiles)
                wt.Type = ::Const.Tactical.TerrainType.FlatGround;
            c.eq(::Tactical.getNavigator().IsTravelling, false, "Navigator.IsTravelling settled false after F.executeFlyOver");
            if (flyOverDest != null)
                c.eq(airDuelist.getTile().ID, flyOverDest.ID, "airborne rider arrived on far side of Impassable wall");
            try { M.detach(airDuelist); } catch (eDD) {}
            T.despawnUnit(airDuelist);
            T.despawnUnit(foe);
            sweepArenaUnits();
            T.finishCase(114, "test_114_flying_rider_hover_safety_land_lock_wing_injury_stun_and_flyover", c);
            _next();
        });
    }

    // -------------------------------------------------------------------------
    // #115: Tamed Flying Pets (Eagle Mark, Wounded Vulture Land + Scavenge) & Undead Flying Coffin Pets (PlayerAnimals AI & Squad Hold)
    // -------------------------------------------------------------------------
    local function test_115_tamed_flying_pets_and_undead_flying_coffin_pets_ai( _arena, _next )
    {
        sweepArenaUnits();
        T.caseRun(115, "test_115_tamed_flying_pets_and_undead_flying_coffin_pets_ai", function(c)
        {
            local ox = _arena.X + 1, oy = _arena.Y + 1;

            // 1. Tamed Eagle Pet (`Const.Faction.PlayerAnimals`, `wild_eagle`) marks enemy for allied archer!
            local eaglePet = spawnSoloPlaceholder("wild_eagle", ::Const.Faction.PlayerAnimals, ox, oy, true);
            local playerArcher = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, ox, oy + 2, false);
            T.equipLoadout(playerArcher, "scripts/items/weapons/hunting_bow", "scripts/items/ammo/quiver_of_arrows", "scripts/items/armor/linen_tunic", null);
            local enemyFoe = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, ox + 6, oy, false);
            T.equipLoadout(enemyFoe, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/mail_hauberk", null);
            T.ensureVisible(eaglePet, enemyFoe.getTile());

            F.getState(eaglePet).BeastChargeRound = F.getRound(); // out of direct pounce range anyway (d=6)
            local eagleBeh = prepareAIAgent(eaglePet, false);
            local eagleOpt = AI.evaluateActor(eagleBeh, eaglePet, {});
            c.ok(eagleOpt != null && eagleOpt.Mode == "eagle_mark" && eagleOpt.TargetID == enemyFoe.getID(),
                "tamed wild_eagle pet (PlayerAnimals) selects pale_eagle_mark on visible enemy (got " + (eagleOpt == null ? "null" : eagleOpt.Mode) + ")");
            c.eq(eaglePet.getSkills().getSkillByID(F.EagleMarkID).use(enemyFoe.getTile()), true, "tamed eagle pet applies Eagle Mark");
            c.eq(enemyFoe.getSkills().hasSkill(F.EagleMarkedID), true, "enemy receives pale_eagle_marked from PlayerAnimals pet");

            // 2. Tamed Vulture Pet (`Const.Faction.PlayerAnimals`, `bp_ash_vulture`) wounded (<= 50% HP) lands adjacent to real corpse & scavenges!
            T.placeAt(enemyFoe, ox + 9, oy + 5); // keep enemyFoe out of pounce range while testing wounded vulture corpse scavenge
            local vulturePet = spawnSoloPlaceholder("bp_ash_vulture", ::Const.Faction.PlayerAnimals, ox + 2, oy + 2, true);
            vulturePet.getBaseProperties().Hitpoints = 100;
            vulturePet.getSkills().update();
            vulturePet.setHitpoints(40); // 40% <= 50%
            F.getState(vulturePet).StanceCooldownUntil = 0;
            F.getState(vulturePet).TakeOffRound = -10;
            F.getState(vulturePet).BeastChargeRound = F.getRound();

            // Spawn and kill a bandit adjacent to vulturePet to create an authentic consumable corpse!
            local corpseTile = ::Tactical.getTileSquare(ox + 3, oy + 2);
            local victim = T.spawnUnit("scripts/entity/tactical/enemies/bandit_thug", ::Const.Faction.Enemy, ox + 3, oy + 2, false);
            victim.kill(null, null, ::Const.FatalityType.None, true);
            c.eq(F.tileHasConsumableCorpse(corpseTile), true, "authentic consumable corpse spawned adjacent to vulture pet");

            local vulBeh = prepareAIAgent(vulturePet, false);
            F.getState(vulturePet).BeastChargeRound = F.getRound();
            local vulLandOpt = AI.evaluateActor(vulBeh, vulturePet, {});
            c.ok(vulLandOpt != null && vulLandOpt.Mode == "land",
                "wounded airborne vulture pet adjacent to corpse chooses pale_land first (got " + (vulLandOpt == null ? "null" : vulLandOpt.Mode) + ")");
            c.eq(vulturePet.getSkills().getSkillByID(F.LandID).use(vulturePet.getTile()), true, "vulture pet lands");

            vulturePet.setActionPoints(6);
            F.getState(vulturePet).BeastChargeRound = F.getRound();
            local vulScavOpt = AI.evaluateActor(vulBeh, vulturePet, {});
            c.ok(vulScavOpt != null && vulScavOpt.Mode == "vulture_scavenge",
                "grounded wounded vulture pet chooses pale_vulture_scavenge on adjacent corpse (got " + (vulScavOpt == null ? "null" : vulScavOpt.Mode) + ")");
            c.eq(vulturePet.getSkills().getSkillByID(F.ScavengeID).use(corpseTile), true, "vulture pet scavenges corpse");
            c.eq(vulturePet.getHitpoints(), 55, "vulture pet heals +15% max HP (40 -> 55)");
            c.eq(corpseTile.IsCorpseSpawned, false, "scavenged corpse consumed cleanly");

            // 3. Undead Flying Coffin Pet (`Const.Faction.PlayerAnimals`, mounted on `test_fly_undead`):
            // Fights with prototype enemy AI agent, respects `AI.isSquadHolding` & `AI.mayOverrideFormation`, and dives when released!
            T.despawnUnit(eaglePet);
            T.despawnUnit(vulturePet);
            T.despawnUnit(playerArcher);
            local cofLine = T.findStraightLine(_arena, 4);
            local coffinPet = T.spawnUnit("scripts/entity/tactical/enemies/skeleton_medium", ::Const.Faction.PlayerAnimals, cofLine.Tiles[0].SquareCoords.X, cofLine.Tiles[0].SquareCoords.Y, false);
            disableAsyncVSE(coffinPet);
            T.equipLoadout(coffinPet, "scripts/items/weapons/winged_mace", null, "scripts/items/armor/linen_tunic", null);
            T.setExactArmorWeight(coffinPet, 10);
            T.givePerk(coffinPet, "scripts/skills/perks/perk_pale_mounted_combat");
            M.attach(coffinPet, M.newRecord("test_fly_medium", { SkipTraits = true, Source = "test" }));
            M.getState(coffinPet).Record.Undead <- true;
            F.grantFlightSkills(coffinPet);
            F.enterAirborne(coffinPet, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
            local prevSBattle = S.Battle;
            if (S.Battle == null)
                S.Battle = { CompanyContact = false };
            coffinPet.getFlags().set("undead", true);
            coffinPet.getFlags().set("PaleFormationSummon", true);

            T.equipLoadout(enemyFoe, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            T.placeAt(enemyFoe, cofLine.Tiles[4].SquareCoords.X, cofLine.Tiles[4].SquareCoords.Y); // straight 3-tile dive ray (Landing = Tiles[3])!
            T.ensureVisible(coffinPet, enemyFoe.getTile());

            local cofBeh = prepareAIAgent(coffinPet, false);
            local origHolding = AI.isSquadHolding;
            local origLineHolding = AI.isLineHolding;
            AI.isSquadHolding = @(_a) false;
            AI.isLineHolding = @(_a) false;
            coffinPet.isWaitActionSpent <- @() true;
            try { coffinPet.setWaitActionSpent(true); } catch (eWS) {}
            local cofAttackOpt = AI.evaluateActor(cofBeh, coffinPet, {});
            c.ok(cofAttackOpt != null && (cofAttackOpt.Mode == "charge" || cofAttackOpt.Mode == "move_charge"),
                "flying undead coffin pet (PlayerAnimals) dives enemy when squad is not holding (got " + (cofAttackOpt == null ? "null" : cofAttackOpt.Mode) + ")");

            AI.isSquadHolding = @(_a) true;
            local holdApproach = S.Flight.AI.findBestAirborneApproach(cofBeh, coffinPet, [enemyFoe], {}, { MustClose = false, IdealMin = 3, IdealMax = 5, ReserveMountFat = 8 });
            local holdOverride = (cofAttackOpt != null)
                ? AI.mayOverrideFormation(coffinPet, { Mode = cofAttackOpt.Mode, Priority = cofAttackOpt.Priority, Landing = cofAttackOpt.LandingTile })
                : false;
            c.ok(holdApproach == null && holdOverride == false,
                "flying undead coffin pet respects AI.isSquadHolding & AI.mayOverrideFormation (holds formation instead of solo advancing/diving)");
            AI.isSquadHolding = origHolding;
            AI.isLineHolding = origLineHolding;
            S.Battle = prevSBattle;

            T.despawnUnit(enemyFoe);
            try { M.detach(coffinPet); } catch (eDC2) {}
            T.despawnUnit(coffinPet);
        });
        sweepArenaUnits();
        _next();
    }

    // -------------------------------------------------------------------------
    // #116: Ground Unit Anti-Air, Anti-Stall, Bag Swap, Chokepoint `pale_pass_under`, & Net/Fire/Archer Priority + Giant Immunity
    // -------------------------------------------------------------------------
    local function test_116_ground_antiair_pass_under_no_stall_and_net_fire_priority( _arena, _next )
    {
        sweepArenaUnits();
        local c = T.newChecker();
        local ox = _arena.X + 1, oy = _arena.Y + 1;

        // 1. Ground Melee Anti-Stall when ONLY Airborne enemies remain + Bag Anti-Air Swap (`swap_antiair`)!
        local airOnlyFoe = spawnSoloPlaceholder("pale_test_flyer_medium", ::Const.Faction.Player, ox + 3, oy + 1, true);
        local groundMelee = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, ox + 1, oy + 1, false);
        T.equipLoadout(groundMelee, "scripts/items/weapons/arming_sword", "scripts/items/shields/heater_shield", "scripts/items/armor/mail_hauberk", null);
        T.ensureVisible(groundMelee, airOnlyFoe.getTile());

        local gmBeh = prepareAIAgent(groundMelee, false);
        local gmAgent = groundMelee.getAIAgent();
        local gmKnown = gmAgent.getKnownOpponents();
        gmKnown.clear();
        gmKnown.push({ Actor = ::WeakTableRef(airOnlyFoe), Tile = airOnlyFoe.getTile(), TTL = 5 });
        local engageBeh = gmAgent.getBehavior(::Const.AI.Behavior.ID.EngageMelee);
        if (engageBeh != null)
        {
            engageBeh.evaluate(groundMelee);
            c.eq(engageBeh.getScore(), 0, "ai_engage_melee returns Score == 0 (zero stall/oscillation) when ONLY airborne enemies exist");
        }
        // Put throwing axe in groundMelee's Bag (temporarily make parked ground Player units friendly so airOnlyFoe is the sole visible foe) -> `swap_antiair`!
        local parkedGroundPlayers = [];
        foreach (u in ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (u != null && !::MSU.isNull(u) && u.isAlive() && u.getID() != airOnlyFoe.getID() && !u.isAlliedWith(groundMelee))
            {
                parkedGroundPlayers.push({ Unit = u, Fac = u.getFaction() });
                u.setFaction(::Const.Faction.Enemy);
            }
        }
        local jav = ::new("scripts/items/weapons/throwing_axe");
        groundMelee.getItems().addToBag(jav);
        groundMelee.getSkills().update();
        local swapOpt = AI.evaluateActor(gmBeh, groundMelee, {});
        foreach (pg in parkedGroundPlayers)
            pg.Unit.setFaction(pg.Fac);
        c.ok(swapOpt != null && swapOpt.Mode == "swap_antiair" && swapOpt.SwapItem == jav,
            "ground melee with bag throwing weapon swaps to anti-air weapon when only airborne foes remain (got " + (swapOpt == null ? "null" : swapOpt.Mode) + ")");

        // Ground archer with an Airborne enemy directly adjacent (`d == 1`) and 0 ground foes MUST NOT switch to melee!
        local groundArcher = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, ox + 3, oy + 2, false);
        T.equipLoadout(groundArcher, "scripts/items/weapons/hunting_bow", "scripts/items/ammo/quiver_of_arrows", "scripts/items/armor/linen_tunic", null);
        groundArcher.getItems().addToBag(::new("scripts/items/weapons/shortsword"));
        prepareAIAgent(groundArcher, true);
        local gaAgent = groundArcher.getAIAgent();
        local gaKnown = gaAgent.getKnownOpponents();
        gaKnown.clear();
        gaKnown.push({ Actor = ::WeakTableRef(airOnlyFoe), Tile = airOnlyFoe.getTile(), TTL = 5 });
        local swMeleeBeh = gaAgent.getBehavior(::Const.AI.Behavior.ID.SwitchToMelee);
        if (swMeleeBeh != null)
        {
            local swScore = swMeleeBeh.onEvaluate(groundArcher);
            c.eq(swScore, ::Const.AI.Behavior.Score.Zero, "ground archer does NOT panic-swap to melee when adjacent enemy is Airborne overhead");
        }
        T.despawnUnit(groundMelee);

        // 2. Anti-Air Target Weighting (Archer, Flaming Arrows, Throw Net, Spider Web) & Giant (`Reach >= 9`) Net/Web Immunity!
        local groundTwin = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, ox + 3, oy + 5, false);
        local airTwin = spawnMountedFlyer("test_fly_raptor", null, ::Const.Faction.Player, ox + 5, oy + 2, true);
        local giantSolo = spawnSoloPlaceholder("pale_test_flyer_large", ::Const.Faction.Player, ox + 4, oy + 3, true); // Size 9 -> Giant Net Immune!
        T.equipLoadout(groundTwin, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
        T.equipLoadout(airTwin, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
        T.placeAt(groundArcher, ox + 1, oy + 3);
        T.ensureVisible(groundArcher, groundTwin.getTile());
        T.ensureVisible(groundArcher, airTwin.getTile());
        T.ensureVisible(groundArcher, giantSolo.getTile());

        local qBeh = gaAgent.getBehavior(::Const.AI.Behavior.ID.PaleMountedCharge);
        local quickShot = groundArcher.getSkills().getSkillByID("actives.quick_shot");
        c.ok(quickShot != null, "ground archer has actives.quick_shot");
        if (quickShot != null)
        {
            local valGround = qBeh.queryTargetValue(groundArcher, groundTwin, quickShot);
            local valAir = qBeh.queryTargetValue(groundArcher, airTwin, quickShot);
            F.applyEagleMark(airTwin, groundArcher);
            local valAirMarking = qBeh.queryTargetValue(groundArcher, airTwin, quickShot);
            F.clearEagleMarkOfCaster(airTwin, "test");
            c.ok(valAir > valGround, "ranged AI up-weights Airborne target over matched Ground target (" + valAir + " > " + valGround + ")");
            c.ok(valAirMarking > valAir, "ranged AI further prioritizes Eagle-Mark-maintaining flyer (" + valAirMarking + " > " + valAir + ")");
        }

        // Net thrower (`actives.throw_net`) & Spider web (`actives.pale_mount_web`): prioritizes Size < 9 airborne, 0.0 on Size >= 9 giant!
        local netter = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, ox + 4, oy + 2, false);
        T.equipLoadout(netter, "scripts/items/weapons/arming_sword", "scripts/items/tools/reinforced_throwing_net", "scripts/items/armor/mail_shirt", null);
        local netBeh = prepareAIAgent(netter, false);
        local throwNetSk = netter.getSkills().getSkillByID("actives.throw_net");
        c.ok(throwNetSk != null, "netter has actives.throw_net");
        if (throwNetSk != null)
        {
            local netValAirNormal = netBeh.queryTargetValue(netter, airTwin, throwNetSk);
            local netValGiant = netBeh.queryTargetValue(netter, giantSolo, throwNetSk);
            c.ok(netValAirNormal > 0.0, "throw_net scores positive against nettable airborne rider (" + netValAirNormal + ")");
            c.approx(netValGiant, 0.0, 0.0001, "throw_net queryTargetValue == 0.0 against SizeClass >= 9 giant solo flyer");
        }

        M.attach(netter, M.newRecord("spider", { SkipTraits = true }));
        netter.getSkills().update();
        local webSk = netter.getSkills().getSkillByID("actives.pale_mount_web");
        c.ok(webSk != null, "spider rider has actives.pale_mount_web");
        if (webSk != null)
        {
            c.ok(netBeh.queryTargetValue(netter, airTwin, webSk) > 0.0, "pale_mount_web scores positive against nettable airborne rider");
            c.approx(netBeh.queryTargetValue(netter, giantSolo, webSk), 0.0, 0.0001, "pale_mount_web queryTargetValue == 0.0 against SizeClass >= 9 giant solo flyer");
        }

        T.despawnUnit(airOnlyFoe);
        T.despawnUnit(groundArcher);
        T.despawnUnit(groundTwin);
        T.despawnUnit(airTwin);
        T.despawnUnit(giantSolo);
        T.despawnUnit(netter);

        // 3. Chokepoint `actives.pale_pass_under` (`从下方穿过`):
        // Build a sealed 1-tile corridor along a straight 4-tile hex line: [0]=walker, [1]=Airborne blocker, [2]=empty, [3]=grounded target, flanks=Impassable!
        local line = T.findStraightLine(_arena, 3);
        c.ok(line != null, "found 4-tile straight line for pale_pass_under corridor");
        local sealedWalls = [];
        local walker = null, airBlocker = null, farGroundFoe = null;
        if (line != null)
        {
            local lineIDs = {};
            foreach (lt in line.Tiles)
                lineIDs[lt.ID] <- true;
            foreach (lt in [line.Tiles[0], line.Tiles[1], line.Tiles[2]])
            {
                for (local d = 0; d < 6; ++d)
                {
                    if (!lt.hasNextTile(d))
                        continue;
                    local nt = lt.getNextTile(d);
                    if (!(nt.ID in lineIDs) && !nt.IsOccupiedByActor && nt.Type != ::Const.Tactical.TerrainType.Impassable)
                    {
                        nt.Type = ::Const.Tactical.TerrainType.Impassable;
                        sealedWalls.push(nt);
                    }
                }
            }

            walker = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, line.Tiles[0].SquareCoords.X, line.Tiles[0].SquareCoords.Y, false);
            T.equipLoadout(walker, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/mail_hauberk", null);
            airBlocker = spawnSoloPlaceholder("pale_test_flyer_medium", ::Const.Faction.Player, line.Tiles[1].SquareCoords.X, line.Tiles[1].SquareCoords.Y, true);
            farGroundFoe = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, line.Tiles[3].SquareCoords.X, line.Tiles[3].SquareCoords.Y, false);
            T.equipLoadout(farGroundFoe, "scripts/items/weapons/hunting_bow", "scripts/items/ammo/quiver_of_arrows", "scripts/items/armor/linen_tunic", null);
            T.ensureVisible(walker, airBlocker.getTile());
            T.ensureVisible(walker, farGroundFoe.getTile());

            local wBeh = prepareAIAgent(walker, false);
            local passOpt = AI.evaluateActor(wBeh, walker, {});
            c.ok(passOpt != null && passOpt.Mode == "pass_under" && passOpt.TargetTile != null && passOpt.TargetTile.ID == line.Tiles[2].ID,
                "ground melee blocked by airborne unit in chokepoint selects actives.pale_pass_under to Tiles[2] (got " + (passOpt == null ? "null" : passOpt.Mode) + ")");
            local passSk = walker.getSkills().getSkillByID(F.PassUnderID);
            c.eq(passSk.use(line.Tiles[2]), true, "actives.pale_pass_under executes cleanly through airborne hex");
        }

        T.waitUntilIdle(function()
        {
            foreach (wt in sealedWalls)
                wt.Type = ::Const.Tactical.TerrainType.FlatGround;
            if (walker != null && line != null)
                c.eq(walker.getTile().ID, line.Tiles[2].ID, "walker arrived at Tiles[2] behind airborne blocker");
            T.despawnUnit(walker);
            T.despawnUnit(airBlocker);
            T.despawnUnit(farGroundFoe);
            sweepArenaUnits();
            T.finishCase(116, "test_116_ground_antiair_pass_under_no_stall_and_net_fire_priority", c);
            _next();
        });
    }

    // -------------------------------------------------------------------------
    // #117: Placeholder Squad AI vs AI + Side-Swapped Mirror Battles (Light Flying Cav, Heavy Flying Cav, Solo Flyers)
    // -------------------------------------------------------------------------
    local function spawnMirrorArchetype( _kind, _faction, _x, _y )
    {
        if (_kind == "solo_small")
            return spawnSoloPlaceholder("pale_test_flyer_small", _faction, _x, _y, true);
        if (_kind == "solo_med")
            return spawnSoloPlaceholder("pale_test_flyer_medium", _faction, _x, _y, true);
        if (_kind == "solo_large")
            return spawnSoloPlaceholder("pale_test_flyer_large", _faction, _x, _y, true);
        if (_kind == "light_fly_melee")
        {
            local u = spawnMountedFlyer("test_fly_light", "test_wing_barding_light", _faction, _x, _y, true, null, false);
            T.equipLoadout(u, "scripts/items/weapons/arming_sword", "scripts/items/shields/buckler_shield", "scripts/items/armor/padded_leather", "scripts/items/helmets/aketon_cap");
            T.setExactArmorWeight(u, 14);
            T.givePerk(u, "scripts/skills/perks/perk_pale_wheel_about");
            prepareAIAgent(u, false);
            return u;
        }
        if (_kind == "light_fly_bow")
        {
            local u = spawnMountedFlyer("test_fly_light", null, _faction, _x, _y, true, null, true);
            T.setExactArmorWeight(u, 12);
            T.givePerk(u, "scripts/skills/perks/perk_pale_wheel_about");
            prepareAIAgent(u, true);
            return u;
        }
        if (_kind == "heavy_fly_cav")
        {
            local u = spawnMountedFlyer("test_fly_heavy", "test_wing_barding_heavy", _faction, _x, _y, true, null, false);
            T.equipLoadout(u, "scripts/items/weapons/winged_mace", "scripts/items/shields/heater_shield", "scripts/items/armor/coat_of_plates", "scripts/items/helmets/full_helm");
            foreach (pk in ["perk_pale_iron_hooves", "perk_pale_trample", "perk_battle_forged"])
            {
                try { T.givePerk(u, "scripts/skills/perks/" + pk); } catch (eP) {}
            }
            prepareAIAgent(u, false);
            return u;
        }
        local g = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", _faction, _x, _y, false);
        disableAsyncVSE(g);
        if (_kind == "grd_spear")
        {
            T.equipLoadout(g, "scripts/items/weapons/fighting_spear", "scripts/items/shields/heater_shield", "scripts/items/armor/mail_hauberk", "scripts/items/helmets/nasal_helmet");
            try { g.getItems().addToBag(::new("scripts/items/tools/throwing_net")); } catch (eN) {}
            prepareAIAgent(g, false);
        }
        else if (_kind == "grd_bill_net")
        {
            T.equipLoadout(g, "scripts/items/weapons/arming_sword", "scripts/items/tools/reinforced_throwing_net", "scripts/items/armor/mail_hauberk", "scripts/items/helmets/nasal_helmet");
            try { g.getItems().addToBag(::new("scripts/items/weapons/throwing_axe")); } catch (eJ) {}
            prepareAIAgent(g, false);
        }
        else
        {
            T.equipLoadout(g, "scripts/items/weapons/hunting_bow", "scripts/items/ammo/quiver_of_arrows", "scripts/items/armor/padded_leather", "scripts/items/helmets/aketon_cap");
            try { g.getItems().addToBag(::new("scripts/items/weapons/shortsword")); } catch (eS) {}
            prepareAIAgent(g, true);
        }
        return g;
    }

    local function test_117_placeholder_squad_mirror_battles_zero_deadlock( _arena, _next )
    {
        local c = T.newChecker();
        local tsb = ::Tactical.TurnSequenceBar;
        local savedParked = [];
        foreach (u in ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (u != null && !::MSU.isNull(u) && u.isAlive() && u.isPlacedOnMap())
                savedParked.push({ Unit = u, X = u.getTile().SquareCoords.X, Y = u.getTile().SquareCoords.Y });
        }

        try
        {
            if (::Tactical.CameraDirector != null && !("_g12FastPatched" in ::Tactical.CameraDirector))
            {
                ::Tactical.CameraDirector._g12FastPatched <- true;
                ::Tactical.CameraDirector.addMoveToTileEvent <- function( ... ) {};
                ::Tactical.CameraDirector.addJumpToTileEvent <- function( ... ) {};
                ::Tactical.CameraDirector.addMoveSlowlyToTileEvent <- function( ... ) {};
                ::Tactical.CameraDirector.addDelay <- function( ... ) {};
            }
        }
        catch (eCam) {}

        local groundMix = ["grd_spear", "grd_bill_net", "grd_archer", "grd_spear"];
        local lightFlyMix = ["light_fly_melee", "light_fly_bow", "light_fly_melee", "light_fly_bow"];
        local heavyFlyMix = ["heavy_fly_cav", "heavy_fly_cav", "heavy_fly_cav", "grd_archer"];
        local soloFlyMix = ["solo_small", "solo_med", "solo_med", "solo_large"];

        local jobs = [
            { Name = "p2_mirror_light_flying_cav", Leg = "AB", Seed = 21201, A = lightFlyMix, B = groundMix },
            { Name = "p2_mirror_light_flying_cav", Leg = "BA", Seed = 21201, A = groundMix, B = lightFlyMix },
            { Name = "p2_mirror_heavy_flying_cav", Leg = "AB", Seed = 21202, A = heavyFlyMix, B = groundMix },
            { Name = "p2_mirror_heavy_flying_cav", Leg = "BA", Seed = 21202, A = groundMix, B = heavyFlyMix },
            { Name = "p2_mirror_solo_flyers",      Leg = "AB", Seed = 21203, A = soloFlyMix,  B = groundMix },
            { Name = "p2_mirror_solo_flyers",      Leg = "BA", Seed = 21203, A = groundMix,   B = soloFlyMix }
        ];

        G12.SoloWaitCalls = 0;
        G12.SoloKiteViolations = 0;
        G12.TotalMirrorDamage = 0;
        local completedLegs = 0;
        local prevLegUnits = [];
        foreach (entry in savedParked)
        {
            try { tsb.removeEntity(entry.Unit); } catch (eR) {}
        }

        local function runOneMirrorLeg( _job, _legDone )
        {
            // Park previous leg's survivors out to border (0..2, 0..8) BEFORE spawning new leg so TurnSequenceBar never empties mid-removeFromMap!
            local prevAlive = [];
            local pSlot = 0;
            foreach (u in prevLegUnits)
            {
                if (u == null || ::MSU.isNull(u) || !u.isPlacedOnMap() || !u.isAlive())
                    continue;
                local px = pSlot % 3;
                local py = (pSlot / 3) + 6;
                pSlot += 1;
                local corner = ::Tactical.getTileSquare(px, py);
                if (corner != null && corner.IsEmpty)
                    ::Tactical.getNavigator().teleport(u, corner, null, null, false, 0.0);
                prevAlive.push(u);
            }

            T.beginMirrorLeg();
            ::Math.seedRandom(_job.Seed);
            for (local x = _arena.X; x < _arena.X + _arena.W; ++x)
            {
                for (local y = _arena.Y; y < _arena.Y + _arena.H; ++y)
                {
                    local tile = ::Tactical.getTileSquare(x, y);
                    if (tile == null)
                        continue;
                    if (!tile.IsOccupiedByActor)
                        T.clearTile(tile);
                    tile.Level = 0;
                    tile.Type = ::Const.Tactical.TerrainType.FlatGround;
                    tile.IsBadTerrain = false;
                    tile.Properties.Effect = null;
                    try { tile.Properties.remove("Corpse"); } catch (eC) {}
                }
            }

            F.resetBattleState();
            G12.MirrorActive = true;
            local sideA = [], sideB = [];
            for (local i = 0; i < _job.A.len(); ++i)
            {
                local u = spawnMirrorArchetype(_job.A[i], ::Const.Faction.Player, _arena.X + 1, _arena.Y + 1 + i);
                u.m.IsControlledByPlayer = false;
                try { if (tsb.findEntityByID(tsb.m.AllEntities, u.getID()) == null) tsb.addEntity(u); } catch (eA) {}
                sideA.push(u);
            }
            for (local j = 0; j < _job.B.len(); ++j)
            {
                local u = spawnMirrorArchetype(_job.B[j], ::Const.Faction.Enemy, _arena.X + 9, _arena.Y + 1 + j);
                try { if (tsb.findEntityByID(tsb.m.AllEntities, u.getID()) == null) tsb.addEntity(u); } catch (eB) {}
                sideB.push(u);
            }

            foreach (oldU in prevAlive)
            {
                try { M.detach(oldU); } catch (eDO) {}
                try { tsb.removeEntity(oldU); } catch (eRO) {}
                T.despawnUnit(oldU);
            }
            prevLegUnits = [];
            prevLegUnits.extend(sideA);
            prevLegUnits.extend(sideB);

            T.revealArena(_arena.X + 5, _arena.Y + 3, 10);
            local startRound = ::Time.getRound();
            local maxLegRounds = 5;
            local dmgBefore = G12.TotalMirrorDamage;
            try { tsb.initNextRound(); }
            catch (eNR) { try { tsb.initNextTurn(true); } catch (eNT) {} }

            local polls = 0;
            local watchLeg = null;
            watchLeg = function( _tag )
            {
                polls += 1;
                local aliveA = 0, aliveB = 0;
                foreach (a in sideA)
                    if (T.isOnField(a)) ++aliveA;
                foreach (b in sideB)
                    if (T.isOnField(b)) ++aliveB;
                local rElapsed = ::Time.getRound() - startRound + 1;
                if (aliveA == 0 || aliveB == 0 || rElapsed >= maxLegRounds || polls >= 400)
                {
                    G12.MirrorActive = false;
                    local stalled = (polls >= 400 && aliveA > 0 && aliveB > 0 && rElapsed < maxLegRounds);
                    c.eq(stalled, false, _job.Name + " [" + _job.Leg + "] completed without deadlock/stall (rounds=" + rElapsed + ", polls=" + polls + ")");
                    local legDmg = G12.TotalMirrorDamage - dmgBefore;
                    c.ok(legDmg > 0, _job.Name + " [" + _job.Leg + "] dealt positive combat damage (" + legDmg + ")");
                    T.logPair(_job.Name, {
                        leg = _job.Leg,
                        seed = _job.Seed,
                        rounds = rElapsed,
                        aliveA = aliveA,
                        aliveB = aliveB,
                        dmg = legDmg
                    });
                    T.waitUntilIdle(function()
                    {
                        completedLegs += 1;
                        _legDone();
                    });
                    return;
                }
                ::Time.scheduleEvent(::TimeUnit.Real, 120, watchLeg, null);
            };
            ::Time.scheduleEvent(::TimeUnit.Real, 150, watchLeg, null);
        }

        local steps = [];
        foreach (jb in jobs)
        {
            local jobCopy = jb;
            steps.push(function(stepNext) { runOneMirrorLeg(jobCopy, stepNext); });
        }
        T.runSeq(steps, function()
        {
            G12.MirrorActive = false;
            try { ::Time.setVirtualSpeed(1.0); } catch (eSpd2) {}
            foreach (entry in savedParked)
            {
                if (entry.Unit != null && !::MSU.isNull(entry.Unit) && entry.Unit.isAlive() && entry.Unit.isPlacedOnMap())
                {
                    try { if (tsb.findEntityByID(tsb.m.AllEntities, entry.Unit.getID()) == null) tsb.addEntity(entry.Unit); } catch (eRA) {}
                }
            }
            // Keep final leg's living units untouched on map (just like g8_paired_benchmarks.nut) so TurnSequenceBar activeEntity is never nullified before combat exit!
            c.eq(completedLegs, 6, "all 6 AI-vs-AI + side-swapped mirror legs completed");
            c.eq(G12.SoloWaitCalls, 0, "0 solo flyers ever executed Wait across live multi-round battles");
            c.eq(G12.SoloKiteViolations, 0, "0 solo flyers violated 2-turn anti-kite when adjacent same-layer target was reachable");
            T.finishCase(117, "test_117_placeholder_squad_mirror_battles_zero_deadlock", c);
            _next();
        });
    }

    // -------------------------------------------------------------------------
    // #118: Plan B §7.6 Non-`flight1` Old-Engine Fallback & Live CoherentUI HUD Banner ("有单位在空中，暂用基础自动战斗")
    // -------------------------------------------------------------------------
    local function test_118_planb_non_flight1_fallback_and_hud_banner( _ts, _arena, _next )
    {
        local c = T.newChecker();
        local hasPlanB = ("BGP" in ::getroottable()) && ("Autopilot" in ::BGP) && ("Frontline" in ::BGP.Autopilot);
        c.eq(hasPlanB, true, "BGP.Autopilot.Frontline loaded");
        if (!hasPlanB)
        {
            T.finishCase(118, "test_118_planb_non_flight1_fallback_and_hud_banner", c);
            _next();
            return;
        }

        local PF = ::BGP.Autopilot.Frontline;
        local tscr = _ts.m.TacticalScreen;
        local tsb = ::Tactical.TurnSequenceBar;
        local savedOnline = PF.Rollout.ServerOnline;
        local savedHasFl1A = ("HasFlight1" in PF.PlanB) ? PF.PlanB.HasFlight1 : false;
        local savedHasFl1B = ("HasFlight1" in PF.Rollout) ? PF.Rollout.HasFlight1 : false;
        local savedHudVis = PF.Hud.Visible;
        local savedIsOnAI = ("IsOnAI" in tsb.m) ? tsb.m.IsOnAI : false;

        local ox = _arena.X + 2, oy = _arena.Y + 2;
        local walkerBro = T.spawnUnit("scripts/entity/tactical/player", ::Const.Faction.Player, ox, oy, false);
        try { walkerBro.setStartValuesEx(["sellsword_background"], false); } catch (eBg) {}
        T.equipLoadout(walkerBro, "scripts/items/weapons/arming_sword", "scripts/items/shields/heater_shield", "scripts/items/armor/mail_hauberk", "scripts/items/helmets/nasal_helmet");
        walkerBro.setActionPoints(9);
        walkerBro.setFatigue(0);
        walkerBro.enableAIControl();
        walkerBro.getAIAgent().onTurnStarted();

        local flyingBro = T.spawnUnit("scripts/entity/tactical/player", ::Const.Faction.Player, ox, oy + 2, false);
        try { flyingBro.setStartValuesEx(["sellsword_background"], false); } catch (eBg2) {}
        T.equipLoadout(flyingBro, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
        T.setExactArmorWeight(flyingBro, 10);
        M.attach(flyingBro, M.newRecord("test_fly_medium", { SkipTraits = true, Source = "test" }));
        F.grantFlightSkills(flyingBro);
        F.landActor(flyingBro, "reset", null, 0);
        flyingBro.setActionPoints(9);
        flyingBro.enableAIControl();
        flyingBro.getAIAgent().onTurnStarted();

        local airEnemy = spawnSoloPlaceholder("pale_test_flyer_medium", ::Const.Faction.Enemy, ox + 3, oy, true);
        local grdEnemy = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, ox + 2, oy + 1, false);
        T.equipLoadout(grdEnemy, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/mail_shirt", null);
        T.ensureVisible(walkerBro, airEnemy.getTile());
        T.ensureVisible(walkerBro, grdEnemy.getTile());

        // 1. Old server online WITHOUT `flight1` capability while `airEnemy` is Airborne:
        tscr.bgpRolloutSetStatus({ online = true, audit_4table = false, wide_budget = false, cap_flight1 = false, caps_csv = "" });
        PF.resetState();
        c.eq(PF.Rollout.ServerOnline, true, "simulated old engine sets ServerOnline == true");
        c.eq(PF.PlanB.HasFlight1, false, "simulated old engine sets PlanB.HasFlight1 == false");
        c.eq(F.anyAirborne(), true, "airEnemy is currently Airborne on field");
        c.eq(PF.isAirborneFallbackActive(), true, "isAirborneFallbackActive() == true when HasFlight1 == false & anyAirborne()");
        c.eq(PF.shouldQueryPlanB(walkerBro, walkerBro.getAIAgent()), null, "shouldQueryPlanB returns null during non-flight1 airborne fallback");

        // Drive Autopilot HUD visible with flightFallback = true and probe live CoherentUI DOM!
        tsb.m.IsOnAI = true;
        PF.Hud.Visible = false;
        PF.Hud.LastTurnKey = "";
        _ts.onUpdate();
        T.LastPlanBHudReport <- null;
        tscr.m.JSHandle.asyncCall("cavTestProbePlanBHud", { phase = "fallback_active" });

        local function waitHudReport( _cb )
        {
            local tries = 0;
            local poll = null;
            poll = function( _tag )
            {
                if (T.LastPlanBHudReport != null || tries >= 40)
                {
                    _cb(T.LastPlanBHudReport);
                    return;
                }
                tries += 1;
                ::Time.scheduleEvent(::TimeUnit.Real, 35, poll, null);
            };
            ::Time.scheduleEvent(::TimeUnit.Real, 35, poll, null);
        }

        waitHudReport(function(rep1)
        {
            c.ok(rep1 != null && rep1.visible == true, "Autopilot Plan B HUD DOM rendered visible during fallback");
            c.ok(rep1 != null && rep1.hasFallbackText == true,
                "HUD displays '有单位在空中，暂用基础自动战斗' while non-flight1 fallback is active");

            // 2. Land ALL airborne units -> fallback clears immediately and Plan B queries resume!
            F.landActor(airEnemy, "active", null, 2);
            c.eq(F.anyAirborne(), false, "all units on field are now Grounded");
            c.eq(PF.isAirborneFallbackActive(), false, "isAirborneFallbackActive() clears immediately once all units land");
            PF.resetState();
            local qAfterLand = PF.shouldQueryPlanB(walkerBro, walkerBro.getAIAgent());
            c.ok(qAfterLand == "macro" || qAfterLand == "atomic",
                "shouldQueryPlanB resumes returning macro/atomic immediately after all flyers land (got " + qAfterLand + ")");

            PF.Hud.LastTurnKey = "";
            tscr.m.JSHandle.asyncCall("bgpHudJson", "{\"hudMethod\":\"bgpHudTurn\",\"round\":2,\"online\":true,\"flightFallback\":false,\"speed\":1.0,\"activeId\":" + walkerBro.getID() + ",\"aname\":\"Test\",\"side\":0,\"ap\":9,\"zoc\":1,\"pCalls\":1,\"pOverrides\":0,\"pFallbacks\":0,\"pAlive\":2,\"pMax\":2,\"eAlive\":2,\"eMax\":2,\"pHp\":200,\"pHpMax\":200,\"pArm\":200,\"pArmMax\":200,\"eHp\":200,\"eHpMax\":200,\"eArm\":100,\"eArmMax\":100}");
            T.LastPlanBHudReport = null;
            tscr.m.JSHandle.asyncCall("cavTestProbePlanBHud", { phase = "all_landed" });

            waitHudReport(function(rep2)
            {
                c.ok(rep2 != null && rep2.hasFallbackText == false,
                    "HUD clears '有单位在空中，暂用基础自动战斗' immediately once all units land");

                // 3. Upgrade server status to `flight1` capability and re-launch `airEnemy` aloft -> walker queries Plan B, flying rider stays on heuristic AI!
                tscr.bgpRolloutSetStatus({ online = true, audit_4table = false, wide_budget = false, cap_flight1 = true, caps_csv = "flight1" });
                F.enterAirborne(airEnemy, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "test" });
                F.enterAirborne(flyingBro, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "test" });
                c.eq(PF.PlanB.HasFlight1, true, "flight1 capability parsed into PlanB.HasFlight1");
                c.eq(PF.isAirborneFallbackActive(), false, "isAirborneFallbackActive() == false when server advertises flight1");
                PF.resetState();
                local qFlight1Walker = PF.shouldQueryPlanB(walkerBro, walkerBro.getAIAgent());
                c.ok(qFlight1Walker == "macro" || qFlight1Walker == "atomic",
                    "walker brother queries Plan B normally while flyers are aloft when server advertises flight1 (got " + qFlight1Walker + ")");
                c.eq(PF.shouldQueryPlanB(flyingBro, flyingBro.getAIAgent()), null,
                    "mounted flying brother always returns shouldQueryPlanB == null (uses heuristic flight AI per §7.6)");

                // Clean up and restore Autopilot HUD & Rollout state!
                try { walkerBro.cancelAIControl(); } catch (eC1) {}
                try { flyingBro.cancelAIControl(); } catch (eC2) {}
                try { M.detach(flyingBro); } catch (eD) {}
                T.despawnUnit(walkerBro);
                T.despawnUnit(flyingBro);
                T.despawnUnit(airEnemy);
                T.despawnUnit(grdEnemy);

                tsb.m.IsOnAI = savedIsOnAI;
                PF.Rollout.ServerOnline = savedOnline;
                PF.PlanB.HasFlight1 = savedHasFl1A;
                PF.Rollout.HasFlight1 = savedHasFl1B;
                PF.Hud.Visible = savedHudVis;
                PF.Hud.LastTurnKey = "";
                PF.resetState();
                tscr.m.JSHandle.asyncCall("bgpHudJson", "{\"hudMethod\":\"bgpHudAutopilotState\",\"visible\":false,\"reset\":true}");

                T.finishCase(118, "test_118_planb_non_flight1_fallback_and_hud_banner", c);
                _next();
            });
        });
    }

    local function testFlightChoices( arena, next )
    {
        local x = arena.X + 3, y = arena.Y + 3;
        local enemy = ::Const.Faction.Enemy, player = ::Const.Faction.Player;
        local spawn = function( name, dx, dy, fac )
        {
            local u = T.spawnUnit("scripts/entity/tactical/enemies/" + name, fac, x + dx, y + dy, false);
            disableAsyncVSE(u);
            u.getSkills().update();
            return u;
        };
        local dummy = function( dx, dy, fac )
        {
            local u = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", fac, x + dx, y + dy, false);
            T.equipLoadout(u, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/mail_hauberk", null);
            u.getBaseProperties().Hitpoints = 300;
            u.getSkills().update();
            u.setHitpoints(300);
            return u;
        };
        local check = function( c, u, id )
        {
            local beh = prepareAIAgent(u);
            local score = beh.onEvaluate(u);
            c.ok(score > 0 && beh.m.SkillID == id, "expected " + id + ", got " + beh.m.Mode + "/" + beh.m.SkillID);
            if (score > 0) c.ok(beh.revalidateBeforeUse(u), "live revalidation: " + beh.m.SkillID);
            return beh;
        };
        sweepArenaUnits();
        T.caseRun(151, "flight_real_species_choices", function(c)
        {
            local victim = dummy(1, 0, player);
            foreach (name in ["wild_gryphon", "wild_wyvern", "wild_wyvern_young", "wild_eagle", "frost_eagle",
                "bp_gargoyle", "bp_ash_vulture", "vampiric_bat", "rf_draugr_frost_raven", "pale_barrow_crows", "bp_flamewing_wyvern_boss"])
            {
                local u = spawn(name, 0, 0, enemy);
                F.landActor(u, "reset", null, 0);
                local beh = prepareAIAgent(u);
                local state = F.ensureState(u);
                state.NoMeleeTurns = 2;
                state.MustMeleeThisTurn <- true;
                T.ensureVisible(u, victim.getTile());
                local score = beh.onEvaluate(u);
                c.ok(score > 0 && beh.m.Mode == "strike" && beh.revalidateBeforeUse(u), name + " forced melee " + beh.m.SkillID);
                if (name == "wild_gryphon") c.eq(beh.m.SkillID, "actives.pale_gryphon_beak", "gryphon cracks armor");
                if (name == "wild_wyvern")
                {
                    T.placeAt(victim, x + 2, y);
                    state.BeastChargeRound = F.getRound();
                    check(c, u, "actives.pale_wyvern_tail_sting");
                    T.placeAt(victim, x + 1, y);
                }
                T.despawnUnit(u);
            }
        });
        sweepArenaUnits();
        T.caseRun(152, "flight_shaman_and_boss_choices", function(c)
        {
            local shaman = spawn("orc_shaman", 0, 0, enemy);
            local victim = dummy(4, 0, player);
            local helper = dummy(2, 0, enemy), wing = dummy(2, 1, enemy);
            T.ensureVisible(shaman, victim.getTile());
            local buff = check(c, shaman, "actives.orc_shaman_ere_we_go");
            c.ok(buff.m.TargetTile != null && buff.m.TargetTile.getDistanceTo(helper.getTile()) <= 1
                && buff.m.TargetTile.getDistanceTo(wing.getTile()) <= 1, "cry covers both fighters");
            victim.setHitpoints(1);
            check(c, shaman, "actives.orc_shaman_skull_crack");
            sweepArenaUnits();
            local boss = spawn("bp_flamewing_wyvern_boss", 0, 0, enemy);
            boss.setHitpoints(400);
            boss.triggerEnragedPhase2();
            local a = dummy(1, 0, player), b = dummy(0, 1, player);
            check(c, boss, "actives.pale_flamewing_tail");
            local friend = dummy(0, -1, enemy);
            c.eq(F.AI.areaValue(boss, boss.getSkills().getSkillByID("actives.pale_flamewing_tail"), a), 0, "no friendly sweep");
        });
        sweepArenaUnits();
        T.caseRun(153, "flight_coffin_and_plan_a", function(c)
        {
            local rider = spawn("skeleton_medium", 0, 0, ::Const.Faction.PlayerAnimals);
            T.equipLoadout(rider, "scripts/items/weapons/winged_mace", null, "scripts/items/armor/linen_tunic", null);
            T.givePerk(rider, "scripts/skills/perks/perk_pale_mounted_combat");
            M.attach(rider, M.newRecord("undead_wyvern", { SkipTraits = true, Source = "test" }));
            F.grantFlightSkills(rider);
            F.enterAirborne(rider, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
            local foe = dummy(3, 0, enemy);
            T.ensureVisible(rider, foe.getTile());
            M.getState(rider).ChargeRound = F.getRound();
            rider.getFlags().add("PaleFormationSummon");
            check(c, rider, "actives.pale_mount_wyvern_spit");
            local front = ::BGP.Autopilot.Frontline;
            c.eq(front.netValueFactor(foe, rider), 0.0, "giant immune, even for a backpack net");
            c.eq(AI.mayOverrideFormation(rider, { Priority = "anti_forced_landing", Mode = "land" }), true, "coffin rider may land");
            M.getState(rider).ChargeRound = -10;
            local danger = front.hasThreatBeforeNextTurn(foe, [rider]);
            c.ok(danger.Count <= 1, "one rider counted at most once");
        });
        sweepArenaUnits();
        T.caseRun(154, "counter_cavalry_four_layers", function(c)
        {
            local line = T.findStraightLine(arena, 4), start = line.Tiles[0], goal = line.Tiles[4];
            local rider = spawnMountedFlyer("pegasus", "", enemy, start.SquareCoords.X, start.SquareCoords.Y, true);
            local defender = spawnMountedFlyer("pegasus", "", player, goal.SquareCoords.X, goal.SquareCoords.Y, true);
            rider.isWaitActionSpent <- @() true;
            defender.isWaitActionSpent <- @() true;
            T.ensureVisible(rider, goal);
            T.ensureVisible(defender, start);
            local ai = prepareAIAgent(rider);
            local sk = M.getChargeAttack(rider);
            local fstate = F.getState(rider);
            fstate.TakeOffRound = F.getRound();
            c.ok(F.AI.canFlyerThreatenTile(rider, goal), "air vs air intercept legal on takeoff turn");
            c.ok(AI.counterCavalryFactor(rider, defender, sk) > 1.0, "air vs air active rider priority");
            local intercept = AI.evaluateActor(ai, rider, {});
            c.ok(intercept != null && intercept.Plan != null && intercept.Plan.ChargeMode == "air", "intercept in air");
            F.landActor(defender, "reset", null, 0);
            c.ok(!F.AI.canFlyerThreatenTile(rider, goal), "air vs ground dive locked on takeoff");
            c.ok(!AI.canRiderChargeTile(defender, start), "ground vs air cannot charge");
            fstate.TakeOffRound = -10;
            local dive = AI.evaluateActor(ai, rider, {});
            c.ok(dive != null && dive.Plan != null && dive.Plan.ChargeMode == "dive", "air vs ground dive against cavalry");
            F.landActor(rider, "reset", null, 0);
            c.ok(AI.canRiderChargeTile(rider, goal), "ground vs ground live charge threat");
            local high = AI.counterCavalryFactor(rider, defender, sk);
            M.getState(defender).ChargeRound = F.getRound();
            c.ok(high > AI.counterCavalryFactor(rider, defender, sk), "ready horse ranks above one on cooldown");
            sweepArenaUnits();
            local netter = dummy(0, 0, enemy);
            T.equipLoadout(netter, "scripts/items/weapons/arming_sword", "scripts/items/tools/reinforced_throwing_net", "scripts/items/armor/mail_shirt", null);
            netter.getBaseProperties().RangedSkill = 110;
            local target = spawnMountedFlyer("pegasus", "", player, x + 2, y, true);
            T.ensureVisible(netter, target.getTile());
            local net = check(c, netter, "actives.throw_net");
            c.eq(net.m.Mode, "counter_net", "ground vs air net selection");
            c.ok(F.AI.counterNet(netter, [target], { [net.m.Key] = true }) == null, "failed net action is not retried");
            local giant = spawnMountedFlyer("royal_gryphon", "", player, x, y + 2, true);
            T.ensureVisible(netter, giant.getTile());
            c.ok(F.AI.counterNet(netter, [giant], {}) == null, "do not net a giant rider");
        });
        local bat = function( roll )
        {
            local u = spawn("goblin_sky_hunter", 0, 0, enemy);
            u.m.LoadoutRollOverride = roll;
            u.assignRandomEquipment();
            u.attachFlightMountIfNeeded();
            F.grantFlightSkills(u);
            F.enterAirborne(u, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
            local bait = dummy(0, 2, player);
            bait.setHitpoints(1);
            T.ensureVisible(u, bait.getTile());
            return u;
        };
        local skyTarget = function( u, id, dist )
        {
            local target = spawnMountedFlyer(id, "", player, x + dist, y, true);
            T.ensureVisible(u, target.getTile());
            return target;
        };
        sweepArenaUnits();
        T.caseRun(155, "sky_hunter_net_and_spare", function(c)
        {
            local u = bat(10), target = skyTarget(u, "pegasus", 2);
            local beh = check(c, u, "actives.throw_net");
            c.eq(beh.m.TargetID, target.getID(), "net an airborne rider before attacking the one-HP ground bait");
            c.eq(beh.m.Priority, "sky_hunt", "interception wins arbitration");
            local net = u.getSkills().getSkillByID("actives.throw_net");
            local before = u.getActionPoints();
            local netCost = net.getActionPointCost();
            net.use(target.getTile());
            c.ok(u.getActionPoints() == before - netCost && u.getItems().hasEmptySlot(::Const.ItemSlot.Offhand), "first net spent on hit or miss");
            T.placeAt(target, x + 6, y);
            local second = spawnMountedFlyer("pegasus", "", player, x, y - 3, true);
            T.ensureVisible(u, second.getTile());
            beh = prepareAIAgent(u);
            beh.onEvaluate(u);
            c.eq(beh.m.Mode, "swap_antiair", "reload spare net, got " + beh.m.SkillID);
            if (beh.m.Mode == "swap_antiair")
            {
                beh.onExecute(u);
                c.ok(u.getSkills().hasSkill("actives.throw_net"), "spare equipped");
                c.ok(beh.onEvaluate(u) > 0 && beh.m.Mode == "counter_net" && beh.m.TargetID == second.getID()
                    && beh.revalidateBeforeUse(u), "Angler can cast at three tiles after paid swap");
            }
        });
        sweepArenaUnits();
        T.caseRun(156, "sky_hunter_pike_net", function(c)
        {
            local u = bat(95), target = skyTarget(u, "pegasus", 2), pike = u.getMainhandItem();
            local beh = prepareAIAgent(u);
            beh.onEvaluate(u);
            c.eq(beh.m.Mode, "swap_antiair", "pike loadout selects bag net, got " + beh.m.SkillID + " main=" + pike.getID());
            if (beh.m.Mode != "swap_antiair") return;
            beh.onExecute(u);
            c.ok(u.getSkills().hasSkill("actives.throw_net"), "net equipped with pike stowed");
            c.ok(beh.onEvaluate(u) > 0 && beh.m.Mode == "counter_net" && beh.revalidateBeforeUse(u), "can net now");
            u.getSkills().getSkillByID("actives.throw_net").use(target.getTile());
            beh = prepareAIAgent(u);
            beh.onEvaluate(u);
            if (beh.m.Mode == "swap_antiair") beh.onExecute(u);
            c.ok(::MSU.isEqual(u.getMainhandItem(), pike), "original pike recovered");
        });
        sweepArenaUnits();
        T.caseRun(157, "sky_hunter_bow_pike_and_approach", function(c)
        {
            foreach (roll in [50, 95])
            {
                local u = bat(roll), target = skyTarget(u, "royal_gryphon", 2);
                local beh = prepareAIAgent(u);
                beh.onEvaluate(u);
                c.ok(beh.m.Priority == "sky_hunt" && beh.m.TargetID == target.getID()
                    && beh.m.Mode == (roll == 50 ? "archer_shot" : "strike") && beh.revalidateBeforeUse(u),
                    "use bow or pike vs immune flyer " + roll + " got " + beh.m.Mode + "/" + beh.m.SkillID);
                sweepArenaUnits();
            }
            local u = bat(10), target = skyTarget(u, "pegasus", 4);
            local beh = prepareAIAgent(u);
            beh.onEvaluate(u);
            c.ok(beh.m.SkillID == "move_sky_net" && beh.m.StepTile.getDistanceTo(target.getTile()) <= u.getSkills().getSkillByID("actives.throw_net").getMaxRange(),
                "close into net range, got " + beh.m.Mode + "/" + beh.m.SkillID);
        });
        sweepArenaUnits();
        T.caseRun(158, "raptor_commitment", function(c)
        {
            local gryphon = spawn("wild_gryphon", 0, 0, enemy);
            local victim = dummy(1, 0, player);
            F.landActor(gryphon, "reset", null, 0);
            local beh = prepareAIAgent(gryphon);
            gryphon.setActionPoints(8);
            beh.onEvaluate(gryphon);
            c.eq(beh.m.SkillID, "actives.pale_gryphon_claw", "keep enough AP for two claw attacks");
            sweepArenaUnits();
            local eagle = spawn("wild_eagle", 0, 0, enemy);
            F.enterAirborne(eagle, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
            local archer = dummy(0, 2, enemy);
            T.equipLoadout(archer, "scripts/items/weapons/hunting_bow", "scripts/items/ammo/quiver_of_arrows", "scripts/items/armor/linen_tunic", null);
            prepareAIAgent(archer, true);
            local mark = dummy(3, 0, player);
            T.ensureVisible(archer, mark.getTile());
            local st = F.ensureState(eagle);
            st.BeastChargeRound = F.getRound();
            local e = check(c, eagle, F.EagleMarkID);
            c.ok(F.AI.markSupport(eagle, mark) > 0, "eagle recognizes allied shot");
            c.ok(e.m.Skill != null && e.m.Skill.use(mark.getTile()), "eagle marks prey");
            st.BeastChargeRound = -10;
            local option = AI.evaluateActor(e, eagle, {});
            c.ok(option == null || (option.Mode != "land" && option.Mode != "beast_charge" && option.Mode != "move_beast_charge"),
                "keep mark for allied shot instead of clearing it immediately");
            st.NoMeleeTurns = 2;
            st.MustMeleeThisTurn <- true;
            eagle.setActionPoints(10);
            option = AI.evaluateActor(e, eagle, {});
            c.ok(option != null && (option.Mode == "beast_charge" || option.Mode == "move_beast_charge"), "forced close overrides mark");
        });
        sweepArenaUnits();
        T.caseRun(159, "flamewing_empty_center_and_sweep", function(c)
        {
            local boss = spawn("bp_flamewing_wyvern_boss", 0, 0, enemy);
            F.enterAirborne(boss, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
            local fire = boss.getSkills().getSkillByID("actives.pale_flamewing_breath");
            local origin = boss.getTile(), center = origin.getNextTile(1).getNextTile(1);
            local cone = fire.getAffectedTiles(origin, center);
            foreach (i in [1, 2])
            {
                local tile = cone[i];
                local u = dummy(tile.SquareCoords.X - x, tile.SquareCoords.Y - y, player);
                T.ensureVisible(boss, u.getTile());
            }
            local beh = check(c, boss, fire.getID());
            c.ok(beh.m.TargetTile != null && beh.m.TargetTile.IsEmpty && F.AI.flameCone(boss, fire, origin, beh.m.TargetTile) >= 2.0,
                "empty ground aim point hits both enemies");
            cone[2].getEntity().setFaction(enemy);
            c.eq(F.AI.flameCone(boss, fire, origin, center), 0.0, "reject friendly fire");
            c.ok(!beh.revalidateBeforeUse(boss), "abort if an ally enters the selected cone");
            cone[2].getEntity().setFaction(player);
            F.getState(boss).NoMeleeTurns = 2;
            local opt = AI.evaluateActor(beh, boss, {});
            c.ok(opt != null && opt.SkillID != fire.getID(), "even a two-target cone cannot bypass the third-turn melee rule");
        });
        sweepArenaUnits();
        local batArcher = function( foes )
        {
            local u = spawn("goblin_bat_rider", 0, 0, enemy);
            u.assignRandomEquipment();
            u.attachFlightMountIfNeeded();
            F.grantFlightSkills(u);
            F.enterAirborne(u, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
            local beh = prepareAIAgent(u, true);
            local known = u.getAIAgent().getKnownOpponents();
            known.clear();
            foreach (foe in foes)
            {
                T.ensureVisible(u, foe.getTile());
                known.push({ Actor = ::WeakTableRef(foe), Tile = foe.getTile(), TTL = 5 });
            }
            return { Actor = u, Behavior = beh };
        };
        T.caseRun(163, "cave_bat_venom_and_finish", function(c)
        {
            local first = dummy(0, 3, player), second = dummy(0, -3, player);
            foreach (foe in [first, second])
                T.equipLoadout(foe, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            local pair = batArcher([first, second]), u = pair.Actor, beh = pair.Behavior;
            c.ok(u.getSkills().hasSkill("racial.goblin_ambusher") && !u.getCurrentProperties().IsAffectedByNight, "night poison archer");
            foreach (immune in [first, second])
            {
                foreach (foe in [first, second])
                {
                    foe.getBaseProperties().IsImmuneToPoison = foe.getID() == immune.getID();
                    foe.getSkills().update();
                }
                local score = beh.onEvaluate(u);
                c.ok(score > 0 && beh.m.Mode == "archer_shot" && beh.m.Key.find("bat_bow:") == 0
                    && beh.m.TargetID != immune.getID() && beh.revalidateBeforeUse(u), "prefer the susceptible target over " + immune.getID() + " " + beh.m.Key);
            }
            second.setHitpoints(1);
            c.ok(beh.onEvaluate(u) > 0 && beh.m.TargetID == second.getID() && beh.revalidateBeforeUse(u), "finish despite poison immunity");
            local air = skyTarget(u, "pegasus", 3);
            u.getAIAgent().getKnownOpponents().push({ Actor = ::WeakTableRef(air), Tile = air.getTile(), TTL = 5 });
            c.ok(beh.onEvaluate(u) > 0 && beh.m.TargetID == air.getID() && beh.revalidateBeforeUse(u), "keep airborne priority over ground kill");
        });
        sweepArenaUnits();
        T.caseRun(164, "cave_bat_shoot_and_evade_net", function(c)
        {
            local netter = dummy(0, 2, player);
            T.equipLoadout(netter, "scripts/items/weapons/arming_sword", "scripts/items/tools/reinforced_throwing_net", "scripts/items/armor/linen_tunic", null);
            local pair = batArcher([netter]), u = pair.Actor, beh = pair.Behavior;
            local range = netter.getSkills().getSkillByID("actives.throw_net").getMaxRange();
            c.ok(beh.onEvaluate(u) > 0 && beh.m.Mode == "archer_shot" && beh.revalidateBeforeUse(u)
                && u.getActionPoints() - beh.m.Skill.getActionPointCost() >= 2, "shoot first with AP for retreat");
            local ap = u.getActionPoints();
            if (beh.m.Skill != null) beh.m.Skill.use(netter.getTile());
            c.ok(u.getActionPoints() < ap, "selected arrow actually fired");
            // Pin the remaining budget so both bow variants face the same follow-up decision.
            u.setActionPoints(4);
            local score = beh.onEvaluate(u);
            c.ok(score > 0 && beh.m.SkillID == "move_bat_evade" && beh.m.StepTile != null
                && beh.m.StepTile.getDistanceTo(netter.getTile()) > range
                && beh.m.StepTile.getDistanceTo(netter.getTile()) <= u.getMainhandItem().getRangeMax(),
                "leave net range without losing bow reach " + beh.m.Key);
            if (beh.m.StepTile != null)
            {
                local nav = ::Tactical.getNavigator(), settings = AI.buildNavSettings(u);
                local found = nav.findPath(u.getTile(), beh.m.StepTile, settings, 0);
                local cost = found ? nav.getCostForPath(u, settings, u.getActionPoints(), u.getFatigueMax() - u.getFatigue()) : null;
                c.ok(cost != null && cost.IsComplete && cost.End.ID == beh.m.StepTile.ID, "navigator can pay before refund");
            }
            local dry = F.AI.batVolley(beh, u, AI.getRoleProfile(u), [netter], {}, u.getMainhandItem(), 0);
            c.ok(dry == null || dry.Mode != "move_only", "no escape without mount stamina");
        });
        sweepArenaUnits();
        T.caseRun(165, "cave_bat_night_and_pursuit", function(c)
        {
            local bowman = dummy(0, 3, player);
            T.equipLoadout(bowman, "scripts/items/weapons/hunting_bow", "scripts/items/ammo/quiver_of_arrows", "scripts/items/armor/linen_tunic", null);
            bowman.getBaseProperties().Vision = 5;
            local night = ::new("scripts/skills/special/night_effect");
            bowman.getSkills().add(night);
            bowman.getSkills().update();
            local vision = bowman.getCurrentProperties().getVision();
            local pair = batArcher([bowman]), u = pair.Actor, beh = pair.Behavior;
            M.getState(u).Turn.ShotUsed = true;
            u.setActionPoints(4);
            local score = beh.onEvaluate(u);
            c.ok(vision == 3 && score > 0 && beh.m.SkillID == "move_bat_evade" && beh.m.StepTile != null
                && beh.m.StepTile.getDistanceTo(bowman.getTile()) > vision
                && beh.m.StepTile.getDistanceTo(bowman.getTile()) <= u.getMainhandItem().getRangeMax(),
                "night exit beyond enemy vision " + vision + " " + beh.m.Key);
            bowman.getSkills().removeByID(night.getID());
            bowman.getSkills().update();
            c.ok(bowman.getCurrentProperties().getVision() == 5 && beh.onEvaluate(u) > 0 && beh.m.Mode == "archer_shot"
                && beh.revalidateBeforeUse(u), "shoot when no reachable position denies return fire");
            sweepArenaUnits();
            local rider = dummy(0, 2, player);
            M.attach(rider, M.newRecord("pegasus", { SkipTraits = true }));
            F.grantFlightSkills(rider);
            F.enterAirborne(rider, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
            pair = batArcher([rider]);
            u = pair.Actor;
            beh = pair.Behavior;
            M.getState(u).Turn.ShotUsed = true;
            u.setActionPoints(4);
            score = beh.onEvaluate(u);
            c.ok(score > 0 && beh.m.SkillID == "move_bat_evade" && beh.m.StepTile != null
                && beh.m.StepTile.getDistanceTo(rider.getTile()) > 3, "open distance from airborne melee " + beh.m.Key);
        });
        sweepArenaUnits();
        // These wrappers ship with the expanded raise map. Older flight-only builds have no such classes.
        local raisedPath = "scripts/entity/tactical/bgp_undead/bgp_undead_";
        if (::IO.enumerateFiles("scripts/entity/tactical/bgp_undead").find(raisedPath + "goblin_sky_hunter") != null)
        {
            local spawnAlly = function( path )
            {
                local u = T.spawnUnit(path, ::Const.Faction.PlayerAnimals, x, y, false);
                disableAsyncVSE(u);
                u.m.IsControlledByPlayer = false;
                return u;
            };
            local mind = function( u, foe )
            {
                u.setActionPoints(u.getActionPointsMax());
                u.setFatigue(0);
                u.getSkills().update();
                T.lightArena();
                T.ensureVisible(u, foe.getTile());
                local ag = u.getAIAgent();
                ag.onTurnStarted();
                local known = ag.getKnownOpponents();
                known.clear();
                known.push({ Actor = ::WeakTableRef(foe), Tile = foe.getTile(), TTL = 5 });
                return ag.getBehavior(::Const.AI.Behavior.ID.PaleMountedCharge);
            };
            T.caseRun(160, "raised_flyers_and_coffin_beasts", function(c)
            {
                local count = 0;
                foreach (name in ["wild_wyvern_young", "wild_wyvern", "wild_gryphon", "wild_eagle", "frost_eagle", "bp_ash_vulture", "bp_flamewing_wyvern_boss"])
                {
                    local paths = [raisedPath + name];
                    if (name != "bp_flamewing_wyvern_boss") paths.push("scripts/companions/types/companions_bgp_pale_" + name);
                    foreach (path in paths)
                    {
                        local u = spawnAlly(path), target = dummy(1, 0, enemy);
                        F.landActor(u, "resurrect", null, 0);
                        local beh = mind(u, target);
                        c.ok(beh != null && F.isSoloFlyer(u) && !F.isFlyingRider(u), path + " native solo AI");
                        c.ok(!::Tactical.TurnSequenceBar.canEntityWait(u), path + " cannot wait");
                        local st = F.ensureState(u);
                        st.MustMeleeThisTurn <- true;
                        st.NoMeleeTurns = 2;
                        c.ok(beh.onEvaluate(u) > 0 && beh.m.Mode == "strike" && beh.m.TargetID == target.getID()
                            && beh.revalidateBeforeUse(u), path + " selects legal same-layer melee " + beh.m.SkillID);
                        ++count;
                        sweepArenaUnits();
                    }
                }
                c.eq(count, 13, "seven raised beasts and six undead flying companions");
            });
            sweepArenaUnits();
            T.caseRun(161, "raised_greenskin_and_coffin_roles", function(c)
            {
                local count = 0;
                foreach (prefix in [raisedPath, "scripts/entity/tactical/bgp_pet/bgp_pet_"])
                    foreach (name in ["orc_shaman", "orc_sky_raider", "orc_wyvern_rider", "goblin_bat_rider", "goblin_sky_hunter"])
                    {
                        local u = spawnAlly(prefix + name);
                        if (name == "goblin_sky_hunter") u.m.LoadoutRollOverride = 10;
                        u.assignRandomEquipment();
                        local target = dummy(2, 0, enemy);
                        if (name == "orc_shaman") target.setHitpoints(1);
                        else
                        {
                            local mount = name == "orc_wyvern_rider" ? "undead_wyvern" : (name == "orc_sky_raider" ? "undead_wyvern_young" : "vampiric_bat_mount");
                            M.attach(u, M.newRecord(mount, { SkipTraits = true, Source = "test" }));
                            F.grantFlightSkills(u);
                            F.enterAirborne(u, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
                            M.getState(u).ChargeRound = F.getRound();
                            if (name.find("goblin") == 0)
                            {
                                M.attach(target, M.newRecord("pegasus", { SkipTraits = true }));
                                F.grantFlightSkills(target);
                                F.enterAirborne(target, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
                            }
                        }
                        local beh = mind(u, target);
                        c.ok(beh != null && !F.isSoloFlyer(u), prefix + name + " keeps native agent");
                        local score = beh.onEvaluate(u);
                        local expected = name == "orc_shaman" ? beh.m.SkillID == "actives.orc_shaman_skull_crack"
                            : name == "goblin_sky_hunter" ? beh.m.Mode == "counter_net"
                            : name == "goblin_bat_rider" ? beh.m.Mode == "archer_shot"
                            : beh.m.SkillID == "actives.pale_mount_wyvern_spit" || beh.m.Mode == "archer_shot";
                        c.ok(score > 0 && expected && beh.m.TargetID == target.getID() && beh.revalidateBeforeUse(u),
                            prefix + name + " attack " + beh.m.Mode + "/" + beh.m.SkillID);
                        ++count;
                        sweepArenaUnits();
                    }
                c.eq(count, 10, "five raised greenskins and five coffin pets");
            });
            sweepArenaUnits();
            T.caseRun(162, "hunter_training_and_mirrored_gear", function(c)
            {
                local u = bat(95), victim = skyTarget(u, "pegasus", 3);
                local perk = u.getSkills().getSkillByID("perk.rf_offhand_training");
                c.ok(perk != null && u.getSkills().hasSkill("perk.rf_angler") && u.getSkills().hasSkill("perk.rf_kingfisher"), "pike trapper kit");
                local beh = prepareAIAgent(u);
                perk.onTurnStart();
                u.getSkills().update();
                local net = null;
                foreach (it in u.getItems().getAllItemsAtSlot(::Const.ItemSlot.Bag))
                    if (it != null && it.getID() == "tool.throwing_net") net = it;
                local swapAP = u.getItems().getActionCost([net, u.getMainhandItem()]);
                u.setActionPoints(::Math.max(1, swapAP));
                perk.m.IsSpent = true;
                u.getSkills().update();
                beh.onEvaluate(u);
                c.ok(beh.m.Mode != "swap_antiair", "spent training cannot finance the follow-up throw");
                perk.onTurnStart();
                u.getSkills().update();
                beh.onEvaluate(u);
                c.ok(beh.m.Mode == "swap_antiair", "swap plus free Angler throw with limited AP, got " + beh.m.SkillID);
                if (beh.m.Mode == "swap_antiair")
                {
                    beh.onExecute(u);
                    local sk = u.getSkills().getSkillByID("actives.throw_net");
                    c.ok(sk != null && sk.getActionPointCost() == 0 && sk.getMaxRange() == 3, "equipped net costs zero at range three");
                    c.ok(beh.onEvaluate(u) > 0 && beh.m.Mode == "counter_net" && beh.revalidateBeforeUse(u), "free throw selected after paying swap");
                    local before = u.getActionPoints();
                    sk.use(victim.getTile());
                    c.ok(u.getActionPoints() == before && u.getItems().hasEmptySlot(::Const.ItemSlot.Offhand), "net consumed without spending AP");
                }
                sweepArenaUnits();
                local mirrored = spawnAlly(raisedPath + "goblin_sky_hunter");
                T.equipLoadout(mirrored, "scripts/items/weapons/greenskins/goblin_spear", "scripts/items/tools/reinforced_throwing_net", null, null);
                local air = spawnMountedFlyer("pegasus", "", enemy, x + 2, y, true);
                local m = mind(mirrored, air);
                c.ok(F.AI.isSkyHunter(mirrored) && !M.isMounted(mirrored) && !mirrored.getFlags().has("pale_sky_hunter_loadout"), "mirrored foot hunter recognized");
                c.ok(m.onEvaluate(mirrored) > 0 && m.m.Priority == "sky_hunt" && m.m.Mode == "counter_net" && m.revalidateBeforeUse(mirrored), "mirrored kit uses actual net");
            });
            sweepArenaUnits();
        }

        // Directed Plan A tests use the real flight and frontline behaviors.
        local pets = ::Const.Faction.PlayerAnimals;
        local function riderAt( mid, tile, faction = null, ranged = false )
        {
            local u = spawnMountedFlyer(mid, "", faction == null ? pets : faction, tile.SquareCoords.X, tile.SquareCoords.Y, true, null, ranged);
            u.isTurnDone <- @() false;
            return u;
        }

        sweepArenaUnits();
        T.caseRun(190, "plan_a_angler_range_and_immunity", function(c)
        {
            local line = T.findStraightLine(arena, 5).Tiles, t = line[0];
            local hunter = spawn("goblin_sky_hunter", t.SquareCoords.X - x, t.SquareCoords.Y - y, enemy);
            hunter.m.LoadoutRollOverride = 10;
            hunter.assignRandomEquipment();
            hunter.attachFlightMountIfNeeded();
            F.grantFlightSkills(hunter);
            F.enterAirborne(hunter, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
            hunter.getBaseProperties().RangedSkill = 115;
            hunter.isTurnDone <- @() false;
            prepareAIAgent(hunter);
            local sk = hunter.getSkills().getSkillByID("actives.throw_net");
            local inspect = function( a, tile )
            {
                T.ensureVisible(a, t);
                local beh = prepareAIAgent(a, true);
                AI.openCache(beh, a, [hunter]);
                local risk = AI.landingPressure(a, tile, true, false);
                local retreat = AI.getArcherHarm(a, [], tile);
                AI.closeCache();
                return { Risk = risk, Harm = retreat };
            };
            local actor = riderAt("undead_pegasus", line[5], pets, true);
            local giant = riderAt("undead_gryphon", line[4], pets, true);
            local r3 = inspect(actor, line[3]), r4 = inspect(actor, line[4]), big = inspect(giant, line[2]);
            c.ok(AI.PlanA.controls(actor) && !AI.PlanA.controls(hunter), "friendly riders only");
            c.ok(r3.Risk > r4.Risk && r3.Risk > 0.0 && r3.Harm > 0.0, "direct net reach exceeds step hazard");
            c.ok(F.isGiantNetImmune(giant) && big.Risk == 0.0 && big.Harm == 0.0, "immune gryphon ignores net");
            hunter.setActionPoints(0);
            local idle = inspect(actor, line[3]);
            c.ok(idle.Risk == 0.0 && idle.Harm == 0.0 && !sk.isAffordable(), "insufficient AP removes threat");
            local originalInitiative = actor.getTurnOrderInitiative();
            hunter.isTurnDone <- @() true;
            hunter.getTurnOrderInitiative <- @() originalInitiative + 30;
            local first = inspect(actor, line[3]);
            c.ok(first.Risk > 0.0 && first.Risk < r3.Risk, "a faster hunter still has a hand net next round");
            c.eq(inspect(actor, line[4]).Risk, 0.0, "no speculative extra step next round");
            hunter.getTurnOrderInitiative <- @() originalInitiative - 30;
            c.eq(inspect(actor, line[3]).Risk, 0.0, "the rider can reposition before a slower throw");
            hunter.isTurnDone <- @() false;
            hunter.setActionPoints(hunter.getActionPointsMax());
            c.eq(sk.getMaxRange(), 3, "real Angler");
            hunter.getItems().unequip(hunter.getItems().getItemAtSlot(::Const.ItemSlot.Offhand));
            hunter.getSkills().update();
            local spent = inspect(actor, line[3]);
            c.ok(spent.Risk == 0.0 && spent.Harm == 0.0, "no net, no lingering threat");
        });
        sweepArenaUnits();
        T.caseRun(191, "plan_a_imminent_intercept_and_wasted_net", function(c)
        {
            local u = dummy(0, 0, pets);
            T.equipLoadout(u, "scripts/items/weapons/fighting_spear", "scripts/items/tools/reinforced_throwing_net", "scripts/items/armor/mail_shirt", null);
            u.getBaseProperties().RangedSkill = 135;
            local a = riderAt("pegasus", ::Tactical.getTileSquare(x, y - 2), enemy);
            local b = riderAt("pegasus", ::Tactical.getTileSquare(x, y + 2), enemy);
            M.getState(a).ChargeRound = F.getRound();
            a.setActionPoints(0);
            F.getState(b).TakeOffRound = -10;
            M.getState(b).ChargeRound = -10;
            T.ensureVisible(u, a.getTile());
            T.ensureVisible(u, b.getTile());
            local beh = prepareAIAgent(u);
            AI.openCache(beh, u, [a, b]);
            local picked = F.AI.counterNet(u, [a, b], {});
            local use = F.AI.counterNet(u, [b], {});
            local decoy = F.AI.counterNet(u, [a], {});
            AI.closeCache();
            c.ok(picked != null && picked.TargetID == b.getID() && F.AI.canFlyerThreatenTile(b, u.getTile()), "ignore spent bait for a live dive");
            c.ok(decoy != null && use != null && use.Score > decoy.Score, "live dive wins equal hit odds");
            local pf = ::BGP.Autopilot.Frontline;
            local state = pf.battleState(), prev = "PlanBAtomicCmd" in state ? state.PlanBAtomicCmd : null;
            state.PlanBAtomicCmd <- { ActorID = u.getID(), Round = ::Time.getRound() };
            local excluded = !AI.PlanA.controls(u);
            state.PlanBAtomicCmd = prev;
            c.ok(excluded && AI.PlanA.controls(u), "no interference with an atomic Plan B command");
        });
        sweepArenaUnits();
        T.caseRun(192, "plan_a_bone_breath_empty_center", function(c)
        {
            local line = T.findStraightLine(arena, 4).Tiles;
            local u = riderAt("bone_dragon", line[0]);
            M.getState(u).ChargeRound = F.getRound();
            local sk = u.getSkills().getSkillByID("actives.pale_mount_bone_dragon_breath");
            local center = line[3], tiles = sk.getAffectedTiles(line[0], center);
            local a = riderAt("pegasus", tiles[1], enemy), b = riderAt("pegasus", tiles[2], enemy);
            foreach (tile in tiles) T.ensureVisible(u, tile);
            local beh = prepareAIAgent(u);
            local opt = F.AI.bestMountAttack(u, [a, b], {}, F.getHoverFatigue(u));
            local rating = beh.onEvaluate(u);
            local recheck = rating > 0 && beh.revalidateBeforeUse(u);
            c.ok(sk.isUsableOn(center) && center.IsEmpty && tiles[1].getDistanceTo(line[0]) > sk.getMaxRange()
                && tiles[2].getDistanceTo(line[0]) > sk.getMaxRange(), "only the wings can reach both targets");
            c.ok(opt != null && opt.SkillID == sk.getID() && opt.TargetTile.ID == center.ID && opt.TargetID < 0,
                "empty center chosen over a single hit");
            c.ok(beh.m.SkillID == sk.getID() && beh.m.Mode == "flyer_skill" && beh.m.TargetID < 0 && recheck,
                "real evaluator and executor accept a legal empty center");
            local failed = {};
            failed[opt.Key] <- true;
            local fallback = AI.PlanA.boneBreath(u, sk, [a, b], failed);
            c.ok(fallback == null || fallback.Key != opt.Key, "no repeat after a failed cast");
            local far = ::Tactical.getTileSquare(x + 3, y + 2);
            T.placeAt(b, far.SquareCoords.X, far.SquareCoords.Y);
            local ally = riderAt("pegasus", tiles[2]);
            c.ok(!beh.revalidateBeforeUse(u), "cancel if a living ally moves into the cone");
            ally.getFlags().set("PalePermanentUndead", true);
            ally.getFlags().set("undead", true);
            c.ok(sk.isUndeadEntity(ally) && beh.revalidateBeforeUse(u), "protected undead may share the cone");
            F.landActor(a, "reset", null, 0);
            c.ok(!beh.revalidateBeforeUse(u), "never spend breath on an empty layer");
            F.enterAirborne(a, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
            u.setActionPoints(0);
            c.ok(!beh.revalidateBeforeUse(u), "reject an unaffordable cast");
        });
        sweepArenaUnits();
        T.caseRun(193, "plan_a_backline_dive_vs_layer_lock", function(c)
        {
            local line = T.findStraightLine(arena, 5).Tiles;
            local u = dummy(line[0].SquareCoords.X - x, line[0].SquareCoords.Y - y, pets);
            local foe = riderAt("pegasus", line[1], enemy);
            prepareAIAgent(u);
            T.ensureVisible(u, foe.getTile());
            local pf = ::BGP.Autopilot.Frontline;
            F.getState(foe).TakeOffRound = F.getRound();
            local adjacent = pf.canEnemyReachBacklineTile(foe, u.getTile(), u);
            T.placeAt(foe, line[4].SquareCoords.X, line[4].SquareCoords.Y);
            T.ensureVisible(u, foe.getTile());
            local locked = pf.canEnemyReachBacklineTile(foe, u.getTile(), u);
            F.getState(foe).TakeOffRound = -10;
            M.getState(foe).ChargeRound = -10;
            local incoming = pf.canEnemyReachBacklineTile(foe, u.getTile(), u);
            local trueDive = F.AI.canFlyerThreatenTile(foe, u.getTile());
            u.setHitpoints(30);
            local info = { Brothers = [u], Enemies = [foe] };
            local alarm = pf.assessBacklineThreat(u, info);
            c.ok(!adjacent && !locked, "no false alarm during takeoff lock, even at distance one");
            c.ok(incoming && trueDive, "actual long-range dive recognized");
            c.ok(alarm.UrgentHigh && alarm.HighDist == 4 && alarm.HighTile.ID == foe.getTile().ID, "respond before adjacency");
        });

        sweepArenaUnits();
        T.caseRun(194, "plan_a_keep_offhand_or_counter", function(c)
        {
            local pf = ::BGP.Autopilot.Frontline;
            local u = T.spawnUnit("scripts/entity/tactical/player", player, x, y);
            disableAsyncVSE(u);
            u.setStartValuesEx(["pale_grave_guard_background"], false);
            u.getFlags().set("PalePermanentUndead", true);
            u.getFlags().set("undead", true);
            u.getBaseProperties().RangedSkill = 120;
            u.getBaseProperties().ActionPoints = 9;
            u.getBaseProperties().Stamina = 160;
            T.equipLoadout(u, "scripts/items/weapons/fighting_spear", "scripts/items/shields/heater_shield",
                "scripts/items/armor/mail_shirt", null);
            T.givePerk(u, "scripts/skills/perks/perk_quick_hands");
            local items = u.getItems(), net = ::new("scripts/items/tools/reinforced_throwing_net");
            local shield = items.getItemAtSlot(::Const.ItemSlot.Offhand);
            items.addToBag(net);
            local foe = riderAt("pegasus", ::Tactical.getTileSquare(x, y + 2), enemy);
            F.getState(foe).TakeOffRound = -10;
            M.getState(foe).ChargeRound = -10;
            u.getSkills().update();
            u.setFatigue(0);
            u.setHitpoints(u.getHitpointsMax());
            u.setActionPoints(9);
            u.m.IsControlledByPlayer = true;
            u.enableAIControl();
            T.ensureVisible(u, foe.getTile());
            local ag = u.getAIAgent();
            ag.onTurnStarted();
            local fl = ag.getBehavior(::Const.AI.Behavior.ID.BGP_Frontline);
            local info = pf.assessBattle(u, ag);
            info.Enemies = [foe];
            local settings = ::Autopilot.msu.ModSettings;
            local bags = settings.getSetting("nets"), hand = settings.getSetting("bgpAutoEquippedNet");
            local oldB = bags.getValue(), oldH = hand.getValue(), err = null;
            bags.setPersistence(false);
            hand.setPersistence(false);
            try
            {
                bags.set(true);
                hand.set(true);
                local fee = items.getActionCost([shield,net]);
                local plan = pf.findBagNetPlan(u,info);
                c.ok(plan != null && fl != null && AI.isUnderAutopilot(u), "shield bearer counters imminent dive");
                c.ok(fee > 0, "shield swap costs AP even with Quick Hands");
                local extra = ::new("scripts/items/tools/throwing_net");
                items.addToBag(extra);
                c.ok(pf.findBagNetPlan(u, info) == null, "never strand a shield behind a second net");
                items.removeFromBag(extra);
                u.setActionPoints(1);
                c.ok(pf.findBagNetPlan(u, info) == null, "do not pay for an incomplete sequence");
                u.setActionPoints(9);
                bags.set(false);
                items.unequip(shield);
                local disabled = pf.findBagNetPlan(u,info);
                c.ok(disabled == null && !::Autopilot.conf("nets") && ::Autopilot.conf("bgpAutoEquippedNet"),
                    "permission for an equipped net never opens the bag");
                items.equip(shield);
                bags.set(true);
                if (plan != null && fl != null)
                {
                    fl.m.Mode = "unbag_net";
                    fl.m.WeaponToEquip = plan.Net;
                    fl.m.PlanBBagStep2 = null;
                    fl.onExecute(u);
                    local pick = pf.findBestNetTarget(u, info), thrown = u.getSkills().getSkillByID("actives.throw_net");
                    local safe = false;
                    foreach (it in items.getAllItemsAtSlot(::Const.ItemSlot.Bag))
                        if (it != null && ::MSU.isEqual(it, shield)) safe = true;
                    c.ok(safe && thrown != null && pick != null && pick.Tile.ID == foe.getTile().ID,
                        "shield saved and live target still legal");
                    c.eq(u.getActionPoints(), 9 - fee, "pay for switching exactly once");
                    if (pick != null)
                    {
                        local cost = thrown.getActionPointCost();
                        pick.Skill.use(pick.Tile);
                        c.eq(u.getActionPoints(), 9 - fee - cost, "actual net AP deducted once");
                        c.ok(items.hasEmptySlot(::Const.ItemSlot.Offhand), "net consumed");
                        u.setActionPoints(9);
                        local restore = ag.getBehavior(::Const.AI.Behavior.ID.AP_UnbagShield);
                        c.ok(restore != null && restore.onEvaluate(u) > 0, "stowed shield can be recovered");
                        if (restore != null && restore.m.ShieldToEquip != null) restore.onExecute(u);
                        c.ok(::MSU.isEqual(items.getItemAtSlot(::Const.ItemSlot.Offhand), shield), "original shield recovered");
                        local far = riderAt("pegasus", ::Tactical.getTileSquare(x, y - 3), enemy);
                        F.getState(far).TakeOffRound = -10;
                        M.getState(far).ChargeRound = -10;
                        info.Enemies = [far];
                        T.ensureVisible(u, far.getTile());
                        items.addToBag(extra);
                        T.givePerk(u, "scripts/skills/perks/perk_rf_angler");
                        local training = T.givePerk(u, "scripts/skills/perks/perk_rf_offhand_training");
                        local switchCost = items.getActionCost([shield, extra]);
                        u.setActionPoints(switchCost);
                        u.setFatigue(0);
                        training.m.IsSpent = true;
                        u.getSkills().update();
                        c.ok(pf.findBagNetPlan(u, info) == null, "spent offhand training cannot finance a cast");
                        training.onTurnStart();
                        u.getSkills().update();
                        local trained = pf.findBagNetPlan(u, info);
                        c.ok(trained != null && far.getTile().getDistanceTo(u.getTile()) == 3, "reserve a free three-hex cast");
                        if (trained != null)
                        {
                            fl.m.Mode = "unbag_net";
                            fl.m.WeaponToEquip = trained.Net;
                            fl.onExecute(u);
                            local actual = u.getSkills().getSkillByID("actives.throw_net");
                            c.ok(actual != null && actual.getMaxRange() == 3 && actual.getActionPointCost() == 0
                                && actual.isAffordable() && actual.isUsableOn(far.getTile()), "detached estimate matches equipped skill");
                            c.eq(u.getActionPoints(), 0, "all AP went to shield removal");
                        }
                    }
                }
            }
            catch(e) { err = e; }
            bags.set(oldB);
            hand.set(oldH);
            u.cancelAIControl();
            if (err != null) throw err;
            c.ok(fl != null, "frontline available");
        });

        sweepArenaUnits();
        T.caseRun(195, "plan_a_steer_around_net", function(c)
        {
            local line = T.findStraightLine(arena,6).Tiles, t = line[6];
            local enemyRider = spawn("goblin_sky_hunter", t.SquareCoords.X - x, t.SquareCoords.Y - y, enemy);
            enemyRider.m.LoadoutRollOverride = 10;
            enemyRider.assignRandomEquipment();
            enemyRider.attachFlightMountIfNeeded();
            F.grantFlightSkills(enemyRider);
            F.enterAirborne(enemyRider, { Instant = true, IsTakeOff = false, CooldownTurns = 0, Reason = "battle_start" });
            enemyRider.getBaseProperties().RangedSkill = 125;
            enemyRider.isTurnDone <- @() false;
            prepareAIAgent(enemyRider);
            local u = riderAt("undead_pegasus", line[0], pets, true);
            local beh = prepareAIAgent(u, true);
            local approach = function()
            {
                T.ensureVisible(u,t);
                AI.openCache(beh,u,[enemyRider]);
                local pick = F.AI.findBestAirborneApproach(beh,u,[enemyRider],{}, { MustClose = true });
                AI.closeCache();
                return pick == null ? 99 : pick.LandingTile.getDistanceTo(t);
            };
            local threat = approach();
            local net = enemyRider.getSkills().getSkillByID("actives.throw_net");
            local r = net.getMaxRange();
            local ok = net.isUsable() && net.isAffordable();
            local seen = AI.isTileVisibleForAI(u,t);
            enemyRider.getItems().unequip(enemyRider.getItems().getItemAtSlot(::Const.ItemSlot.Offhand));
            enemyRider.getSkills().update();
            local safe = approach();
            c.ok(ok && seen && threat < 6 && threat > r, "advance outside a visible net's range");
            c.ok(safe > 0 && safe <= r && safe < threat, "close once the net is gone");
            c.eq(r, 3, "real net range for approach");
        });
        sweepArenaUnits();

        T.caseRun(196, "plan_a_step_and_throw_against_flight", function(c)
        {
            local line = T.findStraightLine(arena, 4).Tiles;
            local u = dummy(line[0].SquareCoords.X - x, line[0].SquareCoords.Y - y, pets);
            T.equipLoadout(u, "scripts/items/weapons/fighting_spear", "scripts/items/tools/throwing_net",
                "scripts/items/armor/mail_shirt", null);
            u.getBaseProperties().RangedSkill = 135;
            u.getBaseProperties().ActionPoints = 9;
            local foe = riderAt("pegasus", line[3], enemy);
            F.getState(foe).TakeOffRound = -10;
            M.getState(foe).ChargeRound = -10;
            local beh = prepareAIAgent(u);
            local skill = u.getSkills().getSkillByID("actives.throw_net");
            T.ensureVisible(u, foe.getTile());
            c.eq(skill.getMaxRange(), 2, "test begins one hex beyond net range");
            local step = function()
            {
                AI.openCache(beh, u, [foe]);
                local pick = AI.PlanA.netStep(beh, u, [foe], {});
                AI.closeCache();
                return pick;
            };
            u.setActionPoints(skill.getActionPointCost());
            c.ok(step() == null, "moving without throw AP is not a counter");
            u.setActionPoints(9);
            u.getBaseProperties().RangedSkill = 1;
            u.getSkills().update();
            c.ok(step() == null, "do not chase a five percent shot");
            u.getBaseProperties().RangedSkill = 135;
            u.getSkills().update();
            local first = step();
            c.ok(first != null && first.StepTile.getDistanceTo(foe.getTile()) <= 2, "advance into throw range");
            if (first == null) return;
            c.ok(first.PaidAP + skill.getActionPointCost() <= u.getActionPoints()
                && skill.isUsableOn(foe.getTile(), first.StepTile), "move and legal throw fit in one turn");
            local full = u.getActionPoints();
            T.placeAt(u, first.StepTile.SquareCoords.X, first.StepTile.SquareCoords.Y);
            u.setActionPoints(full - first.PaidAP);
            T.ensureVisible(u, foe.getTile());
            local action = F.AI.counterNet(u, [foe], {});
            c.ok(action != null && action.TargetID == foe.getID() && action.Skill.isAffordable(), "reacquire target after moving");
            c.ok(beh.onEvaluate(u) > 0 && beh.m.Mode == "counter_net" && beh.revalidateBeforeUse(u),
                "actual behavior now throws at the visible rider");
        });
        sweepArenaUnits();

        T.caseRun(197, "plan_a_protect_vulnerable_flank", function(c)
        {
            local line = T.findStraightLine(arena, 6).Tiles;
            local guard = riderAt("undead_gryphon", line[0]);
            local foe = riderAt("pegasus", line[3], enemy);
            local ward = dummy(line[6].SquareCoords.X - x, line[6].SquareCoords.Y - y, pets);
            ward.setHitpoints(50);
            local beh = prepareAIAgent(guard);
            T.ensureVisible(guard, foe.getTile());
            F.getState(foe).TakeOffRound = -10;
            M.getState(foe).ChargeRound = -10;
            local sample = function()
            {
                AI.openCache(beh, guard, [foe]);
                local cover = AI.PlanA.coverThreat(guard, foe);
                local bias = AI.PlanA.intercept(guard, foe, true, { LethalChance = 0.0, RamKills = false });
                AI.closeCache();
                return { Cover = cover, Bias = bias };
            };
            local ready = sample();
            c.ok(F.AI.canFlyerThreatenTile(foe, ward.getTile()) && ready.Cover > 0 && ready.Bias > 0,
                "a legal dive at a wounded ally attracts aerial interception");
            c.ok(!AI.PlanA.controls(foe) && AI.PlanA.intercept(foe, guard, true, {}) == 0.0, "no enemy tactics changed");
            F.getState(foe).TakeOffRound = F.getRound();
            local locked = sample();
            c.ok(locked.Cover == 0 && locked.Bias == 0, "no fictitious dive on takeoff");
            F.getState(foe).TakeOffRound = -10;
            foe.setActionPoints(0);
            c.ok(sample().Cover == 0, "one decision cannot reuse a stale threat");
            foe.setActionPoints(foe.getActionPointsMax());
            local surveys = 0, old = AI.collectVisibleEnemies;
            local error = null;
            AI.collectVisibleEnemies = function(b, a)
            {
                if (a.getID() == guard.getID()) ++surveys;
                return old.call(this, b, a);
            };
            try { beh.onEvaluate(guard); }
            catch (e) { error = e; }
            AI.collectVisibleEnemies = old;
            if (error != null) throw error;
            c.eq(surveys, 1, "one live survey for the ground and air layers");
            c.ok(AI.cacheFor(guard) == null, "the combined evaluation releases its cache");
        });
        sweepArenaUnits();

        T.caseRun(198, "plan_a_sky_net_wait_and_initiative", function(c)
        {
            local line = T.findStraightLine(arena, 8).Tiles;
            local u = riderAt("vampiric_bat_mount", line[0]);
            u.getFlags().set("pale_sky_hunter_loadout", "spear_net");
            T.equipLoadout(u, "scripts/items/weapons/greenskins/goblin_spear",
                "scripts/items/tools/reinforced_throwing_net", "scripts/items/armor/linen_tunic", null);
            u.getBaseProperties().RangedSkill = 120;
            u.getBaseProperties().Hitpoints = 55;
            u.setHitpoints(55);
            local foe = riderAt("pegasus", line[7], enemy);
            local beh = prepareAIAgent(u);
            u.isWaitActionSpent <- @() false;
            F.getState(foe).TakeOffRound = -10;
            M.getState(foe).ChargeRound = -10;
            T.ensureVisible(u, foe.getTile());
            local decide = function()
            {
                AI.openCache(beh, u, [foe]);
                local wait = AI.PlanA.waitForAirPrey(u, [foe], [foe], {});
                local act = F.AI.skyHunt(beh, u, AI.getRoleProfile(u), [foe], {}, null);
                local risk = AI.PlanA.airChargeRisk(u, line[4]);
                local safe = AI.PlanA.airChargeRisk(u, line[0]);
                AI.closeCache();
                return { Hold = wait, Act = act, Risk = risk, Safe = safe };
            };
            local before = decide();
            c.ok(before.Risk > 0.0 && before.Safe == 0.0, "an exposed hex is unsafe before an aerial charge");
            c.ok(before.Hold != null && before.Act != null && before.Act.SkillID == "wait_for_net",
                "keep AP for the net instead of drifting into charge range");
            u.isWaitActionSpent <- @() true;
            c.ok(decide().Hold == null, "never wait twice");
            u.isWaitActionSpent <- @() false;
            T.placeAt(foe, line[2].SquareCoords.X, line[2].SquareCoords.Y);
            T.ensureVisible(u, foe.getTile());
            local close = decide();
            c.ok(close.Hold == null && close.Act != null && close.Act.Mode == "counter_net", "throw once the prey closes");
            local back = dummy(line[6].SquareCoords.X - x, line[6].SquareCoords.Y - y, pets);
            foe.setActionPoints(0);
            foe.isTurnDone <- @() true;
            foe.getTurnOrderInitiative <- @() 180;
            back.getTurnOrderInitiative <- @() 90;
            local pf = ::BGP.Autopilot.Frontline;
            T.ensureVisible(back, foe.getTile());
            local info = { Brothers = [back], Enemies = [foe] };
            c.ok(pf.assessBacklineThreat(back, info).UrgentHigh, "a faster rider may dive before the next reposition");
            back.getTurnOrderInitiative <- @() 210;
            c.ok(!pf.assessBacklineThreat(back, info).UrgentHigh, "a slower, spent rider is not an emergency");
        });
        sweepArenaUnits();

        T.caseRun(199, "plan_a_bone_dragon_shift_then_breathe", function(c)
        {
            local line = T.findStraightLine(arena, 6).Tiles;
            local rider = riderAt("bone_dragon", line[0]);
            local sk = rider.getSkills().getSkillByID("actives.pale_mount_bone_dragon_breath");
            local cone = sk.getAffectedTiles(line[1], line[4]);
            local a = riderAt("pegasus", cone[1], enemy), b = riderAt("pegasus", cone[2], enemy);
            // The post-cast cooldown check needs live targets, including on a critical head hit.
            foreach (victim in [a,b])
            {
                victim.getBaseProperties().Hitpoints = 400;
                victim.getSkills().update();
                victim.setHitpoints(400);
            }
            M.getState(rider).ChargeRound = F.getRound();
            local beh = prepareAIAgent(rider);
            foreach (tile in cone) T.ensureVisible(rider, tile);
            local choose = function( failed = null )
            {
                if (!T.isOnField(a) || !T.isOnField(b))
                {
                    c.ok(false,"both breath targets must remain on the map to test cooldown");
                    return null;
                }
                AI.openCache(beh, rider, [a, b]);
                local opt = F.AI.bestMountAttack(rider, [a, b], failed, F.getHoverFatigue(rider));
                AI.closeCache();
                return opt;
            };
            c.ok(cone[1].getDistanceTo(line[0]) == 5 && cone[2].getDistanceTo(line[0]) == 5,
                "both wings begin one step beyond the full cone");
            rider.setActionPoints(sk.getActionPointCost());
            c.ok(choose() == null, "cannot pay to step and breathe");
            rider.setActionPoints(rider.getActionPointsMax());
            local shift = choose();
            c.ok(shift != null && shift.SkillID == "move_pa_breath" && shift.StepTile.ID == line[1].ID,
                "a one-hex shift lines up both targets");
            if (shift == null || shift.StepTile == null) return;
            local failed = {};
            failed[shift.Key] <- true;
            local alt = choose(failed);
            c.ok(alt == null || alt.Key != shift.Key, "a failed step is not retried");
            c.ok(shift.PaidAP + sk.getActionPointCost() <= rider.getActionPoints(), "shift reserves the cast AP");
            local ap = rider.getActionPoints();
            T.placeAt(rider, shift.StepTile.SquareCoords.X, shift.StepTile.SquareCoords.Y);
            rider.setActionPoints(ap - shift.PaidAP);
            local opt = choose();
            c.ok(opt != null && opt.SkillID == sk.getID() && opt.TargetTile.ID == line[4].ID,
                "re-evaluate and aim at the new empty center");
            if (opt == null || opt.SkillID != sk.getID()) return;
            local mountBefore = M.getMountFatigueAvailable(rider), before = rider.getActionPoints();
            local fee = sk.getMountFatigueCost(), action = sk.getActionPointCost();
            sk.use(opt.TargetTile);
            c.eq(rider.getActionPoints(), before - action, "breath charged only once");
            c.eq(M.getMountFatigueAvailable(rider), mountBefore - fee, "mount paid for one breath");
            c.ok(!sk.isUsable() && choose() == null, "honor cooldown after the actual cast");
        });
        sweepArenaUnits();

        T.caseRun(200, "plan_a_evaluation_scope_and_hold", function(c)
        {
            local line = T.findStraightLine(arena, 5).Tiles;
            local actor = riderAt("undead_gryphon", line[0]);
            local a = riderAt("pegasus", line[1], enemy), b = riderAt("pegasus", line[4], enemy);
            local beh = prepareAIAgent(actor);
            local role = AI.getRoleProfile(actor), state = M.getState(actor);
            actor.setActionPoints(3);
            T.ensureVisible(actor, a.getTile());
            T.ensureVisible(actor, b.getTile());
            c.ok(AI.PlanA.keepAirContact(actor, role, [a, b]), "spare AP is not a reason to release a pinned flier");
            actor.setHitpoints(5);
            c.ok(!AI.PlanA.keepAirContact(actor, role, [a, b]), "keep evacuation available at low HP");
            actor.setHitpoints(actor.getHitpointsMax());
            actor.setActionPoints(actor.getActionPointsMax());
            local calls = 0, real = beh.queryTargetValue;
            beh.queryTargetValue = function(who, foe, attack = null)
            {
                ++calls;
                return real.call(this, who, foe, attack);
            };
            local skill = M.getChargeAttack(actor), fee = M.chargeCost(state, actor);
            AI.openCache(beh, actor, [a, b]);
            local v1 = AI.querySafeTargetValue(beh, actor, a, skill);
            local v2 = AI.querySafeTargetValue(beh, actor, a, skill);
            c.ok(v1 == v2 && calls == 1, "score one skill and target only once per evaluation");
            AI.querySafeTargetValue(beh, actor, b, skill);
            c.eq(calls, 2, "different targets have their own values");
            c.ok(::MSU.isEqual(AI.previewSwing(actor), skill)
                && AI.previewChargeCost(state, actor).AP == fee.AP
                && AI.previewChargeCost(state, actor).RiderFatigue == fee.RiderFatigue
                && AI.previewChargeCost(state, actor).MountFatigue == fee.MountFatigue, "live attack and cost preserved");
            AI.closeCache();
            AI.openCache(beh, actor, [a, b]);
            AI.querySafeTargetValue(beh, actor, a, skill);
            AI.closeCache();
            beh.queryTargetValue = real;
            c.eq(calls, 3, "the next evaluation must query again");
            local walker = T.spawnUnit("scripts/entity/tactical/player", player, line[2].SquareCoords.X, line[2].SquareCoords.Y);
            disableAsyncVSE(walker);
            walker.setStartValuesEx(["pale_crypt_longbow_background"], false);
            walker.getFlags().set("PalePermanentUndead", true);
            walker.getFlags().set("undead", true);
            T.equipLoadout(walker, "scripts/items/weapons/war_bow", "scripts/items/ammo/quiver_of_arrows",
                "scripts/items/armor/padded_leather", null);
            walker.setActionPoints(walker.getActionPointsMax());
            walker.setFatigue(0);
            walker.m.IsControlledByPlayer = true;
            walker.enableAIControl();
            c.ok(AI.PlanA.controls(walker) && !AI.PlanA.needsBaseline(walker, AI.getRoleProfile(walker)),
                "regular bow shots stay with the ordinary attack evaluator");
            T.equipLoadout(walker, "scripts/items/weapons/fighting_spear", null, "scripts/items/armor/mail_shirt", null);
            T.givePerk(walker, "scripts/skills/perks/perk_mastery_spear");
            walker.getSkills().update();
            walker.setActionPoints(walker.getActionPointsMax());
            c.ok(AI.PlanA.needsBaseline(walker, AI.getRoleProfile(walker)), "a real spearwall needs comparison");
            walker.cancelAIControl();
            c.ok(!AI.PlanA.controls(walker), "manual control restores the normal path");
        });
        sweepArenaUnits();
        next();
    }

    T.registerGroup(mod, "g12", {
        Title = "P2 Flight AI & Anti-Air: No-Wait, 2T Anti-Kite, Hover Safety, Pets/Coffins, Pass-Under, Mirror Battles & Non-flight1 Fallback",
        Kind = "world",
        Scenario = "scenario.pale_sovereign",
        Seed = "CAVTESTG12",
        OnWorld = function( _ws, _done )
        {
            local defaultWasTrue = (S.MSU.ModSettings.getSetting("PaleFlight_Enabled").getValue() == true && F.isEnabled() == true);
            installFlightTestPlaceholders();
            setFlightSettingInMemory("PaleFlight_Enabled", true);

            local dummySpec = clone ::Const.World.Spawn.Troops.BanditThug;
            dummySpec.Faction <- ::Const.Faction.Enemy;
            dummySpec.Variant <- 0;

            T.startFlatCombat(_ws, "CavFlightP2_G12", [dummySpec], function( _ts )
            {
                T.enableTurbo50(_ts);
                local arena = T.prepareFlatArena(12, 8);
                // Keep arena lit on every controlled AI evaluation (same pattern as g6_heuristic_ai.nut) so parked activeEntity sight never hides arena tiles.
                local savedAI = {};
                foreach (name in ["collectVisibleEnemies", "openCache", "estimateNormalBaseline"])
                {
                    if (name in AI)
                    {
                        local origFn = AI[name];
                        savedAI[name] <- origFn;
                        AI[name] = function( ... )
                        {
                            T.lightArena();
                            vargv.insert(0, this);
                            return origFn.acall(vargv);
                        };
                    }
                }
                local restoreAILight = function()
                {
                    foreach (name, origFn in savedAI)
                        AI[name] = origFn;
                    savedAI = {};
                };

                T.runSeq([
                    function(next) { test_112_default_off_and_solo_flyer_no_wait_and_clean_end(arena, defaultWasTrue, next); },
                    function(next) { test_113_solo_flyer_2turn_anti_kite_and_arena_round1_exemption(arena, next); },
                    function(next) { test_114_flying_rider_hover_safety_land_lock_wing_injury_stun_and_flyover(arena, next); },
                    function(next) { test_115_tamed_flying_pets_and_undead_flying_coffin_pets_ai(arena, next); },
                    function(next) { test_116_ground_antiair_pass_under_no_stall_and_net_fire_priority(arena, next); },
                    function(next) { testFlightChoices(arena, next); },
                    function(next) { test_118_planb_non_flight1_fallback_and_hud_banner(_ts, arena, next); },
                    function(next) { restoreAILight(); test_117_placeholder_squad_mirror_battles_zero_deadlock(arena, next); }
                ], function()
                {
                    T.disableTurbo50(_ts);
                    restoreAILight();
                    cleanupFlightTestPlaceholders();
                    _done(_ts);
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
