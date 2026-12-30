// Cavalry Test Group G3: Single-Entry Raise, Dual-Death Rollback, Temp Mount Guard, Soul Bind, Tame & Command.
// Includes campaign integration, companion art and mixed elemental damage cases.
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
            local recM = M.newRecord("bone_warhorse", { SkipTraits = true, Dur = 35 });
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
                M.emit("settle.before", { Entry = M.Battle.Ledger[origUID], Victory = true, Owner = null, Outcome = outcome });
                c.eq(outcome.Result, "none", "captured native enemy yields Result=none (no loot)");
                c.eq(outcome.DropArmor, false, "captured native enemy yields DropArmor=false");

                // Dismounted native enemy produces walking coffin (no mount).
                local foeD = T.spawnUnit("scripts/entity/tactical/enemies/zombie_knight", ::Const.Faction.Enemy, _arena.X + 5, _arena.Y + 3);
                M.attach(foeD, M.newRecord("bone_warhorse", { SkipTraits = true, Dur = 30 }));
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
            local recSeq = M.newRecord("bone_warhorse", { SkipTraits = true, Dur = 10 });
            M.attach(foeSeq, recSeq);
            // Kill mount first (dismount), then kill rider -> NOT same-hit double-death!
            M.dismount(foeSeq, "destroyed");
            local seqDouble = R.isSameHitDoubleDeath(foeSeq, M.getState(foeSeq), false, ::Const.FatalityType.None);
            c.ok(seqDouble != null && seqDouble.OK == false, "mount dying before rider is NOT same-hit double-death");
            T.despawnUnit(foeSeq);

            // Same-hit double-death: rider mounted, both HP<=0 and Dur<=0 on same hit.
            local foeDual = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 5, _arena.Y + 3);
            T.equipLoadout(foeDual, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
            local recDual = M.newRecord("warhorse", { SkipTraits = true, Dur = 5 });
            M.putArmor(recDual, M.newArmorRecord("mail_barding", { Val = 50 }));
            M.attach(foeDual, recDual);
            foeDual.setHitpoints(10);
            local dualTile = foeDual.getTile();
            // Deal massive body physical hit (80 dmg) so both mount (share 28 >= 5 -> Dur=0) and rider (52 >= 10 -> dies) die in same hit!
            foeDual.onDamageReceived(necro, null, T.makePhysicalHit(80, 0, 1.0, ::Const.BodyPart.Body));
            c.eq(foeDual.isAlive(), false, "dual-death enemy rider killed");
            local preview = R.previewRaise(necro, dualTile, false);
            c.ok(preview != null && preview.Valid, "same-tile double death yields a valid preview");
            if (preview != null && preview.Valid)
            {
                c.eq(preview.Mounted, true, "same-hit same-tile double-death previews as mounted raise");
                c.eq(preview.MountID, "bone_warhorse", "living warhorse dual-death raises as bone_warhorse");
                c.eq(preview.MountDur, M.floor(M.Mounts.bone_warhorse.Durability * 0.45).tointeger(), "raised mount Dur = floor(45% * DurMax)");
                c.eq(preview.ArmorID, "mail_barding", "mirror residual armor carried onto raised mount");
                c.ok(preview.WarningText.len() > 0, "preview includes mounted raise warning text");

                // Fail inside the real resurrection path after spawning the rider. The next
                // attempt must use the original corpse, not a recreated record or item.
                local corpse = ::BGP.Necro.getCorpse(dualTile);
                local originalGear = [], originalLoot = clone dualTile.Items;
                if (corpse != null && ("Items" in corpse) && corpse.Items != null)
                    foreach (slot, row in corpse.Items.getData())
                        foreach (index, item in row)
                            if (item != null && typeof item != "integer")
                                originalGear.push({ Slot = slot, Index = index, Item = item, Condition = item.getCondition() });
                local beforeCount = ::Tactical.Entities.getAllInstancesAsArray().len();
                local previousStage = R.DebugFailStage, interrupted = null, err = null;
                R.DebugFailStage = "attach";
                try { interrupted = ::BGP.Necro.raise(necro, dualTile); }
                catch (error) { err = error; }
                R.DebugFailStage = previousStage;
                if (err != null) throw err;
                local restoredPair = R.getEligiblePair(necro, dualTile);
                local checkPreview = R.previewRaise(necro, dualTile);
                c.ok(interrupted == null && dualTile.IsEmpty && dualTile.IsCorpseSpawned, "failed attach restores unoccupied corpse tile");
                c.eq(::Tactical.Entities.getAllInstancesAsArray().len(), beforeCount, "failed attach leaves no extra unit");
                c.ok(restoredPair != null && restoredPair.MountUID == preview.MountUID && !R.isMountConsumed(preview.MountUID)
                    && checkPreview != null && checkPreview.Valid && checkPreview.Signature == preview.Signature, "retry has the same corpse and mount");
                local back = ::BGP.Necro.getCorpse(dualTile);
                c.ok(back == corpse && originalGear.len() + originalLoot.len() > 0, "recover original corpse with a real loadout");
                c.eq(dualTile.Items.len(), originalLoot.len(), "the same number of items remain on the ground");
                foreach (idx, item in originalLoot)
                    c.ok(idx < dualTile.Items.len() && ::MSU.isEqual(item, dualTile.Items[idx])
                        && item.getContainer() == null && item.m.Tile != null && item.m.Tile.ID == dualTile.ID,
                        "ground item returned to its original hex and position");
                foreach (orig in originalGear)
                {
                    local piece = back.Items.getData()[orig.Slot][orig.Index];
                    c.ok(piece != null && ::MSU.isEqual(piece, orig.Item) && ::MSU.isEqual(piece.getContainer(), back.Items)
                        && piece.getCondition() == orig.Condition, "corpse retains exact item instance, slot and condition");
                }
                local realRaise = dualTile.IsEmpty ? ::BGP.Necro.raise(necro, dualTile) : null;
                c.ok(realRaise != null && M.isMounted(realRaise), "post-rollback corpse actually raises mounted");
                if (realRaise != null)
                {
                    local state = M.getState(realRaise);
                    c.ok(state != null && state.Temporary && state.Record.Dur == preview.MountDur
                        && state.Record.Armor == preview.ArmorID && state.Record.ArmorVal == preview.ArmorVal,
                        "resurrected horse and armor match the original preview");
                    c.ok(R.isMountConsumed(preview.MountUID) && R.getEligiblePair(necro, dualTile) == null, "successful retry consumes the original mount once");
                    foreach (orig in originalGear)
                        if (orig.Slot == ::Const.ItemSlot.Body || orig.Slot == ::Const.ItemSlot.Head)
                            c.ok(::MSU.isEqual(realRaise.getItems().getItemAtSlot(orig.Slot), orig.Item),
                                "retry equips the original armor");
                    M.detach(realRaise);
                    T.despawnUnit(realRaise);
                }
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
            M.attach(sumUnit, M.newRecord("bone_warhorse", { SkipTraits = true }), { Temporary = true });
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

    // An entity can have real brushes, full opacity and live HP while its
    // interrupted rise still leaves it 200 units below its own tile.
    local function test_201_ghoul_rise_and_coffins( arena, next )
    {
        local c = T.newChecker(), group = [], owners = [], pets = [];
        local N = ::BGP.Necro, C = ::BGP.Champion;
        local function inspect( u, name, skin )
        {
            local tile = u.getTile();
            c.ok(!u.m.IsRaising && u.isAttackable(), name + " rise=" + u.m.IsRaising + " target=" + u.isAttackable()
                + " elapsed=" + (::Time.getVirtualTimeF() - u.m.RenderAnimationStartTime)
                + " duration=" + (::Const.Combat.ResurrectAnimationTime * u.m.RenderAnimationSpeed));
            c.ok(::Math.abs(u.getPos().X - tile.Pos.X) < 1 && ::Math.abs(u.getPos().Y - tile.Pos.Y) < 1,
                name + " rendered at its own hex: dy=" + (u.getPos().Y - tile.Pos.Y));
            foreach (id in ["body", "head", "injury"])
            {
                local sp = u.getSprite(id);
                c.ok(sp.HasBrush && ::doesBrushExist(sp.getBrush().Name), name + " registered " + id);
                if (id != "injury")
                    c.ok(sp.Visible && sp.Alpha > 0 && sp.Scale > 0, name + " visible " + id);
                if (skin != null)
                {
                    local expected = id == "body" ? "bust_ghoul_body_0" + skin
                        : "bust_ghoul_0" + skin + (id == "head" ? "_head_01" : "_injured");
                    c.ok(sp.HasBrush && sp.getBrush().Name == expected, name + " keeps " + expected);
                }
            }
        }
        try
        {
            foreach (i, key in ["ghoul", "ghoul_medium", "ghoul_high", "ghoul_medium", "ghoul_high", "ghoul_high"])
            {
                local x = arena.X + 1 + i, y = arena.Y + 1;
                local skin = i >= 4 ? i + 1 : null;
                local owner = T.spawnUnit("scripts/entity/tactical/player", ::Const.Faction.Player, x, y + 2);
                owners.push(owner);
                owner.setStartValuesEx(["bgp_necromancer_background"], false);
                if (!N.canRaiseAll(owner)) owner.getSkills().add(::new("scripts/skills/backgrounds/bgp_necromancer_background"));
                local old = owner.getItems().getItemAtSlot(::Const.ItemSlot.Accessory);
                if (old != null) owner.getItems().unequip(old);
                local foe = T.spawnUnit("scripts/entity/tactical/enemies/" + key, ::Const.Faction.Enemy, x, y);
                if (i >= 3) foe.makeMiniboss();
                if (skin != null)
                {
                    foe.m.BossVariant <- skin;
                    ::LocalBlackPyramid.setupGhoul(foe);
                    c.eq(foe.m.BossVariant, skin, "real boss profile selected");
                }
                local tile = foe.getTile();
                foe.kill(owner, null, ::Const.FatalityType.None, true);
                local raised = N.raise(owner, tile);
                c.ok(raised != null && raised.m.IsRaising, "real corpse starts rising " + i);
                if (raised == null) continue;
                // Simulate a missed frame even in runs where the whole arena is rendered.
                if (i == 0) raised.setRenderCallbackEnabled(false);
                group.push({ Unit = raised, Name = "raised " + i, Skin = skin });
                local it = ::new("scripts/items/accessory/wardog_item");
                it.setType(::BGP.NecroPet.getTypeForEntity(raised, false));
                ::BGP.NecroPet.fillFromEntity(it, raised);
                if (skin != null) c.eq(it.getVariant(), skin, "coffin carries the original ghoul skin");
                owner.getItems().equip(it);
                owner.getSkills().update();
                local target = ::Tactical.getTileSquare(x, y + 4), pet = null;
                if (!target.IsEmpty) T.clearTile(target);
                if (i == 2 || i == 3 || i == 5)
                {
                    it.m.BGP_GuardDown = true;
                    pet = C.reviveFromData(owner, null, target, { IsPet = true, Item = it }, false);
                    c.ok(pet != null && pet.m.IsRaising, "coffin guard starts rising " + i);
                }
                else
                {
                    it.m.Wounds = 51;
                    local sk = owner.getSkills().getSkillByID("actives.unleash_companion");
                    c.ok(sk != null && sk.onUse(owner, target) && target.IsOccupiedByActor, "real coffin release " + i);
                    if (target.IsOccupiedByActor) pet = target.getEntity();
                }
                if (pet == null) continue;
                pets.push(it);
                group.push({ Unit = pet, Name = "coffin " + i, Skin = skin });
            }
        }
        catch (e) { c.ok(false, "ghoul setup: " + e); }
        ::Time.scheduleEvent(::TimeUnit.Virtual, 2100, function(_)
        {
            try
            {
                c.eq(group.len(), 12, "six corpses and six companion paths");
                foreach (r in group)
                {
                    inspect(r.Unit, r.Name, r.Skin);
                    if (r.Unit.getSize() < 3)
                    {
                        local size = r.Unit.getSize();
                        r.Unit.grow(true);
                        c.eq(r.Unit.getSize(), size + 1, "growth remains active " + r.Name);
                        local body = r.Unit.getSprite("body");
                        c.ok(body.HasBrush && body.getBrush().Name.find("bgpu_bust_ghoul_body_") == 0,
                            "growth retains bound appearance " + r.Name);
                    }
                }
            }
            catch (e) { c.ok(false, "ghoul validation: " + e); }
            foreach (it in pets) it.setEntity(null);
            foreach (r in group) T.despawnUnit(r.Unit);
            foreach (o in owners) T.despawnUnit(o);
            T.finishCase(201, "ghoul_rise_and_coffins", c);
            next();
        }, null);
    }

    local function test_206_pyramid_corpses( arena, next )
    {
        T.caseRun(206, "pyramid_and_pale_share_one_corpse", function(c)
        {
            local owner = T.spawnUnit("scripts/entity/tactical/player", ::Const.Faction.Player, arena.X + 7, arena.Y + 3);
            owner.setStartValuesEx(["bgp_necromancer_background"], false);
            local N = ::BGP.Necro, BP = ::LocalBlackPyramid, U = ::UndeadCurse;
            local f = owner.getFlags();
            foreach (flag in ["PaleChief", "PalePermanentUndead"])
            {
                f.add(flag);
                U.transform(owner, "uc_form_skeleton_effect");
                c.ok(!owner.getSkills().hasSkill("effects.uc_form") && !owner.m.UC_IsDeathless, "no second origin conversion: " + flag);
                f.remove(flag);
            }
            local u = T.spawnUnit(::Const.World.Spawn.Troops.BanditThug.Script, ::Const.Faction.Enemy, arena.X + 8, arena.Y + 3);
            local tile = u.getTile();
            u.kill(owner, null, ::Const.FatalityType.None, true);
            local corpse = N.getCorpse(tile);
            local raise = ::new("scripts/skills/actives/uc_raise_dead_skill");
            local infect = ::new("scripts/skills/actives/uc_infect_corpse_skill");
            owner.getSkills().add(infect);
            owner.getSkills().add(raise);
            c.ok(typeof corpse == "table" && BP.usableCorpse(tile) == corpse, "native human corpse");
            foreach (flag in ["BGP_Guard", "BGP_Unconscious", "PaleConsecratedCorpse", "BGP_Consumed", "UC_Consumed"])
            {
                local had = flag in corpse, before = had ? corpse[flag] : null;
                corpse[flag] <- true;
                c.ok(!raise.isRaisableCorpse(tile) && !infect.onVerifyTarget(owner.getTile(), tile), "protected corpse: " + flag);
                if (had) corpse[flag] = before; else delete corpse[flag];
            }
            c.ok(raise.isRaisableCorpse(tile), "raise remains legal for an ordinary corpse");
            c.ok(infect.onVerifyTarget(owner.getTile(), tile), "infection remains legal for an ordinary corpse");
            c.ok(U.infectCorpse(owner, tile) && !U.infectCorpse(owner, tile), "one infection per corpse");
            local raw = clone corpse;
            tile.Properties.set("Corpse", raw);
            c.ok(!U.isInfectedTile(tile), "infection is not inherited by the next body");
            U.detonateInfectedCorpses(owner);
            c.ok(tile.Properties.Effect == null || tile.Properties.Effect.Type != "miasma", "no detonation after replacement");
            tile.Properties.set("Corpse", corpse);
            local previous = ::Const.Movement.AnnounceDiscoveredEntities;
            ::Const.Movement.AnnounceDiscoveredEntities = false;
            local success = false;
            try { success = raise.spawnMinion(owner, tile); }
            catch (err) { c.ok(false, "native UC raise: " + err); }
            c.ok(!::Const.Movement.AnnounceDiscoveredEntities, "nested movement state restored");
            ::Const.Movement.AnnounceDiscoveredEntities = previous;
            c.ok(success && tile.IsOccupiedByActor && !tile.IsCorpseSpawned, "spawn before consumption");
            c.ok(("UC_Consumed" in corpse) && corpse.UC_Consumed && ("BGP_Consumed" in corpse) && corpse.BGP_Consumed,
                "both resurrect paths see consumption");
            c.ok(!N.isValidResurrectCorpse(corpse) && !raise.spawnMinion(owner, tile), "no second raise");
            if (tile.IsOccupiedByActor) T.despawnUnit(tile.getEntity());
            T.despawnUnit(owner);
        });
        next();
    }

    local function test_207_pyramid_equipment( arena, next )
    {
        T.caseRun(207, "pyramid_perks_and_mounted_equipment", function(c)
        {
            local BP = ::LocalBlackPyramid, slots = ::Const.ItemSlot;
            local u = T.spawnUnit("scripts/entity/tactical/player", ::Const.Faction.Player, arena.X + 2, arena.Y + 2);
            local foe = T.spawnUnit(::Const.World.Spawn.Troops.BanditThug.Script, ::Const.Faction.Enemy, arena.X + 7, arena.Y + 2);
            u.setStartValuesEx(["bgp_necromancer_background"], false);
            local sk = u.getSkills(), items = u.getItems();
            foreach (id in ["trait.huge", "trait.tiny"]) if (sk.hasSkill(id)) sk.removeByID(id);
            T.equipLoadout(u, "scripts/items/weapons/arming_sword");
            T.givePerk(u, "scripts/skills/perks/perk_bp_aug_two_weapon_fighter");
            local blade = ::new("scripts/items/weapons/dagger");
            u.getFlags().add("PaleGhost");
            c.ok(!items.equip(blade) && items.hasEmptySlot(slots.Offhand), "a ghost cannot bypass offhand restrictions");
            u.getFlags().remove("PaleGhost");
            blade.m.IsPaleCrusaderConsecrated <- true;
            c.ok(!items.equip(blade) && items.hasEmptySlot(slots.Offhand), "no holy offhand on a necromancer");
            blade.m.IsPaleCrusaderConsecrated = false;
            c.ok(items.equip(blade) && ::MSU.isEqual(items.getItemAtSlot(slots.Offhand), blade), "normal dual wield");
            local stream = T.newMemStream();
            items.onSerialize(stream);
            stream.resetRead();
            items.clear();
            items.onDeserialize(stream);
            c.eq(stream.Pos, stream.Buf.len(), "entire equipment stream consumed");
            c.eq(items.getItemAtSlot(slots.Mainhand).getID(), "weapon.arming_sword", "mainhand restored");
            c.eq(items.getItemAtSlot(slots.Offhand).getID(), "weapon.dagger", "offhand restored");
            local off = items.getItemAtSlot(slots.Offhand);
            items.unequip(off);
            c.eq(off.getSlotType(), slots.Mainhand, "offhand weapon returns to canonical slot");
            local attack = sk.getSkillByID("actives.slash");
            local perk = sk.getSkillByID("perk.bp_aug.two_weapon_fighter");
            local tag = { Skill = attack, Actor = u, TargetEntity = foe, Self = perk, Container = sk, TargetTile = u.getTile() };
            sk.setBusy(true);
            c.ok(attack != null && perk != null && !BP.readyFollowUp(tag, null) && !sk.isBusy(), "moved target cancels and releases busy state");
            local cloak = ::new("scripts/skills/actives/bp_aug_cloak_skill");
            sk.add(cloak);
            c.ok(!cloak.isMounted(u) && !u.isAlliedWith(foe), "normal unmounted target");
            sk.add(::new("scripts/skills/effects/effect_bp_aug_cloak"));
            sk.update();
            c.ok(u.m.LocalBPCloak && foe.isAlliedWith(u), "distant opponent cannot target a cloaked actor");
            foreach (mid in ["bone_warhorse", "undead_gryphon"])
            {
                M.attach(u, M.newRecord(mid, { SkipTraits = true }));
                sk.update();
                sk.collectGarbage();
                c.ok(M.isMounted(u) && cloak.isMounted(u), "actual mount checked: " + mid);
                c.ok(!u.m.LocalBPCloak && !sk.hasSkill("effects.bp_aug.cloak") && !foe.isAlliedWith(u), "mount breaks cloak");
                c.ok(!cloak.onUse(u, u.getTile()), "no direct cloak on a mounted unit");
                M.detach(u);
                c.ok(!cloak.isMounted(u), "dismount restores eligibility");
            }
            T.despawnUnit(u);
            T.despawnUnit(foe);
        });
        next();
    }

    local function test_214_champion_direwolf_art( arena, next )
    {
        T.caseRun(214, "champion_direwolf_raised_and_pet_art", function(c)
        {
            foreach (pet in [false, true])
            {
                local key = pet ? "bgp_pet/bgp_pet_bp_direwolf_champion" : "bgp_undead/bgp_undead_bp_direwolf_champion";
                local u = T.spawnUnit("scripts/entity/tactical/" + key, ::Const.Faction.Player, arena.X + 7, arena.Y + 2, false);
                foreach (variant in [4, 5])
                {
                    if (pet) u.setVariant(variant);
                    else u.applyBPChampionLook(variant);
                    local prefix = "bgpu_bp_direwolf_0" + variant;
                    foreach (pct in [0.5, 1.0])
                    {
                        u.setHitpoints(::Math.max(1, ::Math.floor(u.getHitpointsMax() * pct)));
                        u.onUpdateInjuryLayer();
                        local head = u.getSprite("head"), body = u.getSprite("body"), mane = u.getSprite("head_frenzy");
                        c.ok(body.HasBrush && body.getBrush().Name == prefix, key + " body " + variant);
                        c.ok(head.HasBrush && head.getBrush().Name == prefix + "_head", key + " head " + variant);
                        c.ok(!mane.Visible && !mane.HasBrush, key + " champion has its own mane");
                        c.eq(u.getSprite("injury").Visible, pct < 0.66, key + " injury layer " + pct);
                    }
                    c.ok(::doesBrushExist(prefix + "_body_dead") && ::doesBrushExist(prefix + "_head_dead"), key + " corpse " + variant);
                }
                T.despawnUnit(u);
            }
        });
        next();
    }

    local function test_215_spell_and_element_hits( arena, next )
    {
        local c = T.newChecker(), attacker = null, ghost = null, blade = null;
        local cleanup = function()
        {
            if (attacker != null && !::MSU.isNull(attacker)) T.despawnUnit(attacker);
            if (ghost != null && !::MSU.isNull(ghost)) T.despawnUnit(ghost);
            T.finishCase(215, "ghost_physical_element_and_spell_packets", c);
            next();
        };
        try
        {
            local F = S.Flight, B = ::BGP.Autopilot.Frontline;
            attacker = T.spawnUnit("scripts/entity/tactical/enemies/bandit_thug", ::Const.Faction.Enemy, arena.X + 6, arena.Y + 2, false);
            T.equipLoadout(attacker, "scripts/items/weapons/arming_sword", null, null, null);
            ghost = T.spawnUnit("scripts/entity/tactical/player", ::Const.Faction.Player, arena.X + 5, arena.Y + 2);
            ghost.setStartValuesEx(["pale_ghost_background"], false);
            T.equipLoadout(ghost, null, null, null, null);
            ghost.getBaseProperties().Hitpoints = 200;
            ghost.getSkills().update();
            local ward = ghost.getSkills().getSkillByID("effects.pale_ghost_ward");
            local reset = function(charges)
            {
                // A previous holy hit prevents healing. Clear the test packet's status before resetting HP.
                foreach (status in ::Elemental.Status)
                    if (status!="") ghost.getSkills().removeByID("effects."+status);
                ghost.getSkills().collectGarbage();
                ghost.getSkills().update();
                ghost.setHitpoints(100);
                if (!ghost.isAlive() || ghost.getHitpoints()!=100) throw "failed to reset ghost between packets";
                ward.m.Charges = charges;
                ward.m.LastBlockedUseSeq = -1;
                ward.m.BlockingHit = false;
            };
            local hit = T.makePhysicalHit(40, 40, 1.0, ::Const.BodyPart.Body);
            delete hit.PaleMountPhysical;
            delete hit.PaleMountFixed;
            hit.DamageType <- ::Const.Damage.DamageType.Blunt;
            local skills = attacker.getSkills(), slash = skills.getSkillByID("actives.slash");
            // These attacks use a generic attack interface even when dealing magic.
            foreach (path in [
                "actives/sb_drainblood_skill", "actives/sb_electric_skill", "actives/sb_fireball_skill",
                "actives/sb_flamewave_skill", "actives/sb_fonature_skill", "actives/sb_frostblast_skill",
                "actives/sb_gale_skill", "actives/sb_holyspear_skill", "actives/sb_puri_skill",
                "ph_champs/ph_champ_ghastly_touch", "actives/ignite_firelance_skill",
                "actives/pale_vulture_ember", "actives/pale_mount_vulture_ember"
            ])
            {
                local magic = ::new("scripts/skills/" + path);
                skills.add(magic);
                local id = magic.getID();
                reset(1);
                ghost.onDamageReceived(attacker, magic, clone hit);
                local cv=::Elemental.Conversion;
                local spellDamage=id in cv && cv[id].School=="Fire"?0:id in cv && cv[id].School=="Holy"?52:40;
                c.eq(ghost.getHitpoints(), 100-spellDamage, id + " spell uses its own resistance");
                c.eq(ward.m.Charges, 1, id + " does not use a physical ward");
                skills.removeByID(id);
                skills.collectGarbage();
            }
            foreach (key in ["sb_shockwave_skill", "sb_stormfury_skill", "sb_rock_skill"])
            {
                local attack = ::new("scripts/skills/actives/" + key);
                skills.add(attack);
                reset(0);
                ghost.onDamageReceived(attacker, attack, clone hit);
                c.eq(ghost.getHitpoints(), 80, key + " is a physical attack");
                skills.removeByID(attack.getID());
                skills.collectGarbage();
            }
            local burn = clone hit;
            burn.DamageType = ::Const.Damage.DamageType.Burning;
            c.eq(F.isGhostWardPhysicalHit(attacker, slash, burn), false, "rolled fire damage on a weapon");
            c.eq(F.isGhostWardPhysicalHit(attacker, slash, hit), true, "same weapon, regular hit");
            local ijirok = { getType = @() ::Const.EntityType.TricksterGod };
            foreach (key in ["actives.gore", "actives.rf_gore_zoc_skill"])
            {
                c.eq(F.bypassesGhostResistance(ijirok, key, hit), false, key + " physical core, teleport ice is a separate packet");
                c.eq(F.bypassesGhostResistance(attacker, key, hit), false, key + " ordinary Gore");
            }
            foreach (element in ["Fire", "Ice", "Thunder"])
            {
                reset(1);
                ::Elemental.applyElementalEffect(ghost, attacker, slash, element, 20, ::Const.BodyPart.Body, false);
                c.eq(ghost.getHitpoints(), element=="Fire"?100:80, element + " direct packet respects immunity");
                c.eq(ward.m.Charges, 1, element + " direct packet leaves the ward intact");
            }
            // An enchanted weapon deals a normal blow AND three independent elemental packets.
            local weapon = attacker.getMainhandItem();
            ::Elemental.setWeaponElementalData(weapon, { Fire = 6, Ice = 6, Thunder = 6 });
            c.eq(::Elemental.getWeaponElementalData(weapon).Damages.len(), 2, "only two active enchantments");
            foreach (n in [0, 2])
            {
                reset(n);
                ghost.onDamageReceived(attacker, slash, clone hit);
                c.eq(ghost.getHitpoints(), n == 0 ? 74 : 94, "40 physical plus fire immunity and one ice packet, wards=" + n);
                c.eq(ward.m.Charges, n == 0 ? 0 : 1, "only the blade can consume a layer");
            }
            ::Elemental.setWeaponElementalData(weapon, {});
            blade = ::new("scripts/skills/actives/slash_lightning");
            skills.add(blade);
            reset(0);
            local primary = clone hit;
            primary.MV_PropertiesForUse <- attacker.getCurrentProperties();
            c.eq(::Elemental.detectVanillaElement(attacker, blade, primary), null, "blade strike remains physical");
            ghost.onDamageReceived(attacker, blade, primary);
            c.eq(ghost.getHitpoints(), 80, "the blade itself still gets reduced");
            // Use the live delayed callback of the original sword, including the shared skill ID.
            reset(1);
            // Keep the actor and its tile live through both delayed callbacks.
            if (!ghost.isAlive() || !ghost.isPlacedOnMap()) throw "missing lightning target";
            blade.applyEffect({ User = attacker, Target = ghost, TargetTile = ghost.getTile(), Skill = blade }, 50);
            ::Time.scheduleEvent(::TimeUnit.Virtual, 400, function(_tag)
            {
                try
                {
                    local arc = 100 - ghost.getHitpoints();
                    c.ok(arc >= 10 && arc <= 20, "real lightning arc applied after the physical strike, damage=" + arc);
                    c.eq(ward.m.Charges, 1, "delayed lightning cannot consume a physical ward");
                    ::logInfo("[CAV_TEST][INFO] mixed weapon: physical 40, fire immune, ice 6, delayed arc=" + arc);
                }
                catch (err) { c.ok(false, "lightning callback " + err); }
                cleanup();
            }, null);
        }
        catch (err)
        {
            c.ok(false, "spell/element test " + err);
            cleanup();
        }
    }

    // Shared entity IDs and two capture routes must not double-apply the spirit adjustment.
    local function test_221_spirit_defense(arena, next)
    {
        local units = [];
        T.caseRun(221, "spirit_phase_and_hound_capture", function(c)
        {
            local spawn = function(path, faction)
            {
                local u = T.spawnUnit(path, faction, arena.X + 1 + units.len(), arena.Y + 3);
                units.push(u);
                return u;
            };
            local enemy = "scripts/entity/tactical/enemies/";
            foreach (key, md in { ghost = 30, rf_banshee = 15, ghost_knight = 44, zombie_boss = 25 })
            {
                local u = spawn(enemy + key, ::Const.Faction.Enemy);
                u.getSkills().onCombatStarted();
                u.getSkills().update();
                c.eq(u.getBaseProperties().MeleeDefense, md, key + " base defense");
                c.eq(S.Flight.hasGhostResistance(u, u.getSkills()), key != "zombie_boss", key + " resistance");
            }
            local NP = ::BGP.NecroPet, pets = ::Const.Faction.PlayerAnimals;
            local it = ::new("scripts/items/accessory/wardog_item");
            it.setType(NP.getTypeForScript(enemy + "rf_hollenhund", true));
            local wild = spawn(enemy + "rf_hollenhund", ::Const.Faction.Enemy);
            local bind=::new("scripts/skills/actives/bgp_necro_bind_skill"), types=::Const.Companions.TypeList;
            local caster=T.spawnUnit("scripts/entity/tactical/player",::Const.Faction.Player,arena.X+2,arena.Y+2);
            caster.setStartValuesEx(["sellsword_background"],false);
            T.equipLoadout(caster,null,null,null,null);
            caster.getSkills().add(bind);
            bind.onCombatStarted();
            local caught=0, stash=::World.Assets.getStash(), firstPet=null, weakAP=null;
            foreach (key,kind in {vampiric_bat="VampiricBat",rf_draugr_frost_raven="RFDraugrFrostRaven",pale_barrow_crows="PaleBarrowCrows",rf_hollenhund="BGP_rf_hollenhund"})
            {
                local at=T.traceLine(caster.getTile(),1,6)[6];
                local t=T.spawnUnit(enemy+key,::Const.Faction.Enemy,at.SquareCoords.X,at.SquareCoords.Y);
                T.ensureVisible(caster,at);
                if (key!="rf_hollenhund")
                {
                    if (!S.Flight.isAirborne(t)) S.Flight.enterAirborne(t,{Instant=true,IsTakeOff=false,CooldownTurns=0,Reason="battle_start"});
                    c.ok(S.Flight.isAirborne(t),"wild airborne "+key);
                }
                c.eq(::Const.Companions.resolveTameType(t,caster),null,"living route closed "+key);
                c.eq(NP.getTypeForEntity(t,false),types[kind],"bind type "+key);
                c.eq(NP.getTypeForEntity(t,true),types[kind],"strict bind type "+key);
                c.ok(!bind.canCommand(caster,t),"no full HP bind "+key);
                t.setHitpoints(1);
                if (caught==3)
                {
                    c.ok(bind.spent(caster) && !bind.isUsable() && !bind.onUse(caster,at),"fourth bind blocked");
                    c.eq(caster.getFlags().getAsInt("BGP_TamingUndeadDays"),9,"no extra days on rejection");
                    caster.getSkills().getSkillByID("effects.bgp_taming_undead").onNewDay();
                    bind.onCombatStarted();
                    c.eq(bind.used(caster),0,"new combat resets charges");
                }
                c.ok(bind.canCommand(caster,t),"low HP guaranteed "+key);
                c.ok(caster.getTile().getDistanceTo(at)==6 && bind.verifyTargetAndRange(at,caster.getTile()),"six hex target "+key);
                local itemSlot=::Const.ItemSlot.Accessory;
                local before=clone stash.getItems();
                c.ok(bind.onUse(caster,at),"bind actually commits "+key);
                local got=caster.getItems().getItemAtSlot(itemSlot);
                if (caught==0) firstPet=got;
                else
                {
                    c.ok(got==firstPet,"first pet stays equipped");
                    got=null;
                    foreach (obj in stash.getItems()) if (obj!=null && before.find(obj)==null) { got=obj; break; }
                    if (got!=null) stash.remove(got);
                }
                ++caught;
                c.ok(got!=null && got.getType()==types[kind] && !at.IsOccupiedByActor,"bind keeps original type "+key);
                c.eq(bind.used(caster),caught==4?1:caught,"success count");
                local fx=caster.getSkills().getSkillByID("effects.bgp_taming_undead");
                c.eq(fx.getDays(),caught==4?11:caught*3,"accumulated days");
                if (weakAP==null) weakAP=caster.getActionPointsMax();
                c.eq(caster.getActionPointsMax(),weakAP,"weakness magnitude does not stack");
                if (at.IsOccupiedByActor) T.despawnUnit(t);
            }
            if (firstPet!=null) caster.getItems().unequip(firstPet);
            T.despawnUnit(caster);
            c.eq(M.bodyMass(wild),30,"a physical hound keeps mass despite ghost resistance");
            c.eq(wild.getBaseProperties().MeleeDefense, 15, "wild hound");
            NP.fillFromEntity(it, wild);
            c.eq(it.m.Attributes.MeleeDefense, 15, "direct capture preserves defense");
            local raised = spawn("scripts/entity/tactical/bgp_undead/bgp_undead_rf_hollenhund", pets);
            c.eq(raised.getBaseProperties().MeleeDefense, 15, "raised hound");
            NP.fillFromEntity(it, raised);
            c.eq(it.m.Attributes.MeleeDefense, 15, "binding a raised hound preserves defense");
            it.m.Attributes.MeleeDefense += 3;
            local pet = spawn("scripts/entity/tactical/bgp_pet/bgp_pet_rf_hollenhund", pets);
            pet.setItem(it);
            pet.applyCompanionScaling();
            pet.getSkills().update();
            c.eq(pet.getBaseProperties().MeleeDefense, 18, "release preserves growth before restraint");
            local collar = ::new("scripts/items/accessory/wardog_item");
            collar.setType(::Const.Companions.TypeList.Hollenhund);
            local dog = spawn("scripts/companions/types/companions_rf_hollenhund", pets);
            dog.setItem(collar);
            dog.applyCompanionScaling();
            c.eq(dog.getBaseProperties().MeleeDefense, 15, "ordinary companion shares wild defense");
        });
        foreach (u in units) T.despawnUnit(u);
        next();
    }

    local function test_222_spell_costs_and_retinue( arena, next )
    {
        local oldLevel = S.followerLevel, units = [];
        T.caseRun(222, "test_222_spell_costs_and_retinue", function(c)
        {
            local spells = [
                ["bgp_necro_raise_skill",14], ["bgp_necro_possess_skill",16], ["bgp_necro_infusion_skill",16],
                ["bgp_corpse_explosion_skill",12], ["bgp_necro_flesh_reforge_skill",15], ["bgp_necro_curse_of_ages_skill",24],
                ["bgp_necro_bind_skill",16], ["pale_weaken",12], ["pale_summon_zombie",20], ["pale_summon_skeleton",20],
                ["pale_soul_chain",16]
            ];
            c.eq(spells.len(), ::BGP.Necro.SpellIDs.len(), "each Grandmaster spell is covered");
            foreach (i, bg in ["militia_background","bgp_necromancer_background","pale_necromancer_background"])
            {
                local u = T.spawnUnit("scripts/entity/tactical/player", ::Const.Faction.Player, arena.X+2+i, arena.Y+2);
                units.push(u);
                u.setStartValuesEx([bg], false);
                local sk = u.getSkills(), expected = i == 0 ? 0 : 2;
                foreach (row in spells)
                {
                    local spell = ::new("scripts/skills/actives/" + row[0]);
                    c.ok(spell.getID() in ::BGP.Necro.SpellIDs, "registered: " + row[0]);
                    if (!sk.hasSkill(spell.getID())) sk.add(spell);
                }
                foreach (script in ["pale_corpse_shot","pale_soul_strike"])
                    if (!sk.hasSkill("actives." + script)) sk.add(::new("scripts/skills/actives/" + script));
                sk.update();
                local props = u.getCurrentProperties();
                props.FatigueOnSkillUse = 0;
                props.FatigueEffectMult = 1.0;
                foreach (row in spells)
                {
                    local spell = sk.getSkillByID(::new("scripts/skills/actives/" + row[0]).getID());
                    c.eq(spell.getFatigueCost(), row[1]+expected, bg + " " + row[0]);
                }
                foreach (id in ["actives.pale_corpse_shot","actives.pale_soul_strike"])
                {
                    local skill = sk.getSkillByID(id);
                    c.eq(skill.getFatigueCost(), skill.m.FatigueCost, "non-spell " + id);
                }
                if (i == 0) continue;
                sk.add(::new("scripts/skills/perks/perk_bgp_necro_mastery"));
                sk.update();
                u.getCurrentProperties().FatigueOnSkillUse = 0;
                u.getCurrentProperties().FatigueEffectMult = 1.0;
                c.eq(sk.getSkillByID("actives.bgp_necro_raise").getFatigueCost(), 13, "rounded mastery then flat cost");
            }
            local u = units[0], flags = u.getFlags();
            S.followerLevel = @(_key) 6;
            local fx = ::new("scripts/skills/effects/pale_follower_buffs_effect");
            u.getSkills().add(fx);
            foreach (kind in ["legion","blood"])
            {
                flags.set("PaleSoulbound",kind);
                local props = clone u.getBaseProperties();
                props.DamageTotalMult = 1.0;
                fx.onUpdate(props);
                c.approx(props.DamageTotalMult,1.05,0.001,"retinue " + kind);
            }
            flags.remove("PaleSoulbound");
            flags.add("PaleGhost");
            local strike = u.getSkills().getSkillByID("actives.pale_soul_strike");
            foreach (morale in [::Const.MoraleState.Steady,::Const.MoraleState.Wavering,::Const.MoraleState.Ignore])
            {
                local props = { DamageTotalMult = 1.0, DamageDirectAdd = 0.0 };
                local target = { Morale = morale, getMoraleState = function() { return this.Morale; } };
                fx.onAnySkillUsed(strike,target,props);
                c.approx(props.DamageTotalMult, morale == ::Const.MoraleState.Wavering ? 1.05 : 1.0, 0.001, "ghost morale gate");
                c.approx(props.DamageDirectAdd,0.05,0.001,"ghost penetration intact");
            }
        });
        S.followerLevel = oldLevel;
        foreach (u in units) T.despawnUnit(u);
        next();
    }

    T.registerGroup(mod, "g3", {
        Title = "Single-Entry Raise, Dual-Death Rollback, Soul Bind, Tame & Command",
        Kind = "tactical",
        Scenario = "scenario.pale_sovereign",
        Seed = "CAVTESTG3",
        ArenaW = 10,
        ArenaH = 7,
        OnTactical = function( _ts, _arena, _done )
        {
            T.runSeq([
                function(next) { test_22_capture_undead_cavalry(_arena, next); },
                function(next) { test_35_single_entry_raise_and_rollback(_arena, next); },
                function(next) { test_43_soul_bind_command_tame_dedup(_arena, next); },
                function(next) { test_201_ghoul_rise_and_coffins(_arena, next); },
                function(next) { test_206_pyramid_corpses(_arena, next); },
                function(next) { test_207_pyramid_equipment(_arena, next); },
                function(next) { test_214_champion_direwolf_art(_arena, next); },
                function(next) { test_215_spell_and_element_hits(_arena, next); },
                function(next) { test_221_spirit_defense(_arena, next); },
                function(next) { test_222_spell_costs_and_retinue(_arena, next); }
            ], _done);
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
