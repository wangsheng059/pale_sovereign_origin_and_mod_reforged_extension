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

    // Controlled skill/queue checks. The autonomous samples use the unmodified
    // real turn bar separately; none of these fixtures enter their statistics.
    local function checkWaitWindows( arena, c )
    {
        local pf = ::BGP.Autopilot.Frontline, bar = ::Tactical.TurnSequenceBar;
        local units = [], saved = clone bar.m.CurrentEntities;
        local spawn = function(fac, x, y, weapon) {
            local u = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", fac, arena.X+x, arena.Y+y);
            units.push(u);
            T.equipLoadout(u, "scripts/items/weapons/" + weapon);
            u.getBaseProperties().Initiative = fac == ::Const.Faction.Player ? 230 : 60;
            u.getSkills().update();
            u.setActionPoints(9);
            u.setFatigue(0);
            u.setHitpoints(u.getHitpointsMax());
            u.m.IsWaitActionSpent = false;
            u.m.IsTurnDone = false;
            return u;
        };
        local failure = null;
        try {
            local heavy = spawn(::Const.Faction.Player, 2, 1, "greatsword");
            local foe = spawn(::Const.Faction.Enemy, 2, 5, "greatsword");
            local friend = spawn(::Const.Faction.Player, 5, 2, "two_handed_hammer");
            T.ensureVisible(heavy, foe.getTile());
            T.lightArena();
            local original = heavy.getBaseProperties().Initiative;
            heavy.getBaseProperties().Initiative += 80 - heavy.getInitiative();
            heavy.getSkills().update();
            c.eq(pf.projectedTurnOrder(heavy,10,true),52,"80 minus strike cost before the wait penalty");
            heavy.getBaseProperties().Initiative += 10;
            heavy.getSkills().update();
            c.eq(pf.projectedTurnOrder(heavy,10,true),60,"90 retains initiative over 55");
            heavy.getBaseProperties().Initiative += 10;
            heavy.getSkills().update();
            c.eq(pf.projectedTurnOrder(heavy,25),75,"Riposte cost affects order before recovery");
            heavy.getBaseProperties().Initiative = original;
            heavy.getSkills().update();
            bar.m.CurrentEntities.clear();
            bar.m.CurrentEntities.extend([heavy, foe, friend]);
            local info = { Enemies = [foe], Brothers = [heavy,friend] };
            friend.m.IsWaitActionSpent = true;
            local order = pf.inspectTurnBar(heavy,info);
            c.eq(order.TotalAfterMe,2,"both remaining phases visible");
            c.eq(order.EarlierAllies.len(),1,"earlier waiter acts before new waiter");
            c.eq(order.Phase1Enemies.len(),1,"approaching enemy in phase one");
            heavy.setActionPoints(7);
            local op = pf.waitForApproach(heavy,info,order,false);
            c.ok(op != null && op.Reason == "wait_next_initiative","partial AP, enemy must close, two-handed counter before next enemy turn");
            heavy.getBaseProperties().Initiative = 15;
            heavy.getSkills().update();
            c.eq(pf.waitForApproach(heavy,info,order,false),null,"slow two-hander cannot assume next initiative");
            heavy.getBaseProperties().Initiative = 230;
            heavy.getSkills().update();
            foe.setActionPoints(2);
            c.eq(pf.waitForApproach(heavy,info,order,false),null,"foe cannot close in remaining AP");
            foe.setActionPoints(9);
            T.placeAt(foe, arena.X+2, arena.Y+2);
            c.eq(pf.waitForApproach(heavy,info,pf.inspectTurnBar(heavy,info),false),null,"standing strike must not defer to approach");
            local blade = spawn(::Const.Faction.Player,3,2,"arming_sword");
            blade.setActionPoints(1);
            bar.m.CurrentEntities.clear();
            bar.m.CurrentEntities.push(blade);
            c.ok(pf.idleOnePointWait(blade),"a one-point wait cannot pay for an ordinary step");
            c.eq(pf.waitForSecondWindStrike(blade,info),null,"no assumed AP without perk");
            local helper = spawn(::Const.Faction.Player,6,3,"arming_sword");
            helper.getSkills().add(::new("scripts/skills/actives/bgp_necro_infusion_skill"));
            bar.m.CurrentEntities.push(helper);
            c.ok(pf.idleOnePointWait(blade),"living ally cannot be infused");
            blade.getFlags().set("undead",true);
            c.ok(!pf.idleOnePointWait(blade),"queued caster can give an undead ally AP");
            helper.m.IsTurnDone = true;
            c.ok(pf.idleOnePointWait(blade),"finished caster cannot help before reactivation");
            bar.m.CurrentEntities.pop();
            blade.getFlags().remove("undead");
            T.givePerk(blade,"scripts/skills/perks/perk_rf_second_wind");
            blade.getSkills().update();
            c.ok(!pf.idleOnePointWait(blade),"preserve the real Second Wind wait");
            local swing = pf.waitForSecondWindStrike(blade,info);
            c.ok(swing != null && swing.Reason=="wait_second_wind_strike","four points enable a real adjacent strike");
            local slash = blade.getSkills().getSkillByID("actives.slash");
            c.eq(blade.getActionPoints(),1,"the forecast never grants AP");
            c.ok(!slash.isUsableOn(foe.getTile(),blade.getTile()),"still cannot strike at one AP");
            bar.m.CurrentEntities.push(foe);
            c.eq(pf.waitForSecondWindStrike(blade,info),null,"no last-slot claim while foe is pending");
            bar.m.CurrentEntities.pop();
            blade.setActionPoints(4);
            c.ok(slash.isUsableOn(foe.getTile(),blade.getTile()),"actual target allowed at four AP");
            c.eq(pf.waitForSecondWindStrike(blade,info),null,"no wait when the strike is already payable");
            local decisive = T.givePerk(heavy, "scripts/skills/perks/perk_rf_decisive");
            decisive = heavy.getSkills().getSkillByID("perk.rf_decisive");
            decisive.setStacks(2);
            c.ok(pf.losesWaitWindow(heavy), "preserve active Decisive");
            T.givePerk(heavy, "scripts/skills/perks/perk_rf_second_wind");
            heavy.setActionPoints(1);
            heavy.setFatigue(19);
            heavy.getBaseProperties().InitiativeForTurnOrderAdditional += 40;
            heavy.getSkills().update();
            bar.m.CurrentEntities.clear();
            bar.m.CurrentEntities.push(heavy);
            c.ok(pf.canMeaningfullyWait(heavy), "last slot can use Second Wind");
            c.approx(heavy.getCurrentProperties().InitiativeAfterWaitMult,0.75,0.001,"normal wait multiplier");
            heavy.wait();
            c.eq(heavy.getActionPoints(),4,"Wait restores AP to four");
            c.eq(heavy.getFatigue(),19,"Wait does not refresh fatigue");
            c.eq(heavy.getTurnOrderInitiative(), ((heavy.getInitiative()
                + heavy.getCurrentProperties().InitiativeForTurnOrderAdditional) * 0.75).tointeger(),
                "Wait applies to the complete order value");
            c.eq(decisive.m.Stacks,0,"Wait consumes Decisive");
            c.eq(pf.projectedTurnOrder(heavy,0,true),heavy.getTurnOrderInitiative(),"no second wait multiplier");
            local projected = pf.projectedTurnOrder(heavy,10);
            heavy.setFatigue(heavy.getFatigue()+10);
            heavy.getSkills().update();
            c.eq(projected,heavy.getTurnOrderInitiative(),"extra fatigue is charged before multiplying the entire order");
            c.ok(heavy.isWaitActionSpent() && !pf.canMeaningfullyWait(heavy), "no double wait");
            T.givePerk(friend,"scripts/skills/perks/perk_relentless");
            c.approx(friend.getCurrentProperties().InitiativeAfterWaitMult,1.0,0.001,"Relentless exempts waiting penalty");
            local bow = spawn(::Const.Faction.Player, 7, 2, "heavy_crossbow");
            bow.getItems().equip(::new("scripts/items/ammo/quiver_of_bolts"));
            bow.getMainhandItem().setLoaded(false);
            local reload = ::new("scripts/skills/actives/reload_bolt");
            reload.setItem(bow.getMainhandItem());
            bow.getSkills().add(reload);
            bow.getSkills().update();
            c.ok(pf.losesWaitWindow(bow),"prefer legal reload before waiting");

            // The live reference in getKnownOpponents survives a prior sighting.
            // Control only visibility, leaving the placed actors and factions real.
            local listFor = function(other) {
                local ag = { getKnownOpponents = function() { return [{ Actor = other }]; } };
                return { getAgent = function() { return ag; } };
            };
            local enemyList = listFor(foe), ourList = listFor(heavy);
            local discovered = foe.isDiscovered, hidden = foe.isHiddenToPlayer, tile = foe.getTile;
            local conceal = true, reads = 0, fogCell = false;
            foe.isDiscovered <- @() true;
            foe.isHiddenToPlayer <- function() { return conceal; };
            foe.getTile <- function() {
                ++reads;
                if (fogCell) return { IsVisibleForPlayer = false };
                return tile.call(this);
            };
            local visionError = null;
            try {
                c.eq(M.AI.collectKnownEnemies(enemyList,heavy,[]).len(),0,"do not plan a wait around a concealed former contact");
                c.ok(!M.AI.mayTrackCurrentOpponent({ getFaction = @() ::Const.Faction.PlayerAnimals },foe),"player pets use public contacts");
                c.eq(reads,0,"no current position read for a concealed enemy");
                conceal = false;
                fogCell = true;
                c.eq(M.AI.collectKnownEnemies(enemyList,heavy,[]).len(),0,"a fogged tile is not a public contact");
                fogCell = false;
                c.eq(M.AI.collectKnownEnemies(enemyList,heavy,[]).len(),1,"reacquire a visible opponent");
                c.eq(M.AI.collectKnownEnemies(enemyList,heavy,[foe]).len(),1,"keep one visible contact");
            } catch (err) { visionError = err; }
            foe.getTile = tile;
            foe.isHiddenToPlayer = hidden;
            foe.isDiscovered = discovered;
            if (visionError != null) throw visionError;
            local oldHidden = heavy.isHiddenToPlayer;
            heavy.isHiddenToPlayer <- @() true;
            try { c.eq(M.AI.collectKnownEnemies(ourList,foe,[]).len(),1,"hostile profiles retain concealed player actors"); }
            catch (err) { visionError = err; }
            heavy.isHiddenToPlayer = oldHidden;
            if (visionError != null) throw visionError;
        } catch (err) { failure = err; }
        bar.m.CurrentEntities.clear();
        bar.m.CurrentEntities.extend(saved);
        foreach (u in units) T.despawnUnit(u);
        if (failure != null) throw failure;
    }

    // Turn-level tactics (mounts_ai_tactics.nut): staging, no walk-back after Wheel About, unhorse, spearwall vs chargers,
    // decisive arbitration, and the bleed effect's getDamage() that vanilla ai_defend_riposte calls.
    local function checkRiderTactics( _arena, c )
    {
        local AI = M.AI, X = _arena.X, Y = _arena.Y, footman = "scripts/entity/tactical/humans/noble_footman";
        local prepare = function( _unit )
        {
            _unit.setActionPoints(9);
            _unit.setFatigue(0);
            _unit.getSkills().update();
            local agent = _unit.getAIAgent();
            AI.ensureAgentBehavior(agent, true);
            try { agent.onTurnStarted(); } catch (e) {}
            return agent.getBehavior(::Const.AI.Behavior.ID.PaleMountedCharge);
        };
        local rider = T.spawnUnit(footman, ::Const.Faction.Enemy, X, Y + 3);
        local foe = T.spawnUnit(footman, ::Const.Faction.Player, X + 11, Y + 3);   // a knight horse walks 2 tiles and still charges 6
        T.equipLoadout(rider, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/mail_hauberk", null);
        T.equipLoadout(foe, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/mail_hauberk", null);
        rider.getBaseProperties().Stamina = 160;
        M.attach(rider, M.newRecord("knight_warhorse", { SkipTraits = true }));
        local beh = prepare(rider);
        T.ensureVisible(rider, foe.getTile());

        // Out of charge reach: hold for the charge instead of walking into contact.
        local far = AI.evaluateActor(beh, rider, {});
        c.ok(AI.LastDecisions[rider.getID()].Hold, "charge-ready rider holds instead of walking into contact");
        c.ok(far == null || far.Mode == "wait" || far.Mode == "move_only", "out of reach -> wait or stage, got " + (far == null ? "null" : far.Mode));

        // In reach: charge now, or wait first while enemies still have to move.
        // (The arena terrain is random: take the first spot with a real charge lane.)
        foreach (spot in [[4, 3], [3, 3], [4, 4], [4, 2], [3, 4], [3, 2], [4, 5], [4, 1]])
        {
            T.placeAt(foe, X + spot[0], Y + spot[1]);
            if (M.planCharge(rider, foe.getTile()).len() > 0)
                break;
        }
        T.ensureVisible(rider, foe.getTile());
        local near = AI.evaluateActor(beh, rider, {});
        c.ok(near != null && (near.Mode == "charge" || near.Mode == "move_charge" || near.Mode == "wait"), "in reach -> charge (or wait for it), got " + (near == null ? "null" : near.Mode));

        // Wheeled this turn: Hold forbids walking back.
        M.getState(rider).Turn.Wheeled = true;
        AI.evaluateActor(beh, rider, {});
        c.ok(AI.LastDecisions[rider.getID()].Hold, "rider that wheeled out never walks back in the same turn");
        M.getState(rider).Turn.Wheeled = false;

        // Lethality is a probability: on-hit damage vs hitpoints, then multiplied by hit chance once.
        local plans = M.planCharge(rider, foe.getTile());
        c.ok(plans.len() > 0, "charge plan available at 4 tiles");
        if (plans.len() > 0)
        {
            local out = AI.estimateChargeOutcome(rider, M.getState(rider), plans[0]);
            c.ok(out.LethalChance >= 0.0 && out.LethalChance <= out.WeaponHitProb + 0.001, "LethalChance never exceeds hit chance");
            foe.setHitpoints(1);
            c.approx(AI.estimateChargeOutcome(rider, M.getState(rider), plans[0]).LethalChance, 1.0, 0.001, "guaranteed ram kill -> LethalChance 1.0");
        }

        // Unhorse: a walker with a grab skill throws off a rider below the pull threshold, and ignores a healthy mount.
        local hooker = T.spawnUnit(footman, ::Const.Faction.Player, X + 2, Y + 3);
        T.equipLoadout(hooker, "scripts/items/weapons/hooked_blade", null, "scripts/items/armor/mail_hauberk", null);
        T.placeAt(foe, X + 8, Y + 5);
        T.ensureVisible(hooker, rider.getTile());
        local agent = ::new("scripts/ai/tactical/agents/military_melee_agent");
        AI.ensureAgentBehavior(agent, false);
        agent.finalizeBehaviors();
        agent.setActor(hooker);
        hooker.setAIAgent(agent);
        local walkerBeh = prepare(hooker), role = AI.getRoleProfile(hooker), diag = { CandidatesCount = 0, RejectedReasons = [] };
        local record = M.getState(rider).Record, context = AI.getMasterContext(hooker, role, [rider]);
        c.ok(AI.findBestUnhorseOption(walkerBeh, hooker, role, context, null, [rider], {}, diag) == null, "healthy mount -> no unhorse attempt");
        record.Dur = 5;
        local unhorse = AI.findBestUnhorseOption(walkerBeh, hooker, role, context, null, [rider], {}, diag);
        c.ok(unhorse != null && unhorse.Mode == "unhorse" && unhorse.TargetID == rider.getID(), "mount below pull threshold -> unhorse");
        record.Dur = record.DurMax;

        // Spearwall: a spearman braces when a ready charger can reach him, and not when it is on cooldown.
        T.equipLoadout(hooker, "scripts/items/weapons/fighting_spear", null, "scripts/items/armor/mail_hauberk", null);
        T.placeAt(hooker, X + 4, Y + 3);
        prepare(hooker);
        AI.openCache(walkerBeh, hooker, [rider]);
        local wall = AI.findBestSpearwallOption(walkerBeh, hooker, AI.getRoleProfile(hooker), context, null, [rider], {}, diag);
        AI.closeCache();
        M.getState(rider).ChargeRound = ::Time.getRound();
        AI.openCache(walkerBeh, hooker, [rider]);
        local noWall = AI.findBestSpearwallOption(walkerBeh, hooker, AI.getRoleProfile(hooker), context, null, [rider], {}, diag);
        AI.closeCache();
        c.ok(wall != null && wall.Mode == "spearwall", "ready charger in reach -> spearwall");
        c.ok(noWall == null, "charger on cooldown -> no spearwall");

        c.ok(!("shouldQueryPlanB" in ::BGP.Autopilot.Frontline), "local combat has no service gate");

        // Every damage-over-time effect must expose getDamage(): vanilla ai_defend_riposte calls it and hangs the battle otherwise.
        hooker.getSkills().add(::new("scripts/skills/effects/pale_mounted_bleed_effect"));
        local dots = 0;
        foreach (skill in hooker.getSkills().m.Skills)
            if (skill.isType(::Const.SkillType.DamageOverTime))
            {
                ++dots;
                c.ok(skill.getDamage() > 0, skill.getID() + " exposes getDamage()");
            }
        c.ok(dots > 0, "bleed effect attached");
        T.despawnUnit(rider);
        T.despawnUnit(foe);
        T.despawnUnit(hooker);
    };

    // Whole-turn planner (mounts_ai_turn.nut) and the formation exemption for rider pets.
    local function checkTurnPlanner( _arena, c )
    {
        local AI = M.AI, X = _arena.X, Y = _arena.Y, footman = "scripts/entity/tactical/humans/noble_footman", units = [], diag = { CandidatesCount = 0, RejectedReasons = [] };
        local spawn = function( _faction, _x, _y, _main )
        {
            local unit = T.spawnUnit(footman, _faction, X + _x, Y + _y);
            T.equipLoadout(unit, "scripts/items/weapons/" + _main, null, "scripts/items/armor/mail_hauberk", null);
            units.push(unit);
            return unit;
        };
        local prepare = function( _unit )
        {
            _unit.setActionPoints(_unit.getActionPointsMax());
            _unit.setFatigue(0);
            _unit.getSkills().update();
            local agent = _unit.getAIAgent();
            AI.ensureAgentBehavior(agent, true);
            try { agent.onTurnStarted(); } catch (e) {}
            return agent.getBehavior(::Const.AI.Behavior.ID.PaleMountedCharge);
        };
        local foe = spawn(::Const.Faction.Player, 4, 3, "greatsword"), rider = spawn(::Const.Faction.Enemy, 3, 3, "greataxe");
        for (local i = 0; i < 6; ++i)
            if (foe.getTile().hasNextTile(i) && foe.getTile().getNextTile(i).IsEmpty)
            {
                ::Tactical.getNavigator().teleport(rider, foe.getTile().getNextTile(i), null, null, false, 0.0);
                break;
            }
        foe.getBaseProperties().Hitpoints = 300;
        foe.getSkills().update();
        foe.setHitpoints(300);
        M.attach(rider, M.newRecord("necroserpent", { SkipTraits = true }));
        T.givePerk(rider, "scripts/skills/perks/perk_pale_mounted_combat");
        rider.getBaseProperties().MeleeSkill = 90;
        local beh = prepare(rider), state = M.getState(rider);
        T.ensureVisible(rider, foe.getTile());
        local decide = function( _ap )
        {
            rider.setActionPoints(_ap);
            local role = AI.getRoleProfile(rider);
            AI.openCache(beh, rider, [foe]);
            local ret = AI.chooseOption(beh, rider, role, [foe], {});
            AI.closeCache();
            return ret;
        };
        c.eq(rider.getTile().getDistanceTo(foe.getTile()), 1, "serpent rider stands next to his target");
        local full = decide(9), rest = decide(3);
        c.ok(full != null && full.Mode == "strike", "9 AP with a two-hander -> swing first, got " + (full == null ? "null" : full.Mode));
        c.ok(rest != null && (rest.Mode == "mount_bite" || rest.Mode == "wheel_about"), "3 AP left -> bite or wheel instead of idling, got " + (rest == null ? "null" : rest.Mode));
        AI.openCache(beh, rider, [foe]);
        local role = AI.getRoleProfile(rider), foes = AI.profileFoes(beh, rider, role), here = AI.getRiderHarm(rider, foes, rider.getTile());
        AI.closeCache();
        c.ok(here > 0.0, "expected harm next to a foe is positive (" + here + ")");
        state.WheelUntil = ::Time.getRound() + 1;
        AI.openCache(beh, rider, [foe]);
        AI.cacheFor(rider).WheelTiles <- [rider.getTile()];
        c.ok(AI.findWheel(beh, rider, role, null, null) == null, "unspent Wheel About bonus -> planner never wheels again");
        AI.closeCache();
        state.WheelUntil = null;

        // Plan A riders only: no Wheel About without a charge next turn, and an earlier swap from the Lance to the sword. Enemies keep the old rules.
        local isAuto = AI.isUnderAutopilot, fatigue = state.MountFat, dur = state.Record.Dur, idle = { Ready = false }, ready = { Ready = true };
        state.Record.Dur = state.Record.DurMax;
        rider.setHitpoints(rider.getHitpointsMax());
        rider.getItems().unequip(rider.getMainhandItem());
        rider.getItems().equip(::new("scripts/items/weapons/pale_heavy_lance"));
        rider.getMainhandItem().setCondition(rider.getMainhandItem().getConditionMax());
        rider.getItems().addToBag(::new("scripts/items/weapons/arming_sword"));
        rider.getSkills().update();
        rider.setActionPoints(4);
        state.MountFat = state.MountFatMax;
        role = AI.getRoleProfile(rider);
        foreach (auto in [false, true])
        {
            AI.isUnderAutopilot = auto ? function( _actor ) { return true; } : function( _actor ) { return false; };
            local who = auto ? "Plan A rider" : "enemy rider";
            c.eq(AI.isWheelWasted(rider, state, idle), auto, who + ", no charge next turn, not in danger");
            c.eq(AI.isWheelWasted(rider, state, ready), false, who + ", charge ready next turn");
            AI.LanceSwitchRound = {};
            c.eq(AI.evaluateLanceSwitch(beh, rider, role, [foe], {}) != null, auto, who + " stuck in melee with 4 AP swaps the Lance for the sword");
            rider.setHitpoints(::Math.max(1, (rider.getHitpointsMax() * 0.3).tointeger()));
            c.eq(AI.isWheelWasted(rider, state, idle), false, who + ", badly hurt -> may still get out");
            rider.setHitpoints(rider.getHitpointsMax());
        }
        AI.isUnderAutopilot = isAuto;
        AI.LanceSwitchRound = {};
        state.MountFat = fatigue;
        state.Record.Dur = dur;

        // Rider pets that march with the formation may wait and stage beside it, never far from it.
        local pet = spawn(::Const.Faction.PlayerAnimals, 1, 2, "arming_sword");
        spawn(::Const.Faction.Player, 0, 3, "arming_sword");
        spawn(::Const.Faction.Player, 0, 1, "arming_sword");
        pet.getFlags().set("PaleFormationSummon", true);
        M.attach(pet, M.newRecord("bone_warhorse", { SkipTraits = true }));
        prepare(pet);
        if ("isFormationUndead" in ::PaleSovereign && ::PaleSovereign.isFormationUndead(pet))
        {
            local near = pet.getTile(), far = ::Tactical.getTileSquare(X + 11, Y + 6);
            c.ok(AI.mayOverrideFormation(pet, { Mode = "wait", Priority = "normal", Landing = null }), "formation rider pet may wait for its charge");
            c.ok(AI.mayOverrideFormation(pet, { Mode = "charge", Priority = "normal", Landing = near }), "charge landing beside the squad is allowed");
            c.ok(!AI.mayOverrideFormation(pet, { Mode = "charge", Priority = "normal", Landing = far }), "charge far from the squad is not");
            c.ok(!AI.mayOverrideFormation(pet, { Mode = "strike", Priority = "normal", Landing = null }), "other actions stay with the formation");
        }
        foreach (unit in units)
            T.despawnUnit(unit);
        units.clear();

        // Two equal targets at the same reach: charge the one that stands alone, not the one with fresh friends around the landing.
        local charger = spawn(::Const.Faction.Enemy, 1, 4, "arming_sword"), alone = spawn(::Const.Faction.Player, 5, 1, "arming_sword"), backed = spawn(::Const.Faction.Player, 5, 7, "arming_sword"), foes2 = [alone, backed];
        foreach (spot in [[4, 8], [6, 7], [5, 8]])
            foes2.push(spawn(::Const.Faction.Player, spot[0], spot[1], "arming_sword"));
        M.attach(charger, M.newRecord("warhorse", { SkipTraits = true }));
        local mind = prepare(charger);
        foreach (foe2 in foes2)
            T.ensureVisible(charger, foe2.getTile());
        AI.openCache(mind, charger, foes2);
        local pick = AI.findBestChargeOption(mind, charger, AI.getRoleProfile(charger), AI.getMasterContext(charger, AI.getRoleProfile(charger), foes2), null, foes2, {}, diag);
        local lone = AI.getRiderHarm(charger, AI.profileFoes(mind, charger, AI.getRoleProfile(charger)), alone.getTile()), crowd = AI.getRiderHarm(charger, AI.profileFoes(mind, charger, AI.getRoleProfile(charger)), backed.getTile());
        AI.closeCache();
        c.ok(crowd > lone, "a landing among fresh foes is expected to hurt more (" + crowd + " > " + lone + ")");
        c.ok(pick != null && pick.TargetID == alone.getID(), "charge picks the isolated target, got " + (pick == null ? "null" : pick.TargetID == backed.getID() ? "the backed one" : pick.Mode));
        foreach (unit in units)
            T.despawnUnit(unit);
    };

    // Crusader rider skills (mounts_ai_crusader.nut), wheel-loop guard, shoot-then-retreat archers, Plan A hooks (mounts_ai_autopilot.nut).
    local function checkCrusaderAndAutopilot( _arena, c )
    {
        local AI = M.AI, X = _arena.X, Y = _arena.Y, footman = "scripts/entity/tactical/humans/noble_footman", units = [];
        local spawn = function( _script, _faction, _x, _y, _main, _armor = "mail_hauberk" )
        {
            local unit = T.spawnUnit(_script, _faction, X + _x, Y + _y);
            T.equipLoadout(unit, "scripts/items/weapons/" + _main, null, "scripts/items/armor/" + _armor, null);
            units.push(unit);
            return unit;
        };
        local prepare = function( _unit )
        {
            _unit.setActionPoints(_unit.getActionPointsMax());
            _unit.setFatigue(0);
            _unit.getSkills().update();
            local agent = _unit.getAIAgent();
            AI.ensureAgentBehavior(agent, true);
            try { agent.onTurnStarted(); } catch (e) {}
            return agent.getBehavior(::Const.AI.Behavior.ID.PaleMountedCharge);
        };
        local rite = function( _beh, _unit, _foes )
        {
            local role = AI.getRoleProfile(_unit), diag = { CandidatesCount = 0, RejectedReasons = [] };
            AI.openCache(_beh, _unit, _foes);
            local ret = AI.findBestCrusaderOption(_beh, _unit, role, AI.estimateNormalBaseline(_beh, _unit, role, _foes), _foes, {}, diag);
            AI.closeCache();
            return ret;
        };

        // Holy Smite: two swings affordable -> strike first to build Wrath; only 4 AP left -> smite.
        local knight = spawn("scripts/entity/tactical/humans/pale_crusader_paladin_exemplar", ::Const.Faction.Enemy, 3, 3, "arming_sword");
        local foe = spawn(footman, ::Const.Faction.Player, 4, 3, "arming_sword");
        foreach (spot in [[4, 3], [2, 3], [3, 4], [3, 2]])
        {
            T.placeAt(foe, X + spot[0], Y + spot[1]);
            if (foe.getTile().getDistanceTo(knight.getTile()) == 1)
                break;
        }
        foe.getBaseProperties().Hitpoints = 300;
        foe.getSkills().update();
        foe.setHitpoints(300);
        M.attach(knight, M.newRecord("sanctum_warhorse", { SkipTraits = true }));
        c.eq(AI.getRoleProfile(knight).IsCrusader, true, "exemplar rider is recognised as a crusader");
        local beh = prepare(knight);
        T.ensureVisible(knight, foe.getTile());
        knight.getSkills().getSkillByID("effects.pale_crusader_wrath").m.Stacks = 2;
        local both = rite(beh, knight, [foe]);
        c.ok(both == null || both.SkillID != AI.Crusader.SmiteID, "two swings affordable -> normal strike before Holy Smite");
        knight.setActionPoints(4);
        local single = rite(beh, knight, [foe]);
        c.ok(single != null && single.SkillID == AI.Crusader.SmiteID, "4 AP left with 2 Wrath -> Holy Smite, got " + (single == null ? "null" : single.SkillID));
        knight.getSkills().getSkillByID("effects.pale_crusader_wrath").m.Stacks = 1;
        c.eq(AI.getSmiteFollowUp(knight, 4, 60), 28, "charge can chain into Holy Smite with 1 Wrath");
        c.eq(AI.getSmiteFollowUp(knight, 3, 60), 0, "3 AP left -> no Holy Smite follow-up");

        // Inspiration goes to an ally who can use it, never to one with no enemy in reach.
        local ally = spawn(footman, ::Const.Faction.Enemy, 2, 4, "greatsword");
        prepare(ally);
        AI.openCache(beh, knight, [foe]);
        local useful = AI.getInspirationValue(ally);
        AI.closeCache();
        AI.openCache(beh, knight, []);
        AI.Cache.Enemies = [];   // openCache adds every enemy the squad already knows about
        local useless = AI.getInspirationValue(ally);
        AI.closeCache();
        c.ok(useful > 0.3, "Inspiration is worth casting on a two-hander about to fight (" + useful + ")");
        c.eq(useless, 0.0, "Inspiration is worthless without enemies in reach");

        // Undying frenzy: all in, no waiting, no fatigue price, no Wheel About.
        c.ok(!AI.isAllIn(knight), "normal rider is not all-in");
        knight.getSkills().add(::new("scripts/skills/effects/pale_crusader_undying_frenzy_effect"));
        c.ok(AI.isAllIn(knight) && AI.getFatiguePrice(knight, 40) == 0.0, "undying frenzy -> all-in, fatigue is free");
        knight.getSkills().removeByID("effects.pale_crusader_undying_frenzy");

        // Wheel loop guard: the Wheel About bonus must be spent before wheeling again.
        local state = M.getState(knight), wheel = ::new("scripts/skills/actives/pale_wheel_about");
        state.WheelUntil = ::Time.getRound() + 1;
        AI.openCache(beh, knight, [foe]);
        c.ok(AI.scoreMeleeWheel(beh, knight, AI.getRoleProfile(knight), null, wheel, [knight.getTile()]) == null, "unspent Wheel About bonus -> no second Wheel About");
        AI.closeCache();
        state.WheelUntil = null;

        // Wolf bite: never swaps out a harder weapon swing, but fills leftover AP.
        local biter = spawn(footman, ::Const.Faction.Enemy, 1, 4, "arming_sword", "linen_tunic");
        T.givePerk(biter, "scripts/skills/perks/perk_pale_mounted_combat");
        for (local i = 0; i < 6; ++i)
        {
            if (!foe.getTile().hasNextTile(i) || !foe.getTile().getNextTile(i).IsEmpty)
                continue;
            ::Tactical.getNavigator().teleport(biter, foe.getTile().getNextTile(i), null, null, false, 0.0);
            break;
        }
        M.attach(biter, M.newRecord("dire_mount_wolf", { SkipTraits = true }));
        biter.getMainhandItem().m.RegularDamage = 150;
        biter.getMainhandItem().m.RegularDamageMax = 150;
        local jaws = prepare(biter), chance = { CandidatesCount = 0, RejectedReasons = [] };
        T.ensureVisible(biter, foe.getTile());
        local bite = function( _ap )
        {
            biter.setActionPoints(_ap);
            local profile = AI.getRoleProfile(biter);
            AI.openCache(jaws, biter, [foe]);
            local ret = AI.findBestMountBiteOption(jaws, biter, profile, AI.getMasterContext(biter, profile, [foe]), AI.estimateNormalBaseline(jaws, biter, profile, [foe]), [foe], {}, chance);
            AI.closeCache();
            return ret;
        };
        c.eq(biter.getTile().getDistanceTo(foe.getTile()), 1, "wolf rider stands next to his target");
        c.ok(bite(4) == null, "4 AP: the stronger weapon swing beats the bite");
        c.ok(bite(3) != null, "3 AP: the bite fills AP the weapon cannot use");

        // Mounted archer: has a shot from where he stands -> no moving first; after the shot he backs off from pursuers.
        local archer = spawn(footman, ::Const.Faction.Player, 1, 1, "war_bow", "linen_tunic"), hunter = spawn(footman, ::Const.Faction.Enemy, 4, 1, "arming_sword");
        T.givePerk(archer, "scripts/skills/perks/perk_pale_mounted_archery");
        archer.getBaseProperties().RangedSkill = 90;
        archer.getItems().equip(::new("scripts/items/ammo/quiver_of_arrows"));
        M.attach(archer, M.newRecord("warhorse", { SkipTraits = true }));
        local bow = prepare(archer), role = AI.getRoleProfile(archer), diag = { CandidatesCount = 0, RejectedReasons = [] };
        T.ensureVisible(archer, hunter.getTile());
        M.getState(archer).Turn.StartTile = archer.getTile();
        local context = AI.getMasterContext(archer, role, [hunter]), baseline = AI.estimateNormalBaseline(bow, archer, role, [hunter]);
        c.ok(baseline.BestSkill != null && baseline.BestSkill.isRanged(), "mounted archer has a standing shot");
        AI.openCache(bow, archer, [hunter]);
        local kite = AI.findBestPositioningOption(bow, archer, role, context, baseline, [hunter], {}, diag);
        AI.closeCache();
        c.ok(kite == null, "standing shot available -> shoot before moving");
        AI.openCache(bow, archer, [hunter]);
        local shot = AI.findArcherShot(bow, archer, role, baseline, [hunter], {}, diag);
        AI.closeCache();
        c.ok(shot != null && shot.SkillID == "actives.quick_shot", "pursuer closing in -> quick shot that leaves AP to back off, got " + (shot == null ? "null" : shot.SkillID));
        M.getState(archer).Turn.ShotUsed = true;
        archer.setActionPoints(3);   // not enough for another shot
        AI.openCache(bow, archer, [hunter]);
        local foes = AI.profileFoes(bow, archer, role), danger = AI.getArcherHarm(archer, foes, archer.getTile()), retreat = AI.findArcherRetreat(bow, archer, role, context, baseline, [hunter], {}, diag);
        c.ok(retreat != null && AI.getArcherHarm(archer, foes, retreat.StepTile) < danger - 4.0, "after the shot he steps out of the pursuer's reach (" + danger + ")");
        AI.closeCache();
        M.getState(archer).Turn.ShotUsed = false;

        // Spearmen brace against lancers, never against horse archers.
        c.ok(!AI.isChargeCapable(archer) && AI.isChargeCapable(knight), "a bow rider is no charge threat, a sword rider is");
        local spearman = spawn(footman, ::Const.Faction.Enemy, 5, 6, "fighting_spear"), shield = prepare(spearman);
        archer.getBaseProperties().Initiative = 300;   // acts before the spearman's next turn
        archer.getSkills().update();
        local brace = function( _foe, _x, _alone = true )
        {
            T.placeAt(_foe, X + _x, Y + 6);
            T.ensureVisible(spearman, _foe.getTile());
            local profile = AI.getRoleProfile(spearman);
            AI.openCache(shield, spearman, [_foe]);
            if (_alone)
                AI.Cache.Enemies = [_foe];
            local ret = AI.findBestSpearwallOption(shield, spearman, profile, AI.getMasterContext(spearman, profile, [_foe]), null, [_foe], {}, { CandidatesCount = 0, RejectedReasons = [] });
            AI.closeCache();
            return ret;
        };
        c.ok(brace(archer, 9) == null, "no spearwall against a mounted archer");
        archer.getItems().unequip(archer.getMainhandItem());
        archer.getItems().equip(::new("scripts/items/weapons/arming_sword"));
        archer.getSkills().update();
        local fresh = brace(archer, 9);
        c.ok(fresh != null, "the same rider with a sword is worth bracing for");
        c.ok(brace(archer, 9, false) == null, "allies already fighting within reach -> join them instead of bracing");
        c.ok(brace(archer, 7) == null, "a rider he can reach and stab this turn -> close in instead of bracing");
        // Behind his own polearm the wall covers nobody: he steps up in front first. Beside it he is in the front rank already.
        local pike = spawn(footman, ::Const.Faction.Enemy, 6, 6, "pike"), ahead = null;
        prepare(spearman);
        c.ok(brace(archer, 9) == null, "a comrade stands between him and the rider -> no spearwall behind his back");
        AI.openCache(shield, spearman, [archer]);
        AI.Cache.Enemies = [archer];
        ahead = AI.findWallStep(shield, spearman, AI.getRoleProfile(spearman), null, [archer], {}, { CandidatesCount = 0, RejectedReasons = [] });
        c.ok(ahead != null && ahead.StepTile.getDistanceTo(archer.getTile()) <= pike.getTile().getDistanceTo(archer.getTile()), "he walks up to the front rank instead");
        c.ok(ahead != null && spearman.getActionPoints() - ahead.PaidAP >= spearman.getSkills().getSkillByID("actives.spearwall").getActionPointCost(), "and keeps the action points for the wall");
        c.ok(ahead != null && AI.isWallUseful(spearman, ahead.StepTile, archer, AI.collectAllies(spearman)), "where the wall does stop the rider");
        AI.closeCache();
        T.placeAt(pike, X + 5, Y + 7);
        c.ok(brace(archer, 9) != null, "a comrade at his side is no reason to hold back");
        // An archer behind him counts for less than a polearm out in front.
        local bowman = spawn(footman, ::Const.Faction.Enemy, 4, 6, "hunting_bow");
        T.placeAt(pike, X + 6, Y + 8);
        prepare(spearman);
        c.ok(brace(archer, 9) == null, "he does not stay with the archer while the polearm stands alone");
        AI.openCache(shield, spearman, [archer]);
        AI.Cache.Enemies = [archer];
        ahead = AI.findWallStep(shield, spearman, AI.getRoleProfile(spearman), null, [archer], {}, { CandidatesCount = 0, RejectedReasons = [] });
        AI.closeCache();
        c.ok(ahead != null && ahead.StepTile.getDistanceTo(pike.getTile()) == 1, "he goes to the polearm's side");
        // Too far to brace this turn as well: he still walks up to the polearm and stays there.
        T.placeAt(pike, X + 8, Y + 9);
        T.placeAt(archer, X + 10, Y + 6);
        AI.openCache(shield, spearman, [archer]);
        AI.Cache.Enemies = [archer];
        ahead = AI.findWallStep(shield, spearman, AI.getRoleProfile(spearman), null, [archer], {}, { CandidatesCount = 0, RejectedReasons = [] });
        AI.closeCache();
        c.ok(ahead != null && ahead.StepTile.getDistanceTo(pike.getTile()) <= 2 && ahead.PaidAP > 5, "he follows a polearm that ran ahead even when no action points are left for the wall");
        local post = shield.getAgent().getBehavior(::Const.AI.Behavior.ID.EngageMelee);
        M.Battle.WallPosts[spearman.getID()] <- ::Time.getRound();
        post.m.Score = 100;
        c.ok(post.evaluate(spearman) && post.m.Score == 0, "and does not run past him afterwards");
        delete M.Battle.WallPosts[spearman.getID()];
        T.placeAt(pike, X + 13, Y + 13);
        c.ok(brace(archer, 9) != null, "with only the archer around he still braces for him");
        T.despawnUnit(bowman);
        T.despawnUnit(pike);
        // A rider with a two-tile weapon next to the wall's edge never has to walk into it.
        T.placeAt(archer, X + 7, Y + 6);
        c.ok(AI.isWallUseful(spearman, spearman.getTile(), archer, []), "a sword rider two tiles away still has to come closer");
        archer.getItems().unequip(archer.getMainhandItem());
        archer.getItems().equip(::new("scripts/items/weapons/pale_war_lance"));
        archer.getSkills().update();
        c.ok(AI.getStandingReach(archer) == 2 && !AI.isWallUseful(spearman, spearman.getTile(), archer, []), "a lancer two tiles away stabs over it");
        archer.getItems().unequip(archer.getMainhandItem());
        archer.getItems().equip(::new("scripts/items/weapons/arming_sword"));
        archer.getSkills().update();
        // A raised wall only stabs those who walk into it, so its owner stays put.
        local walk = shield.getAgent().getBehavior(::Const.AI.Behavior.ID.EngageMelee);
        spearman.getSkills().add(::new("scripts/skills/effects/spearwall_effect"));
        walk.m.Score = 100;
        c.ok(walk.evaluate(spearman) && walk.m.Score == 0, "a spearman with his wall up does not walk into contact");
        spearman.getSkills().removeByID("effects.spearwall");
        M.Battle.IdleWalls[spearman.getID()] <- { Round = ::Time.getRound() - 1, Count = 2 };
        local stale = brace(archer, 9);
        c.ok(fresh != null && stale != null && stale.Score < fresh.Score, "two idle spearwalls in a row make the next one less attractive");
        delete M.Battle.IdleWalls[spearman.getID()];

        // Plan A: infantry-only formation moves never apply to riders; foot brothers see the charge range of enemy riders.
        c.ok(AI.isFrontlineBlocked({ m = { Mode = "opening_terrain" } }, false, 0.0), "riders ignore infantry formation moves");
        c.ok(!AI.isFrontlineBlocked({ m = { Mode = "hazard_step" } }, true, 0.0), "holding riders may still leave hazards");
        c.ok(AI.HasPlanA, "Plan A front line module found");
        if (AI.HasPlanA)
        {
            local front = ::BGP.Autopilot.Frontline, target = null;
            T.placeAt(foe, X + 9, Y + 6);
            T.placeAt(archer, X + 9, Y + 5);
            prepare(knight);
            foreach (x in [7, 6, 0])
            {
                local tile = ::Tactical.getTileSquare(X + x, Y + 3), distance = tile.getDistanceTo(knight.getTile());
                if (distance == 3 || distance == 4)
                    target = tile;
            }
            if (target != null && M.getChargeBlock(knight) == null)
            {
                c.ok(AI.canRiderChargeTile(knight, target), "ready rider reaches a tile 3-4 away");
                c.ok(front.canEnemyMeleeThreatenTile(knight, target), "Plan A counts the charge range as melee threat");
                state.ChargeRound = ::Time.getRound();
                c.ok(!AI.canRiderChargeTile(knight, target), "rider on cooldown does not");
                state.ChargeRound = -99;
            }
        }
        foreach (unit in units)
            T.despawnUnit(unit);
    };

    local function checkStrikePlanner( _arena, c )
    {
        local AI = M.AI, X = _arena.X, Y = _arena.Y, footman = "scripts/entity/tactical/humans/noble_footman", units = [];
        local spawn = function( _faction, _x, _main )
        {
            local unit = T.spawnUnit(footman, _faction, X + _x, Y + 3);
            T.equipLoadout(unit, "scripts/items/weapons/" + _main, null, "scripts/items/armor/mail_hauberk", null);
            unit.getBaseProperties().Hitpoints = 120;
            unit.getBaseProperties().Stamina = 200;
            unit.getSkills().update();
            unit.setHitpoints(120);
            units.push(unit);
            return unit;
        };
        local rider = spawn(::Const.Faction.Enemy, 5, "winged_mace");
        M.attach(rider, M.newRecord("knight_warhorse", { SkipTraits = true }));
        local fresh = spawn(::Const.Faction.Player, 8, "arming_sword"), hurt = spawn(::Const.Faction.Player, 9, "arming_sword"), ring = [];
        for (local i = 0; i < 6; ++i)
            if (rider.getTile().hasNextTile(i) && rider.getTile().getNextTile(i).IsEmpty && ::Math.abs(rider.getTile().getNextTile(i).Level - rider.getTile().Level) <= 1)
                ring.push(rider.getTile().getNextTile(i));
        c.ok(ring.len() >= 2, "strike planner arena has two adjacent tiles");
        if (ring.len() >= 2)
        {
            ::Tactical.getNavigator().teleport(fresh, ring[0], null, null, false, 0.0);
            ::Tactical.getNavigator().teleport(hurt, ring[1], null, null, false, 0.0);
            rider.setActionPoints(9);
            rider.setFatigue(0);
            local agent = rider.getAIAgent();
            AI.ensureAgentBehavior(agent, true);
            try { agent.onTurnStarted(); } catch (e) {}
            local beh = agent.getBehavior(::Const.AI.Behavior.ID.PaleMountedCharge);
            T.ensureVisible(rider, fresh.getTile());
            T.ensureVisible(rider, hurt.getTile());
            local bash = rider.getSkills().getSkillByID("actives.bash"), knock = rider.getSkills().getSkillByID("actives.knock_out");
            c.ok(bash != null && knock != null, "mace offers both a normal swing and a stun");
            local worth = function( _skill, _foe )
            {
                AI.openCache(beh, rider, [fresh, hurt]);
                local ret = AI.getStrikeWorth(rider, _skill, _foe);
                AI.closeCache();
                return ret;
            };
            local healthy = worth(bash, hurt);
            hurt.setHitpoints(12);
            c.ok(worth(bash, hurt) > healthy * 1.5, "a foe about to die is worth clearly more than the same foe at full health");
            local pick = function()
            {
                local role = AI.getRoleProfile(rider), diag = { CandidatesCount = 0, RejectedReasons = [] };
                AI.openCache(beh, rider, [fresh, hurt]);
                local ret = AI.findBestStrikeOption(beh, rider, role, AI.estimateNormalBaseline(beh, rider, role, [fresh, hurt]), [fresh, hurt], {}, diag);
                AI.closeCache();
                return ret;
            };
            local kill = pick();
            c.ok(kill != null && kill.Mode == "strike" && kill.TargetID == hurt.getID(), "planner finishes the wounded foe first");
            local open = worth(knock, fresh);
            fresh.getSkills().add(::new("scripts/skills/effects/stunned_effect"));
            c.ok(open > worth(knock, fresh), "stunning a foe who is already out is worth less");
            c.ok(worth(bash, fresh) > worth(knock, fresh), "against a stunned foe the normal swing wins");
        }

        // A foe who keeps up Riposte is spared for one round only.
        if (AI.HasPlanA)
        {
            local front = ::BGP.Autopilot.Frontline, id = fresh.getID();
            c.ok(!front.isRiposteStalling(fresh), "first round against a Riposte: yield");
            front.RiposteStall[id] <- { First = ::Time.getRound() - 1, Last = ::Time.getRound() - 1 };
            c.ok(front.isRiposteStalling(fresh), "second round in a row: attack anyway");
            front.RiposteStall[id] <- { First = ::Time.getRound() - 5, Last = ::Time.getRound() - 3 };
            c.ok(!front.isRiposteStalling(fresh), "a broken streak starts over");
            delete front.RiposteStall[id];
        }
        foreach (unit in units)
            T.despawnUnit(unit);
    };

    // #10: AI target selection, charge vs abort (spearwall/brace/bogged), move-then-charge, light AP refund,
    //      walker Slay Mount vs mounted NEVER Slay Mount, failed-key anti-loop, charge lock compliance.
    // Every registered enemy rider (E.MountedToBase, so future units are covered too) must own the behavior and act:
    // charge, stage or wait when a foe is in reach, shoot with a bow, strike, bite or wheel when he stands next to one.
    local function checkEnemyRoster( _arena, c )
    {
        local AI = M.AI, E = M.Enemies, X = _arena.X, Y = _arena.Y, footman = "scripts/entity/tactical/humans/noble_footman", scripts = [], idle = [], count = 0, lanes = 0, charges = 0;
        foreach (script, foot in E.MountedToBase)
            scripts.push(script);
        scripts.sort();
        scripts.push(E.GrandmasterScript);   // fixed unicorn rider, has no mounted subclass
        local spawnRider = function( _script )
        {
            local deferring = E.DeferringSpawn;
            E.DeferringSpawn = true;
            local unit = T.spawnUnit(_script, ::Const.Faction.Enemy, X + 1, Y + 3, true);
            E.DeferringSpawn = deferring;
            local meta = E.getMountedMeta(_script);
            if (meta != null && M.Families[M.Mounts[meta.Mount].Family].LimitWeight && M.getWeight(unit) > M.WeightLimit)
                T.setExactArmorWeight(unit, 28);
            c.ok(E.activateActor(unit).OK, "rider activates: " + _script);
            unit.setActionPoints(unit.getActionPointsMax());
            unit.setFatigue(0);
            unit.getSkills().update();
            AI.ensureAgentBehavior(unit.getAIAgent(), true);
            try { unit.getAIAgent().onTurnStarted(); } catch (e) {}
            return unit;
        };
        local foe = T.spawnUnit(footman, ::Const.Faction.Player, X + 5, Y + 3);
        T.equipLoadout(foe, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/mail_hauberk", null);
        foreach (script in scripts)
        {
            local rider = spawnRider(script), agent = rider.getAIAgent(), id = ::Const.AI.Behavior.ID.PaleMountedCharge, beh = agent.getBehavior(id), isActing = false;
            c.ok(beh != null && agent.m.Properties.BehaviorMult[id] > 0.0, "cavalry AI attached: " + script);
            ++count;
            foreach (index, spots in [[[5, 3], [4, 3], [5, 4], [5, 2], [4, 5], [4, 1]], [[2, 3]]])
            {
                foreach (spot in spots)
                {
                    T.placeAt(foe, X + spot[0], Y + spot[1]);
                    if (M.planCharge(rider, foe.getTile()).len() > 0)
                        break;
                }
                T.ensureVisible(rider, foe.getTile());
                local option = AI.evaluateActor(beh, rider, {});
                isActing = isActing || option != null || AI.LastDecisions[rider.getID()].BaselineScore > 0.0;   // a usable attack is carried out by the vanilla behaviors
                if (index == 0 && M.planCharge(rider, foe.getTile()).len() > 0)
                    ++lanes;
                if (index == 0 && option != null && (option.Mode == "charge" || option.Mode == "move_charge"))
                    ++charges;
            }
            if (!isActing)
                idle.push(script.slice(script.find("pale_mounted_") + 13) + " with " + (rider.getMainhandItem() == null ? "nothing" : rider.getMainhandItem().getID()) + ", rejected " + AI.LastDecisions[rider.getID()].RejectedReasons.len());
            T.placeAt(foe, X + 8, Y + 5);
            T.despawnUnit(rider);
        }
        c.ok(count >= 94, "whole enemy roster checked (" + count + ")");
        c.ok(charges >= lanes * 0.8 && lanes >= 60, "riders with a charge lane use it (" + charges + "/" + lanes + ")");
        c.eq(idle.len(), 0, "every rider finds something to do" + (idle.len() > 0 ? ", idle: " + idle.reduce(@(_a, _b) _a + "; " + _b) : ""));

        // Light skeleton riders skirmish; only heavy ones stay with the phalanx.
        local chief = spawnRider(E.mountedScriptOf("rr_skeleton_chief", "bone_warhorse")), heavy = null;
        c.ok(M.isLight(chief) && !AI.getRoleProfile(chief).IsAncientEmpire, "light skeleton chief is not tied to the phalanx");
        T.despawnUnit(chief);
        heavy = spawnRider(E.mountedScriptOf("rf_skeleton_legatus", "hellfire_destrier"));
        c.ok(!M.isLight(heavy) && AI.getRoleProfile(heavy).IsAncientEmpire, "heavy legatus stays with the phalanx");
        T.despawnUnit(heavy);

        // The executioner's sword: Decapitate competes with the plain swing and wins against a badly wounded man.
        local headsman = spawnRider(E.mountedScriptOf("rr_skeleton_executioner", "bone_warhorse"));
        T.equipLoadout(headsman, "scripts/items/weapons/exesword", null, null, null);
        local beh = headsman.getAIAgent().getBehavior(::Const.AI.Behavior.ID.PaleMountedCharge);
        T.placeAt(foe, X + 2, Y + 3);
        T.ensureVisible(headsman, foe.getTile());
        foe.getBaseProperties().Hitpoints = 300;
        foe.getSkills().update();
        foe.setHitpoints(90);
        headsman.setActionPoints(6);
        local swing = headsman.getSkills().getSkillByID("actives.execute"), chop = headsman.getSkills().getSkillByID("actives.exesword_decapitate");
        c.ok(swing != null && chop != null, "executioner's sword has both skills");
        if (swing != null && chop != null)
        {
            local plain = AI.getSkillHurt(swing, foe), severe = AI.getSkillHurt(chop, foe), option = AI.evaluateActor(beh, headsman, {});
            local better = plain.Damage * plain.Hit > severe.Damage * severe.Hit ? swing : chop;
            c.ok(severe.Damage > plain.Damage, "Decapitate hurts a wounded man more (" + severe.Damage + " vs " + plain.Damage + ")");
            c.ok(option != null && option.Mode == "strike" && option.SkillID == better.getID(), "wounded man -> " + better.getID() + ", got " + (option == null ? "null" : option.SkillID));
        }
        T.despawnUnit(headsman);

        // Heavy crossbow: reload first (moving locks the reload), back off once that is done.
        local archer = spawnRider(E.mountedScriptOf("master_archer", "warhorse"));
        T.equipLoadout(archer, "scripts/items/weapons/heavy_crossbow", null, "scripts/items/armor/linen_tunic", null);
        local quiver = archer.getItems().getItemAtSlot(::Const.ItemSlot.Ammo);
        if (quiver != null)
            archer.getItems().unequip(quiver);
        archer.getItems().equip(::new("scripts/items/ammo/quiver_of_bolts"));
        beh = archer.getAIAgent().getBehavior(::Const.AI.Behavior.ID.PaleMountedCharge);
        T.placeAt(foe, X + 4, Y + 3);
        T.ensureVisible(archer, foe.getTile());
        archer.getAIAgent().onTurnStarted();
        AI.evaluateActor(beh, archer, {});
        local state = M.getState(archer), role = AI.getRoleProfile(archer), reload = null;
        c.ok(role.IsHeavyReloadRanged, "heavy crossbow rider recognised");
        archer.getMainhandItem().setLoaded(false);
        reload = ::new("scripts/skills/actives/reload_bolt");   // the shot itself adds this skill
        reload.setItem(archer.getMainhandItem());
        archer.getSkills().add(reload);
        archer.getSkills().update();
        state.Turn.ShotUsed = true;
        local retreat = function( _ap )
        {
            archer.setActionPoints(_ap);
            AI.openCache(beh, archer, [foe]);
            AI.Cache.Allies = [];   // parked units at the map corner would pull him away
            local ret = AI.findArcherRetreat(beh, archer, role, AI.getMasterContext(archer, role, [foe]), AI.estimateNormalBaseline(beh, archer, role, [foe]), [foe], {}, { CandidatesCount = 0, RejectedReasons = [] });
            AI.closeCache();
            return ret;
        };
        archer.setActionPoints(6);
        c.ok(AI.getReadySkill(archer, "actives.reload_bolt") != null, "6 AP left: reload is ready");
        c.ok(retreat(6) == null, "unloaded heavy crossbow -> reload before backing off");
        c.ok(retreat(3) != null, "not enough AP to reload -> back off now");
        // Undead mounts burn at 150%: vanilla movement may not end on a burning tile; fireproof mounts do not care.
        foreach (id, isShy in { bone_warhorse = true, rotten_boar = true, undead_direwolf = true, spider = true, hellfire_destrier = false, hellhound = false, warhorse = false })
            c.eq(AI.isFireShy({ Family = M.Families[M.Mounts[id].Family], Mount = M.Mounts[id] }), isShy, "fire avoidance of " + id);
        T.despawnUnit(archer);

        T.despawnUnit(foe);
        // Reforged's delayed spawn event must skip an actor that left the map within the same frame (used to crash the game).
        local huskarl = "scripts/entity/tactical/enemies/rf_draugr_huskarl", spawnShielded = function()
        {
            local unit = T.spawnUnit(huskarl, ::Const.Faction.Enemy, X + 1, Y + 3);
            T.equipLoadout(unit, "scripts/items/weapons/rf_draugr/rf_draugr_sword", "scripts/items/shields/rf_draugr/rf_draugr_round_shield", null, null);
            return unit;
        };
        local gone = spawnShielded();
        T.despawnUnit(gone);
        ::Tactical.Entities.RF_onSpawn(gone);
        c.ok(!gone.getFlags().has("RF_HasOnSpawnBeenCalled") && !gone.getSkills().hasSkill("perk.rf_rebuke"), "removed actor gets no spawn event");
        local present = spawnShielded();
        ::Tactical.Entities.RF_onSpawn(present);
        c.ok(present.getFlags().has("RF_HasOnSpawnBeenCalled") && present.getSkills().hasSkill("perk.rf_rebuke"), "actor on the map still gets its spawn perks");
        T.despawnUnit(present);
        c.note("roster=" + count + " charges=" + charges + "/" + lanes);
    };

    local function checkRotation( arena, mounted, c, next )
    {
        local tiles = T.findStraightLine(arena, 2).Tiles;
        local spawn = function(i, side)
        {
            local pos = tiles[i].SquareCoords;
            local unit = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", side, pos.X, pos.Y);
            T.equipLoadout(unit, "scripts/items/weapons/arming_sword", "scripts/items/shields/kite_shield", "scripts/items/armor/mail_hauberk", null);
            return unit;
        };
        local actor = spawn(0, ::Const.Faction.Enemy), ally = spawn(1, ::Const.Faction.Enemy), foe = spawn(2, ::Const.Faction.Player);
        if (mounted) M.attach(actor, M.newRecord("knight_warhorse", { SkipTraits = true }));
        ally.setHitpoints(4);
        T.lightArena();
        T.ensureVisible(actor, tiles[1]);
        actor.setActionPoints(9);
        actor.setFatigue(0);
        T.waitUntilIdle(function()
        {
            try
            {
                local agent = actor.getAIAgent(), skill = actor.getSkills().getSkillByID("actives.rotation");
                agent.onTurnStarted();
                local behavior = agent.getBehavior(::Const.AI.Behavior.ID.Rotation);
                c.ok(skill.isUsable() && skill.onVerifyTarget(tiles[0], tiles[1]), "legal rescue");
                behavior.m.Skill = skill;
                behavior.m.TargetTile = tiles[1];
                behavior.onBeforeExecute(actor);
                local complete = false;
                for (local i = 0; i < 5 && !complete && actor.isPlacedOnMap(); ++i)
                    complete = behavior.onExecute(actor);
                c.ok(!actor.isPlacedOnMap() && !ally.isPlacedOnMap(), "both detached in rotation");
                c.eq(actor.getActionPoints(), 6, "one rotation paid");
                foreach (unit in [actor, ally])
                {
                    // Catch a regression before a native call can dereference tile zero.
                    local saved = unit.getTile, ai = unit.getAIAgent(), reads = 0;
                    unit.getTile <- function()
                    {
                        if (!this.isPlacedOnMap()) { ++reads; return tiles[0]; }
                        return saved.call(this);
                    };
                    ai.m.NextBehaviorToEvaluate = -3;
                    ai.think(true);
                    for (local tick = 0; tick < 4; ++tick) ai.evaluate(unit);
                    unit.getTile = saved;
                    c.eq(reads, 0, "no detached tile reads");
                    c.eq(ai.m.NextBehaviorToEvaluate, -3, "no evaluation during swap");
                }
            }
            catch (err) { c.ok(false, "rotation execution: " + err); }
            T.waitUntilIdle(function()
            {
                try
                {
                    c.ok(tiles[1].getEntity() == actor && tiles[0].getEntity() == ally, "both arrived");
                    c.eq(actor.getSkills().getSkillByID("actives.rotation").m.RF_Schedules.len(), 0, "rotation completed");
                    foreach (unit in [actor, ally])
                        c.eq(unit.m.RF_switchEntitiesCallbacks.len(), 0, "swap callback drained");
                    actor.getAIAgent().evaluate(actor);
                    c.ok(actor.getAIAgent().m.NextBehaviorToEvaluate != -3, "AI resumes after arrival");
                }
                catch (err) { c.ok(false, "rotation settlement: " + err); }
                foreach (unit in [actor, ally, foe]) T.despawnUnit(unit);
                next();
            });
        });
    }

    local function test_10_ai_charge_scoring_and_safety( _arena, _next, rotation )
    {
        T.caseRun(10, "test_10_ai_charge_scoring_and_safety", function(c)
        {
            c.Checks += rotation.Checks;
            c.Fails.extend(rotation.Fails);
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

            local cav = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, line.Tiles[0].SquareCoords.X, line.Tiles[0].SquareCoords.Y);
            local softTgt = T.spawnUnit("scripts/entity/tactical/humans/peasant", ::Const.Faction.Player, line.Tiles[3].SquareCoords.X, line.Tiles[3].SquareCoords.Y);
            T.equipLoadout(cav, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/mail_hauberk", null);
            T.equipLoadout(softTgt, "scripts/items/weapons/wooden_stick", null, null, null);
            M.attach(cav, M.newRecord("knight_warhorse", { SkipTraits = true }));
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
            local enemyCav = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, line.Tiles[1].SquareCoords.X, line.Tiles[1].SquareCoords.Y);
            T.equipLoadout(enemyCav, "scripts/items/weapons/arming_sword", "scripts/items/shields/heater_shield", "scripts/items/armor/coat_of_plates", "scripts/items/helmets/full_helm");
            enemyCav.getBaseProperties().Hitpoints = 150;
            enemyCav.setHitpoints(150);
            local ecRec = M.newRecord("knight_warhorse", { SkipTraits = true, Dur = 18 });
            M.putArmor(ecRec, M.newArmorRecord("knight_barding", { Val = 60 }));
            M.attach(enemyCav, ecRec);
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
            T.ensureVisible(cav, enemyCav.getTile());
            try { cav.updateVisibilityForFaction(); cav.updateVisibilityForEntity(); } catch (eVis) {}
            try { agent.onTurnStarted(); } catch (eTS2) {}
            local roleW = AI.getRoleProfile(cav);
            c.eq(roleW.IsWalker, true, "detached actor role is walker");
            // Slay Mount competes with a plain swing in expected damage: it must win when one hit breaks the mount.
            // (Full plate at 25% to hit leaves almost nothing to pass on to the mount, so use a mail rider and a steady hand.)
            T.equipLoadout(enemyCav, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/mail_shirt", null);
            cav.getBaseProperties().MeleeSkill = 110;
            cav.getSkills().update();
            local slayAt = function( _dur )
            {
                M.getState(enemyCav).Record.Dur = _dur;
                local plain = AI.estimateNormalBaseline(beh, cav, roleW, [enemyCav]), why = { CandidatesCount = 0, RejectedReasons = [] };
                local opt = AI.findBestSlayMountOption(beh, cav, roleW, AI.getMasterContext(cav, roleW, [enemyCav]), plain, [enemyCav], {}, why);
                ::logInfo("[CAV_TEST][INFO] slay dur=" + _dur + " score=" + (opt == null ? "null" : opt.Score) + " base=" + plain.Score + " candidates=" + why.CandidatesCount + " rejected=" + why.RejectedReasons.len());
                return opt;
            };
            local slayOpt = slayAt(4);
            c.ok(slayOpt != null && slayOpt.Mode == "slay_mount" && slayOpt.TargetID == enemyCav.getID(), "walking billhook picks slay_mount when one hit breaks the mount");

            // 4. Spectral / root-immune target returns 0.0 target value for net & web!
            local specTgt = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 7, _arena.Y + 3);
            specTgt.getSkills().add(::new("scripts/skills/racial/ghost_racial"));
            specTgt.getBaseProperties().IsImmuneToRoot = true;
            specTgt.getSkills().update();
            M.attach(specTgt, M.newRecord("bone_warhorse", { SkipTraits = true }), { Rider = "spectral", Temporary = true });
            local netTool = ::new("scripts/items/tools/throwing_net");
            cav.getItems().equip(netTool);
            local tNet = cav.getSkills().getSkillByID("actives.throw_net");
            if (tNet != null)
                c.approx(beh.queryTargetValue(cav, specTgt, tNet), 0.0, 0.001, "throw_net queryTargetValue against spectral rider == 0.0");

            // 5. Light cavalry AP refund prediction & Charge Lock compliance.
            M.attach(cav, M.newRecord("dire_mount_wolf", { SkipTraits = true }));
            local stC = M.getState(cav);
            stC.Turn = M.newTurnState();
            c.eq(AI.getExpectedLightRefund(cav, stC, 2, 4, 2), 2, "expected light refund for 2 tiles (4 AP, exact BFS=2) == 2");
            c.eq(AI.getExpectedLightRefund(cav, stC, 2, 4), 0, "conservative lower-bound refund == 0 when 1-AP road exists without per-step BFS");
            c.eq(AI.getExpectedLightRefund(cav, stC, 1, 1), 0, "1-AP step yields 0 light refund (min 1 AP floor)");
            c.eq(AI.getExpectedLightRefund(cav, stC, 2, 4, 1), 1, "mixed 1-AP + 3-AP exact per-step refund == 1 (never overestimates)");
            // Post-charge same-turn mutex (movement lock cancelled; Turn.Charged blocks 2nd charge & same-turn wheel_about).
            stC.Turn.Charged = true;
            stC.ChargeRound = ::Time.getRound();
            cav.getSkills().update();
            local postChargeEval = AI.evaluateActor(beh, cav, {});
            c.ok(postChargeEval == null || (postChargeEval.Mode != "charge" && postChargeEval.Mode != "move_charge" && postChargeEval.Mode != "wheel_about"), "Turn.Charged blocks 2nd charge and same-turn wheel_about in AI");

            T.despawnUnit(cav);
            T.despawnUnit(softTgt);
            T.despawnUnit(enemyCav);
            T.despawnUnit(specTgt);
            checkRiderTactics(_arena, c);
            checkCrusaderAndAutopilot(_arena, c);
            checkTurnPlanner(_arena, c);
            checkStrikePlanner(_arena, c);
            checkWaitWindows(_arena, c);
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
            local S = ::PaleSovereign;
            local mentor = null;
            local spawnedMentor = false;
            foreach (u in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player))
            {
                if (u != null && !::MSU.isNull(u) && u.isAlive() && ("isChief" in S && S.isChief(u)))
                {
                    mentor = u;
                    break;
                }
            }
            if (mentor == null)
            {
                mentor = T.spawnUnit("scripts/entity/tactical/player", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 3);
                spawnedMentor = true;
                mentor.getFlags().set("PaleChief", true);
                try { mentor.setStartValuesEx(["pale_necromancer_background"], false); } catch (eBg) {}
            }
            local mentorHome = spawnedMentor ? null : mentor.getTile();
            T.placeAt(mentor, _arena.X + 2, _arena.Y + 3);
            local lich = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.PlayerAnimals, _arena.X + 3, _arena.Y + 3);
            lich.getFlags().set("PaleLich", true);
            lich.getFlags().set("PaleGuard", true);
            try { lich.getSkills().add(::new("scripts/skills/effects/pale_barrow_dread_effect")); } catch (eDread) {}
            T.equipLoadout(lich, "scripts/items/weapons/fighting_spear", null, "scripts/items/armor/mail_hauberk", null);
            M.attach(lich, M.newRecord("bone_warhorse", { SkipTraits = true }));

            local threat = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 2, _arena.Y + 4);
            local farFoe = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 7, _arena.Y + 3);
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
            local boarTgt = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, tBoarTgt.SquareCoords.X, tBoarTgt.SquareCoords.Y);
            local wallUnit = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, tWall.SquareCoords.X, tWall.SquareCoords.Y);
            local slamYes = AI.predictWallSlam(boarTgt, landingT, boarTgt.getTile(), 2);
            c.ok(slamYes != null && slamYes.Blocked == true, "boar predicts wall slam (Blocked=true) when enemy is backed by blocker");
            boarTgt.getBaseProperties().IsImmuneToKnockBackAndGrab = true;
            boarTgt.getSkills().update();
            local slamImm = AI.predictWallSlam(boarTgt, landingT, boarTgt.getTile(), 2);
            c.ok(slamImm != null && slamImm.Blocked == false && slamImm.CanPush == false, "boar predicts NO wall slam against knockback-immune target");

            // 3. Family queryTargetValue preferences (camel vs horse, wolf vs low-HP/ranged, hellhound vs backliner).
            local dummyA = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 5, _arena.Y + 5);
            local dummyB = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 6, _arena.Y + 5);
            AI.ensureAgentBehavior(dummyA.getAIAgent(), true);
            local beh = dummyA.getAIAgent().getBehavior(::Const.AI.Behavior.ID.PaleMountedCharge);
            T.equipLoadout(dummyA, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            T.equipLoadout(dummyB, "scripts/items/weapons/hunting_bow", null, "scripts/items/armor/linen_tunic", null);
            M.attach(dummyA, M.newRecord("dire_mount_wolf", { SkipTraits = true }));
            local sl = dummyA.getSkills().getSkillByID("actives.slash");
            if (sl != null)
            {
                local vRanged = beh.queryTargetValue(dummyA, dummyB, sl);
                T.equipLoadout(dummyB, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
                local vMelee = beh.queryTargetValue(dummyA, dummyB, sl);
                c.ok(vRanged >= vMelee, "wolf prefers ranged/vulnerable targets over equal melee target");
            }

            // 4. Raised temporary rider on summon round has Charge blocked via RaisedNoChargeRound (Section 9.1 / 10.3).
            local tmpRider = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 5);
            T.equipLoadout(tmpRider, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            local tmpState = M.attach(tmpRider, M.newRecord("bone_warhorse", { SkipTraits = true }), { Temporary = true, RaisedNoChargeRound = ::Time.getRound() });
            c.eq(tmpState.RaisedNoChargeRound, ::Time.getRound(), "temporary raised rider records RaisedNoChargeRound");
            c.ok(M.getChargeBlock(tmpRider) != null, "newly-raised temporary rider blocked from charging on spawn round via RaisedNoChargeRound");
            local tmpEval = AI.evaluateActor(beh, tmpRider, {});
            c.ok(tmpEval == null || (tmpEval.Mode != "charge" && tmpEval.Mode != "move_charge"), "AI rejects charge candidates when RaisedNoChargeRound matches current round");

            if (spawnedMentor)
                T.despawnUnit(mentor);
            else
                ::Tactical.getNavigator().teleport(mentor, mentorHome, null, null, false, 0.0);   // not in the way of the roster check below
            T.despawnUnit(lich);
            T.despawnUnit(threat);
            T.despawnUnit(farFoe);
            T.despawnUnit(boarTgt);
            T.despawnUnit(wallUnit);
            T.despawnUnit(dummyA);
            T.despawnUnit(dummyB);
            T.despawnUnit(tmpRider);

            checkEnemyRoster(_arena, c);
        });
        _next();
    };

    T.registerGroup(mod, "g6", {
        Title = "Heuristic Cavalry & Anti-Cavalry AI",
        Kind = "tactical",
        Scenario = "scenario.pale_sovereign",
        Seed = "CAVTESTG6",
        ArenaW = 10,
        ArenaH = 7,
        OnTactical = function( _ts, _arena, _done )
        {
            local AI = ::PaleSovereign.Mounts.AI;
            local savedAI = {};
            // Every AI evaluation starts with the whole arena in sight, whatever the random map does to the active entity's view.
            foreach (name in ["openCache", "estimateNormalBaseline"])
            {
                local original = AI[name];
                savedAI[name] <- original;
                AI[name] = function( ... )
                {
                    T.lightArena();
                    vargv.insert(0, this);
                    return original.acall(vargv);
                };
            }
            local rotation = T.newChecker();
            T.runSeq([
                function(next) { checkRotation(_arena, false, rotation, next); },
                function(next) { checkRotation(_arena, true, rotation, next); },
                function(next) { test_10_ai_charge_scoring_and_safety(_arena, next, rotation); },
                function(next) { test_40_lich_bodyguard_and_family_ai(_arena, next); }
            ], function()
            {
                foreach (name, original in savedAI)
                    AI[name] = original;
                _done();
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
