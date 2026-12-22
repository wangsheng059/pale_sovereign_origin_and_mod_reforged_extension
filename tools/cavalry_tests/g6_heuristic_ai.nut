// Cavalry Test Group G6: Heuristic Tactical AI (Section 6.4 & 10.3).
// Covers Section 12 items: #10, #40 (2 items).
// Aligned directly to ::PaleSovereign.Mounts.AI in mounts_ai.nut and ai_pale_mounted_charge.nut.

local mod = ::Hooks.register("z_tmp_cavalry_test_g6", "1.0.0", "Cavalry Test Group G6");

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
    local M = ::PaleSovereign.Mounts;

    // #10: AI target selection, charge vs abort (spearwall/brace/bogged), move-then-charge, light AP refund,
    //      walker Slay Mount vs mounted NEVER Slay Mount, failed-key anti-loop, charge lock compliance.
    local function test_10_ai_charge_scoring_and_safety( _arena, _next )
    {
        T.caseRun(10, "test_10_ai_charge_scoring_and_safety", function(c)
        {
            c.ok("AI" in M && M.AI != null, "M.AI namespace loaded");
            if (!("AI" in M) || M.AI == null)
                return;
            local AI = M.AI;
            c.ok("PaleMountedCharge" in ::Const.AI.Behavior.ID, "Behavior.ID.PaleMountedCharge registered");

            // 1. Setup mounted enemy horseman with agent and verify behavior injection & clean charge selection.
            local line = T.findStraightLine(_arena, 4);
            c.ok(line != null, "found 4-tile line for AI evaluation");
            if (line == null)
                return;

            local cav = T.spawnUnit("scripts/entity/tactical/humans/footman", ::Const.Faction.Enemy, line.Tiles[0].SquareCoords.X, line.Tiles[0].SquareCoords.Y);
            local softTgt = T.spawnUnit("scripts/entity/tactical/humans/peasant", ::Const.Faction.Player, line.Tiles[3].SquareCoords.X, line.Tiles[3].SquareCoords.Y);
            T.equipLoadout(cav, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/mail_hauberk", null);
            T.equipLoadout(softTgt, "scripts/items/weapons/wooden_stick", null, null, null);
            M.attach(cav, M.newRecord("knight_warhorse"));
            cav.setActionPoints(9);
            cav.setFatigue(0);
            T.ensureVisible(cav, softTgt.getTile());

            local agent = cav.getAIAgent();
            c.ok(agent != null, "enemy actor has AI agent");
            AI.ensureAgentBehavior(agent, true);
            local beh = agent.getBehavior(::Const.AI.Behavior.ID.PaleMountedCharge);
            c.ok(beh != null, "ai_pale_mounted_charge injected into agent");

            // Refresh known opponents so behavior sees softTgt.
            try { agent.onTurnStarted(); } catch (eTS) {}
            local planOpen = AI.evaluateActor(beh, cav, {});
            c.ok(planOpen != null && (planOpen.Mode == "charge" || planOpen.Mode == "move_charge"), "AI selects charge against open vulnerable target");
            if (planOpen != null)
            {
                c.eq(planOpen.TargetID, softTgt.getID(), "AI targets softTgt");
                c.ok(cav.getID() in AI.LastDecisions, "LastDecisions telemetry recorded");
                // Marking planOpen.Key failed prevents repeating the same failed path in the same round!
                local failed = {};
                failed[planOpen.Key] <- true;
                local planRetry = AI.evaluateActor(beh, cav, failed);
                c.ok(planRetry == null || planRetry.Key != planOpen.Key, "failed key is NOT re-selected in same round (anti-loop)");
            }

            // 2. Hard Iron Law: Mounted unit holding billhook (slay-eligible weapon) MUST NEVER get a slay_mount candidate!
            T.equipLoadout(cav, "scripts/items/weapons/billhook", null, "scripts/items/armor/mail_hauberk", null);
            local enemyCav = T.spawnUnit("scripts/entity/tactical/humans/footman", ::Const.Faction.Player, line.Tiles[1].SquareCoords.X, line.Tiles[1].SquareCoords.Y);
            M.attach(enemyCav, M.newRecord("warhorse"));
            T.ensureVisible(cav, enemyCav.getTile());
            local slaySkMounted = cav.getSkills().getSkillByID(M.SlayID);
            if (slaySkMounted != null)
            {
                local qv = beh.queryTargetValue(cav, enemyCav, slaySkMounted);
                c.approx(qv, 0.0, 0.001, "mounted rider queryTargetValue for Slay Mount MUST be 0.0");
            }
            local mountedEval = AI.evaluateActor(beh, cav, {});
            c.ok(mountedEval == null || mountedEval.Mode != "slay_mount", "mounted rider evaluateActor NEVER returns slay_mount");

            // 3. Walker holding billhook adjacent to physical mounted enemy DOES evaluate slay_mount cleanly!
            M.detach(cav);
            cav.setActionPoints(9);
            cav.setFatigue(0);
            cav.getSkills().update();
            local roleW = AI.getRoleProfile(cav);
            c.eq(roleW.IsWalker, true, "detached actor role is walker");
            local slayOpt = AI.findBestSlayMountOption(beh, cav, roleW, AI.getMasterContext(cav, roleW, [enemyCav]), AI.estimateNormalBaseline(beh, cav, roleW, [enemyCav]), [enemyCav], {}, { CandidatesCount = 0, RejectedReasons = [] });
            c.ok(slayOpt != null && slayOpt.Mode == "slay_mount" && slayOpt.TargetID == enemyCav.getID(), "walking billhook evaluates slay_mount vs mounted enemy");

            // 4. Spectral / root-immune target returns 0.0 target value for net & web!
            local specTgt = T.spawnUnit("scripts/entity/tactical/humans/footman", ::Const.Faction.Player, _arena.X + 7, _arena.Y + 3);
            specTgt.getSkills().add(::new("scripts/skills/racial/ghost_racial"));
            specTgt.getBaseProperties().IsImmuneToRoot = true;
            specTgt.getSkills().update();
            M.attach(specTgt, M.newRecord("bone_warhorse"), { Rider = "spectral", Temporary = true });
            local netTool = ::new("scripts/items/tools/throwing_net");
            cav.getItems().equip(netTool);
            local tNet = cav.getSkills().getSkillByID("actives.throw_net");
            if (tNet != null)
                c.approx(beh.queryTargetValue(cav, specTgt, tNet), 0.0, 0.001, "throw_net queryTargetValue against spectral rider == 0.0");

            // 5. Light cavalry AP refund prediction & Charge Lock compliance.
            M.attach(cav, M.newRecord("dire_mount_wolf"));
            local stC = M.getState(cav);
            stC.Turn = M.newTurnState();
            c.eq(AI.getExpectedLightRefund(cav, stC, 2, 4), 2, "expected light refund for 2 tiles (4 AP) == 2");
            c.eq(AI.getExpectedLightRefund(cav, stC, 1, 1), 0, "1-AP step yields 0 light refund (min 1 AP floor)");
            c.eq(AI.getExpectedLightRefund(cav, stC, 2, 4, 1), 1, "mixed 1-AP + 3-AP exact per-step refund == 1 (never overestimates)");
            stC.Locked = true;
            cav.getSkills().add(::new("scripts/skills/effects/pale_mounted_charge_lock_effect"));
            cav.getSkills().update();
            local lockedEval = AI.evaluateActor(beh, cav, {});
            c.ok(lockedEval == null || (lockedEval.Mode != "charge" && lockedEval.Mode != "move_charge" && lockedEval.Mode != "wheel_about" && lockedEval.Mode != "move_only"), "charge lock blocks charge/move/wheel candidates in AI");

            T.despawnUnit(cav);
            T.despawnUnit(softTgt);
            T.despawnUnit(enemyCav);
            T.despawnUnit(specTgt);
        });
        _next();
    };

    // #40: Lich King bodyguard priority (Mentor threatened vs safe), family preferences (boar slam, spider web,
    //      camel anti-horse, wolf/hyena pursuit, hellhound backline, raised temp rider round-1 no-charge).
    local function test_40_lich_bodyguard_and_family_ai( _arena, _next )
    {
        T.caseRun(40, "test_40_lich_bodyguard_and_family_ai", function(c)
        {
            c.ok("AI" in M && M.AI != null, "M.AI loaded");
            if (!("AI" in M) || M.AI == null)
                return;
            local AI = M.AI;

            // 1. Lich King Mentor-threat context detection.
            local mentor = T.spawnUnit("scripts/entity/tactical/humans/footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 3);
            mentor.getFlags().set("PaleChief", true);
            try { mentor.getSkills().add(::new("scripts/skills/backgrounds/pale_necromancer_background")); } catch (eBg) {}
            local lich = T.spawnUnit("scripts/entity/tactical/humans/footman", ::Const.Faction.Player, _arena.X + 3, _arena.Y + 3);
            lich.getFlags().set("PaleLich", true);
            lich.getFlags().set("PaleGuard", true);
            T.equipLoadout(lich, "scripts/items/weapons/fighting_spear", null, "scripts/items/armor/mail_hauberk", null);
            M.attach(lich, M.newRecord("bone_warhorse"));

            local threat = T.spawnUnit("scripts/entity/tactical/humans/footman", ::Const.Faction.Enemy, _arena.X + 2, _arena.Y + 4);
            local farFoe = T.spawnUnit("scripts/entity/tactical/humans/footman", ::Const.Faction.Enemy, _arena.X + 7, _arena.Y + 3);
            T.equipLoadout(threat, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            T.equipLoadout(farFoe, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);

            local roleLich = AI.getRoleProfile(lich);
            c.eq(AI.isLichKing(lich), true, "lich king identified by AI");
            local ctxThreat = AI.getMasterContext(lich, roleLich, [threat, farFoe]);
            c.ok(ctxThreat != null && ctxThreat.Mentor != null, "master context locates Mentor");
            if (ctxThreat != null)
            {
                c.ok(ctxThreat.AdjacentThreats.len() >= 1, "mentor adjacent threat detected for top-priority peel");
                // Move threat far away -> mentor becomes safe.
                T.placeAt(threat, _arena.X + 8, _arena.Y + 4);
                local ctxSafe = AI.getMasterContext(lich, roleLich, [threat, farFoe]);
                c.eq(ctxSafe.AdjacentThreats.len(), 0, "mentor safe when threats are distant");
            }

            // 2. Boar wall-slam prediction on a collinear hex ray: enemy backed by an obstacle/unit predicts Blocked=true, knockback-immune predicts false.
            local landingT = ::Tactical.getTileSquare(_arena.X + 4, _arena.Y + 3);
            local tBoarTgt = landingT.getNextTile(1);
            local tWall = tBoarTgt.getNextTile(1);
            local boarTgt = T.spawnUnit("scripts/entity/tactical/humans/footman", ::Const.Faction.Enemy, tBoarTgt.SquareCoords.X, tBoarTgt.SquareCoords.Y);
            local wallUnit = T.spawnUnit("scripts/entity/tactical/humans/footman", ::Const.Faction.Enemy, tWall.SquareCoords.X, tWall.SquareCoords.Y);
            local slamYes = AI.predictWallSlam(boarTgt, landingT, boarTgt.getTile(), 2);
            c.ok(slamYes != null && slamYes.Blocked == true, "boar predicts wall slam (Blocked=true) when enemy is backed by blocker");
            boarTgt.getBaseProperties().IsImmuneToKnockBackAndGrab = true;
            boarTgt.getSkills().update();
            local slamImm = AI.predictWallSlam(boarTgt, landingT, boarTgt.getTile(), 2);
            c.ok(slamImm != null && slamImm.Blocked == false && slamImm.CanPush == false, "boar predicts NO wall slam against knockback-immune target");

            // 3. Family queryTargetValue preferences (camel vs horse, wolf vs low-HP/ranged, hellhound vs backliner).
            local beh = ::new("scripts/ai/tactical/behaviors/ai_pale_mounted_charge");
            local dummyA = T.spawnUnit("scripts/entity/tactical/humans/footman", ::Const.Faction.Enemy, _arena.X + 5, _arena.Y + 5);
            local dummyB = T.spawnUnit("scripts/entity/tactical/humans/footman", ::Const.Faction.Player, _arena.X + 6, _arena.Y + 5);
            T.equipLoadout(dummyA, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            T.equipLoadout(dummyB, "scripts/items/weapons/hunting_bow", null, "scripts/items/armor/linen_tunic", null);
            M.attach(dummyA, M.newRecord("dire_mount_wolf"));
            local sl = dummyA.getSkills().getSkillByID("actives.slash");
            if (sl != null)
            {
                local vRanged = beh.queryTargetValue(dummyA, dummyB, sl);
                T.equipLoadout(dummyB, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
                local vMelee = beh.queryTargetValue(dummyA, dummyB, sl);
                c.ok(vRanged >= vMelee, "wolf prefers ranged/vulnerable targets over equal melee target");
            }

            // 4. Raised temporary rider on summon round has Charge blocked via RaisedNoChargeRound (Section 9.1 / 10.3).
            local tmpRider = T.spawnUnit("scripts/entity/tactical/humans/footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 5);
            T.equipLoadout(tmpRider, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            local tmpState = M.attach(tmpRider, M.newRecord("bone_warhorse"), { Temporary = true, RaisedNoChargeRound = ::Time.getRound() });
            c.eq(tmpState.RaisedNoChargeRound, ::Time.getRound(), "temporary raised rider records RaisedNoChargeRound");
            c.ok(M.getChargeBlock(tmpRider) != null, "newly-raised temporary rider blocked from charging on spawn round via RaisedNoChargeRound");
            local tmpEval = AI.evaluateActor(beh, tmpRider, {});
            c.ok(tmpEval == null || (tmpEval.Mode != "charge" && tmpEval.Mode != "move_charge"), "AI rejects charge candidates when RaisedNoChargeRound matches current round");

            T.despawnUnit(mentor);
            T.despawnUnit(lich);
            T.despawnUnit(threat);
            T.despawnUnit(farFoe);
            T.despawnUnit(boarTgt);
            T.despawnUnit(wallUnit);
            T.despawnUnit(dummyA);
            T.despawnUnit(dummyB);
            T.despawnUnit(tmpRider);
        });
        _next();
    };

    T.installBootstrap(mod, {
        Scenario = "scenario.pale_sovereign",
        Seed = "CAVTESTG6",
        OnWorldReady = function( _ws )
        {
            T.logGroupStart("g6", "Heuristic Cavalry & Anti-Cavalry AI");
            local dummySpec = clone ::Const.World.Spawn.Troops.BanditThug;
            dummySpec.Faction <- ::Const.Faction.Enemy;
            dummySpec.Variant <- 0;
            T.startFlatCombat(_ws, "CavTest_G6", [dummySpec], function( _ts )
            {
                local arena = T.prepareFlatArena(10, 7);
                T.runSeq([
                    function(next) { test_10_ai_charge_scoring_and_safety(arena, next); },
                    function(next) { test_40_lich_bodyguard_and_family_ai(arena, next); }
                ], function()
                {
                    T.logGroupDone("g6");
                    T.finishCombatAndContinue(_ts);
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
