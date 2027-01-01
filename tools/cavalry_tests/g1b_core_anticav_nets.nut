// Cavalry Test Group G1B: P1 Core Engine - Anti-Cavalry, Brace, Intercept, Slay Mount, Pincer, Hunt, Post-Ram Recheck, Nets.
// Covers Section 12 items: #20, #26, #27, #28, #29, #30, #49, #57, #58, #59, #60, #61, #62, #63 (14 items).

local mod = ::Hooks.register("z_tmp_cavalry_test_g1b", "1.0.0", "Cavalry Test Group G1B");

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

    // #20: Walker brace (x1.35 dur, zero mount reach), passive intercept, polearm ambush +10, mounted spear vs cav exception.
    local function test_20_brace_intercept_ambush( _arena, _next )
    {
        T.caseRun(20, "test_20_brace_intercept_ambush", function(c)
        {
            local walkerSpear = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 2);
            local walkerPole = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 4);
            local rider = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 3, _arena.Y + 2);
            T.equipLoadout(walkerSpear, "scripts/items/weapons/fighting_spear", null, "scripts/items/armor/linen_tunic", null);
            T.equipLoadout(walkerPole, "scripts/items/weapons/billhook", null, "scripts/items/armor/linen_tunic", null);
            T.equipLoadout(rider, "scripts/items/weapons/fighting_spear", null, "scripts/items/armor/linen_tunic", null);
            M.attach(rider, M.newRecord("warhorse", { SkipTraits = true }));

            // Walker bracing & mount durability x1.35 hit kind.
            c.eq(M.isBracing(walkerSpear), true, "walking spearman is bracing");
            c.eq(M.isBracing(walkerPole), true, "walking polearm is bracing");
            c.eq(M.isBracing(rider), false, "mounted spearman is NOT bracing");
            local thrustW = walkerSpear.getSkills().getSkillByID("actives.thrust");
            c.ok(thrustW != null, "fighting spear grants thrust");
            if (thrustW != null)
                c.eq(M.getHitKind(thrustW), "brace", "walking spear thrust has brace hit kind (x1.35)");

            // Mounted spearman attacking another mounted rider: +50% dmg, +5 hit, ignores own mount reach, no brace.
            // Disable Reforged rf_reach on attacker so Reach delta between mounted cav and walker doesn't offset the +5 spear bonus.
            local rider2 = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 4, _arena.Y + 2);
            rider2.getBaseProperties().IsAffectedByReach = false;
            T.equipLoadout(rider2, "scripts/items/weapons/fighting_spear", null, "scripts/items/armor/linen_tunic", null);
            M.attach(rider2, M.newRecord("warhorse", { SkipTraits = true }));
            local thrustM = rider2.getSkills().getSkillByID("actives.thrust");
            if (thrustM != null)
            {
                c.eq(M.getHitKind(thrustM), "normal", "mounted spear thrust is NOT brace");
                c.eq(M.ignoresMountReach(thrustM, rider2, rider), true, "mounted spear vs cavalry zeroes offensive mount reach");
                local pVsCav = rider2.getSkills().buildPropertiesForUse(thrustM, rider);
                local pVsWalk = rider2.getSkills().buildPropertiesForUse(thrustM, walkerPole);
                c.approx(pVsCav.DamageTotalMult / pVsWalk.DamageTotalMult, 1.5, 0.02, "mounted spear piercing vs cav => x1.50 dmg");
                c.approx(pVsCav.MeleeSkill - pVsWalk.MeleeSkill, 5.0, 0.2, "mounted spear piercing vs cav => +5 hit");
            }

            // Polearm ambush (+10 hit against Exposed charged rider) ONLY for walker.
            local stR = M.getState(rider);
            local strikeP = walkerPole.getSkills().getSkillByID("actives.strike");
            if (strikeP != null)
            {
                stR.Exposed = false;
                local pUnexp = walkerPole.getSkills().buildPropertiesForUse(strikeP, rider);
                stR.Exposed = true;
                local pExp = walkerPole.getSkills().buildPropertiesForUse(strikeP, rider);
                c.approx(pExp.MeleeSkill - pUnexp.MeleeSkill, 10.0, 0.2, "walking polearm gets +10 hit vs Exposed charged rider");
            }

            // Hellhound ignores spearwall yet is still eligible for passive brace when defender unengaged.
            c.eq(M.Families.hellhound.Charge.IgnoreSpearwall, true, "hellhound ignores spearwall");
            c.eq(M.Families.boar.Charge.IgnorePushback, true, "boar ignores spearwall pushback");
            T.placeAt(rider, _arena.X + 6, _arena.Y + 2); // move rider away so walkerSpear is unengaged
            c.eq(M.canBrace(walkerSpear, rider), true, "unengaged walking spearman can brace incoming charger");

            T.despawnUnit(walkerSpear);
            T.despawnUnit(walkerPole);
            T.despawnUnit(rider);
            T.despawnUnit(rider2);
        });
        _next();
    };

    // #26: Anti-cavalry matrix (spear/polearm/dual-tag/2-tile 2H x walker/mounted x infantry/new cav/vanilla wolfrider).
    local function test_26_anti_cavalry_matrix( _arena, _next )
    {
        T.caseRun(26, "test_26_anti_cavalry_matrix", function(c)
        {
            // Pure antiCavalryMult contract (Draft 35).
            c.approx(M.antiCavalryMult(true, true, true, false), 1.5, 0.001, "spear/polearm melee piercing = x1.50");
            c.approx(M.antiCavalryMult(true, true, false, false), 1.25, 0.001, "spear/polearm melee non-piercing = x1.25");
            c.approx(M.antiCavalryMult(false, true, true, true), 1.25, 0.001, "2-tile 2H melee piercing = x1.25");
            c.approx(M.antiCavalryMult(false, true, false, true), 1.25, 0.001, "2-tile 2H melee non-piercing = x1.25");
            c.approx(M.antiCavalryMult(false, true, true, false), 1.0, 0.001, "1-tile non-spear melee = x1.00");
            c.approx(M.antiCavalryMult(true, false, true, true), 1.0, 0.001, "ranged attack = x1.00");

            // Live targets: infantry vs mounted rider vs vanilla goblin wolfrider vs separated goblin.
            local atk = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 3);
            local inf = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 4, _arena.Y + 3);
            local cav = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 4, _arena.Y + 4);
            local wolfR = T.spawnUnit("scripts/entity/tactical/enemies/goblin_wolfrider", ::Const.Faction.Enemy, _arena.X + 4, _arena.Y + 2);
            local gobFoot = T.spawnUnit("scripts/entity/tactical/enemies/goblin_fighter", ::Const.Faction.Enemy, _arena.X + 4, _arena.Y + 5);
            M.attach(cav, M.newRecord("warhorse", { SkipTraits = true }));

            c.eq(M.isCavalry(inf), false, "infantry not cavalry");
            c.eq(M.isCavalry(cav), true, "mounted rider is cavalry");
            c.eq(M.isVanillaWolfrider(wolfR), true, "vanilla goblin_wolfrider detected");
            c.eq(M.isCavalry(wolfR), true, "vanilla goblin_wolfrider is cavalry");
            c.eq(M.isCavalry(gobFoot), false, "separated goblin_fighter is not cavalry");

            // Test with Longaxe (2-tile 2H non-polearm, non-spear): x1.25 vs cav & wolfrider, x1.0 vs inf & gobFoot, +0 hit.
            T.equipLoadout(atk, "scripts/items/weapons/longaxe", null, "scripts/items/armor/linen_tunic", null);
            local strikeL = atk.getSkills().getSkillByID("actives.strike");
            if (strikeL != null)
            {
                local pInf = atk.getSkills().buildPropertiesForUse(strikeL, inf);
                local pCav = atk.getSkills().buildPropertiesForUse(strikeL, cav);
                local pWR = atk.getSkills().buildPropertiesForUse(strikeL, wolfR);
                local pGF = atk.getSkills().buildPropertiesForUse(strikeL, gobFoot);
                c.approx(pCav.DamageTotalMult / pInf.DamageTotalMult, 1.25, 0.02, "longaxe vs new cav = x1.25");
                c.approx(pWR.DamageTotalMult / pInf.DamageTotalMult, 1.25, 0.02, "longaxe vs vanilla wolfrider = x1.25");
                c.approx(pGF.DamageTotalMult / pInf.DamageTotalMult, 1.0, 0.02, "longaxe vs separated goblin = x1.00");
                c.approx(pCav.MeleeSkill, pInf.MeleeSkill, 0.2, "longaxe gives +0 hit bonus");
            }

            // Test with Pike (pure polearm piercing): x1.50 vs cav, +0 hit bonus (spear tag absent).
            T.equipLoadout(atk, "scripts/items/weapons/pike", null, "scripts/items/armor/linen_tunic", null);
            local imp = atk.getSkills().getSkillByID("actives.impale");
            if (imp != null)
            {
                local pInf2 = atk.getSkills().buildPropertiesForUse(imp, inf);
                local pCav2 = atk.getSkills().buildPropertiesForUse(imp, cav);
                c.approx(pCav2.DamageTotalMult / pInf2.DamageTotalMult, 1.5, 0.02, "pure polearm impale vs cav = x1.50");
                c.approx(pCav2.MeleeSkill, pInf2.MeleeSkill, 0.2, "pure polearm impale gives +0 spear hit bonus");
            }

            // Test with Javelin (actives.throw_javelin): x1.25 vs cav & wolfrider, x1.0 vs infantry & separated goblin.
            T.equipLoadout(atk, "scripts/items/weapons/javelin", null, "scripts/items/armor/linen_tunic", null);
            local jav = atk.getSkills().getSkillByID("actives.throw_javelin");
            c.ok(jav != null, "javelin grants actives.throw_javelin");
            if (jav != null)
            {
                local pInfJ = atk.getSkills().buildPropertiesForUse(jav, inf);
                local pCavJ = atk.getSkills().buildPropertiesForUse(jav, cav);
                local pWRJ = atk.getSkills().buildPropertiesForUse(jav, wolfR);
                local pGFJ = atk.getSkills().buildPropertiesForUse(jav, gobFoot);
                c.approx(pCavJ.DamageTotalMult / pInfJ.DamageTotalMult, 1.25, 0.02, "throw_javelin vs cav = x1.25");
                c.approx(pWRJ.DamageTotalMult / pInfJ.DamageTotalMult, 1.25, 0.02, "throw_javelin vs vanilla wolfrider = x1.25");
                c.approx(pGFJ.DamageTotalMult / pInfJ.DamageTotalMult, 1.0, 0.02, "throw_javelin vs separated goblin = x1.00");
                c.approx(pCavJ.RangedSkill, pInfJ.RangedSkill, 0.2, "throw_javelin gives +0 ranged hit bonus");
            }

            // Control: Throwing Axe (actives.throw_axe) stays x1.00 vs cav.
            T.equipLoadout(atk, "scripts/items/weapons/throwing_axe", null, "scripts/items/armor/linen_tunic", null);
            local taxe = atk.getSkills().getSkillByID("actives.throw_axe");
            if (taxe != null)
            {
                local pInfA = atk.getSkills().buildPropertiesForUse(taxe, inf);
                local pCavA = atk.getSkills().buildPropertiesForUse(taxe, cav);
                c.approx(pCavA.DamageTotalMult / pInfA.DamageTotalMult, 1.0, 0.02, "throw_axe vs cav stays x1.00");
            }

            // Test with Throwing Spear (actives.throw_spear): x1.25 damage vs unshielded cav & x1.25 shield damage vs shielded cav.
            T.equipLoadout(atk, "scripts/items/weapons/throwing_spear", null, "scripts/items/armor/linen_tunic", null);
            local tspr = atk.getSkills().getSkillByID("actives.throw_spear");
            c.ok(tspr != null, "throwing_spear grants actives.throw_spear");
            if (tspr != null)
            {
                local pInfS = atk.getSkills().buildPropertiesForUse(tspr, inf);
                local pCavS = atk.getSkills().buildPropertiesForUse(tspr, cav);
                local pWRS = atk.getSkills().buildPropertiesForUse(tspr, wolfR);
                c.approx(pCavS.DamageTotalMult / pInfS.DamageTotalMult, 1.25, 0.02, "throw_spear vs unshielded cav = x1.25");
                c.approx(pWRS.DamageTotalMult / pInfS.DamageTotalMult, 1.25, 0.02, "throw_spear vs unshielded wolfrider = x1.25");

                local shInf = ::new("scripts/items/shields/kite_shield");
                local shCav = ::new("scripts/items/shields/kite_shield");
                inf.getItems().equip(shInf);
                cav.getItems().equip(shCav);
                local cInf0 = shInf.getCondition();
                local cCav0 = shCav.getCondition();
                tspr.onApplyShieldDamage({ User = atk, Skill = tspr, TargetTile = inf.getTile(), Shield = shInf, Damage = 32 });
                tspr.onApplyShieldDamage({ User = atk, Skill = tspr, TargetTile = cav.getTile(), Shield = shCav, Damage = 32 });
                c.eq(cInf0 - shInf.getCondition(), 32, "throw_spear shield damage vs infantry == 32");
                c.eq(cCav0 - shCav.getCondition(), 40, "throw_spear shield damage vs cavalry == 40 (+25%)");
            }

            T.despawnUnit(atk);
            T.despawnUnit(inf);
            T.despawnUnit(cav);
            T.despawnUnit(wolfR);
            T.despawnUnit(gobFoot);
        });
        _next();
    };

    // #27: Close-range exemption for mounted polearm/2-tile melee, weapon 5 + mount 2 => 5/7 switching, bog & startle reach.
    local function test_27_long_weapon_close_exempt_and_reach( _arena, _next )
    {
        T.caseRun(27, "test_27_long_weapon_close_exempt_and_reach", function(c)
        {
            local rider = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 3, _arena.Y + 3);
            local adjInf = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 4, _arena.Y + 3);
            local adjCav = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 3, _arena.Y + 4);
            T.equipLoadout(rider, "scripts/items/weapons/pike", null, "scripts/items/armor/linen_tunic", null);
            T.equipLoadout(adjInf, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            T.equipLoadout(adjCav, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            M.attach(adjCav, M.newRecord("warhorse", { SkipTraits = true }));

            // Dismounted pike at 1 tile suffers close-range penalty; mounted ignores it!
            local imp = rider.getSkills().getSkillByID("actives.impale");
            c.ok(imp != null, "pike grants impale");
            if (imp != null)
            {
                c.eq(M.ignoresCloseRange(imp, rider), false, "walker does NOT ignore close-range penalty");
                local pWalk = rider.getSkills().buildPropertiesForUse(imp, adjInf);
                M.attach(rider, M.newRecord("warhorse", { SkipTraits = true }));
                rider.getSkills().update();
                c.eq(M.ignoresCloseRange(imp, rider), true, "mounted rider ignores close-range penalty");
                local pMount = rider.getSkills().buildPropertiesForUse(imp, adjInf);
                c.ok(pMount.MeleeSkill >= pWalk.MeleeSkill + 14, "mounted pike removes -15 adjacent penalty");
                M.detach(rider);
                c.eq(M.ignoresCloseRange(imp, rider), false, "detaching immediately restores close-range penalty");
            }

            // Mounted spearman (reach +2): vs cavalry => loses +2 offensive mount reach; vs unbraced infantry => keeps +2!
            T.equipLoadout(rider, "scripts/items/weapons/fighting_spear", null, "scripts/items/armor/linen_tunic", null);
            M.attach(rider, M.newRecord("warhorse", { SkipTraits = true }));
            // Move adjCav to keep only 1 adjacent enemy (no bogging) while testing each target.
            T.placeAt(adjCav, _arena.X + 6, _arena.Y + 4);
            rider.getSkills().update();
            local thrust = rider.getSkills().getSkillByID("actives.thrust");
            if (thrust != null)
            {
                local pVsInf = rider.getSkills().buildPropertiesForUse(thrust, adjInf);
                local pVsCav = rider.getSkills().buildPropertiesForUse(thrust, adjCav);
                c.eq(pVsInf.Reach - pVsCav.Reach, 2, "mounted spearman reach drops by 2 when attacking cavalry vs unbraced infantry");
            }

            // Bogging & camel High Saddle tolerance math.
            local b1 = M.bog(2, 1, 0, false);
            local b2 = M.bog(2, 2, 0, false);
            local b2Tol = M.bog(2, 2, 1, false);
            local b3 = M.bog(2, 3, 1, false);
            local b2MC = M.bog(2, 2, 0, true);
            c.eq(b1.Reach, 2, "1 adj => full reach +2");
            c.eq(b2.Reach, 1, "2 adj => halved reach +1");
            c.eq(b2.Defense, -5, "2 adj => -5 MDef");
            c.eq(b2Tol.Reach, 2, "war_camel BogTolerance=1 treats 2 adj as unbogged");
            c.eq(b2Tol.Defense, 0, "war_camel BogTolerance=1 has 0 MDef penalty at 2 adj");
            c.eq(b3.Reach, 0, "3 adj => 0 mount reach even with BogTolerance");
            c.eq(b2MC.Defense, -3, "Mounted Combat halves bogged MDef (-5 -> -3)");
            foreach (entry in [[0, 0, 3, 0], [1, 0, 3, 0], [2, -5, -3, 1], [3, -10, -5, 2], [4, -15, -8, 3], [5, -20, -10, 3], [6, -25, -13, 3]])
            {
                local plain = M.bog(2, entry[0], 0, false), trained = M.bog(2, entry[0], 0, true);
                c.eq(plain.Defense, entry[1], entry[0] + " adj => MDef " + entry[1]);
                c.eq(trained.Defense, entry[2], entry[0] + " adj with Mounted Combat => MDef " + entry[2]);
                c.eq(plain.Level, entry[3], entry[0] + " adj => bog level " + entry[3]);
            }

            T.despawnUnit(rider);
            T.despawnUnit(adjInf);
            T.despawnUnit(adjCav);
        });
        _next();
    };

    // #28: Slay Mount refresh (mounted/dismounted/foot/spectral/wolfrider), costs, mastery adjacent penalty, body-only, x2.0.
    local function test_28_slay_mount_full( _arena, _next )
    {
        T.caseRun(28, "test_28_slay_mount_full", function(c)
        {
            local atk = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 3);
            local cav = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 3, _arena.Y + 3);
            local farCav = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 4, _arena.Y + 3);
            local wolfR = T.spawnUnit("scripts/entity/tactical/enemies/goblin_wolfrider", ::Const.Faction.Enemy, _arena.X + 2, _arena.Y + 4);
            local specCav = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 2, _arena.Y + 2);
            M.attach(cav, M.newRecord("warhorse", { SkipTraits = true }));
            M.attach(farCav, M.newRecord("warhorse", { SkipTraits = true }));
            M.attach(specCav, M.newRecord("bone_warhorse", { SkipTraits = true }), { Rider = "spectral", Temporary = true });

            // Equip billhook (2-tile 2H polearm with cutting).
            T.equipLoadout(atk, "scripts/items/weapons/billhook", null, "scripts/items/armor/linen_tunic", null);
            local slay = atk.getSkills().getSkillByID(M.SlayID);
            c.ok(slay != null, "billhook grants pale_slay_mount");
            if (slay != null)
            {
                local strike = atk.getSkills().getSkillByID("actives.strike");
                c.eq(slay.getBaseValue("FatigueCost"), strike.getBaseValue("FatigueCost") + 5, "slay costs +5 fatigue over template");
                c.eq(slay.getBaseValue("ActionPointCost"), strike.getBaseValue("ActionPointCost"), "slay inherits cutting template AP");

                // Walker usable on physical mount, rejected on vanilla wolfrider & spectral rider.
                c.eq(slay.isUsable(), true, "walker can use slay");
                c.eq(slay.onVerifyTarget(atk.getTile(), cav.getTile()), true, "slay targets physical mount");
                c.eq(slay.onVerifyTarget(atk.getTile(), wolfR.getTile()), false, "slay rejects vanilla wolfrider (no independent Dur)");
                c.eq(slay.onVerifyTarget(atk.getTile(), specCav.getTile()), false, "slay rejects spectral mount");

                // 2-tile 2H without mastery: -15 hit at 1 tile, 0 at 2 tiles; with polearm mastery: 0 at 1 tile!
                // Isolate from Reforged rf_reach and rf_polearm_adjacency (0.10.1 evaluates adjacency immediately in buildPropertiesForUse)
                // so we measure pure pale_slay_mount adjacent penalty against the same target `cav` at 1 vs 2 tiles.
                atk.getBaseProperties().IsAffectedByReach = false;
                atk.getSkills().update();
                local poleAdj = atk.getSkills().getSkillByID("special.rf_polearm_adjacency");
                local savedAdj = poleAdj != null ? poleAdj.m.__MeleeSkillModifier : null;
                if (poleAdj != null) poleAdj.m.__MeleeSkillModifier = 0;
                local pAdjNoM = atk.getSkills().buildPropertiesForUse(slay, cav);
                T.placeAt(atk, _arena.X + 1, _arena.Y + 3); // 2 tiles from cav at (_arena.X + 3, _arena.Y + 3)
                local pFarNoM = atk.getSkills().buildPropertiesForUse(slay, cav);
                T.placeAt(atk, _arena.X + 2, _arena.Y + 3); // back to 1 tile from cav
                c.approx(pFarNoM.MeleeSkill - pAdjNoM.MeleeSkill, 15.0, 0.2, "2-tile 2H slay without mastery has -15 adjacent penalty");
                c.approx(pAdjNoM.HitChance[::Const.BodyPart.Head], 0.0, 0.01, "slay head chance == 0");
                c.approx(pAdjNoM.HitChance[::Const.BodyPart.Body], 100.0, 0.01, "slay body chance == 100");
                atk.getSkills().add(::new("scripts/skills/perks/perk_mastery_polearm"));
                atk.getSkills().update();
                if (poleAdj != null) poleAdj.m.__MeleeSkillModifier = 0;
                local pAdjWithM = atk.getSkills().buildPropertiesForUse(slay, cav);
                c.approx(pFarNoM.MeleeSkill - pAdjWithM.MeleeSkill, 0.0, 0.2, "2-tile 2H slay with matching mastery has 0 adjacent penalty");
                if (poleAdj != null) poleAdj.m.__MeleeSkillModifier = savedAdj;

                // Mount attacker -> slay immediately forbidden & hidden; dismount -> immediately restored!
                M.attach(atk, M.newRecord("warhorse", { SkipTraits = true }));
                atk.getSkills().update();
                c.eq(slay.isUsable(), false, "mounted rider CANNOT use slay");
                c.eq(slay.isHidden(), true, "mounted rider hides slay");
                M.dismount(atk, "scripted");
                c.eq(slay.isUsable(), true, "dismounted rider immediately regains slay");
            }

            T.despawnUnit(atk);
            T.despawnUnit(cav);
            T.despawnUnit(farCav);
            T.despawnUnit(wolfR);
            T.despawnUnit(specCav);
        });
        _next();
    };

    // #29: Pincer angles (60/120/180), dead pinner invalid, per-round dedup; Hunt passive fatigue & +5 first hit.
    local function test_29_pincer_and_hunt( _arena, _next )
    {
        T.caseRun(29, "test_29_pincer_and_hunt", function(c)
        {
            local center = ::Tactical.getTileSquare(_arena.X + 5, _arena.Y + 3);
            local target = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, center.SquareCoords.X, center.SquareCoords.Y);
            local walker = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, center.getNextTile(0).SquareCoords.X, center.getNextTile(0).SquareCoords.Y);
            local rider = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 1, _arena.Y + 3);
            T.equipLoadout(walker, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            T.equipLoadout(rider, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            M.attach(rider, M.newRecord("dire_mount_wolf", { SkipTraits = true }));

            local walkers = M.getPincerWalkers(rider, target);
            c.eq(walkers.len(), 1, "1 pinning ally found adjacent to target");
            c.eq(M.getPincerTier(walkers, target, center.getNextTile(1)), 0, "60 deg gap (dir 0 vs 1) -> Tier 0");
            c.eq(M.getPincerTier(walkers, target, center.getNextTile(2)), 1, "120 deg gap (dir 0 vs 2) -> Tier 1");
            c.eq(M.getPincerTier(walkers, target, center.getNextTile(3)), 2, "180 deg gap (dir 0 vs 3) -> Tier 2");
            c.eq(M.isPincer(walkers, target, center.getNextTile(1)), false, "60 deg gap (dir 0 vs 1) is NOT pincer");
            c.eq(M.isPincer(walkers, target, center.getNextTile(2)), true, "120 deg gap (dir 0 vs 2) IS pincer");
            c.eq(M.isPincer(walkers, target, center.getNextTile(3)), true, "180 deg gap (dir 0 vs 3) IS pincer");

            // Allied cavalry ALSO qualifies as pinner, and multiple pinners take max(gap) without stacking.
            local allyCav = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, center.getNextTile(1).SquareCoords.X, center.getNextTile(1).SquareCoords.Y);
            T.equipLoadout(allyCav, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            M.attach(allyCav, M.newRecord("warhorse", { SkipTraits = true }));
            local allPinners = M.getPincerWalkers(rider, target);
            c.eq(allPinners.len(), 2, "both allied walker and allied cavalry qualify as pinners");
            // Landing at dir 4: vs walker(dir 0)=gap 2 (120°), vs allyCav(dir 1)=gap 3 (180°) -> takes max Tier 2!
            c.eq(M.getPincerTier(allPinners, target, center.getNextTile(4)), 2, "multi-ally takes max(gap) -> Tier 2 (180° via allied cavalry)");
            T.despawnUnit(allyCav);

            // Pincer ram multiplier: 120° (+25%) and 180° (+50%), floored; Braced disables Pincer multiplier & Speed.
            local r0 = M.ram({ Family = "horse", Tier = 2, Distance = 3, Turned = false, WheelBonus = false, Startled = false, Weight = 0, Hooves = false, Braced = false, Initiative = 60, PincerTier = 0 });
            local r120 = M.ram({ Family = "horse", Tier = 2, Distance = 3, Turned = false, WheelBonus = false, Startled = false, Weight = 0, Hooves = false, Braced = false, Initiative = 60, PincerTier = 1 });
            local r180 = M.ram({ Family = "horse", Tier = 2, Distance = 3, Turned = false, WheelBonus = false, Startled = false, Weight = 0, Hooves = false, Braced = false, Initiative = 60, PincerTier = 2 });
            c.eq(r0.Total, 28, "base ram 12+10+6=28");
            c.eq(r120.Total, 35, "120° pincer ram floor(28*1.25)=35");
            c.eq(r180.Total, 42, "180° pincer ram floor(28*1.50)=42");

            // Shield + Shieldwall MDef bypass (25% / 50%) and hitchance consistency.
            T.equipLoadout(target, "scripts/items/weapons/arming_sword", "scripts/items/shields/heater_shield", "scripts/items/armor/linen_tunic", null);
            target.getSkills().add(::new("scripts/skills/effects/shieldwall_effect"));
            target.getSkills().update();
            local atkSk = rider.getSkills().getSkillByID("actives.slash");
            local shDef = M.getTargetShieldDefense(target, atkSk);
            c.ok(shDef >= 30, "heater shield + shieldwall total MDef >= 30 (got " + shDef + ")");
            local pB1 = M.getPincerBonus(1, target, atkSk);
            local pB2 = M.getPincerBonus(2, target, atkSk);
            c.eq(pB1.Hit, 5, "120° hit +5");
            c.eq(pB1.ShieldBypass, M.floor(shDef * 0.25).tointeger(), "120° ignores 25% shield+shieldwall MDef");
            c.eq(pB1.Morale, -10, "120° morale -10");
            c.eq(pB1.MoraleHooves, -18, "120° + Hooves morale -18");
            c.eq(pB2.Hit, 10, "180° hit +10");
            c.eq(pB2.ShieldBypass, M.floor(shDef * 0.50).tointeger(), "180° ignores 50% shield+shieldwall MDef");
            c.eq(pB2.Morale, -15, "180° morale -15");
            c.eq(pB2.MoraleHooves, -22, "180° + Hooves morale -22");

            // Verify live preview hitchance == live weapon-phase hitchance for 120° and 180° vs Shield + Shieldwall.
            if (atkSk != null)
            {
                rider.getBaseProperties().MeleeSkill = 80;
                target.getBaseProperties().MeleeDefense = 10;
                rider.getSkills().update();
                target.getSkills().update();
                local hit0 = M.getChargeWeaponHitchance(rider, target, { Landing = center.getNextTile(1), Pincer = false, PincerTier = 0, Startled = false });
                local hit1 = M.getChargeWeaponHitchance(rider, target, { Landing = center.getNextTile(2), Pincer = true, PincerTier = 1, Startled = false });
                local hit2 = M.getChargeWeaponHitchance(rider, target, { Landing = center.getNextTile(3), Pincer = true, PincerTier = 2, Startled = false });
                c.ok(hit1 > hit0, "120° rear-charge preview hit (" + hit1 + ") > 60° non-pincer (" + hit0 + ")");
                c.ok(hit2 > hit1, "180° rear-charge preview hit (" + hit2 + ") > 120° (" + hit1 + ")");
                // Compare live weapon-phase applyAttackModifiers delta for 180° vs non-pincer.
                local prevCharge = M.Battle.Charge;
                M.Battle.Charge = { Phase = "weapon", Rider = rider, Target = target, State = M.getState(rider), Pincer = false, PincerTier = 0 };
                local pNo = rider.getSkills().buildPropertiesForUse(atkSk, target);
                M.Battle.Charge = { Phase = "weapon", Rider = rider, Target = target, State = M.getState(rider), Pincer = true, PincerTier = 2 };
                local p180 = rider.getSkills().buildPropertiesForUse(atkSk, target);
                M.Battle.Charge = prevCharge;
                c.approx(p180.MeleeSkill - pNo.MeleeSkill, 10.0 + pB2.ShieldBypass, 0.2, "live weapon phase applies +10 hit + 50% shield+shieldwall bypass");
            }

            // Verify checkChargeMorale passes exact penalties (-10 / -15 without Hooves; -18 / -22 with Hooves).
            local dummyTile = center.getNextTile(3);
            local origRiderTile = rider.getTile();
            c.ok(T.placeAt(rider, dummyTile.SquareCoords.X, dummyTile.SquareCoords.Y) != null, "landing tile is free for the rider");
            c.eq(rider.getTile().getDistanceTo(target.getTile()), 1, "rider stands next to the target before the morale checks");
            local capturedMorale = [];
            local origCheckMorale = target.checkMorale;
            target.checkMorale = function( _change, _difficulty, _type = 0, _showIconBeforeMoraleIcon = "", _noNewLine = false )
            {
                capturedMorale.push(_difficulty);
                return false;
            };
            if (target.getID() in M.Battle.MoraleRounds) delete M.Battle.MoraleRounds[target.getID()];
            M.checkChargeMorale({ Rider = rider, Target = target, TargetID = target.getID(), State = M.getState(rider), Pincer = true, PincerTier = 1, DeathRide = false }, dummyTile);
            M.checkChargeMorale({ Rider = rider, Target = target, TargetID = target.getID(), State = M.getState(rider), Pincer = true, PincerTier = 2, DeathRide = false }, dummyTile);
            T.givePerk(rider, "scripts/skills/perks/perk_pale_iron_hooves");
            c.eq(capturedMorale.len(), 2, "both checks without iron hooves arrived, distance " + rider.getTile().getDistanceTo(target.getTile()));
            if (target.getID() in M.Battle.MoraleRounds) delete M.Battle.MoraleRounds[target.getID()];
            M.checkChargeMorale({ Rider = rider, Target = target, TargetID = target.getID(), State = M.getState(rider), Pincer = true, PincerTier = 1, DeathRide = false }, dummyTile);
            if (target.getID() in M.Battle.MoraleRounds) delete M.Battle.MoraleRounds[target.getID()];
            M.checkChargeMorale({ Rider = rider, Target = target, TargetID = target.getID(), State = M.getState(rider), Pincer = true, PincerTier = 2, DeathRide = false }, dummyTile);
            target.checkMorale = origCheckMorale;
            T.placeAt(rider, origRiderTile.SquareCoords.X, origRiderTile.SquareCoords.Y);
            rider.getSkills().removeByID(M.Perk.Hooves);
            rider.getSkills().update();
            c.eq(capturedMorale.len(), 4, "captured 4 morale checks");
            if (capturedMorale.len() == 4)
            {
                c.eq(capturedMorale[0], -10, "120° morale penalty == -10");
                c.eq(capturedMorale[1], -15, "180° morale penalty == -15");
                c.eq(capturedMorale[2], -18, "120° + Hooves morale penalty == -18");
                c.eq(capturedMorale[3], -22, "180° + Hooves morale penalty == -22");
            }
            target.getSkills().removeByID("effects.shieldwall");
            target.getSkills().update();

            // Per-round dedup.
            M.Battle.PincerRounds[target.getID()] <- ::Time.getRound();
            c.eq(M.isPincer(walkers, target, center.getNextTile(3)), false, "same target cannot be pincered twice in same round");
            delete M.Battle.PincerRounds[target.getID()];

            // Pinner stunned/dead invalidates pincer.
            walker.getBaseProperties().IsStunned = true;
            walker.getSkills().update();
            c.eq(M.isPincer(walkers, target, center.getNextTile(3)), false, "stunned pinner invalidates pincer");
            walker.getBaseProperties().IsStunned = false;
            walker.getSkills().update();

            // Hunt passive: approaching fleeing movement fatigue refund removed (HuntFatigue == 0); first hit +5 preserved.
            c.eq(M.Families.horse.HuntFatigue, 0, "horse HuntFatigue disabled (0)");
            c.eq(M.Families.wolf.HuntFatigue, 0, "wolf HuntFatigue disabled (0)");
            c.eq(M.Families.hyena.HuntFatigue, 0, "hyena HuntFatigue disabled (0)");
            target.m.MoraleState = ::Const.MoraleState.Fleeing;
            local st = M.getState(rider);
            st.Turn = M.newTurnState();
            local tFrom = ::Tactical.getTileSquare(_arena.X + 2, _arena.Y + 3);
            local tNear = ::Tactical.getTileSquare(_arena.X + 3, _arena.Y + 3);
            local tFar = ::Tactical.getTileSquare(_arena.X + 1, _arena.Y + 3);
            st.StepTile = tFrom;
            rider.setFatigue(20);
            M.onStep(rider, st, tNear, 2, 4); // approaching fleeing enemy no longer refunds fatigue
            c.eq(rider.getFatigue(), 20, "approaching fleeing enemy refunds 0 fatigue after removal");
            st.StepTile = tFrom;
            rider.setFatigue(20);
            M.onStep(rider, st, tFar, 2, 4); // moving away -> 0 refund
            c.eq(rider.getFatigue(), 20, "moving away from fleeing enemy refunds 0 fatigue");

            // Hunt first-attack +5 hit vs fleeing target, consumed on attack roll.
            local slash = rider.getSkills().getSkillByID("actives.slash");
            if (slash != null)
            {
                local pHunt = rider.getSkills().buildPropertiesForUse(slash, target);
                M.onAttackRolled(slash, { User = rider, Target = target });
                c.eq(st.Turn.HuntUsed, true, "HuntUsed set on first attack roll vs fleeing");
                local pAfter = rider.getSkills().buildPropertiesForUse(slash, target);
                c.approx(pHunt.MeleeSkill - pAfter.MeleeSkill, 5.0, 0.2, "Hunt first attack gives +5 hit vs fleeing");
            }

            T.despawnUnit(target);
            T.despawnUnit(walker);
            T.despawnUnit(rider);
        });
        _next();
    };

    // #30: Turning rules, camel 2-tile startle aura, push/block vs immune, non-mutating preview.
    local function test_30_charge_path_turn_startle_block( _arena, _next )
    {
        T.caseRun(30, "test_30_charge_path_turn_startle_block", function(c)
        {
            // Turning ram downgrade: horse downgrades 1 tier, wolf does not, boar strictly straight.
            local hStraight = M.ram({ Family = "horse", Tier = 2, Distance = 3, Turned = false, WheelBonus = false, Startled = false, Weight = 0, Hooves = false, Braced = false });
            local hTurn = M.ram({ Family = "horse", Tier = 2, Distance = 3, Turned = true, WheelBonus = false, Startled = false, Weight = 0, Hooves = false, Braced = false });
            local hTurn2 = M.ram({ Family = "horse", Tier = 2, Distance = 2, Turned = true, WheelBonus = false, Startled = false, Weight = 0, Hooves = false, Braced = false });
            local wTurn = M.ram({ Family = "wolf", Tier = 2, Distance = 3, Turned = true, WheelBonus = false, Startled = false, Weight = 0, Hooves = false, Braced = false });
            c.eq(hStraight.Distance, 12, "horse 3-tile straight D=12");
            c.eq(hTurn.Distance, 6, "horse 3-tile turned downgrades D 12->6");
            c.eq(hTurn2.Distance, 0, "horse 2-tile turned downgrades D 6->0");
            c.eq(wTurn.Distance, 8, "wolf 3-tile turned keeps D=8");
            c.eq(M.Families.boar.Charge.Turn, "none", "boar strictly straight (Turn==none)");

            // Camel startle aura: halves horse Distance when charging from outside into 2-tile aura, reduces mount reach -1.
            local hStartled = M.ram({ Family = "horse", Tier = 3, Distance = 4, Turned = false, WheelBonus = false, Startled = true, Weight = 62, Hooves = true, Braced = false });
            c.eq(hStartled.Distance, 9, "startled horse 4-tile D halved 18->9");
            c.eq(hStartled.Tier, 18, "startled keeps Tier=18");
            c.eq(hStartled.Weight, 20, "mass-based impact: hStartled.Weight = 20");
            local wStartled = M.ram({ Family = "wolf", Tier = 2, Distance = 4, Turned = false, WheelBonus = false, Startled = true, Weight = 20, Hooves = true, Braced = false });
            c.eq(wStartled.Distance, 12, "camel startle does NOT affect wolves");

            // Live camel aura detection & non-mutating planCharge preview.
            local horseR = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 3);
            local camelR = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 4, _arena.Y + 3);
            T.equipLoadout(horseR, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            T.equipLoadout(camelR, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            M.attach(horseR, M.newRecord("warhorse", { SkipTraits = true }));
            // Attach any camel mount (register temporary probe camel if P2 camel not yet loaded).
            local camelID = ("camel" in M.Mounts) ? "camel" : null;
            if (camelID != null)
            {
                M.attach(camelR, M.newRecord(camelID, { SkipTraits = true }));
                c.eq(M.isStartled(horseR), true, "horse within 2 tiles of hostile camel is startled");
                c.eq(M.getMountedBonus(horseR).Reach, 1, "startled horse mount reach reduced 2->1");
            }
            else
            {
                c.eq(M.Families.camel.StartlesHorses, true, "camel family has StartlesHorses=true");
            }

            // Plan preview does not consume cooldown or Turn flags.
            local stH = M.getState(horseR);
            local beforeCR = stH.ChargeRound;
            local chargeSk = horseR.getSkills().getSkillByID(M.ChargeID);
            if (chargeSk != null)
            {
                chargeSk.getHitFactors(camelR.getTile());
                c.eq(stH.ChargeRound, beforeCR, "getHitFactors preview does not consume cooldown");
            }

            // Immune target on planChargePush gets +10 fat and does NOT trigger Blocked stun.
            local targetImm = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 5, _arena.Y + 5);
            targetImm.getBaseProperties().IsImmuneToKnockBackAndGrab = true;
            targetImm.getSkills().update();
            targetImm.setFatigue(10);
            local fakeCharge = { Rider = horseR, Target = targetImm, Blocked = false };
            local pushDst = M.planChargePush(fakeCharge, 2);
            c.eq(pushDst, null, "knockback-immune target is not pushed");
            c.eq(fakeCharge.Blocked, false, "knockback-immune target does NOT trigger Blocked stun");
            c.eq(targetImm.getFatigue(), 20, "knockback-immune target receives +10 fatigue");

            T.despawnUnit(horseR);
            T.despawnUnit(camelR);
            T.despawnUnit(targetImm);
        });
        _next();
    };

    // #49: Spear Mastery interaction (slay does NOT inherit/consume free thrust), dual-wield offhand AP tax.
    local function test_49_spear_mastery_and_dual_wield( _arena, _next )
    {
        T.caseRun(49, "test_49_spear_mastery_and_dual_wield", function(c)
        {
            local bro = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 3);
            T.equipLoadout(bro, "scripts/items/weapons/rf_swordstaff", null, "scripts/items/armor/linen_tunic", null);
            bro.getSkills().add(::new("scripts/skills/perks/perk_mastery_spear"));
            bro.getSkills().update();

            local slay = bro.getSkills().getSkillByID(M.SlayID);
            c.ok(slay != null, "rf_swordstaff grants slay via overhead cutting attack");
            if (slay != null)
            {
                c.ok(slay.m.Mastery != "IsSpecializedInSpears", "rf_swordstaff slay does NOT use Spear mastery");
                c.eq(slay.getDamageType().contains(::Const.Damage.DamageType.Cutting), true, "slay DamageType contains Cutting");
                c.eq(slay.getDamageType().contains(::Const.Damage.DamageType.Piercing), false, "slay DamageType excludes Piercing");
                c.ok(slay.getActionPointCost() > 0, "slay is NEVER 0-AP free spear thrust");
            }

            // Dual-wielding offhand weapon pays +1 AP tax even with Mounted Combat (Mounted Combat waives mainhand only).
            try { T.givePerk(bro, "scripts/skills/perks/perk_bp_aug_two_weapon_fighter"); } catch (eDW) {}
            T.equipLoadout(bro, "scripts/items/weapons/arming_sword", "scripts/items/weapons/dagger", "scripts/items/armor/linen_tunic", null);
            M.attach(bro, M.newRecord("warhorse", { SkipTraits = true }));
            T.givePerk(bro, "scripts/skills/perks/perk_pale_mounted_combat");
            bro.getSkills().update();
            local taxed = M.getTaxedSkills(bro, M.getState(bro));
            local mainTaxed = false, offTaxed = false;
            foreach (sk in taxed)
            {
                local desc = M.describeAttack(sk, bro);
                if (desc.Slot == "main") mainTaxed = true;
                if (desc.Slot == "off") offTaxed = true;
            }
            c.eq(mainTaxed, false, "Mounted Combat exempts mainhand melee weapon skills");
            c.eq(offTaxed, true, "Mounted Combat does NOT exempt offhand weapon skills (+1 AP tax remains)");

            // Charge AP = weapon-1 skill AP + 1 within 5-7; the mounted +1 AP tax never counts twice.
            local chargeSk = bro.getSkills().getSkillByID(M.ChargeID), report = "";
            foreach (entry in [
                ["arming_sword", 4, 5], ["fighting_spear", 4, 5], ["dagger", 4, 5], ["ancient/rhomphaia", 4, 5], ["warbrand", 4, 5], ["longsword", 4, 5],
                ["two_handed_wooden_flail", 5, 6], ["rf_greatsword", 5, 6], ["billhook", 6, 7], ["greatsword", 6, 7], ["greataxe", 6, 7], ["two_handed_hammer", 6, 7]
            ])
            {
                T.equipLoadout(bro, "scripts/items/weapons/" + entry[0], null, null, null);
                foreach (hasCombat in [true, false])
                {
                    if (hasCombat != M.hasPerk(bro, "Combat"))
                    {
                        if (hasCombat) T.givePerk(bro, "scripts/skills/perks/perk_pale_mounted_combat");
                        else bro.getSkills().removeByID(M.Perk.Combat);
                    }
                    bro.getSkills().update();
                    local atk = M.getChargeAttack(bro), who = entry[0] + (hasCombat ? " with" : " without") + " Mounted Combat";
                    c.ok(atk != null, who + " has a charge attack");
                    if (atk == null)
                        continue;
                    c.eq(atk.m.ActionPointCost, entry[1] + (hasCombat ? 0 : 1), who + ": swing AP on horseback");
                    c.eq(M.getSwingAP(atk, bro), entry[1], who + ": swing AP without the mounted tax");
                    c.eq(chargeSk.getActionPointCost(), entry[2], who + ": charge AP");
                    bro.setActionPoints(entry[2]);
                    c.eq(chargeSk.isAffordable(), true, who + ": affordable at exactly that AP");
                    bro.setActionPoints(entry[2] - 1);
                    c.eq(chargeSk.isAffordable(), false, who + ": not affordable one AP short");
                    if (hasCombat)
                        report += entry[0] + "=" + atk.getID() + ":" + atk.m.ActionPointCost + ">" + chargeSk.getActionPointCost() + " ";
                }
                T.givePerk(bro, "scripts/skills/perks/perk_pale_mounted_combat");
            }
            // Discounts never go below 5, and a spear thrust made free by its mastery still counts at full price.
            T.equipLoadout(bro, "scripts/items/weapons/dagger", null, null, null);
            T.givePerk(bro, "scripts/skills/perks/perk_mastery_dagger");
            bro.getSkills().update();
            c.eq(chargeSk.getActionPointCost(), 5, "mastered dagger keeps the floor of 5");
            T.equipLoadout(bro, "scripts/items/weapons/spetum", null, null, null);
            bro.getSkills().update();
            local prong = M.getChargeAttack(bro), fullPrice = prong.getBaseValue("ActionPointCost");
            prong.m.ActionPointCost = 0;
            c.eq(chargeSk.getActionPointCost(), ::Math.max(5, ::Math.min(7, fullPrice + 1)), "free spear thrust (base " + fullPrice + ") does not discount the charge");
            bro.getSkills().update();

            // Dual-wielding (Huge 2H+2H, 2H+1H, or 1H+dagger where offhand has lower AP or precedes mainhand in m.Skills)
            // must still resolve the mainhand melee charge attack instead of reporting "需要主手近战武器".
            local hugeBro = T.spawnUnit("scripts/entity/tactical/player", ::Const.Faction.Player, _arena.X + 3, _arena.Y + 3);
            hugeBro.setStartValuesEx(["sellsword_background"], false);
            hugeBro.getSkills().add(::new("scripts/skills/traits/huge_trait"));
            hugeBro.getSkills().add(::new("scripts/skills/perks/perk_bp_aug_two_weapon_fighter"));
            hugeBro.getSkills().add(::new("scripts/skills/perks/perk_pale_mounted_combat"));
            M.attach(hugeBro, M.newRecord("war_boar", { SkipTraits = true }));
            hugeBro.setActionPoints(9);
            hugeBro.setFatigue(0);
            local dwCases = [
                ["2hHammer_MH__armingSword_OH", "scripts/items/weapons/two_handed_hammer", "scripts/items/weapons/arming_sword", "actives.smite"],
                ["skullHammer_MH__spikedMace_OH", "scripts/items/weapons/barbarians/skull_hammer", "scripts/items/weapons/barbarians/two_handed_spiked_mace", "actives.smite"],
                ["armingSword_MH__dagger_OH", "scripts/items/weapons/arming_sword", "scripts/items/weapons/dagger", "actives.slash"]
            ];
            foreach (dc in dwCases)
            {
                local hInv = hugeBro.getItems();
                local oldOh = hInv.getItemAtSlot(::Const.ItemSlot.Offhand);
                if (oldOh != null && oldOh != -1) hInv.unequip(oldOh);
                local oldMh = hInv.getItemAtSlot(::Const.ItemSlot.Mainhand);
                if (oldMh != null && oldMh != -1) hInv.unequip(oldMh);
                hInv.m.Items[::Const.ItemSlot.Offhand][0] = null;
                hugeBro.getSkills().update();
                hInv.equip(::new(dc[1]));
                hInv.equip(::new(dc[2]));
                hugeBro.getSkills().update();
                // Also force offhand skills before mainhand skills to mirror post-swap / deserialized ordering.
                local skArr = hugeBro.getSkills().m.Skills;
                local ohIdx = -1, mhIdx = -1;
                foreach (idx, sk in skArr)
                {
                    if (sk == null || sk.isGarbage() || !sk.isAttack()) continue;
                    local d = M.describeAttack(sk, hugeBro);
                    if (ohIdx == -1 && d.Slot == "off") ohIdx = idx;
                    if (mhIdx == -1 && d.Slot == "main" && sk.getID() == dc[3]) mhIdx = idx;
                }
                if (ohIdx > mhIdx && mhIdx >= 0)
                {
                    local ohSk = skArr[ohIdx];
                    skArr.remove(ohIdx);
                    skArr.insert(mhIdx, ohSk);
                }
                local dwAtk = M.getChargeAttack(hugeBro);
                local dwBlk = M.getChargeBlock(hugeBro);
                local dwCost = M.chargeCost(M.getState(hugeBro), hugeBro);
                c.ok(dwAtk != null && dwAtk.getID() == dc[3], dc[0] + ": charge resolves mainhand " + dc[3]);
                c.eq(dwBlk, null, dc[0] + ": charge is NOT blocked");
                c.ok(dwCost != null && dwCost.RiderFatigue > 0, dc[0] + ": charge rider fatigue > 0");
            }
            T.despawnUnit(hugeBro);

            c.note(report + "spetum base=" + fullPrice);

            T.despawnUnit(bro);
        });
        _next();
    };

    // #57: Guaranteed ram hit (50 trials vs high MDef + Shieldwall), lethal ram skips weapon, repelled skips ram.
    local function test_57_ram_guaranteed_and_split_phases( _arena, _next )
    {
        T.caseRun(57, "test_57_ram_guaranteed_and_split_phases", function(c)
        {
            local target = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 4, _arena.Y + 3);
            T.equipLoadout(target, "scripts/items/weapons/arming_sword", "scripts/items/shields/heater_shield", null, null);
            target.getBaseProperties().MeleeDefense = 95;
            target.getBaseProperties().Hitpoints = 5000;
            target.getSkills().add(::new("scripts/skills/effects/shieldwall_effect"));
            target.getSkills().update();
            target.setHitpoints(5000);

            local rider = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 3, _arena.Y + 3);
            M.attach(rider, M.newRecord("knight_warhorse", { SkipTraits = true }));
            local chargeSk = rider.getSkills().getSkillByID(M.ChargeID);
            local hitsLanded = 0;
            for (local i = 0; i < 50; ++i)
            {
                local hpBefore = target.getHitpoints();
                local hit = M.makeHit(15, 0.2);
                hit.Injuries = ::Const.Injury.BluntBody;
                target.onDamageReceived(rider, chargeSk, hit);
                if (target.getHitpoints() == hpBefore - 15)
                    hitsLanded += 1;
            }
            c.eq(hitsLanded, 50, "all 50/50 ram hits landed unconditionally with exact 15 dmg vs 95 MDef + Shieldwall");

            // Lethal ram causes isTargetFit == false so strikeCharge skips weapon roll.
            target.setHitpoints(5);
            local killHit = M.makeHit(15, 0.2);
            target.onDamageReceived(rider, chargeSk, killHit);
            local probeCharge = { Rider = rider, Target = target, TargetID = target.getID(), State = M.getState(rider) };
            c.eq(M.isTargetFit(probeCharge), false, "target killed by ram fails isTargetFit so weapon strike is skipped");

            T.despawnUnit(rider);
            T.despawnUnit(target);
        });
        _next();
    };

    // #58: Post-ram recheck (target dismounts during ram -> weapon phase treats target as walker; death skips weapon).
    local function test_58_post_ram_recheck( _arena, _next )
    {
        T.caseRun(58, "test_58_post_ram_recheck", function(c)
        {
            local rider = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 3);
            local target = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 3, _arena.Y + 3);
            rider.getBaseProperties().IsAffectedByReach = false;
            T.equipLoadout(rider, "scripts/items/weapons/fighting_spear", null, "scripts/items/armor/linen_tunic", null);
            T.equipLoadout(target, "scripts/items/weapons/arming_sword", null, null, null);
            target.getBaseProperties().Hitpoints = 200;
            target.getSkills().update();
            target.setHitpoints(200);
            M.attach(rider, M.newRecord("warhorse", { SkipTraits = true }));
            M.attach(target, M.newRecord("warhorse", { SkipTraits = true, Dur = 4 }));

            local thrust = rider.getSkills().getSkillByID("actives.thrust");
            local preProps = rider.getSkills().buildPropertiesForUse(thrust, target);
            c.eq(M.isCavalry(target), true, "target mounted before ram");

            // Apply ram damage = 15 (35% share = 5 >= 4 Dur -> target dismounts while staying alive!).
            local ramHit = M.makeHit(15, 0.2);
            target.onDamageReceived(rider, rider.getSkills().getSkillByID(M.ChargeID), ramHit);
            c.eq(M.isMounted(target), false, "ram dismounted target");
            c.eq(target.isAlive(), true, "target survived ram on foot");

            // Weapon phase re-evaluation sees target as walker: no x1.50 anti-cav, no +5 spear hit, rider regains +2 mount reach!
            local postProps = rider.getSkills().buildPropertiesForUse(thrust, target);
            c.approx(preProps.DamageTotalMult / postProps.DamageTotalMult, 1.5, 0.02, "post-ram dismounted target loses x1.50 anti-cav mult");
            c.approx(preProps.MeleeSkill - postProps.MeleeSkill, 5.0, 0.2, "post-ram dismounted target loses +5 spear-vs-cav hit");
            c.eq(postProps.Reach - preProps.Reach, 2, "post-ram spearman regains +2 mount reach vs newly-dismounted walker");

            T.despawnUnit(rider);
            T.despawnUnit(target);
        });
        _next();
    };

    // #59: Brace reduction numbers (46->15, 15->0, wolf cap 15->7), spearwall x0.5 x1.5 x0.75, single-reaction dedup.
    local function test_59_brace_reduction_and_caps( _arena, _next )
    {
        T.caseRun(59, "test_59_brace_reduction_and_caps", function(c)
        {
            // Draft 35 Section 12 #59 exact braced values.
            local hHooves = M.ram({ Family = "horse", Tier = 3, Distance = 4, Turned = false, WheelBonus = false, Startled = false, Weight = 62, Hooves = true, Braced = false });
            local hHoovesBr = M.ram({ Family = "horse", Tier = 3, Distance = 4, Turned = false, WheelBonus = false, Startled = false, Weight = 62, Hooves = true, Braced = true, Initiative = 170, PincerTier = 2 });
            local hNoHoovesBr = M.ram({ Family = "horse", Tier = 3, Distance = 4, Turned = false, WheelBonus = false, Startled = false, Weight = 62, Hooves = false, Braced = true, Initiative = 170 });
            local wCapBr = M.ram({ Family = "wolf", Tier = 2, Distance = 4, Turned = false, WheelBonus = false, Startled = false, Weight = 30, Hooves = true, Braced = true, Initiative = 150 });
            local w23Br = M.ram({ Family = "wolf", Tier = 2, Distance = 4, Turned = false, WheelBonus = false, Startled = false, Weight = 23, Hooves = true, Braced = true, Initiative = 150 });

            c.eq(hHooves.Total, 56, "mass-based impact: hHooves.Total = 56");
            c.eq(hHoovesBr.Speed, 0, "braced zeroes Speed even at Init 170");
            c.eq(hHoovesBr.Total, 10, "mass-based impact: hHoovesBr.Total = 10");
            c.eq(hNoHoovesBr.Total, 7, "mass-based impact: hNoHoovesBr.Total = 7");
            c.eq(wCapBr.Total, 4, "mass-based impact: wCapBr.Total = 4");
            c.eq(w23Br.Total, 3, "mass-based impact: w23Br.Total = 3");

            // Live BlocksSpears x0.75 during spearwall reaction (and non-double-halving on brace reaction).
            local def = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 4, _arena.Y + 3);
            local rider = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 3, _arena.Y + 3);
            T.equipLoadout(def, "scripts/items/weapons/fighting_spear", null, "scripts/items/armor/linen_tunic", null);
            T.equipLoadout(rider, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            local rec = M.newRecord("knight_warhorse", { SkipTraits = true });
            M.putArmor(rec, M.newArmorRecord("knight_barding", { Val = 120 }));
            M.attach(rider, rec);

            local thrust = def.getSkills().getSkillByID("actives.thrust");
            if (thrust != null)
            {
                // Ordinary spear attack: NO BlocksSpears reduction.
                M.Battle.Reaction = null;
                local pNorm = def.getSkills().buildPropertiesForUse(thrust, rider);
                // Spearwall reaction: BlocksSpears applies x0.75!
                M.Battle.Reaction = { Type = "spearwall", Defender = def, Target = rider };
                local pSW = def.getSkills().buildPropertiesForUse(thrust, rider);
                c.approx(pSW.DamageTotalMult / pNorm.DamageTotalMult, 0.75, 0.02, "knight_barding BlocksSpears multiplies spearwall reaction by 0.75");
                // Brace reaction: BlocksSpears applies x0.75!
                M.Battle.Reaction = { Type = "brace", Defender = def, Target = rider };
                local pBr = def.getSkills().buildPropertiesForUse(thrust, rider);
                c.approx(pBr.DamageTotalMult / pNorm.DamageTotalMult, 0.75, 0.02, "knight_barding BlocksSpears multiplies brace reaction by 0.75");
                // Active spearwall against cavalry cancels out-of-turn x0.5 halving (net x2.0 vs old spearwall, x0.75 with BlocksSpears).
                local wolfRider = T.spawnUnit("scripts/entity/tactical/enemies/goblin_wolfrider", ::Const.Faction.Enemy, _arena.X + 4, _arena.Y + 3);
                M.Battle.Reaction = null;
                local pWolfBase = def.getSkills().buildPropertiesForUse(thrust, wolfRider);

                local swEff = ::new("scripts/skills/effects/spearwall_effect");
                def.getSkills().add(swEff);
                M.Battle.Reaction = { Type = "spearwall", Defender = def, Target = rider };
                local pSwActive = def.getSkills().buildPropertiesForUse(thrust, rider);
                c.approx(pSwActive.DamageTotalMult / pNorm.DamageTotalMult, 0.75, 0.02, "active spearwall vs cavalry cancels out-of-turn halving while keeping BlocksSpears x0.75");
                c.eq(M.getHitKind(thrust, rider), "spearwall", "getHitKind returns spearwall during spearwall reaction");
                // Vanilla Goblin Wolfrider (isCavalry=true, PaleMountState=null) also cancels spearwall out-of-turn x0.5 halving (parity with Rust mount_attack_mult).
                M.Battle.Reaction = null;
                local pWolfHalved = def.getSkills().buildPropertiesForUse(thrust, wolfRider);
                c.approx(pWolfHalved.DamageTotalMult / pWolfBase.DamageTotalMult, 0.50, 0.02, "spearwall halves out-of-turn damage without cavalry reaction");
                M.Battle.Reaction = { Type = "spearwall", Defender = def, Target = wolfRider };
                local pWolfSw = def.getSkills().buildPropertiesForUse(thrust, wolfRider);
                c.approx(pWolfSw.DamageTotalMult / pWolfBase.DamageTotalMult, 1.0, 0.02, "active spearwall vs vanilla goblin_wolfrider also cancels out-of-turn halving");
                T.despawnUnit(wolfRider);
                local swSkill = def.getSkills().getSkillByID("actives.spearwall");
                if (swSkill != null)
                {
                    local hasSwAntiCavTip = false;
                    foreach (entry in swSkill.getTooltip())
                        if (("text" in entry) && typeof entry.text == "string" && entry.text.find("对骑兵") != null && entry.text.find("+70%") != null)
                            hasSwAntiCavTip = true;
                    c.ok(hasSwAntiCavTip, "actives.spearwall tooltip displays anti-cavalry +70% rule when riders on field");
                }
                def.getSkills().remove(swEff);
                M.Battle.Reaction = null;
            }

            // Already reacted via spearwall => braceCharge skips defender.
            local probeCharge = { Rider = rider, Target = def, Reacted = {}, Braced = false };
            probeCharge.Reacted[def.getID()] <- "spearwall";
            M.braceCharge(probeCharge);
            c.eq(probeCharge.Braced, false, "defender that already executed spearwall does NOT also brace");

            T.despawnUnit(def);
            T.despawnUnit(rider);
        });
        _next();
    };

    // #60: Full weapon anti-cavalry & Slay eligibility catalog check across real weapons.
    local function test_60_weapon_anti_cavalry_catalog( _arena, _next )
    {
        T.caseRun(60, "test_60_weapon_anti_cavalry_catalog", function(c)
        {
            local specs = [
                { Script = "scripts/items/weapons/fighting_spear", Slay = false, Mult = 1.5, Hit5 = true, Label = "fighting_spear" },
                { Script = "scripts/items/weapons/warfork", Slay = false, Mult = 1.5, Hit5 = true, Label = "warfork" },
                { Script = "scripts/items/weapons/pike", Slay = false, Mult = 1.5, Hit5 = false, Label = "pike" },
                { Script = "scripts/items/weapons/rf_swordstaff", Slay = true, Mult = 1.25, Hit5 = false, Label = "rf_swordstaff_slay" },
                { Script = "scripts/items/weapons/billhook", Slay = true, Mult = 1.25, Hit5 = false, Label = "billhook_slay" },
                { Script = "scripts/items/weapons/hooked_blade", Slay = true, Mult = 1.25, Hit5 = false, Label = "hooked_blade_slay" },
                { Script = "scripts/items/weapons/longaxe", Slay = true, Mult = 1.25, Hit5 = false, Label = "longaxe_slay" },
                { Script = "scripts/items/weapons/oriental/polemace", Slay = false, Mult = 1.25, Hit5 = false, Label = "polemace" },
                { Script = "scripts/items/weapons/greataxe", Slay = true, Mult = 1.0, Hit5 = false, Label = "greataxe_slay" },
                { Script = "scripts/items/weapons/oriental/two_handed_scimitar", Slay = true, Mult = 1.0, Hit5 = false, Mastery = "IsSpecializedInCleavers", Label = "two_handed_scimitar_slay" },
                { Script = "scripts/items/weapons/ancient/crypt_cleaver", Slay = true, Mult = 1.0, Hit5 = false, Mastery = "IsSpecializedInCleavers", Label = "crypt_cleaver_slay" },
                { Script = "scripts/items/weapons/rf_kriegsmesser", Slay = true, Mult = 1.0, Hit5 = false, Mastery = "IsSpecializedInCleavers", Label = "rf_kriegsmesser_slay" },
                { Script = "scripts/items/weapons/military_cleaver", Slay = false, Mult = 1.0, Hit5 = false, Label = "military_cleaver_1h" },
                { Script = "scripts/items/weapons/arming_sword", Slay = false, Mult = 1.0, Hit5 = false, Label = "arming_sword" }
            ];
            local bro = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 3);
            foreach (sp in specs)
            {
                local w = null;
                try { w = ::new(sp.Script); } catch (eW) { w = null; }
                c.ok(w != null, "instantiate " + sp.Label);
                if (w == null)
                    continue;
                T.equipLoadout(bro, sp.Script, null, "scripts/items/armor/linen_tunic", null);
                local mainW = bro.getMainhandItem();
                local tpl = M.getSlayTemplate(mainW);
                c.eq(tpl != null, sp.Slay, sp.Label + " slay eligibility == " + sp.Slay);
                if (sp.Slay)
                {
                    local slaySk = bro.getSkills().getSkillByID(M.SlayID);
                    c.ok(slaySk != null, sp.Label + " equips pale_slay_mount");
                    if (slaySk != null)
                    {
                        local desc = M.describeAttack(slaySk, bro);
                        local mult = M.antiCavalryMult(desc.Spear || desc.Polearm, desc.Melee, desc.Piercing, desc.Long);
                        c.approx(mult, sp.Mult, 0.001, sp.Label + " slay antiCavalryMult == " + sp.Mult);
                        if ("Mastery" in sp)
                            c.eq(slaySk.m.Mastery, sp.Mastery, sp.Label + " slay mastery == " + sp.Mastery);
                    }
                }
            }
            // Firelance ranged blast gets x1.0.
            try
            {
                T.equipLoadout(bro, "scripts/items/weapons/oriental/firelance", null, "scripts/items/armor/linen_tunic", null);
                local ignite = bro.getSkills().getSkillByID("actives.ignite_firelance");
                if (ignite != null)
                {
                    local dIgn = M.describeAttack(ignite, bro);
                    c.approx(M.antiCavalryMult(dIgn.Spear || dIgn.Polearm, dIgn.Melee, dIgn.Piercing, dIgn.Long), 1.0, 0.001, "firelance ranged blast => x1.0");
                }
            }
            catch (eF) {}

            T.despawnUnit(bro);
        });
        _next();
    };

    // #61: Brace adjacency (other hostile adjacent disables brace, 2-tile threat does not, removal restores, 0 AP/0 Fat).
    local function test_61_brace_adjacency_and_zero_cost( _arena, _next )
    {
        T.caseRun(61, "test_61_brace_adjacency_and_zero_cost", function(c)
        {
            local def = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 5, _arena.Y + 3);
            local charger = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 3);
            local pinner = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 6, _arena.Y + 3);
            T.equipLoadout(def, "scripts/items/weapons/fighting_spear", null, "scripts/items/armor/linen_tunic", null);
            T.equipLoadout(charger, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            T.equipLoadout(pinner, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            M.attach(charger, M.newRecord("warhorse", { SkipTraits = true }));
            if (def.getID() in M.Battle.BraceRounds)
                delete M.Battle.BraceRounds[def.getID()];

            // Pinner adjacent to defender => canBrace == false, yet isBracing == true!
            c.eq(M.canBrace(def, charger), false, "another hostile adjacent disables passive brace");
            c.eq(M.isBracing(def), true, "bracing melee x1.35 still active while adjacent");
            c.ok(!(def.getID() in M.Battle.BraceRounds), "skipped brace does NOT consume round charge");

            // Move pinner to 2 tiles away (polearm threat only) => canBrace == true!
            c.ok(T.placeAt(pinner, _arena.X + 7, _arena.Y + 3) != null, "tile two steps away is free for the pinner");
            c.eq(M.canBrace(def, charger), true, "2-tile hostile does NOT block passive brace");

            // Move charger adjacent (simulating landing) and execute braceCharge: 0 AP & 0 Fatigue spent, consumes round charge!
            T.placeAt(charger, _arena.X + 4, _arena.Y + 3);
            T.ensureVisible(def, charger.getTile());
            def.setActionPoints(5);
            def.setFatigue(25);
            local probe = { Rider = charger, Target = def, Reacted = {}, Braced = false };
            M.braceCharge(probe);
            c.eq(def.getActionPoints(), 5, "passive brace costs 0 AP");
            c.eq(def.getFatigue(), 25, "passive brace costs 0 Fatigue");
            c.eq(M.Battle.BraceRounds[def.getID()], ::Time.getRound(), "brace consumes defender once-per-round counter");
            c.eq(M.canBrace(def, charger), false, "second charge same round cannot trigger brace again");

            T.despawnUnit(def);
            T.despawnUnit(charger);
            T.despawnUnit(pinner);
        });
        _next();
    };

    // #62: Spetum prong / overhead / slay switching and x1.25 + x2.0 non-stacking verification.
    local function test_62_spetum_three_strike_sequence( _arena, _next )
    {
        T.caseRun(62, "test_62_spetum_three_strike_sequence", function(c)
        {
            local atk = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 3);
            local cav = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 3, _arena.Y + 3);
            T.equipLoadout(atk, "scripts/items/weapons/rf_swordstaff", null, "scripts/items/armor/linen_tunic", null);
            M.attach(cav, M.newRecord("knight_warhorse", { SkipTraits = true }));

            local prong = atk.getSkills().getSkillByID("actives.prong");
            local slay = atk.getSkills().getSkillByID(M.SlayID);
            c.ok(prong != null && slay != null, "rf_swordstaff has both prong and pale_slay_mount");
            if (prong != null && slay != null)
            {
                local dProng = M.describeAttack(prong, atk);
                local dSlay = M.describeAttack(slay, atk);
                c.approx(M.antiCavalryMult(dProng.Spear || dProng.Polearm, dProng.Melee, dProng.Piercing, dProng.Long), 1.5, 0.001, "spetum prong = x1.50");
                c.eq(dProng.Spear && dProng.Piercing, true, "spetum prong gets +5 spear piercing hit");
                c.approx(M.antiCavalryMult(dSlay.Spear || dSlay.Polearm, dSlay.Melee, dSlay.Piercing, dSlay.Long), 1.25, 0.001, "spetum slay = x1.25 once");
                c.eq(dSlay.Piercing, false, "spetum slay has no piercing (+0 spear hit)");
                c.eq(M.getHitKind(slay), "slay", "spetum slay uses slay (x2.0) instead of brace (x1.35)");
            }

            // Confirm 3-strike sequence with slay x2.0 on 65 Dur / 120 Saddle matches Section 12.3 (14, 14, 20 -> 17/0).
            local dur = 65, sad = 120;
            for (local k = 0; k < 3; ++k)
            {
                local res = M.split({ HP = 40, Wear = 80, Share = 35.0, Durability = dur, Saddle = sad, Direct = 0.3, Kind = "slay" });
                dur -= res.DurabilityLoss;
                sad -= (res.SaddleShare + res.SaddleBlock);
            }
            c.eq(dur, 17, "3 slay hits leave 17 Dur");
            c.eq(sad, 0, "3 slay hits leave 0 Saddle");

            T.despawnUnit(atk);
            T.despawnUnit(cav);
        });
        _next();
    };

    // #63: Nets & spectral immunity (physical netted locks charge/wheel & halves reach; ghost/spectral immune; net pull; AP tax).
    local function test_63_nets_and_spectral_immunity( _arena, _next )
    {
        T.caseRun(63, "test_63_nets_and_spectral_immunity", function(c)
        {
            local physRider = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 4, _arena.Y + 3);
            local specRider = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 4, _arena.Y + 4);
            local ghostRider = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 4, _arena.Y + 2);
            local netter = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 3);

            T.equipLoadout(physRider, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            T.equipLoadout(netter, "scripts/items/weapons/arming_sword", "scripts/items/tools/throwing_net", "scripts/items/armor/linen_tunic", null);
            M.attach(physRider, M.newRecord("warhorse", { SkipTraits = true, Dur = 40 }));
            T.givePerk(physRider, "scripts/skills/perks/perk_pale_wheel_about");

            // Spectral & normal ghost riders have IsImmuneToRoot via ghost racial.
            specRider.getSkills().add(::new("scripts/skills/racial/ghost_racial"));
            specRider.getBaseProperties().IsImmuneToRoot = true;
            specRider.getSkills().update();
            M.attach(specRider, M.newRecord("bone_warhorse", { SkipTraits = true }), { Rider = "spectral", Temporary = true });

            ghostRider.getSkills().add(::new("scripts/skills/racial/ghost_racial"));
            ghostRider.getBaseProperties().IsImmuneToRoot = true;
            ghostRider.getSkills().update();
            M.attach(ghostRider, M.newRecord("bone_warhorse", { SkipTraits = true }));

            // Check net block predicates.
            c.eq(M.getNetBlock(physRider), null, "physical rider can be netted");
            c.ok(M.getNetBlock(specRider) != null, "spectral rider immune to net");
            c.ok(M.getNetBlock(ghostRider) != null, "normal ghost rider immune to net");
            M.dismount(ghostRider, "scripted");
            c.ok(M.getNetBlock(ghostRider) != null, "dismounted normal ghost remains immune to net");

            // Netting physical rider blocks charge & wheel, halves reach, and prevents boar/horse charge stun/push.
            local reachPre = physRider.getCurrentProperties().getReach();
            physRider.getSkills().add(::new("scripts/skills/effects/net_effect"));
            physRider.getSkills().update();
            c.eq(physRider.getCurrentProperties().IsRooted, true, "net sets IsRooted on physical rider");
            c.ok(M.getChargeBlock(physRider) != null, "netted physical rider cannot charge");
            local wh = physRider.getSkills().getSkillByID(M.WheelID);
            c.ok(wh != null && wh.getBlock() != null, "netted physical rider cannot wheel about");
            c.ok(physRider.getCurrentProperties().getReach() < reachPre, "net reduces netted rider total reach");
            local fakeBoarCharge = { Rider = netter, Target = physRider, Blocked = false };
            physRider.setFatigue(0);
            c.eq(M.planChargePush(fakeBoarCharge, 2), null, "netted rider is not pushed by boar charge");
            c.eq(fakeBoarCharge.Blocked, false, "netted rider is NOT stunned as blocked by boar charge");
            c.eq(physRider.getFatigue(), 10, "netted rider takes +10 fatigue instead of push");
            physRider.getSkills().removeByID("effects.net");
            physRider.getSkills().update();

            // Net pull (rf_net_pull_skill) against physical rider: works without pull-in space, resists at >=50% (-10 Dur) & still nets!
            local pullSk = null;
            try
            {
                pullSk = ::new("scripts/skills/actives/rf_net_pull_skill");
                netter.getSkills().add(pullSk);
                netter.getSkills().update();
                c.eq(pullSk.onVerifyTarget(netter.getTile(), physRider.getTile()), true, "rf_net_pull targets physical rider");
                c.eq(pullSk.onVerifyTarget(netter.getTile(), specRider.getTile()), false, "rf_net_pull rejects spectral rider");
                local tileID = physRider.getTile().ID;
                T.ensureVisible(netter, physRider.getTile());
                pullSk.onUse(netter, physRider.getTile());
                c.eq(physRider.getTile().ID, tileID, "rf_net_pull does NOT drag rider off tile");
                c.eq(M.getState(physRider).Record.Dur, 30, "rf_net_pull at 40/50 (>=50%) deducts 10 Dur -> 30");
                c.eq(physRider.getSkills().hasSkill("effects.net"), true, "rf_net_pull still nets physical rider");
                c.eq(physRider.getSkills().hasSkill("effects.staggered"), true, "rf_net_pull staggers physical rider");
            }
            catch (eNP) { c.ok(false, "rf_net_pull check error: " + eNP); }

            // Mounted rider net/pull AP tax (+1 AP even with Mounted Combat) vs Break Free (0 tax).
            T.equipLoadout(netter, "scripts/items/weapons/arming_sword", "scripts/items/tools/throwing_net", "scripts/items/armor/linen_tunic", null);
            local throwNet = netter.getSkills().getSkillByID("actives.throw_net");
            local baseNetAP = throwNet != null ? throwNet.getBaseValue("ActionPointCost") : 5;
            local basePullAP = pullSk != null ? pullSk.getBaseValue("ActionPointCost") : 6;
            M.attach(netter, M.newRecord("warhorse", { SkipTraits = true }));
            T.givePerk(netter, "scripts/skills/perks/perk_pale_mounted_combat");
            netter.getSkills().update();
            if (throwNet != null)
                c.eq(throwNet.getActionPointCost(), baseNetAP + 1, "mounted rider throw_net pays +1 AP tax");
            if (pullSk != null)
                c.eq(pullSk.getActionPointCost(), basePullAP + 1, "mounted rider rf_net_pull pays +1 AP tax");
            netter.getSkills().add(::new("scripts/skills/effects/net_effect"));
            netter.getSkills().update();
            local bf = netter.getSkills().getSkillByID("actives.break_free");
            if (bf != null)
                c.eq(bf.getActionPointCost(), bf.getBaseValue("ActionPointCost"), "break_free pays NO mount AP tax");

            // A spider's web obeys the size limit of the thrown net: wolves yes, unholds (base Reach 9) no.
            local spinner = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 5);
            local wolf = T.spawnUnit("scripts/entity/tactical/enemies/direwolf", ::Const.Faction.Enemy, _arena.X + 3, _arena.Y + 5);
            local unhold = T.spawnUnit("scripts/entity/tactical/enemies/unhold", ::Const.Faction.Enemy, _arena.X + 2, _arena.Y + 6);
            c.eq(M.bodyMass(wolf),30,"medium direwolf");
            c.eq(M.bodyMass(unhold),185,"huge unhold");
            M.attach(spinner, M.newRecord("spider", { SkipTraits = true }));
            spinner.getSkills().update();
            local web = spinner.getSkills().getSkillByID("actives.pale_mount_web");
            c.ok(web != null, "spider rider has the web skill");
            if (web != null)
            {
                T.ensureVisible(spinner, wolf.getTile());
                T.ensureVisible(spinner, unhold.getTile());
                c.eq(unhold.getBaseProperties().Reach >= ::Reforged.Reach.Default.NetImmune, true, "unhold is net-immune by size");
                c.eq(web.getTargetBlock(wolf), null, "web takes a direwolf");
                c.eq(web.onVerifyTarget(spinner.getTile(), wolf.getTile()), true, "web can be aimed at a direwolf");
                c.eq(web.getTargetBlock(unhold), "体型过大，网不住", "web refuses an unhold by size");
                c.eq(web.onVerifyTarget(spinner.getTile(), unhold.getTile()), false, "web cannot be aimed at an unhold");
                c.eq(web.getUsesUsed(), 0, "checking targets costs no web");
            }
            T.despawnUnit(spinner);
            T.despawnUnit(wolf);
            T.despawnUnit(unhold);

            T.despawnUnit(physRider);
            T.despawnUnit(specRider);
            T.despawnUnit(ghostRider);
            T.despawnUnit(netter);
        });
        _next();
    };

    // #64: Anti-cavalry tooltip injection on pull/knockback, rf_net_pull & rf_flaming_arrows (only when a live rider is on field).
    local function test_64_anticav_tooltips_and_bbforge( _arena, _next )
    {
        T.caseRun(64, "test_64_anticav_tooltips_and_bbforge", function(c)
        {
            // Castle garrison mummies inherit the vampire's default name and must be renamed.
            foreach (pharaoh in [false, true])
            {
                local mummy = T.spawnUnit("scripts/entity/tactical/enemies/black_pyramid_mummy", ::Const.Faction.Enemy, _arena.X + 5, _arena.Y + 3);
                c.eq(mummy.getName(), ::Const.Strings.EntityName[::Const.EntityType.Vampire], "mummy starts with the vampire unit name");
                ::PaleSovereign.applyPaleMummyProfile(mummy, pharaoh);
                c.eq(mummy.getName(), pharaoh ? "法老木乃伊统领" : "古墓木乃伊卫士", "garrison mummy gets its own name");
                T.despawnUnit(mummy);
            }

            local hasText = function( _tt, _needle )
            {
                foreach (entry in _tt)
                    if (entry != null && ("text" in entry) && typeof entry.text == "string" && entry.text.find(_needle) != null)
                        return true;
                return false;
            };

            // Verify BBForge v9.2 loaded cleanly with semver 9.2.101.
            local bfMod = ::Hooks.getMod("mod_bbforge");
            c.ok(bfMod != null, "BBForge mod_bbforge is registered");
            if (bfMod != null)
                c.eq(bfMod.getVersionString(), "9.2.101", "BBForge version is 9.2.101");

            local u = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 3);
            T.equipLoadout(u, "scripts/items/weapons/billhook", null, "scripts/items/armor/linen_tunic", null);
            local hookSk = u.getSkills().getSkillByID("actives.hook");
            local netPullSk = ::new("scripts/skills/actives/rf_net_pull_skill");
            u.getSkills().add(netPullSk);
            local kbSk = ::new("scripts/skills/actives/knock_back");
            u.getSkills().add(kbSk);

            local archer = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 4);
            T.givePerk(archer, "scripts/skills/perks/perk_rf_flaming_arrows");
            T.equipLoadout(archer, "scripts/items/weapons/hunting_bow", null, "scripts/items/armor/linen_tunic", null);
            local flameSk = archer.getSkills().getSkillByID("actives.rf_flaming_arrows");
            c.ok(flameSk != null, "hunting_bow + perk_rf_flaming_arrows grants actives.rf_flaming_arrows");

            // Ensure no live mounted rider on map right now.
            c.eq(M.hasMountedOnField(), false, "no live mounted rider on field initially");
            c.eq(hasText(hookSk.getTooltip(), "对骑兵："), false, "hook tooltip omits anti-cav note without riders");
            c.eq(hasText(kbSk.getTooltip(), "对骑兵："), false, "knock_back tooltip omits anti-cav note without riders");
            c.eq(hasText(netPullSk.getTooltip(), "对骑兵："), false, "rf_net_pull tooltip omits anti-cav note without riders");
            if (flameSk != null)
                c.eq(hasText(flameSk.getTooltip(), "对骑兵："), false, "rf_flaming_arrows tooltip omits anti-cav note without riders");

            // Spawn a mounted rider -> tooltips now show anti-cavalry notes.
            local cav = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 5, _arena.Y + 3);
            M.attach(cav, M.newRecord("warhorse", { SkipTraits = true }));
            c.eq(M.hasMountedOnField(), true, "hasMountedOnField true when mounted rider is alive on map");
            c.eq(hasText(hookSk.getTooltip(), "对骑兵："), true, "hook tooltip shows anti-cav note with rider on field");
            c.eq(hasText(kbSk.getTooltip(), "对骑兵："), true, "knock_back tooltip shows anti-cav note with rider on field");
            c.eq(hasText(netPullSk.getTooltip(), "无需后方空格"), true, "rf_net_pull tooltip shows anti-cav note with rider on field");
            if (flameSk != null)
            {
                c.eq(hasText(flameSk.getTooltip(), "易燃亡灵坐骑火焰抗性"), true, "rf_flaming_arrows explains undead mount fire resistance");
                c.eq(hasText(flameSk.getTooltip(), "−50%"), true, "rf_flaming_arrows shows the signed fire resistance penalty");
                c.eq(hasText(flameSk.getTooltip(), "蛛魔"), true, "rf_flaming_arrows tooltip shows spider +5 durability note");
            }

            // Archers with flaming arrows pick the undead mount whatever the order they spotted it in; without the arrow vanilla decides.
            if (flameSk != null)
            {
                local foot = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 6, _arena.Y + 6);
                local bone = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 4, _arena.Y + 7);
                // Same gear and far too many hitpoints to be shot dead: the only difference left is how well they burn.
                foreach (e in [foot, bone])
                {
                    T.equipLoadout(e, "scripts/items/weapons/arming_sword", "scripts/items/shields/heater_shield", "scripts/items/armor/mail_hauberk", null);
                    e.getBaseProperties().Hitpoints = 400;
                    e.getSkills().update();
                    e.setHitpoints(400);
                }
                M.attach(bone, M.newRecord("bone_warhorse", { SkipTraits = true }));
                archer.getBaseProperties().RangedSkill = 90;
                archer.getSkills().update();
                foreach (e in [foot, bone])
                    T.ensureVisible(archer, e.getTile());
                local agent = ::new("scripts/ai/tactical/agents/bounty_hunter_ranged_agent");
                agent.setActor(archer);
                local bow = agent.getBehavior(::Const.AI.Behavior.ID.AttackBow), aimed = archer.getSkills().getSkillByID("actives.aimed_shot");
                local pick = function( _order, _skills )
                {
                    bow.m.TargetTile = null;
                    local list = [];
                    foreach (e in _order)
                        list.push({ Actor = ::WeakTableRef(e), Tile = e.getTile(), TimesSeen = 1 });
                    bow.selectBestTargetAndSkill(archer, list, _skills);
                    return bow.m.TargetTile == null ? null : bow.m.TargetTile.getEntity().getID();
                };
                local worth = @(_e) bow.queryTargetValue(archer, _e, flameSk);
                ::logInfo("[CAV_TEST][INFO] flame worth foot=" + worth(foot) + " bone=" + worth(bone) + " hit=" + flameSk.getHitchance(foot) + "/" + flameSk.getHitchance(bone));
                c.ok(worth(bone) > worth(foot) * ::PaleSovereign.FireAI.SwitchGain, "undead mount is the better flaming arrow target");
                c.eq(pick([foot, bone], [flameSk, aimed]), bone.getID(), "flaming archer switches from the first seen footman to the undead mount");
                c.eq(pick([bone, foot], [flameSk, aimed]), bone.getID(), "flaming archer keeps the undead mount when it was seen first");
                c.eq(pick([foot, bone], [aimed]), foot.getID(), "archer without a flaming arrow keeps the vanilla choice");
                T.despawnUnit(bone);
                T.despawnUnit(foot);
            }

            // Dismount rider -> notes vanish immediately.
            M.dismount(cav, "scripted");
            c.eq(M.hasMountedOnField(), false, "hasMountedOnField false once rider dismounts");
            c.eq(hasText(hookSk.getTooltip(), "对骑兵："), false, "hook tooltip hides anti-cav note after dismount");
            if (flameSk != null)
                c.eq(hasText(flameSk.getTooltip(), "对骑兵："), false, "rf_flaming_arrows tooltip hides anti-cav note after dismount");

            T.despawnUnit(cav);
            T.despawnUnit(archer);
            T.despawnUnit(u);
        });
        _next();
    };

    // #66: Full Cavalry Lance verification (6 weapons, 2 skills, couched charge, 40-60/50-70/55-75 shield block,
    // Route A wear & Spear Mastery halving, broken lock, consecrated/named/furnace pools, enemy roll & AI switching).
    local function test_66_lances_full_flow( _arena, _next )
    {
        T.caseRun(66, "test_66_lances_full_flow", function(c)
        {
            local S = ::PaleSovereign;
            local E = M.Enemies;
            local AI = M.AI;

            // 1. All 6 Lance weapons instantiate cleanly, report M.isLance==true, and are excluded from Bracing & Slay Mount.
            local lanceScripts = [
                ["scripts/items/weapons/pale_war_lance", 40, 60],
                ["scripts/items/weapons/pale_heavy_lance", 50, 70],
                ["scripts/items/weapons/pale_crusader_lance", 55, 75],
                ["scripts/items/weapons/pale_nether_lance", 55, 75],
                ["scripts/items/weapons/named/named_pale_heavy_lance", 50, 70],
                ["scripts/items/weapons/named/named_pale_crusader_lance", 55, 75]
            ];
            foreach (spec in lanceScripts)
            {
                local w = ::new(spec[0]);
                c.ok(w != null && M.isLance(w), spec[0] + " instantiated & M.isLance == true");
                c.eq(M.getSlayTemplate(w), null, spec[0] + " excluded from Slay Mount");
                local rng = M.getLanceShieldDamageRange(w);
                c.eq(rng[0], spec[1], spec[0] + " shield block min == " + spec[1]);
                c.eq(rng[1], spec[2], spec[0] + " shield block max == " + spec[2]);
            }

            // 2. Named pools & Castle Soul Furnace recipe checks.
            c.ok(::Const.Items.NamedWeapons.find("weapons/named/named_pale_heavy_lance") != null, "named_pale_heavy_lance in Const.Items.NamedWeapons");
            if ("CrusaderNamedWeapons" in S)
                c.ok(S.CrusaderNamedWeapons.find("weapons/named/named_pale_crusader_lance") != null, "named_pale_crusader_lance in S.CrusaderNamedWeapons");
            local netherRec = M.Content.findForgeRecipe("pale_nether_lance");
            c.ok(netherRec != null && netherRec.Kind == "weapon" && netherRec.MinCastle == 3, "pale_nether_lance in Castle Soul Furnace (Lv3 weapon recipe)");

            // 3. Skills, mounted vs on-foot penalties, non-charge 1-tile penalty, Charge AP=5, and Bracing exclusion.
            local rider = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 1, _arena.Y + 3);
            local foe = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 5, _arena.Y + 3);
            T.equipLoadout(rider, "scripts/items/weapons/pale_heavy_lance", "scripts/items/shields/heater_shield", "scripts/items/armor/mail_hauberk", null);
            T.equipLoadout(foe, "scripts/items/weapons/arming_sword", "scripts/items/shields/kite_shield", "scripts/items/armor/mail_hauberk", null);

            // On foot first: no bracing, thrust maxRange==1, AP==5, hit -15, dmg mult 0.65.
            rider.getSkills().update();
            c.eq(M.isBracing(rider), false, "on-foot Lance holder does NOT trigger bracing");
            local thrust = rider.getSkills().getSkillByID("actives.pale_lance_thrust");
            local poke = rider.getSkills().getSkillByID("actives.pale_lance_poke");
            c.ok(thrust != null && poke != null, "Lance equips both pale_lance_thrust & pale_lance_poke");
            c.eq(thrust.getMaxRange(), 1, "on-foot pale_lance_thrust maxRange == 1");
            c.eq(thrust.getActionPointCost(), 5, "on-foot pale_lance_thrust AP == 5 (+1 penalty)");
            c.eq(poke.m.IsIgnoredAsAOO, true, "pale_lance_poke is ignored as AOO");
            c.eq(poke.m.MeleeSkillAdd, 10, "pale_lance_poke gives +10 hit like Reforged thrust");

            // Mount rider on T3 knight_warhorse with Mounted Combat -> maxRange 2, AP 4, Charge AP 5, AOO/ChargeAttack == thrust.
            M.attach(rider, M.newRecord("knight_warhorse", { SkipTraits = true }));
            T.givePerk(rider, "scripts/skills/perks/perk_pale_mounted_combat");
            rider.getSkills().update();
            c.eq(thrust.getMaxRange(), 2, "mounted pale_lance_thrust maxRange == 2");
            c.eq(thrust.getActionPointCost(), 4, "mounted pale_lance_thrust AP == 4 (with Mounted Combat)");
            c.eq(M.getChargeAttack(rider).getID(), "actives.pale_lance_thrust", "M.getChargeAttack selects pale_lance_thrust");
            local chgCost = M.chargeCost(M.getState(rider), rider);
            c.eq(chgCost.AP, 5, "Lance charge AP == 5");

            // 4. Spear Mastery: suppresses Reforged 0-AP free follow-up on both Lance skills, keeps -25% fatigue, halves charge wear 12 -> 6!
            c.eq(M.getLanceChargeWear(rider), 12, "base Lance charge wear == 12");
            T.givePerk(rider, "scripts/skills/perks/perk_mastery_spear");
            rider.getSkills().update();
            local spMastery = rider.getSkills().getSkillByID("perk.mastery.spear");
            c.ok(spMastery != null, "Spear Mastery perk attached");
            if (spMastery != null)
            {
                c.eq(spMastery.isSkillValid(thrust), false, "Spear Mastery suppresses 0-AP free follow-up on pale_lance_thrust");
                c.eq(spMastery.isSkillValid(poke), false, "Spear Mastery suppresses 0-AP free follow-up on pale_lance_poke");
            }
            c.eq(M.getLanceChargeWear(rider), 6, "Spear Mastery halves Lance charge wear to 6");
            c.ok(thrust.getFatigueCost() < 14, "Spear Mastery still reduces Lance thrust fatigue (" + thrust.getFatigueCost() + " < 14)");

            // 5. Active charge weapon-phase couching bonus & shield-block smash (50-70 for T3 Heavy Lance, NO 50% shield bypass, Route A wear!).
            local lanceWep = M.getMainhandMelee(rider);
            local prevCharge = M.Battle.Charge;
            M.Battle.Charge = {
                Rider = rider, Target = foe, State = M.getState(rider), Phase = "weapon",
                Plan = { Distance = 4, Landing = foe.getTile(), Target = foe, TargetTile = foe.getTile() },
                Pincer = false, PincerTier = 0, LanceWearApplied = false
            };
            local pCharge = rider.getSkills().buildPropertiesForUse(thrust, foe);
            c.ok(pCharge.DamageTotalMult >= 1.59, "4-tile Lance charge grants +60% weapon DamageTotalMult (got " + pCharge.DamageTotalMult + ")");
            c.ok(pCharge.DamageDirectAdd >= 0.19, "4-tile Lance charge grants +20% DamageDirectAdd (got " + pCharge.DamageDirectAdd + ")");
            c.ok(pCharge.DamageArmorMult >= 1.39, "4-tile Lance charge grants +40% DamageArmorMult (got " + pCharge.DamageArmorMult + ")");

            // Simulate shield block during charge weapon phase with a 100-durability shield so we measure exact damage in [50, 70].
            local foeShield = foe.getOffhandItem();
            foeShield.m.ConditionMax = 100.0;
            foeShield.setCondition(100.0);
            lanceWep.setCondition(lanceWep.getConditionMax());
            local lanceBefore = lanceWep.getCondition();
            thrust.onShieldHit({ Skill = thrust, User = rider, TargetEntity = foe, Shield = foeShield });
            local shieldDmgDealt = 100.0 - foeShield.getCondition();
            c.ok(shieldDmgDealt >= 50.0 && shieldDmgDealt <= 70.0, "T3 Heavy Lance shield block dealt " + shieldDmgDealt + " shield dmg in [50, 70]");
            c.eq(::Math.round(lanceBefore - lanceWep.getCondition()).tointeger(), 6, "Shield block applied Spear-Mastery-halved Route A wear (-6)");
            M.Battle.Charge = prevCharge;

            // T2 War Lance shield block in [40, 60] & T3 Nether Lance in [55, 75] without Spear Mastery (-12 wear).
            rider.getSkills().removeByID("perk.mastery.spear");
            T.equipLoadout(rider, "scripts/items/weapons/pale_war_lance", "scripts/items/shields/heater_shield", "scripts/items/armor/mail_hauberk", null);
            rider.getSkills().update();
            local warThrust = rider.getSkills().getSkillByID("actives.pale_lance_thrust");
            local warWep = M.getMainhandMelee(rider);
            foeShield.setCondition(100.0);
            M.Battle.Charge = { Rider = rider, Target = foe, State = M.getState(rider), Phase = "weapon", Plan = { Distance = 3 }, Pincer = false, PincerTier = 0, LanceWearApplied = false };
            warWep.setCondition(warWep.getConditionMax());
            local warBefore = warWep.getCondition();
            warThrust.onShieldHit({ Skill = warThrust, User = rider, TargetEntity = foe, Shield = foeShield });
            local warShDmg = 100.0 - foeShield.getCondition();
            c.ok(warShDmg >= 40.0 && warShDmg <= 60.0, "T2 War Lance shield block dealt " + warShDmg + " in [40, 60]");
            c.eq(::Math.round(warBefore - warWep.getCondition()).tointeger(), 12, "No-mastery Lance shield block applied -12 Route A wear");
            M.Battle.Charge = null;

            // T3 Nether-Iron Lance shield block in [55, 75].
            T.equipLoadout(rider, "scripts/items/weapons/pale_nether_lance", "scripts/items/shields/heater_shield", "scripts/items/armor/mail_hauberk", null);
            rider.getSkills().update();
            local netherThrust = rider.getSkills().getSkillByID("actives.pale_lance_thrust");
            local netherWep = M.getMainhandMelee(rider);
            foeShield.setCondition(100.0);
            M.Battle.Charge = { Rider = rider, Target = foe, State = M.getState(rider), Phase = "weapon", Plan = { Distance = 3 }, Pincer = false, PincerTier = 0, LanceWearApplied = false };
            netherThrust.onShieldHit({ Skill = netherThrust, User = rider, TargetEntity = foe, Shield = foeShield });
            local netherShDmg = 100.0 - foeShield.getCondition();
            c.ok(netherShDmg >= 55.0 && netherShDmg <= 75.0, "T3 Nether-Iron Lance shield block dealt " + netherShDmg + " in [55, 75]");
            M.Battle.Charge = null;

            // Broken lance blocks both skills & charge, and AI switches to backup 1H weapon in Bag!
            netherWep.setCondition(0.0);
            rider.getSkills().update();
            c.eq(netherThrust.isUsable(), false, "broken Lance disables pale_lance_thrust");
            c.eq(rider.getSkills().getSkillByID("actives.pale_lance_poke").isUsable(), false, "broken Lance disables pale_lance_poke");
            c.ok(M.getChargeBlock(rider) != null, "broken Lance blocks mounted charge");

            rider.getItems().addToBag(::new("scripts/items/weapons/noble_sword"));
            rider.setActionPoints(9);
            AI.LanceSwitchRound = {};
            local swPlan = AI.evaluateLanceSwitch(null, rider, AI.getRoleProfile(rider), [foe], null);
            c.ok(swPlan != null && swPlan.Mode == "switch_lance" && swPlan.SwapItem.getID() == "weapon.noble_sword", "AI switches from broken Lance to bag noble_sword");

            // Swap manually to backup sword + intact lance in bag, open space, AP=9 -> AI switches back to Lance to charge!
            rider.getItems().unequip(netherWep);
            local intactLance = ::new("scripts/items/weapons/pale_heavy_lance");
            local bagSword = rider.getItems().getAllItemsAtSlot(::Const.ItemSlot.Bag)[0];
            rider.getItems().removeFromBag(bagSword);
            rider.getItems().equip(bagSword);
            rider.getItems().addToBag(intactLance);
            rider.getSkills().update();
            AI.LanceSwitchRound = {};
            local swBack = AI.evaluateLanceSwitch(null, rider, AI.getRoleProfile(rider), [foe], null);
            c.ok(swBack != null && swBack.Mode == "switch_lance" && M.isLance(swBack.SwapItem), "AI switches back to intact bag Lance when charge is ready in open space");

            // The plan must also be carried out: the Lance ends up in hand, the sword in the Bag, and the swap is paid for once.
            if (swBack != null)
            {
                local swapper = ::new(AI.BehaviorScript), swapCost = AI.getItemSwitchAP(rider);
                swapper.m.Mode = swBack.Mode;
                swapper.m.Key = swBack.Key;
                swapper.m.Phase = "swap";
                swapper.m.SwapItem = swBack.SwapItem;
                swapper.m.TargetTile = swBack.TargetTile;
                rider.setActionPoints(9);
                swapper.onExecute(rider);
                c.ok(M.isLance(rider.getMainhandItem()), "executed Lance swap puts the Lance in hand");
                c.ok(rider.getItems().getAllItemsAtSlot(::Const.ItemSlot.Bag).find(bagSword) != null, "executed Lance swap puts the sword into the Bag");
                c.eq(rider.getActionPoints(), 9 - swapCost, "executed Lance swap is paid for once");
                c.eq(intactLance.getCondition(), intactLance.getConditionMax(), "swapping an unused Lance in does not wear it");

                // Vanilla's own "switch to melee" must not undo the choice, whichever of the two is in hand.
                local other = ::new("scripts/ai/tactical/agents/bounty_hunter_melee_agent");
                other.setActor(rider);
                local vanilla = other.getBehavior(::Const.AI.Behavior.ID.SwitchToMelee);
                c.ok(vanilla != null, "agent has the vanilla switch-to-melee behavior");
                c.eq(AI.isLanceKit(rider), true, "Lance in hand counts as a Lance kit");
                rider.setActionPoints(9);
                if (vanilla != null)
                    c.eq(vanilla.onEvaluate(rider), 0, "vanilla never swaps a Lance away");
                c.eq(AI.isLanceKit(foe), false, "a footman with a sword is left to vanilla");
            }

            // 6. Enemy Lance probability distribution rules: mounted knight gets lance + shield + bag backup; orc/serpent rejected; named protected!
            local eKnight = T.spawnUnit("scripts/entity/tactical/humans/knight", ::Const.Faction.Enemy, _arena.X + 7, _arena.Y + 1);
            local eMainPre = eKnight.getMainhandItem();
            if (eMainPre != null && (eMainPre.isItemType(::Const.Items.ItemType.Named) || eMainPre.isItemType(::Const.Items.ItemType.Legendary)))
                T.equipLoadout(eKnight, "scripts/items/weapons/greatsword", null, "scripts/items/armor/coat_of_plates", null);
            local equippedL = E.maybeEquipEnemyLance(eKnight, "knight", "knight_warhorse", false, 1);
            c.eq(equippedL, true, "mounted knight with roll=1 receives Lance");
            c.ok(M.isLance(eKnight.getMainhandItem()), "mounted knight mainhand is now a Lance");
            c.ok(eKnight.getOffhandItem() != null && eKnight.getOffhandItem().isItemType(::Const.Items.ItemType.Shield), "mounted knight with Lance has offhand shield");
            c.ok(AI.findBestBagBackupMelee(eKnight) != null, "mounted knight with Lance has 1H backup melee weapon in Bag");

            local eLeg = T.spawnUnit("scripts/entity/tactical/enemies/rf_skeleton_legatus", ::Const.Faction.Enemy, _arena.X + 8, _arena.Y + 1);
            c.eq(E.maybeEquipEnemyLance(eLeg, "rf_skeleton_legatus", "gilded_necroserpent", false, 1), false, "skeleton legatus on serpent does NOT get Lance");
            T.equipLoadout(eLeg, "scripts/items/weapons/ancient/ancient_sword", "scripts/items/shields/ancient/tower_shield", "scripts/items/armor/ancient/ancient_plate_harness", null);
            c.eq(E.maybeEquipEnemyLance(eLeg, "rf_skeleton_legatus", "hellfire_destrier", false, 1), true, "skeleton legatus on horse gets Nether-Iron Lance");
            c.eq(eLeg.getMainhandItem().getID(), "weapon.pale_nether_lance", "skeleton legatus on horse received pale_nether_lance");

            // Named weapon protection
            local eNamed = T.spawnUnit("scripts/entity/tactical/humans/knight", ::Const.Faction.Enemy, _arena.X + 8, _arena.Y + 2);
            T.equipLoadout(eNamed, "scripts/items/weapons/named/named_sword", "scripts/items/shields/heater_shield", "scripts/items/armor/coat_of_plates", null);
            c.eq(E.maybeEquipEnemyLance(eNamed, "knight", "knight_warhorse", true, 1), false, "Champion with existing Named weapon is NOT overwritten by Lance roll");

            T.despawnUnit(rider);
            T.despawnUnit(foe);
            T.despawnUnit(eKnight);
            T.despawnUnit(eLeg);
            T.despawnUnit(eNamed);
        });
        _next();
    };

    // #67: Tiered enemy Lance Spear perk-group (A/B/C + Champion + preserve original weapon perks) &
    //      Day 100+ enemy mid/high-tier bow archer Flaming Arrows (bandit_sharpshooter/marksman/nomad_archer/goblin_ambusher).
    local function test_67_lance_spear_perks_and_day100_fire_arrows( _arena, _next )
    {
        T.caseRun(67, "test_67_lance_spear_perks_and_day100_fire_arrows", function(c)
        {
            local E = M.Enemies;
            local F = ::PaleSovereign.FireAI;
            local spawned = [];
            local spawnAt = function( _script, _dx, _dy, _equip = false )
            {
                local u = T.spawnUnit(_script, ::Const.Faction.Enemy, _arena.X + _dx, _arena.Y + _dy, _equip);
                spawned.push(u);
                return u;
            };
            local clearSpearPerks = function( _u )
            {
                local sk = _u.getSkills();
                sk.removeByID("perk.rf_through_the_gaps");
                sk.removeByID("perk.mastery.spear");
                sk.removeByID("perk.rf_king_of_all_weapons");
            };

            local err = null;
            try
            {
                // 1. Enemy Lance Spear Perks: Tier A (knight, non-champ) gets full pg.rf_spear & preserves original weapon perks.
                local eA = spawnAt("scripts/entity/tactical/humans/knight", 1, 1);
                clearSpearPerks(eA);
                T.equipLoadout(eA, "scripts/items/weapons/noble_sword", "scripts/items/shields/heater_shield", "scripts/items/armor/coat_of_plates", null);
                T.givePerk(eA, "scripts/skills/perks/perk_mastery_sword");
                c.eq(E.maybeEquipEnemyLance(eA, "knight", "knight_warhorse", false, 1), true, "Tier A knight equips lance");
                c.eq(eA.getSkills().hasSkill("perk.rf_through_the_gaps"), true, "Tier A knight gains Through the Gaps");
                c.eq(eA.getSkills().hasSkill("perk.mastery.spear"), true, "Tier A knight gains Spear Mastery");
                c.eq(eA.getSkills().hasSkill("perk.rf_king_of_all_weapons"), true, "Tier A knight gains King of All Weapons");
                c.eq(eA.getSkills().hasSkill("perk.mastery.sword"), true, "Tier A knight preserves original sword mastery for backup weapon");
                c.eq(M.getLanceChargeWear(eA), M.LanceChargeWearMastery, "Tier A knight spear mastery halves lance charge wear to 6");

                // 2. Tier B (rf_marshal, non-champ): Through the Gaps guaranteed, 50% King of All Weapons, NO Spear Mastery.
                local eB1 = spawnAt("scripts/entity/tactical/humans/rf_marshal", 2, 1);
                clearSpearPerks(eB1);
                T.equipLoadout(eB1, "scripts/items/weapons/noble_sword", "scripts/items/shields/heater_shield", "scripts/items/armor/mail_hauberk", null);
                E.LanceSpearKingRollOverride = 1;
                c.eq(E.maybeEquipEnemyLance(eB1, "rf_marshal", "warhorse", false, 1), true, "Tier B marshal (roll<=50) equips lance");
                c.eq(eB1.getSkills().hasSkill("perk.rf_through_the_gaps"), true, "Tier B marshal (roll<=50) gains Through the Gaps");
                c.eq(eB1.getSkills().hasSkill("perk.rf_king_of_all_weapons"), true, "Tier B marshal (roll<=50) gains King of All Weapons");
                c.eq(eB1.getSkills().hasSkill("perk.mastery.spear"), false, "Tier B marshal does NOT gain Spear Mastery");

                local eB2 = spawnAt("scripts/entity/tactical/humans/rf_marshal", 3, 1);
                clearSpearPerks(eB2);
                T.equipLoadout(eB2, "scripts/items/weapons/noble_sword", "scripts/items/shields/heater_shield", "scripts/items/armor/mail_hauberk", null);
                E.LanceSpearKingRollOverride = 100;
                c.eq(E.maybeEquipEnemyLance(eB2, "rf_marshal", "warhorse", false, 1), true, "Tier B marshal (roll>50) equips lance");
                c.eq(eB2.getSkills().hasSkill("perk.rf_through_the_gaps"), true, "Tier B marshal (roll>50) gains Through the Gaps");
                c.eq(eB2.getSkills().hasSkill("perk.rf_king_of_all_weapons"), false, "Tier B marshal (roll>50) skips King of All Weapons");
                c.eq(eB2.getSkills().hasSkill("perk.mastery.spear"), false, "Tier B marshal (roll>50) has no Spear Mastery");
                E.LanceSpearKingRollOverride = null;

                // 3. Tier C (rf_squire, non-champ): Through the Gaps only; Champion rf_squire promotes to full Tier A.
                local eC = spawnAt("scripts/entity/tactical/humans/rf_squire", 4, 1);
                clearSpearPerks(eC);
                T.equipLoadout(eC, "scripts/items/weapons/arming_sword", "scripts/items/shields/heater_shield", "scripts/items/armor/mail_shirt", null);
                c.eq(E.maybeEquipEnemyLance(eC, "rf_squire", "warhorse", false, 1), true, "Tier C squire equips lance");
                c.eq(eC.getSkills().hasSkill("perk.rf_through_the_gaps"), true, "Tier C squire gains Through the Gaps");
                c.eq(eC.getSkills().hasSkill("perk.mastery.spear"), false, "Tier C squire has NO Spear Mastery");
                c.eq(eC.getSkills().hasSkill("perk.rf_king_of_all_weapons"), false, "Tier C squire has NO King of All Weapons");

                local eCChamp = spawnAt("scripts/entity/tactical/humans/rf_squire", 5, 1);
                clearSpearPerks(eCChamp);
                T.equipLoadout(eCChamp, "scripts/items/weapons/arming_sword", "scripts/items/shields/heater_shield", "scripts/items/armor/mail_shirt", null);
                c.eq(E.maybeEquipEnemyLance(eCChamp, "rf_squire", "warhorse", true, 1), true, "Champion squire equips lance");
                c.eq(eCChamp.getSkills().hasSkill("perk.rf_through_the_gaps"), true, "Champion squire gains Through the Gaps");
                c.eq(eCChamp.getSkills().hasSkill("perk.mastery.spear"), true, "Champion squire promotes to Tier A (Spear Mastery)");
                c.eq(eCChamp.getSkills().hasSkill("perk.rf_king_of_all_weapons"), true, "Champion squire promotes to Tier A (King of All Weapons)");

                // Non-lance roll grants zero spear perks.
                local eNoLance = spawnAt("scripts/entity/tactical/humans/knight", 6, 1);
                clearSpearPerks(eNoLance);
                T.equipLoadout(eNoLance, "scripts/items/weapons/noble_sword", "scripts/items/shields/heater_shield", "scripts/items/armor/coat_of_plates", null);
                c.eq(E.maybeEquipEnemyLance(eNoLance, "knight", "knight_warhorse", false, 100), false, "roll=100 does not equip lance");
                c.eq(eNoLance.getSkills().hasSkill("perk.rf_through_the_gaps"), false, "non-lance knight gets no Through the Gaps");
                c.eq(eNoLance.getSkills().hasSkill("perk.mastery.spear"), false, "non-lance knight gets no Spear Mastery");

                // 4. Day 100+ Enemy Mid/High-Tier Archer Flaming Arrows.
                // Day 99 gate: none of the 4 units receive flaming arrows even with Roll=1 & assignRandomEquipment.
                F.LateFireArrowDayOverride = 99;
                F.LateFireArrowRollOverride = 1;
                local n99 = spawnAt("scripts/entity/tactical/humans/nomad_archer", 1, 3, true);
                local g99 = spawnAt("scripts/entity/tactical/enemies/goblin_ambusher", 2, 3, true);
                c.eq(n99.getSkills().hasSkill("perk.rf_flaming_arrows"), false, "Day 99 nomad_archer has no flaming arrows");
                c.eq(g99.getSkills().hasSkill("perk.rf_flaming_arrows"), false, "Day 99 goblin_ambusher has no flaming arrows");

                // Day 100 with Roll=1: nomad_archer & goblin_ambusher receive perk + active skill directly via assignRandomEquipment hook.
                F.LateFireArrowDayOverride = 100;
                F.LateFireArrowRollOverride = 1;
                local n100 = spawnAt("scripts/entity/tactical/humans/nomad_archer", 3, 3, true);
                c.eq(n100.getSkills().hasSkill("perk.rf_flaming_arrows"), true, "Day 100 nomad_archer gains perk.rf_flaming_arrows");
                c.eq(n100.getSkills().hasSkill("actives.rf_flaming_arrows"), true, "Day 100 nomad_archer gains actives.rf_flaming_arrows");

                local g100 = spawnAt("scripts/entity/tactical/enemies/goblin_ambusher", 4, 3, true);
                c.eq(g100.getSkills().hasSkill("perk.rf_flaming_arrows"), true, "Day 100 goblin_ambusher gains perk.rf_flaming_arrows");
                c.eq(g100.getSkills().hasSkill("actives.rf_flaming_arrows"), true, "Day 100 goblin_ambusher gains actives.rf_flaming_arrows");
                // Verify goblin_ambusher AI behavior list contains actives.rf_flaming_arrows.
                local gBowHasFire = false;
                try
                {
                    foreach (beh in g100.getAIAgent().m.Behaviors)
                        if (beh != null && ("PossibleSkills" in beh.m) && beh.m.PossibleSkills.find("actives.rf_flaming_arrows") != null)
                            gBowHasFire = true;
                }
                catch (eGB) {}
                c.eq(gBowHasFire, true, "goblin_ambusher AI includes actives.rf_flaming_arrows in PossibleSkills");

                // High-tier rf_bandit_sharpshooter (100% when holding bow; 0% when holding crossbow).
                local sh100 = spawnAt("scripts/entity/tactical/enemies/rf_bandit_sharpshooter", 5, 3, true);
                sh100.getSkills().removeByID("perk.rf_flaming_arrows");
                T.equipLoadout(sh100, "scripts/items/weapons/hunting_bow", null, "scripts/items/armor/leather_tunic", null);
                F.LateFireArrowRollOverride = 95; // still <= 100%
                c.eq(F.maybeGrantLateFlamingArrows(sh100, false), true, "Day 100 rf_bandit_sharpshooter with bow gets flaming arrows even at roll=95");
                c.eq(sh100.getSkills().hasSkill("actives.rf_flaming_arrows"), true, "Day 100 rf_bandit_sharpshooter has actives.rf_flaming_arrows");

                // Crossbow exclusion on bandit_marksman.
                local bmXbow = spawnAt("scripts/entity/tactical/enemies/bandit_marksman", 6, 3, true);
                bmXbow.getSkills().removeByID("perk.rf_flaming_arrows");
                T.equipLoadout(bmXbow, "scripts/items/weapons/crossbow", null, "scripts/items/armor/leather_tunic", null);
                F.LateFireArrowRollOverride = 1;
                c.eq(F.maybeGrantLateFlamingArrows(bmXbow, false), false, "bandit_marksman holding crossbow does NOT get flaming arrows");

                // Probability gate (roll=80): normal bandit_marksman (60%) skips, Champion (100%) gets it.
                T.equipLoadout(bmXbow, "scripts/items/weapons/hunting_bow", null, "scripts/items/armor/leather_tunic", null);
                F.LateFireArrowRollOverride = 80;
                c.eq(F.maybeGrantLateFlamingArrows(bmXbow, false), false, "normal bandit_marksman (60%) skips at roll=80");
                c.eq(F.maybeGrantLateFlamingArrows(bmXbow, true), true, "Champion bandit_marksman (100%) gets flaming arrows at roll=80");
                c.eq(bmXbow.getSkills().hasSkill("actives.rf_flaming_arrows"), true, "Champion bandit_marksman has actives.rf_flaming_arrows");

                // Low-tier subclasses strictly excluded even at Day 150 with Roll=1 & assignRandomEquipment.
                F.LateFireArrowDayOverride = 150;
                F.LateFireArrowRollOverride = 1;
                local bmLow = spawnAt("scripts/entity/tactical/enemies/bandit_marksman_low", 7, 3, true);
                local gbLow = spawnAt("scripts/entity/tactical/enemies/goblin_ambusher_low", 8, 3, true);
                c.eq(bmLow.getSkills().hasSkill("perk.rf_flaming_arrows"), false, "Day 150 bandit_marksman_low excluded from flaming arrows");
                c.eq(gbLow.getSkills().hasSkill("perk.rf_flaming_arrows"), false, "Day 150 goblin_ambusher_low excluded from flaming arrows");
            }
            catch (e67) { err = e67; }

            E.LanceSpearKingRollOverride = null;
            F.LateFireArrowDayOverride = null;
            F.LateFireArrowRollOverride = null;
            foreach (u in spawned)
                T.despawnUnit(u);
            if (err != null)
                throw err;
        });
        _next();
    };

    // #68: Laying on Hands heals and cleanses, and dogs attract fewer attacks.
    local function test_68_laying_on_hands_and_attraction( _arena, _next )
    {
        T.caseRun(68, "test_68_laying_on_hands_and_attraction", function(c)
        {
            local monk = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 3);
            local hurt = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 3, _arena.Y + 3);
            local skill = ::new("scripts/skills/actives/bp_aug_laying_on_hands_skill");
            c.ok(::doesBrushExist(skill.m.Overlay), "heal target uses a registered overlay");
            monk.getSkills().add(skill);
            monk.getSkills().update();
            local amount = skill.getHealAmount(), full = hurt.getHitpointsMax();
            c.ok(amount > 0, "heals by resolve: " + amount);
            hurt.setHitpoints(1);
            hurt.getSkills().add(::new("scripts/skills/effects/bleeding_effect"));
            local err = null;
            try { skill.onUse(monk, hurt.getTile()); } catch (e) { err = e; }
            c.eq(err, null, "the skill runs through");
            c.eq(hurt.getHitpoints(), ::Math.min(full, 1 + amount), "healed");
            c.eq(hurt.getSkills().hasSkill("effects.bleeding"), false, "bleeding stopped");
            c.eq(skill.isUsable(), false, "once only");
            hurt.setHitpoints(full);
            skill.onUse(monk, hurt.getTile());
            c.eq(hurt.getHitpoints(), full, "never above the maximum");

            local dog = T.spawnUnit("scripts/entity/tactical/wardog", ::Const.Faction.Enemy, _arena.X + 5, _arena.Y + 3);
            c.approx(dog.getCurrentProperties().TargetAttractionMult, 0.1, 0.001, "a dog hardly draws a blow");
            c.approx(hurt.getCurrentProperties().TargetAttractionMult, 1.0, 0.001, "ordinary men retain their threat");
            foreach (u in [monk, hurt, dog])
                T.despawnUnit(u);
        });
        _next();
    };

    // #69: sling_stone_skill.isUsable() must not call getBackground() on enemies or non-player controlled actors,
    // must survive dangling WeakTableRef backgrounds, and must preserve the shepherd bonus.
    local function test_69_sling_stone_background_guard( _arena, _next )
    {
        T.caseRun(69, "test_69_sling_stone_background_guard", function(c)
        {
            local spawned = [];
            local roster = ::World.getPlayerRoster();
            local shepherd = null;
            local err = null;
            try
            {
                local enemy = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 2, _arena.Y + 3);
                spawned.push(enemy);
                T.equipLoadout(enemy, "scripts/items/weapons/staff_sling", null, "scripts/items/armor/leather_tunic", null);
                local enemySling = enemy.getSkills().getSkillByID("actives.sling_stone");
                c.ok(enemySling != null, "enemy equipped staff_sling has actives.sling_stone");
                c.eq(enemy.isPlayerControlled(), false, "enemy slinger is not player controlled");
                c.eq(::PaleSovereign.getUndeadBackground(enemy), null, "getUndeadBackground safe on enemy without getBackground");
                c.eq(enemySling.isUsable(), true, "enemy sling_stone_skill.isUsable() works when unengaged");

                local heavyEnemy = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 4, _arena.Y + 3);
                spawned.push(heavyEnemy);
                T.equipLoadout(heavyEnemy, "scripts/items/weapons/heavy_staff_sling", null, "scripts/items/armor/leather_tunic", null);
                local heavySling = heavyEnemy.getSkills().getSkillByID("actives.sling_heavy_stone");
                c.ok(heavySling != null, "enemy equipped heavy_staff_sling has actives.sling_heavy_stone");
                c.eq(heavySling.isUsable(), true, "enemy sling_heavy_stone_skill.isUsable() works when unengaged");

                // Melee blockers exert Zone of Control (slings do not).
                local allyBlocker = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 3, _arena.Y + 3);
                spawned.push(allyBlocker);
                T.equipLoadout(allyBlocker, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/leather_tunic", null);
                local enemyBlocker = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 3, _arena.Y + 4);
                spawned.push(enemyBlocker);
                T.equipLoadout(enemyBlocker, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/leather_tunic", null);

                local allyNoBg = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 4);
                spawned.push(allyNoBg);
                allyNoBg.setFaction(::Const.Faction.Player);
                allyNoBg.m.IsControlledByPlayer = true;
                T.equipLoadout(allyNoBg, "scripts/items/weapons/staff_sling", null, "scripts/items/armor/leather_tunic", null);
                local allySling = allyNoBg.getSkills().getSkillByID("actives.sling_stone");
                c.ok(allySling != null, "player-controlled non-player actor has actives.sling_stone");
                c.eq(allyNoBg.isPlayerControlled(), true, "player-controlled non-player actor is player controlled");
                c.eq(enemy.isEngagedInMelee(), true, "enemy slinger engaged in melee");
                c.eq(enemySling.isUsable(), false, "enemy sling_stone_skill.isUsable() false when engaged in melee");
                c.eq(heavyEnemy.isEngagedInMelee(), true, "heavy slinger engaged in melee");
                c.eq(heavySling.isUsable(), false, "enemy sling_heavy_stone_skill.isUsable() false when engaged in melee");
                c.eq(allyNoBg.isEngagedInMelee(), true, "player-controlled non-player slinger engaged in melee");
                c.eq(allySling.isUsable(), false, "player-controlled non-player actor sling_stone_skill.isUsable() survives missing getBackground");

                shepherd = roster.create("scripts/entity/tactical/player");
                shepherd.setStartValuesEx(["shepherd_background"]);
                local shTile = ::Tactical.getTileSquare(_arena.X + 4, _arena.Y + 4);
                T.clearTile(shTile);
                ::Tactical.addEntityToMap(shepherd, shTile.Coords.X, shTile.Coords.Y);
                T.equipLoadout(shepherd, "scripts/items/weapons/staff_sling", null, "scripts/items/armor/leather_tunic", null);
                local shSling = shepherd.getSkills().getSkillByID("actives.sling_stone");
                c.ok(shSling != null, "shepherd has actives.sling_stone");
                c.eq(shepherd.isEngagedInMelee(), true, "shepherd stands adjacent to enemy");
                c.eq(shSling.isUsable(), true, "shepherd retains sling_stone bonus while engaged in melee");

                // Wrap directly without keeping a local strong reference so removeByID leaves a dangling WeakTableRef.
                shepherd.m.Background = ::WeakTableRef(shepherd.getBackground());
                shepherd.getSkills().removeByID("background.shepherd");
                c.eq(::MSU.isNull(shepherd.getBackground()), true, "shepherd background is dangling WeakTableRef");
                c.eq(::PaleSovereign.getUndeadBackground(shepherd), null, "getUndeadBackground safe on dangling WeakTableRef background");
                c.eq(shSling.isUsable(), false, "dangling WeakTableRef background falls back without throwing");
            }
            catch (e69) { err = e69; }

            if (shepherd != null)
            {
                try { T.despawnUnit(shepherd); } catch (eD) {}
                try { roster.remove(shepherd); } catch (eR) {}
            }
            foreach (u in spawned)
                T.despawnUnit(u);
            if (err != null)
                throw err;
        });
        _next();
    };

    T.registerGroup(mod, "g1b", {
        Title = "P1 Core Anti-Cavalry, Brace, Slay Mount, Pincer, Hunt, Post-Ram & Nets",
        Kind = "tactical",
        Scenario = "scenario.pale_sovereign",
        Seed = "CAVTESTG1B",
        ArenaW = 10,
        ArenaH = 7,
        OnPreCombat = function( _ws, _done )
        {
            // #65 (World): Davkul cultist conversion guard on permanent undead & soulbound.
            T.caseRun(65, "test_65_davkul_cultist_undead_guard", function(c)
            {
                local S = ::PaleSovereign;
                local roster = ::World.getPlayerRoster();
                local origGetTime = ::World.getTime;
                local realTime = origGetTime.call(::World);
                local nightTime = {
                    Time = realTime.Time,
                    Days = 20,
                    Hours = 2,
                    TimeOfDay = 0,
                    IsDaytime = false,
                    SecondsPerDay = realTime.SecondsPerDay,
                    SecondsPerHour = realTime.SecondsPerHour
                };
                ::World.getTime = function() { return nightTime; };

                local err = null;
                local created = [];
                try
                {
                    foreach (b in clone roster.getAll())
                    {
                        if (!S.isChief(b))
                            roster.remove(b);
                    }

                    // 3 living cultists + Chief = 4 living bros, ensuring no vanilla min-roster-size early return.
                    for (local ci = 0; ci < 3; ++ci)
                    {
                        local cult = roster.create("scripts/entity/tactical/player");
                        cult.setStartValuesEx(["cultist_background"]);
                        cult.m.Level = 3;
                        created.push(cult);
                    }

                    local permUndead = roster.create("scripts/entity/tactical/player");
                    permUndead.setStartValuesEx(["pale_zombie_background"]);
                    permUndead.getFlags().set("PalePermanentUndead", true);
                    permUndead.getFlags().set("undead", true);
                    permUndead.getSkills().add(::new("scripts/skills/traits/dumb_trait"));
                    permUndead.getSkills().add(::new("scripts/skills/injury_permanent/brain_damage_injury"));
                    created.push(permUndead);

                    local sbUndead = roster.create("scripts/entity/tactical/player");
                    sbUndead.setStartValuesEx(["pale_sb_knight_background"]);
                    sbUndead.getFlags().set("PalePermanentUndead", true);
                    sbUndead.getFlags().set("PaleSoulbound", "knight");
                    sbUndead.getFlags().set("undead", true);
                    sbUndead.getSkills().add(::new("scripts/skills/traits/dumb_trait"));
                    sbUndead.getSkills().add(::new("scripts/skills/injury_permanent/brain_damage_injury"));
                    created.push(sbUndead);

                    c.eq(S.isUndeadBrother(permUndead), true, "S.isUndeadBrother true for permanent undead");
                    c.eq(S.isUndeadBrother(sbUndead), true, "S.isUndeadBrother true for soulbound");
                    c.eq(S.isUndeadBrother(created[0]), false, "S.isUndeadBrother false for living cultist");

                    // All 4 vanilla conversion events must score 0 at night (Day 20) when only undead/soulbound are non-cultists.
                    foreach (evPath in [
                        "scripts/events/events/cultist_vs_uneducated_event",
                        "scripts/events/events/cultist_vs_old_gods_event",
                        "scripts/events/events/dlc4/cultist_origin_vs_uneducated_event",
                        "scripts/events/events/dlc4/cultist_origin_vs_old_gods_event"
                    ])
                    {
                        local ev = ::new(evPath);
                        ev.m.Score = 0;
                        ev.onUpdateScore();
                        c.eq(ev.m.Score, 0, evPath + " scores 0 at night when only undead/soulbound present");
                    }

                    // Pandora's conversion potion must reject undead/soulbound and accept living farmhand.
                    local farmhand = roster.create("scripts/entity/tactical/player");
                    farmhand.setStartValuesEx(["farmhand_background"]);
                    farmhand.getSkills().removeByID("trait.bright");
                    created.push(farmhand);

                    if ("PandorasHobby" in ::getroottable())
                    {
                        local pot = ::new("scripts/items/special/ph_cultist_potion_00_item");
                        c.eq(pot.canBecomeCultist(permUndead), false, "ph_cultist_potion_00 rejects permanent undead");
                        c.eq(pot.canBecomeCultist(sbUndead), false, "ph_cultist_potion_00 rejects soulbound");
                        c.eq(pot.canBecomeCultist(farmhand), true, "ph_cultist_potion_00 still accepts living farmhand");
                    }

                    // In Pale Sovereign origin, all 4 Davkul conversion events are fully disabled (Score == 0) even with living farmhand + cultists at night.
                    foreach (evPath in [
                        "scripts/events/events/cultist_vs_uneducated_event",
                        "scripts/events/events/cultist_vs_old_gods_event",
                        "scripts/events/events/dlc4/cultist_origin_vs_uneducated_event",
                        "scripts/events/events/dlc4/cultist_origin_vs_old_gods_event"
                    ])
                    {
                        local evPS = ::new(evPath);
                        evPS.m.Score = 500;
                        evPS.onUpdateScore();
                        c.eq(evPS.m.Score, 0, evPath + " fully disabled in Pale Sovereign even with living farmhand");
                    }

                    // In non-Pale origins, cultist_vs_uneducated_event still scores > 0 for a living farmhand and never picks undead/soulbound.
                    local origIsActive = S.isActive;
                    S.isActive = function() { return false; };
                    local evLiveErr = null;
                    try
                    {
                        local evLive = ::new("scripts/events/events/cultist_vs_uneducated_event");
                        evLive.m.Score = 0;
                        evLive.onUpdateScore();
                        c.ok(evLive.m.Score > 0, "non-Pale cultist_vs_uneducated_event still scores > 0 at night for living farmhand (score=" + evLive.m.Score + ")");
                        local pickedUndead = false;
                        foreach (k, v in evLive.m)
                            if (v != null && (typeof v == "table" || v instanceof ::WeakTableRef) && S.isUndeadBrother(v))
                                pickedUndead = true;
                        c.eq(pickedUndead, false, "non-Pale cultist_vs_uneducated_event never picks undead/soulbound");
                    }
                    catch (eNonPale) { evLiveErr = eNonPale; }
                    S.isActive = origIsActive;
                    if (evLiveErr != null)
                        throw evLiveErr;

                    // Regression for Downloads/log.html crash: removing background on a living brother holding pale_corpse_shot
                    // after save/load (m.Background is a WeakTableRef) leaves a dangling WeakTableRef during skill_container.update()
                    // and roster UI conversion; neither may throw, and S.repairMissingBackgrounds() must restore both dangling
                    // WeakTableRef and stale garbage background references cleanly.
                    farmhand.getSkills().add(::new("scripts/skills/actives/pale_corpse_shot"));
                    farmhand.m.Background = ::WeakTableRef(farmhand.getBackground());
                    local bgSwapErr = null;
                    try
                    {
                        farmhand.getSkills().removeByID("background.farmhand");
                        c.eq(::MSU.isNull(farmhand.getBackground()), true, "post-load WeakTableRef background is dangling after removeByID");
                        c.eq(S.isNecroHandler(farmhand), false, "S.isNecroHandler safe on dangling WeakTableRef background");
                        // Updating another brother's skills triggers mod_backgroundBonuses_reforged roster scan.
                        S.chief().getSkills().update();
                        local uiBeforeHeal = ::UIDataHelper.convertEntityToUIData(farmhand, null);
                        c.ok(uiBeforeHeal != null, "convertEntityToUIData survives dangling WeakTableRef background");
                        local healed = S.repairMissingBackgrounds();
                        c.ok(healed >= 1, "S.repairMissingBackgrounds heals dangling WeakTableRef background (healed=" + healed + ")");
                        local newBg = farmhand.getBackground();
                        c.ok(newBg != null && !::MSU.isNull(newBg) && newBg.getID() == "background.converted_cultist", "repaired background is converted_cultist");
                        local uiAfterHeal = ::UIDataHelper.convertEntityToUIData(farmhand, null);
                        c.ok(uiAfterHeal != null, "convertEntityToUIData succeeds after repair");
                        // Also verify stale strong reference to a removed (garbage) background heals cleanly.
                        farmhand.getSkills().removeByID("background.converted_cultist");
                        local healed2 = S.repairMissingBackgrounds();
                        c.ok(healed2 >= 1, "S.repairMissingBackgrounds also heals stale garbage background ref (healed2=" + healed2 + ")");
                    }
                    catch (eBgSwap) { bgSwapErr = eBgSwap; }
                    if (bgSwapErr != null)
                        throw bgSwapErr;
                }
                catch (e65) { err = e65; }

                ::World.getTime = origGetTime;
                foreach (b in created)
                    try { roster.remove(b); } catch (eRm) {}
                if (err != null)
                    throw err;
            });
            _done();
        },
        OnTactical = function( _ts, _arena, _done )
        {
            T.runSeq([
                function(next) { test_20_brace_intercept_ambush(_arena, next); },
                function(next) { test_26_anti_cavalry_matrix(_arena, next); },
                function(next) { test_27_long_weapon_close_exempt_and_reach(_arena, next); },
                function(next) { test_28_slay_mount_full(_arena, next); },
                function(next) { test_29_pincer_and_hunt(_arena, next); },
                function(next) { test_30_charge_path_turn_startle_block(_arena, next); },
                function(next) { test_49_spear_mastery_and_dual_wield(_arena, next); },
                function(next) { test_57_ram_guaranteed_and_split_phases(_arena, next); },
                function(next) { test_58_post_ram_recheck(_arena, next); },
                function(next) { test_59_brace_reduction_and_caps(_arena, next); },
                function(next) { test_60_weapon_anti_cavalry_catalog(_arena, next); },
                function(next) { test_61_brace_adjacency_and_zero_cost(_arena, next); },
                function(next) { test_62_spetum_three_strike_sequence(_arena, next); },
                function(next) { test_63_nets_and_spectral_immunity(_arena, next); },
                function(next) { test_64_anticav_tooltips_and_bbforge(_arena, next); },
                function(next) { test_66_lances_full_flow(_arena, next); },
                function(next) { test_67_lance_spear_perks_and_day100_fire_arrows(_arena, next); },
                function(next) { test_68_laying_on_hands_and_attraction(_arena, next); },
                function(next) { test_69_sling_stone_background_guard(_arena, next); }
            ], _done);
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
