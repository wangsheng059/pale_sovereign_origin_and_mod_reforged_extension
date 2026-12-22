// Cavalry Test Group G3: Single-Entry Raise, Dual-Death Rollback, Temp Mount Guard, Soul Bind, Tame & Command.
// Covers Section 12 items: #22, #35, #43 (3 items).
// Aligned directly to ::PaleSovereign.Mounts.Raise in mounts_raise.nut.

local mod = ::Hooks.register("z_tmp_cavalry_test_g3", "1.0.0", "Cavalry Test Group G3");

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
    local S = ::PaleSovereign;

    // #22: Capture native undead cavalry (mounted vs dismounted, 0 loot, x60% Dur, cooldown persistence, 50% recovery, roundtrip).
    local function test_22_capture_undead_cavalry( _arena, _next )
    {
        T.caseRun(22, "test_22_capture_undead_cavalry", function(c)
        {
            c.ok("Raise" in M && M.Raise != null, "M.Raise module loaded");
            if (!("Raise" in M) || M.Raise == null)
                return;
            local R = M.Raise;

            // 1. Spawn native enemy undead cavalry (zombie_knight on bone_warhorse with bone_barding).
            local foeM = T.spawnUnit("scripts/entity/tactical/enemies/zombie_knight", ::Const.Faction.Enemy, _arena.X + 4, _arena.Y + 3);
            local recM = M.newRecord("bone_warhorse", { Dur = 35 });
            M.putArmor(recM, M.newArmorRecord("bone_barding", { Val = 48 }));
            local stM = M.attach(foeM, recM);

            c.eq(R.isNativeCapturableMount(foeM), true, "living mounted native enemy undead cavalry is capturable with mount");
            local capRec = R.buildCapturedCoffinMountRecord(stM);
            c.eq(capRec.DurMax, 30, "captured coffin mount scaled x60% (50 -> 30)");
            c.eq(capRec.Dur, 21, "captured coffin mount preserves ratio via M.rescale (35/50 -> 21/30)");
            c.eq(capRec.NativeLocked, true, "captured native mount locked to coffin");
            c.eq(capRec.Armor, "bone_barding", "captured native armor preserved");
            c.eq(capRec.ArmorVal, 48, "captured native armor wear preserved");
            c.eq(capRec.NativeArmorLocked, true, "captured native armor locked to coffin");
            c.eq(capRec.FactoryGiven, true, "captured native mount never re-grants factory armor");

            // 2. Pack/unpack coffin mount roundtrip preserves PetScaled DurMax=30 & Dur=21 without healing or normalizing to 50.
            local packed = M.pack(capRec);
            local unpacked = R.unpackCoffinMount(packed);
            c.ok(unpacked != null, "unpackCoffinMount succeeds");
            if (unpacked != null)
            {
                c.eq(unpacked.DurMax, 30, "roundtrip preserves PetScaled DurMax=30");
                c.eq(unpacked.Dur, 21, "roundtrip preserves Dur=21");
                c.eq(unpacked.ArmorVal, 48, "roundtrip preserves ArmorVal=48");
            }

            // 3. fillFromEntity on mounted vs dismounted native enemy & zero loot after finalizeCaptureSuccess.
            if (::BGP.HasAC && "NecroPet" in ::BGP)
            {
                local coffinM = ::new("scripts/items/accessory/wardog_item");
                ::BGP.NecroPet.fillFromEntity(coffinM, foeM);
                local storedM = R.getCoffinMount(coffinM);
                c.ok(storedM != null && storedM.Mount == "bone_warhorse" && storedM.Dur == 21, "fillFromEntity saves native mount onto coffin when mounted");
                // Battlefield state MUST NOT be mutated during fillFromEntity (failure safety).
                c.eq(M.isMounted(foeM), true, "fillFromEntity leaves battlefield mount intact prior to capture commit");

                // Commit capture and verify settlement suppresses loot!
                local origUID = recM.UID;
                R.finalizeCaptureSuccess(foeM, "tame", true, origUID);
                c.eq(R.isMountCaptured(origUID), true, "orig mount UID marked captured");
                local outcome = { Result = "wreck", DropArmor = true };
                M.emit("settle.before", { Entry = { UID = origUID, Side = "enemy", Record = recM }, Victory = true, Owner = null, Outcome = outcome });
                c.eq(outcome.Result, "none", "captured native enemy yields Result=none (no loot)");
                c.eq(outcome.DropArmor, false, "captured native enemy yields DropArmor=false");

                // Dismounted native enemy produces walking coffin (no mount).
                local foeD = T.spawnUnit("scripts/entity/tactical/enemies/zombie_knight", ::Const.Faction.Enemy, _arena.X + 5, _arena.Y + 3);
                M.attach(foeD, M.newRecord("bone_warhorse", { Dur = 30 }));
                M.dismount(foeD, "pulled");
                c.eq(R.isNativeCapturableMount(foeD), false, "dismounted enemy is NOT native-mount capturable");
                local coffinD = ::new("scripts/items/accessory/wardog_item");
                ::BGP.NecroPet.fillFromEntity(coffinD, foeD);
                c.eq(R.getCoffinMount(coffinD), null, "dismounted native enemy produces walking coffin (null mount)");
                T.despawnUnit(foeD);
            }

            T.despawnUnit(foeM);
        });
        _next();
    };

    // #35: Single-entry Raise Dead (0 new buttons), same-hit same-tile double-death paired raise (45% temp Dur + mirror armor),
    //      living->undead mapping, sequential/unrelated corpse exclusion, and atomic rollback on failure.
    local function test_35_single_entry_raise_and_rollback( _arena, _next )
    {
        T.caseRun(35, "test_35_single_entry_raise_and_rollback", function(c)
        {
            c.ok("Raise" in M && M.Raise != null, "M.Raise module loaded");
            if (!("Raise" in M) || M.Raise == null)
                return;
            local R = M.Raise;

            // 1. Living -> Undead raise mapping verification (Draft 35 Section 5.2 / 9.1).
            c.eq(R.mapRaisedMountID("warhorse"), "bone_warhorse", "warhorse raises as bone_warhorse");
            c.eq(R.mapRaisedMountID("bone_warhorse"), "bone_warhorse", "bone_warhorse stays bone_warhorse");
            c.eq(R.mapRaisedMountID("knight_warhorse"), "hellfire_destrier", "knight_warhorse maps to hellfire_destrier");
            c.eq(R.mapRaisedMountID("dire_mount_wolf"), "rotten_wolf", "dire_mount_wolf maps to rotten_wolf");

            // 2. Single-entry: verify no separate mount-raise active skill exists on Mentor.
            local necro = null;
            local spawnedNecro = false;
            foreach (u in ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player))
            {
                if (u != null && !::MSU.isNull(u) && u.isAlive() && ("isChief" in S && S.isChief(u)))
                {
                    necro = u;
                    break;
                }
            }
            if (necro == null)
            {
                necro = T.spawnUnit("scripts/entity/tactical/player", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 3);
                spawnedNecro = true;
                try { necro.setStartValuesEx(["pale_necromancer_background"], false); } catch (eB) {}
            }
            T.placeAt(necro, _arena.X + 2, _arena.Y + 3);
            M.detach(necro);
            if (!necro.getSkills().hasSkill("actives.bgp_necro_raise"))
            {
                try { necro.getSkills().add(::new("scripts/skills/actives/bgp_necro_raise_skill")); } catch (eR) {}
            }
            necro.getSkills().update();
            local raiseBtns = 0;
            foreach (sk in necro.getSkills().queryActives())
                if (sk.getID().find("raise") != null)
                    raiseBtns += 1;
            c.eq(raiseBtns, 1, "strictly 1 single-entry Raise Dead button (0 extra mount-raise buttons)");

            // 3. Same-hit same-tile double-death vs sequential death (dismount first, then rider dies).
            local foeSeq = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 4, _arena.Y + 3);
            T.equipLoadout(foeSeq, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            local recSeq = M.newRecord("bone_warhorse", { Dur = 10 });
            M.attach(foeSeq, recSeq);
            // Kill mount first (dismount), then kill rider -> NOT same-hit double-death!
            M.dismount(foeSeq, "destroyed");
            local seqDouble = R.isSameHitDoubleDeath(foeSeq, M.getState(foeSeq), false, ::Const.FatalityType.None);
            c.ok(seqDouble != null && seqDouble.OK == false, "mount dying before rider is NOT same-hit double-death");
            T.despawnUnit(foeSeq);

            // Same-hit double-death: rider mounted, both HP<=0 and Dur<=0 on same hit.
            local foeDual = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 5, _arena.Y + 3);
            T.equipLoadout(foeDual, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            local recDual = M.newRecord("warhorse", { Dur = 5 });
            M.putArmor(recDual, M.newArmorRecord("mail_barding", { Val = 50 }));
            M.attach(foeDual, recDual);
            foeDual.setHitpoints(10);
            local dualTile = foeDual.getTile();
            // Deal massive body physical hit (80 dmg) so both mount (share 28 >= 5 -> Dur=0) and rider (52 >= 10 -> dies) die in same hit!
            foeDual.onDamageReceived(necro, null, T.makePhysicalHit(80, 0, 1.0, ::Const.BodyPart.Body));
            c.eq(foeDual.isAlive(), false, "dual-death enemy rider killed");
            local preview = R.previewRaise(necro, dualTile, false);
            c.ok(preview != null, "previewRaise returned table");
            if (preview != null && preview.Valid)
            {
                c.eq(preview.Mounted, true, "same-hit same-tile double-death previews as mounted raise");
                c.eq(preview.MountID, "bone_warhorse", "living warhorse dual-death raises as bone_warhorse");
                c.eq(preview.MountDur, M.floor(M.Mounts.bone_warhorse.Durability * 0.45).tointeger(), "raised mount Dur = floor(45% * DurMax)");
                c.eq(preview.ArmorID, "mail_barding", "mirror residual armor carried onto raised mount");
                c.ok(preview.WarningText.len() > 0, "preview includes mounted raise warning text");

                // Atomic rollback test: snapshot tile & corpse, simulate partial failure, verify full restoration.
                local corpse = ::BGP.Necro.getCorpse(dualTile);
                local pair = R.getEligiblePair(necro, dualTile, corpse);
                local snap = R.snapshotTileForRaise(dualTile, corpse, pair);
                c.ok(snap != null, "snapshotTileForRaise succeeded");
                if (corpse != null)
                    corpse.BGP_Consumed <- true;
                R.rollbackRaise(snap, null);
                local corpseAfter = ::BGP.Necro.getCorpse(dualTile);
                c.ok(corpseAfter != null, "rollbackRaise restores corpse on tile");
                if (pair != null)
                    c.eq(R.isMountConsumed(pair.MountUID), false, "rollbackRaise does NOT leave mount UID consumed");
            }

            // 4. Temp raised mount attachment enforces Temporary=true, 45% Dur, round-1 charge lock, and ZERO post-battle loot/stash!
            local risen = T.spawnUnit("scripts/entity/tactical/enemies/zombie", ::Const.Faction.Player, _arena.X + 6, _arena.Y + 3);
            local fakePair = {
                Seq = 9999,
                RaisedMountID = "bone_warhorse",
                MountUID = "m_temp_probe_1",
                MountVariant = 0,
                Armor = "mail_barding",
                ArmorVal = 40,
                ArmorVariant = 0
            };
            local attached = R.attachRaisedTempMount(risen, fakePair, "raise");
            c.eq(attached, true, "attachRaisedTempMount returned true");
            local tempState = M.getState(risen);
            c.ok(tempState != null, "M.getState returns attached temporary mount state");
            if (tempState != null)
            {
                c.eq(tempState.Temporary, true, "raised mount strictly marked Temporary=true");
                c.eq(R.isTempRecord(tempState.Record), true, "isTempRecord returns true");
                c.eq(tempState.Record.Dur, M.floor(M.Mounts.bone_warhorse.Durability * 0.45).tointeger(), "temp mount Dur = 45%");
                c.eq(tempState.RaisedNoChargeRound, ::Time.getRound(), "temp mount records RaisedNoChargeRound on spawn round");
                c.eq(tempState.Turn.Charged, true, "temp mount marks Turn.Charged=true on spawn round");
                c.ok(M.getChargeBlock(risen) != null, "getChargeBlock enforces round-1 no-charge");
            }

            T.despawnUnit(risen);
            if (spawnedNecro)
                T.despawnUnit(necro);
        });
        _next();
    };

    // #43: Provenance matrix (native capture vs own-raised command -> walking coffin only vs other-raised vs soul-bind pending vs summons).
    local function test_43_soul_bind_command_tame_dedup( _arena, _next )
    {
        T.caseRun(43, "test_43_soul_bind_command_tame_dedup", function(c)
        {
            c.ok("Raise" in M && M.Raise != null, "M.Raise module loaded");
            if (!("Raise" in M) || M.Raise == null)
                return;
            local R = M.Raise;

            local caster = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 3);
            local otherCaster = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 2, _arena.Y + 4);
            local unit = T.spawnUnit("scripts/entity/tactical/enemies/zombie_knight", ::Const.Faction.Player, _arena.X + 3, _arena.Y + 3);

            // 1. Player-raised minion wearing temp mount: isNativeCapturableMount MUST be false; fillFromEntity yields walking coffin ONLY!
            local tmpPair = { Seq = 1001, RaisedMountID = "bone_warhorse", MountUID = "m_own_raise", MountVariant = 0, Armor = "bone_barding", ArmorVal = 40, ArmorVariant = 0 };
            c.eq(R.attachRaisedTempMount(unit, tmpPair, "raise"), true, "attachRaisedTempMount succeeded for raise entry");
            R.tagRaisedEntity(unit, caster, "scripts/entity/tactical/enemies/zombie_knight", "raise", tmpPair);
            c.eq(R.isPlayerRaisedMinion(unit), true, "tagged unit recognized as player-raised minion");
            c.eq(R.isNativeCapturableMount(unit), false, "player-raised minion with temp mount is NOT native-capturable");
            if (::BGP.HasAC && "NecroPet" in ::BGP)
            {
                local cof = ::new("scripts/items/accessory/wardog_item");
                ::BGP.NecroPet.fillFromEntity(cof, unit);
                c.eq(R.getCoffinMount(cof), null, "commanding own raised rider yields walking coffin ONLY (temp mount never persisted)");
                // Save attempt with temp record directly rejected.
                c.eq(R.saveCoffinMount(cof, M.getState(unit).Record), false, "saveCoffinMount strictly rejects temp mount record");
            }

            // 2. Soul-bind pending unit: CANNOT be tamed, commanded, or re-bound!
            local sbUnit = T.spawnUnit("scripts/entity/tactical/enemies/zombie_knight", ::Const.Faction.Player, _arena.X + 4, _arena.Y + 3);
            R.tagRaisedEntity(sbUnit, caster, "scripts/entity/tactical/enemies/zombie_knight", "soul_bind", null);
            c.eq(R.isPendingSoulboundActor(sbUnit), true, "soul-bound pending actor recognized");
            c.eq(R.isNativeCapturableMount(sbUnit), false, "soul-bound pending actor cannot be captured as native mount");
            if (::BGP.HasAC)
            {
                local bindSk = null;
                try { bindSk = ::new("scripts/skills/actives/bgp_necro_bind_skill"); } catch (eBS) { bindSk = null; }
                if (bindSk != null)
                {
                    caster.getSkills().add(bindSk);
                    c.eq(bindSk.canCommand(caster, sbUnit), false, "bgp_necro_bind_skill forbids commanding pending soulbound ally");
                    // Another caster cannot command caster's raised minion.
                    c.eq(bindSk.canCommand(otherCaster, unit), false, "other necromancer cannot command another caster's raised minion");
                }
            }

            // 3. Summons (PaleSummoned / PaleFormationSummon) strictly excluded from capture/mount persistence.
            local sumUnit = T.spawnUnit("scripts/entity/tactical/enemies/skeleton_medium", ::Const.Faction.Player, _arena.X + 5, _arena.Y + 3);
            sumUnit.getFlags().set("PaleSummoned", true);
            M.attach(sumUnit, M.newRecord("bone_warhorse"), { Temporary = true });
            c.eq(R.isSummonedOrPermanent(sumUnit), true, "PaleSummoned recognized as summoned");
            c.eq(R.isNativeCapturableMount(sumUnit), false, "PaleSummoned excluded from native mount capture");

            // 4. Prototype normalization maps mounted enemy script path back to base walker script (preserving goblin_wolfrider).
            c.eq(R.resolveBaseScript("scripts/entity/tactical/enemies/goblin_wolfrider"), "scripts/entity/tactical/enemies/goblin_wolfrider", "goblin_wolfrider keeps vanilla identity");
            R.registerPrototype("scripts/entity/tactical/mounted/mounted_zombie_knight", "scripts/entity/tactical/enemies/zombie_knight");
            c.eq(R.resolveBaseScript("scripts/entity/tactical/mounted/mounted_zombie_knight"), "scripts/entity/tactical/enemies/zombie_knight", "mounted subclass resolves to base walker script");

            T.despawnUnit(caster);
            T.despawnUnit(otherCaster);
            T.despawnUnit(unit);
            T.despawnUnit(sbUnit);
            T.despawnUnit(sumUnit);
        });
        _next();
    };

    T.installBootstrap(mod, {
        Scenario = "scenario.pale_sovereign",
        Seed = "CAVTESTG3",
        OnWorldReady = function( _ws )
        {
            T.logGroupStart("g3", "Single-Entry Raise, Dual-Death Rollback, Soul Bind, Tame & Command");
            local dummySpec = clone ::Const.World.Spawn.Troops.BanditThug;
            dummySpec.Faction <- ::Const.Faction.Enemy;
            dummySpec.Variant <- 0;
            T.startFlatCombat(_ws, "CavTest_G3", [dummySpec], function( _ts )
            {
                local arena = T.prepareFlatArena(10, 7);
                T.runSeq([
                    function(next) { test_22_capture_undead_cavalry(arena, next); },
                    function(next) { test_35_single_entry_raise_and_rollback(arena, next); },
                    function(next) { test_43_soul_bind_command_tame_dedup(arena, next); }
                ], function()
                {
                    T.logGroupDone("g3");
                    T.finishCombatAndContinue(_ts);
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
