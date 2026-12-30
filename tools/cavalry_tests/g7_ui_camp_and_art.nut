// Cavalry Test Group G7: Camp Mount Prep UI Transactions, Skillbar Capacity, Charge Preview & Art Placeholders.
// Covers Section 12 items: #39, #41, #52 (3 items).
// Aligned directly to ::PaleSovereign.Mounts.UI in mounts_ui.nut.

local mod = ::Hooks.register("z_tmp_cavalry_test_g7", "1.0.0", "Cavalry Test Group G7");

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

    // #41: Camp Mount Prep UI transactional preview, Apply, Cancel rollback, double-click Epoch guard,
    //      stash net-slot check, swap/foot/armor-move, pending claim, and non-Pale charge preview independence.
    local function test_41_camp_panel_transactions( _ws, _next )
    {
        T.caseRun(41, "test_41_camp_panel_transactions", function(c)
        {
            c.ok("UI" in M && M.UI != null, "M.UI backend loaded");
            if (!("UI" in M) || M.UI == null)
                return;
            local U = M.UI;
            c.eq(U.PageSize, 9, "panel pagination strictly 9 items per page");

            local roster = ::World.getPlayerRoster().getAll();
            c.ok(roster.len() >= 1, "at least 1 brother in roster");
            if (roster.len() == 0)
                return;
            local bro = roster[0];
            local stash = ::World.Assets.getStash();

            // Seed two mounts with identical mount ID but different durability & two armors to verify UID disambiguation.
            local mRec1 = M.newRecord("warhorse", { SkipTraits = true, Dur = 50, Source = "test" });
            local mRec2 = M.newRecord("warhorse", { SkipTraits = true, Dur = 33, Source = "test" });
            local aRec1 = M.newArmorRecord("linen_caparison", { Val = 40, Source = "test" });
            local aRec2 = M.newArmorRecord("mail_barding", { Val = 55, Source = "test" });
            stash.add(M.makeMountItem(mRec1));
            stash.add(M.makeMountItem(mRec2));
            stash.add(M.makeArmorItem(aRec1));
            stash.add(M.makeArmorItem(aRec2));

            // 1. Snapshot contains Roster, Coffins, Stash tabs & distinguishes same-name mounts by UID/Dur.
            local snap0 = U.buildSnapshot();
            c.ok(snap0 != null && "brothers" in snap0 && "coffins" in snap0 && "stashMounts" in snap0 && "stashArmors" in snap0, "snapshot exposes brothers/coffins/stash tabs");
            local found1 = false, found2 = false;
            foreach (sm in snap0.stashMounts)
            {
                if (sm.uid == mRec1.UID && sm.dur == 50) found1 = true;
                if (sm.uid == mRec2.UID && sm.dur == 33) found2 = true;
            }
            c.ok(found1 && found2, "same-name mounts with different wear distinguished cleanly by UID");

            // 2. Draft preview + Cancel leaves zero side effects on bro & stash.
            local draftCancel = U.createDraft();
            U.draftSetBro(draftCancel, bro.getID(), { MountUID = mRec1.UID, Rides = true, ArmorUID = aRec1.UID });
            local prevC = U.previewDraft(draftCancel);
            c.eq(prevC.ok, true, "draft preview valid before cancel");
            c.eq(M.getBoundRecord(bro), null, "preview MUST NOT mutate live bro binding");
            U.cancelDraft(draftCancel);
            c.eq(draftCancel.Cancelled, true, "draft marked cancelled");
            c.eq(M.getBoundRecord(bro), null, "cancel leaves zero side effects on bro");

            // 3. Atomic Apply binds mRec1 + equips aRec1 and increments TxEpoch; replay (double-click) fails Epoch check!
            local draftApply = U.createDraft();
            local epochBefore = U.TxEpoch;
            U.draftSetBro(draftApply, bro.getID(), { MountUID = mRec1.UID, Rides = true, ArmorUID = aRec1.UID });
            local payloadApply = U.draftToPayload(draftApply);
            local resApply = U.commitDraft(draftApply);
            c.eq(resApply.ok, true, "commitDraft succeeds atomically");
            c.eq(U.TxEpoch, epochBefore + 1, "TxEpoch incremented to prevent double-click replay");
            local bound1 = M.getBoundRecord(bro);
            c.ok(bound1 != null && bound1.UID == mRec1.UID && bound1.ArmorUID == aRec1.UID && bound1.Rides == true, "bro bound to mRec1 with aRec1");

            local ev = ::World.Events.getEvent("event.pale_evt_mentor_groom_saddles");
            local worn = M.cloneRecord(bound1);
            worn.Dur = 20;
            worn.ArmorVal = 8;
            M.updateBoundRecord(bro, worn);
            local entry = ev.collectOwnedMountRecords(@(r, b) r.UID == mRec1.UID)[0];
            ev.repairSingleMountAndArmor(entry, 11, 12);
            c.ok(M.getBoundRecord(bro).Dur == 31 && M.getState(bro).Record.Dur == 31
                && M.getState(bro).Record.ArmorVal == 20, "event repairs reach the rider before combat");
            ev.repairAllMountArmors(8);
            c.ok(M.getBoundRecord(bro).ArmorVal == 28 && M.getState(bro).Record.ArmorVal == 28,
                "company-wide saddle repairs persist on the live mount");
            M.updateBoundRecord(bro, bound1);

            // Validate live map figures, not only references found in source. Some
            // formations use arrays, and shared UI catalogs keep older names.
            local figures = {};
            local addFigures = function( value )
            {
                foreach (id in typeof value == "array" ? value : [value])
                    if (typeof id == "string" && id.len() > 0) figures[id] <- true;
            };
            foreach (unit in ::DynamicSpawns.Units.LookupMap)
                if (unit != null && "Figure" in unit) addFigures(unit.Figure);
            foreach (party in ::DynamicSpawns.Parties.LookupMap)
                foreach (variant in typeof party == "array" ? party : [party])
                    if (variant != null && (typeof variant == "table" || typeof variant == "instance")
                        && "DefaultFigure" in variant) addFigures(variant.DefaultFigure);
            // Reforged 0.10 uses the heavy figure for bodyguards and medium_elite for both elite variants.
            c.ok("figure_barbarian_01" in figures, "registered rogue barbarians");
            c.ok("figure_rf_skeleton_heavy" in figures && "figure_rf_skeleton_medium_elite" in figures,
                "registered heavy and elite skeletons");
            addFigures(["figure_wildman_06", "figure_southern_01_01", "figure_southern_02_01"]);
            foreach (id, _ in figures)
                c.ok(::doesBrushExist(id), "world party figure " + id);
            c.note("worldFigures=" + figures.len());

            // The preview seats the rider exactly as the battle does; mounted roster portraits keep the blank canvas
            // (Option B: no head clipping on mounted brothers), while compact list avatars and unmounted portraits omit it.
            local info = U.buildRiderInfoFromBro(bro), poses = U.buildSnapshot().poses, look = M.Visuals.computeLayout(bro, "horse", false, "warhorse");
            c.eq(M.isMounted(bro), true, "preview check: bro is riding");
            c.ok(info.pose in poses && poses.mount.len() == M.Mounts.len() + 1, "snapshot carries a seat for every mount");
            foreach (i, v in [look.Rider.X, look.Rider.Y, look.MountScale, look.SocketScale])
                c.ok(::Math.abs(poses[info.pose].warhorse[i] - v) < 0.001, "preview seat equals the battle layout #" + i);
            c.ok(::doesBrushExist("pale_mount_canvas"), "blank canvas brush loaded");
            c.eq(info.figure.find("pale_mount_canvas"), null, "preview figure keeps room above the head");
            c.ok(info.portrait.find("pale_mount_canvas") != null, "compact list portrait leaves the canvas out");
            c.eq(bro.getImagePath().find("pale_mount_canvas"), null, "mounted bro portrait keeps the canvas to prevent head clipping");
            c.eq(M.Visuals.OpenCanvas, false, "canvas closed again");

            // Save/load visual persistence: world_state.saveCampaign/autosave/onSerialize must strip mount deltas BEFORE
            // C++ writes entity sprites and immediately restore afterwards, and V.sanitizeDeserializedActor must heal old saves.
            local V = M.Visuals;
            local mountedN1 = V.probeActorOffsets(bro);
            local origHeadScale = bro.hasSprite("head") ? bro.getSprite("head").Scale : 1.0;
            c.ok(::fabs(mountedN1.Scales.socket - 1.26) < 0.01, "mounted N=1 warhorse socket scale ~ 1.26");
            local duringSave = { Captured = false, Depth = -1, BodyY = -999, SocketScale = -1.0, BodyScale = -1.0, MountVisible = true };
            local spyStream = T.newMemStream();
            local captureOnWrite = function()
            {
                if (duringSave.Captured) return;
                duringSave.Captured = true;
                duringSave.Depth = V.SerializeDepth;
                local mid = V.probeActorOffsets(bro);
                duringSave.BodyY = mid.Offsets.body[1];
                duringSave.SocketScale = mid.Scales.socket;
                duringSave.BodyScale = mid.Scales.body;
                duringSave.MountVisible = mid.MountSprites.pale_mount_back.Visible;
            };
            foreach (wm in ["writeBool", "writeI8", "writeU8", "writeI16", "writeU16", "writeI32", "writeU32", "writeF32", "writeString"])
            {
                local origW = spyStream[wm];
                spyStream[wm] = function( _v ) { captureOnWrite(); origW.call(this, _v); };
            }
            try { _ws.onSerialize(spyStream); } catch (eSer) {}
            c.eq(duringSave.Captured, true, "world_state.onSerialize spy observed engine write window");
            c.eq(duringSave.Depth, 1, "SerializeDepth == 1 during world_state.onSerialize");
            c.eq(duringSave.BodyY, 0, "world_state save strips rider Y lift before C++ writes sprites");
            c.ok(::fabs(duringSave.SocketScale - 1.0) < 0.001, "world_state save strips socket scale before C++ writes sprites");
            c.ok(::fabs(duringSave.BodyScale - origHeadScale) < 0.001, "world_state save restores torso scale before C++ writes sprites");
            c.eq(duringSave.MountVisible, false, "world_state save hides mount sprites before C++ writes sprites");
            c.eq(V.SerializeDepth, 0, "SerializeDepth returns to 0 after world_state.onSerialize");
            // Also exercise world_state.saveCampaign re-entrant suspend/resume wrapper against no-op guard.
            _ws.saveCampaign("__g7_noop__");
            c.eq(V.SerializeDepth, 0, "SerializeDepth returns to 0 after world_state.saveCampaign");
            local afterSer = V.probeActorOffsets(bro);
            c.eq(afterSer.Active, true, "saveCampaign re-applies mounted visuals afterwards");
            c.eq(afterSer.Offsets.body[1], mountedN1.Offsets.body[1], "post-saveCampaign body Y matches clean N=1");
            c.ok(::fabs(afterSer.Scales.socket - mountedN1.Scales.socket) < 0.001, "post-saveCampaign socket scale matches clean N=1");
            c.ok(::fabs(afterSer.Scales.body - mountedN1.Scales.body) < 0.001, "post-saveCampaign torso scale matches clean N=1");

            // Simulate a pre-fix N=4 corrupted save (drifted offsets, 2.07x socket, 0.781x torso, PaleMountVis=null).
            bro.m.PaleMountState = null;
            bro.m.PaleMountVis = null;
            bro.getSprite("pale_mount_back").Visible = true;
            foreach (lid in ["body", "head", "armor", "helmet"])
                if (bro.hasSprite(lid)) bro.setSpriteOffset(lid, ::createVec(-8, 108));
            if (bro.hasSprite("arms_icon")) bro.setSpriteOffset("arms_icon", ::createVec(-40, 52));
            if (bro.hasSprite("socket")) { bro.setSpriteOffset("socket", ::createVec(0, 16)); bro.getSprite("socket").Scale = 2.07; }
            if (bro.hasSprite("body")) bro.getSprite("body").Scale = origHeadScale * 0.781;
            if (bro.hasSprite("head")) bro.getSprite("head").Scale = origHeadScale;
            c.eq(V.sanitizeDeserializedActor(bro), true, "sanitizeDeserializedActor heals N=4 corrupted save");
            c.eq(V.sanitizeDeserializedActor(bro), false, "sanitizeDeserializedActor is idempotent once clean");
            M.syncRider(bro);
            local healed = V.probeActorOffsets(bro);
            c.eq(healed.Offsets.body[1], mountedN1.Offsets.body[1], "healed mounted bro matches clean N=1 body Y");
            c.eq(healed.Offsets.head[1], mountedN1.Offsets.head[1], "healed mounted bro matches clean N=1 head Y");
            c.ok(::fabs(healed.Scales.socket - mountedN1.Scales.socket) < 0.001, "healed mounted bro matches clean N=1 socket scale");
            c.ok(::fabs(healed.Scales.body - mountedN1.Scales.body) < 0.001, "healed mounted bro matches clean N=1 torso scale");

            // Stale payload replay rejected without duplicating mount/armor!
            local replay = U.applyTransaction(payloadApply);
            c.eq(replay.ok, false, "double-click stale-epoch transaction rejected");

            // 4. Switch to foot mode (Rides=false) without moving mount to stash (0 net stash slots required).
            local draftFoot = U.createDraft();
            U.draftSetBro(draftFoot, bro.getID(), { MountUID = mRec1.UID, Rides = false, ArmorUID = aRec1.UID });
            local prevFoot = U.previewDraft(draftFoot);
            c.eq(prevFoot.ok, true, "foot-mode switch valid");
            c.eq(prevFoot.netStashDelta, 0, "foot-mode switch requires 0 stash slots");
            local resFoot = U.commitDraft(draftFoot);
            c.eq(resFoot.ok, true, "foot-mode commit succeeds");
            local boundFoot = M.getBoundRecord(bro);
            c.ok(boundFoot != null && boundFoot.UID == mRec1.UID && boundFoot.Rides == false, "bro switched to foot mode while keeping mount+armor bound");
            c.eq(M.isMounted(bro), false, "foot-mode bro has Riding detached");
            c.ok(bro.getImagePath().find("pale_mount_canvas") != null, "unmounted foot-mode bro portrait leaves the canvas out");

            // Also verify already-unmounted corrupted old saves (pale_mount_back hidden, offsets drifted) heal cleanly,
            // including preserving non-1.0 native scale (e.g. scaled undead 1.12x) via head.Scale.
            bro.setSpriteOffset("body", ::createVec(-4, 54));
            bro.getSprite("socket").Scale = 1.44;
            bro.getSprite("head").Scale = 1.12;
            bro.getSprite("body").Scale = 1.12 * 0.884;
            c.eq(M.Visuals.sanitizeDeserializedActor(bro), true, "sanitizeDeserializedActor heals already-unmounted drifted save");
            c.eq(bro.getSpriteOffset("body").Y, 0, "unmounted healed body Y == 0");
            c.ok(::fabs(bro.getSprite("socket").Scale - 1.0) < 0.001, "unmounted healed socket scale == 1.0");
            c.ok(::fabs(bro.getSprite("body").Scale - 1.12) < 0.001, "unmounted healed body preserves native head scale 1.12");
            // Verify scale-only corruption (zero offsets, socket=1.20) is also caught by ::fabs check.
            bro.getSprite("socket").Scale = 1.20;
            c.eq(M.Visuals.sanitizeDeserializedActor(bro), true, "sanitizeDeserializedActor catches fractional socket scale drift");
            c.ok(::fabs(bro.getSprite("socket").Scale - 1.0) < 0.001, "fractional socket scale restored to 1.0");
            bro.getSprite("head").Scale = origHeadScale;
            bro.getSprite("body").Scale = origHeadScale;

            // 5. Swap to mRec2 while moving aRec1 from old mount onto new mount (KeepOldArmorOnOldMount=false).
            local draftSwap = U.createDraft();
            U.draftSetBro(draftSwap, bro.getID(), { MountUID = mRec2.UID, Rides = true, ArmorUID = aRec1.UID, KeepOldArmorOnOldMount = false });
            local resSwap = U.commitDraft(draftSwap);
            c.eq(resSwap.ok, true, "swap mount + move armor commits cleanly");
            local bound2 = M.getBoundRecord(bro);
            c.ok(bound2 != null && bound2.UID == mRec2.UID && bound2.ArmorUID == aRec1.UID && bound2.Dur == 33, "bro now rides mRec2 (Dur 33) wearing moved aRec1");

            // 6. Unmount back to stash & claim pending verification.
            local draftUnbind = U.createDraft();
            U.draftSetBro(draftUnbind, bro.getID(), { MountUID = "", Rides = true, ArmorUID = "" });
            local resUnbind = U.commitDraft(draftUnbind);
            c.eq(resUnbind.ok, true, "unbind mount returns mount+armor to stash");
            c.eq(M.getBoundRecord(bro), null, "bro unbound cleanly");

            // Verify pending claim action works when Pending queue has an entry.
            local pendRec = M.newRecord("dire_mount_wolf", { SkipTraits = true, Dur = 25, Source = "pending_test" });
            local prevPending = ::World.Flags.get(M.PendingFlag);
            ::World.Flags.set(M.PendingFlag, "M" + M.pack(pendRec));
            local claimRes = U.claimPendingAction();
            c.ok(claimRes != null && claimRes.ok && claimRes.claimed >= 1, "claimPendingAction moves pending mount into stash");
            c.eq(M.getPending().len(), 0, "pending queue emptied after claim");
            ::World.Flags.set(M.PendingFlag, typeof prevPending == "string" ? prevPending : "");

            // 7. Carrion resolution via U.resolveCarrionAction("bury") delegates to M.Content.buryCarrion -> produces undead wreck!
            if ("Content" in M && M.Content != null && "buryCarrion" in M.Content)
            {
                local savedCarrion = ::World.Flags.get(M.CarrionFlag);
                local savedRes = S.get("Reserve");
                local savedMon = ::World.Assets.getMoney();
                local errC = null;
                local carRec = M.newRecord("warhorse", { SkipTraits = true, Dur = 0, DurMax = 50 });
                try
                {
                    S.set("Reserve", 20);
                    ::World.Assets.addMoney(1000);
                    ::World.Flags.set(M.CarrionFlag, "");
                    M.addCarrion(carRec);
                    local wrecksBefore = M.Content.stashMountItems(@(it, r) r.Mount == "bone_warhorse" && r.Wreck).len();
                    local buryRes = U.resolveCarrionAction(carRec.UID, "bury");
                    c.ok(buryRes != null && buryRes.ok == true, "U.resolveCarrionAction(bury) succeeds via M.Content.buryCarrion");
                    local wrecksAfter = M.Content.stashMountItems(@(it, r) r.Mount == "bone_warhorse" && r.Wreck);
                    c.eq(wrecksAfter.len(), wrecksBefore + 1, "U.resolveCarrionAction(bury) produces 1 bone_warhorse wreck in stash");
                    if (wrecksAfter.len() > wrecksBefore)
                    {
                        local createdItem = wrecksAfter[wrecksAfter.len() - 1].Item;
                        try { stash.remove(createdItem); } catch (eRm) {}
                    }
                }
                catch (eCar) { errC = eCar; }
                S.set("Reserve", savedRes);
                ::World.Assets.m.Money = savedMon;
                ::World.Flags.set(M.CarrionFlag, typeof savedCarrion == "string" ? savedCarrion : "");
                if (errC != null) throw errC;
            }
        });
        _next();
    };

    // #39: Full-skill Mentor & ordinary Necromancer skillbar check across foot / mounted / pet / swap:
    //      net +0 extra buttons for raise/coffin, no getItem() WeakTableRef crashes, clean tooltip generation.
    local function test_39_skillbar_buttons_and_zero_extra( _arena, _next )
    {
        T.caseRun(39, "test_39_skillbar_buttons_and_zero_extra", function(c)
        {
            local mentor = null;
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
                try { mentor.setStartValuesEx(["pale_necromancer_background"], false); } catch (eB) {}
            }
            T.placeAt(mentor, _arena.X + 2, _arena.Y + 3);
            M.detach(mentor);
            mentor.getSkills().update();

            local function countActives( _actor )
            {
                local actives = _actor.getSkills().queryActives();
                local raiseCount = 0;
                local mountOnly = 0;
                local itemCrash = 0;
                foreach (sk in actives)
                {
                    if (sk == null || sk.isHidden())
                        continue;
                    local sid = sk.getID();
                    if (sid.find("raise") != null)
                        raiseCount += 1;
                    if (sid == M.ChargeID || sid == M.WheelID || sid.find("pale_mount_") != null)
                        mountOnly += 1;
                    try
                    {
                        local it = sk.getItem();
                        if (it != null)
                            it.isNull();
                    }
                    catch (eIt) { itemCrash += 1; }
                }
                return { Total = actives.len(), Raise = raiseCount, MountOnly = mountOnly, ItemCrash = itemCrash };
            };

            local footStats = countActives(mentor);
            c.eq(footStats.ItemCrash, 0, "foot Mentor skills have 0 getItem().isNull() crashes");
            c.eq(footStats.MountOnly, 0, "foot Mentor has 0 mounted-only active buttons");

            // Mount Mentor on bone_warhorse: only mount-specific actions (charge/wheel) added, ZERO extra raise/coffin buttons!
            M.attach(mentor, M.newRecord("bone_warhorse", { SkipTraits = true }));
            mentor.getSkills().update();
            local mountedStats = countActives(mentor);
            c.eq(mountedStats.ItemCrash, 0, "mounted Mentor skills have 0 getItem().isNull() crashes");
            c.eq(mountedStats.Raise, footStats.Raise, "mounting Mentor adds 0 extra raise buttons");
            c.ok(mountedStats.MountOnly >= 1, "mounted Mentor shows own charge button");

            // Detach cleans up mount skills cleanly and park Mentor outside arena so #52 corridors stay unobstructed.
            M.detach(mentor);
            mentor.getSkills().update();
            local backFoot = countActives(mentor);
            c.eq(backFoot.MountOnly, 0, "detaching removes all mount buttons cleanly");
            T.placeAt(mentor, 1, 1);
        });
        _next();
    };

    // #52: All 34 mounts & 14 armors icon/tooltip checks, GhostTierChoices 4-option data, tactical charge preview + landing selection.
    local function test_52_placeholders_and_ui_data( _arena, _next )
    {
        T.caseRun(52, "test_52_placeholders_and_ui_data", function(c)
        {
            // 1. Validate all 34 mount & 14 armor registry items use formal art icons (zero placeholders) & valid tooltips.
            local mountCount = 0;
            local badIcons = 0;
            local placeholderIcons = 0;
            foreach (id, def in M.Mounts)
            {
                mountCount += 1;
                if (typeof def.Icon != "string" || def.Icon.len() == 0)
                    badIcons += 1;
                else if (def.Icon.find("mounts/pale_mount_") != 0)
                    placeholderIcons += 1;
                local it = M.makeMountItem(M.newRecord(id, { SkipTraits = true }));
                local tt = it.getTooltip();
                c.ok(tt != null && tt.len() >= 4, "mount tooltip valid for " + id);
            }
            c.eq(mountCount, 70, "all 70 mounts (43 ground + 27 flying) registered");
            c.eq(badIcons, 0, "all registered mounts have non-empty icon paths");
            c.eq(placeholderIcons, 0, "all 64 mounts use formal mounts/pale_mount_*_70x70.png icons");

            local armorCount = 0;
            local placeholderArmors = 0;
            foreach (id, def in M.Armors)
            {
                armorCount += 1;
                if (typeof def.Icon != "string" || def.Icon.len() == 0)
                    badIcons += 1;
                else if (def.Icon.find("mounts/armor/pale_marmor_") != 0)
                    placeholderArmors += 1;
                local it = M.makeArmorItem(M.newArmorRecord(id));
                local tt = it.getTooltip();
                c.ok(tt != null && tt.len() >= 4, "armor tooltip valid for " + id);
            }
            c.eq(armorCount, 34, "all 34 armors (22 ground + 12 wing) registered");
            c.eq(badIcons, 0, "all registered armors have non-empty icon paths");
            c.eq(placeholderArmors, 0, "all 34 armors use formal mounts/armor/pale_marmor_*.png icons");

            // 1b. Formal Phase-2 Tactical Brushes, 4-Layer Sprites, Flip, Zero-Drift Roundtrip & Wreck Decals (#52).
            c.ok("Visuals" in M && M.Visuals != null, "M.Visuals loaded");
            if ("Visuals" in M && M.Visuals != null)
            {
                local V = M.Visuals;
                local probe = V.probeAllBrushes();
                c.eq(probe.Total, 1071, "ground catalog including giant spiders, 16 mammoth skins and five new bardings");
                c.eq(probe.MissingCount, 0, "all cavalry atlases loaded (" + probe.PresentCount + "/1071)");

                // Verify variant rolling, persistence, legacy compatibility, clamping, icons, UI summary & visual switching (151 variants + 144 wrecks).
                local seenVars = {};
                for (local ri = 0; ri < 32; ++ri)
                {
                    local rTmp = M.newRecord("warhorse", { SkipTraits = true });
                    c.ok(rTmp.Variant >= 0 && rTmp.Variant <= 3, "warhorse rolled variant in [0..3]");
                    seenVars[rTmp.Variant] <- true;
                }
                c.ok(seenVars.len() >= 2, "newRecord rolls diverse mount variants");
                local vPackSrc = M.newRecord("bone_warhorse", { SkipTraits = true, Variant = 2, SpectralVariant = 2, Dur = 40 });
                local vUnpacked = M.unpack(M.pack(vPackSrc));
                c.eq(vUnpacked.Variant, 2, "mount Variant survives pack/unpack");
                c.eq(vUnpacked.SpectralVariant, 2, "SpectralVariant survives pack/unpack");
                local legacyUnpacked = M.unpack("Mount=swarhorse|UID=sm1-0001|Dur=i40|DurMax=i50|V=i1");
                c.eq(legacyUnpacked.Variant, 0, "legacy record without Variant defaults cleanly to 0");
                c.eq(legacyUnpacked.SpectralVariant, 0, "legacy record without SpectralVariant defaults cleanly to 0");
                local clampedRec = M.normalize(M.newRecord("warhorse", { SkipTraits = true, Variant = 99, SpectralVariant = 99 }));
                c.eq(clampedRec.Variant, 3, "out-of-range Variant clamped to 3");
                c.eq(clampedRec.SpectralVariant, 2, "out-of-range SpectralVariant clamped to 2");
                local itemV2 = M.makeMountItem(M.newRecord("warhorse", { SkipTraits = true, Variant = 2 }));
                c.eq(itemV2.getIcon(), "mounts/pale_mount_warhorse_v2_70x70.png", "mount item icon matches Variant 2");
                local fmtV2 = M.UI.formatRecordSummary(itemV2.getRecord());
                c.eq(fmtV2.variant, 2, "UI summary exposes variant index 2");
                c.eq(fmtV2.icon, "ui/items/mounts/pale_mount_warhorse_v2_70x70.png", "UI summary exposes variant icon");
                c.ok(fmtV2.variantName != "", "UI summary exposes variant appearance label");
                local bkLoreBad = 0;
                if ("UndeadLore" in S && "barrow_knight" in S.UndeadLore.Forms)
                {
                    foreach (ln in S.UndeadLore.Forms.barrow_knight)
                        if (ln.find("没有战马") != null || ln.find("单凭双腿") != null) bkLoreBad += 1;
                    foreach (ln in S.UndeadLore.Camp.barrow_knight)
                        if (ln.find("永远不会再来的战马") != null) bkLoreBad += 1;
                }
                c.eq(bkLoreBad, 0, "barrow_knight lore updated cleanly for V4.0 cavalry identity");

                local iconBrushes = [
                    "pale_mounted_bleed_mini", "pale_mounted_bleed",
                    "pale_mounted_charge", "pale_spectral_charge", "pale_slay_mount",
                    "pale_wheel_about", "pale_mount_bite", "pale_mount_devour", "pale_mount_web",
                    "pale_mount_serpent_bite"
                ];
                local missingIconBrushes = 0;
                foreach (ib in iconBrushes)
                    if (!::doesBrushExist(ib)) missingIconBrushes += 1;
                c.eq(missingIconBrushes, 0, "all 10/10 pale_cavalry_icons.brush sprites loaded in engine");

                local knightBrushes = [
                    "pale_headless_rider_body", "pale_headless_rider_head",
                    "pale_headless_rider_body_dead", "pale_headless_rider_body_injured",
                    "pale_necropolis_knight_body", "pale_necropolis_knight_head",
                    "pale_necropolis_knight_body_injured"
                ];
                local missingKnightBrushes = 0;
                foreach (kb in knightBrushes)
                    if (!::doesBrushExist(kb)) missingKnightBrushes += 1;
                c.eq(missingKnightBrushes, 0, "all 7/7 pale_knights_ext.brush sprites loaded in engine");

                local lanceBrushes = [
                    "icon_pale_war_lance", "icon_pale_war_lance_bloodied",
                    "icon_pale_heavy_lance", "icon_pale_heavy_lance_bloodied",
                    "icon_pale_crusader_lance", "icon_pale_crusader_lance_bloodied",
                    "icon_pale_nether_lance", "icon_pale_nether_lance_bloodied",
                    "icon_named_pale_heavy_lance", "icon_named_pale_heavy_lance_bloodied",
                    "icon_named_pale_crusader_lance", "icon_named_pale_crusader_lance_bloodied"
                ];
                local missingLanceBrushes = 0;
                foreach (lb in lanceBrushes)
                    if (!::doesBrushExist(lb)) missingLanceBrushes += 1;
                c.eq(missingLanceBrushes, 0, "all 12/12 pale_lances.brush sprites loaded in engine");

                // The game builds these names itself and never asks whether the brush exists; a missing corpse overlay stops onDeath.
                local missingNames = [], armorsSeen = 0, skillsSeen = 0;
                foreach (file in ::IO.enumerateFiles("scripts/items/armor/"))
                {
                    if (file.find("pale_") == null) continue;
                    local worn = null;
                    try { worn = ::new(file); } catch (e) { continue; }
                    local corpse = worn.m.SpriteCorpse;
                    if (corpse == null || corpse == "") continue;
                    armorsSeen += 1;
                    foreach (tail in ["", "_arrows", "_javelin"])
                        if (!::doesBrushExist(corpse + tail) && missingNames.find(corpse + tail) == null) missingNames.push(corpse + tail);
                }
                foreach (file in ::IO.enumerateFiles("scripts/skills/actives/"))
                {
                    if (file.find("/pale_") == null) continue;
                    local skill = null;
                    try { skill = ::new(file); } catch (e) { continue; }
                    skillsSeen += 1;
                    if (skill.m.Overlay != "" && !::doesBrushExist(skill.m.Overlay)) missingNames.push(skill.m.Overlay);
                }
                c.ok(armorsSeen >= 19 && skillsSeen >= 10, "own armors and skills enumerated: " + armorsSeen + " / " + skillsSeen);
                local missingText = "";
                foreach (name in missingNames) missingText += " " + name;
                c.eq(missingText, "", "every own armor has its corpse, arrow and javelin brushes, every own skill its pop-up icon");

                local visActor = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, _arena.X + 4, _arena.Y + 4);
                // Exercise the actual integrated classes, including their resolved projectile slots.
                local spellArt = ["sb2_chokentoss", "sb_acciattack", "sb_backstab", "sb_beartrap",
                    "sb_devablow", "sb_gale", "sb_judo", "sb_multishot", "sb_pull", "sb_stormfury"];
                foreach (key in spellArt)
                {
                    local spell = ::new("scripts/skills/actives/" + key + "_skill");
                    c.ok(spell.m.Overlay == "pale_" + key && ::doesBrushExist(spell.m.Overlay),
                        "live spell icon " + key);
                }
                local usedSlots = {};
                foreach (key in ["xxgreenspear", "xxmagicspear", "xxprojectile_01", "xxprojectile_02",
                    "xxprojectile_03", "xxprojectile_04", "xxprojectile_05", "xxprojectile_06"])
                {
                    local idx = ::Const.ProjectileType[key];
                    c.ok(!(idx in usedSlots) && idx >= 0 && idx < ::Const.ProjectileSprite.len()
                        && idx < ::Const.ProjectileDecals.len() && ::doesBrushExist(::Const.ProjectileSprite[idx]),
                        "registered projectile " + key);
                    usedSlots[idx] <- true;
                }
                c.eq(::Const.Tactical.AttackEffectThresh2.len(), 6, "six whirlwind directions");
                foreach (sweep in ::Const.Tactical.AttackEffectThresh2)
                    c.ok(::doesBrushExist(sweep.Brush), "whirlwind brush");
                c.ok(::doesBrushExist("xxhorn_1"), "demon horns");
                c.ok(::doesBrushExist("rf_between_the_eyes_effect"), "local effect alias uses its matching ability art");
                c.ok(::doesBrushExist("bust_miniboss_beast_x"), "registered beast champion pedestal");
                T.equipLoadout(visActor, "scripts/items/weapons/named/fathers_sword", null, null, null);
                // The 0.7.3 heirloom is a two-handed longsword.
                foreach (key in ["overhead_strike","split","swing","split_shield"])
                {
                    local stock=::new("scripts/skills/actives/"+key), active=visActor.getSkills().getSkillByID(stock.getID());
                    c.ok(active!=null && active.m.Icon==stock.m.Icon && active.m.IconDisabled==stock.m.IconDisabled
                        && active.m.Overlay==stock.m.Overlay && ::doesBrushExist(active.m.Overlay),"heirloom art "+key);
                }
                local held = visActor.getMainhandItem();
                foreach (bloody in [true, false])
                {
                    held.setBloodied(bloody);
                    c.ok(::doesBrushExist(visActor.getItems().getAppearance().Weapon),
                        "live mainhand provides a registered weapon sprite");
                }
                T.equipLoadout(visActor, "scripts/items/weapons/fighting_spear", "scripts/items/shields/kite_shield", "scripts/items/armor/mail_hauberk", "scripts/items/helmets/nasal_helmet");
                foreach (pair in [["warhorse", "mail_barding"], ["tamed_direwolf", "leather_beast_armor"], ["frenzied_hyena", "spiked_beast_armor"], ["war_boar", "crude_boar_armor"], ["war_camel", "scale_camel_barding"], ["venomfang_spider", "spider_carapace"], ["hellhound", "bone_plate_beast_armor"], ["necroserpent", "bone_scale_serpent_armor"], ["gilded_necroserpent", "nether_gold_serpent_armor"]])
                {
                    local rt = V.verifyRoundTrip(visActor, pair[0], pair[1]);
                    c.eq(rt.MaxDrift, 0, pair[0] + "+" + pair[1] + " mount->dismount offset drift == 0");
                }
                // Check socket and tier bounds for every registered mount and rider profile.
                local badProfileBounds = 0;
                foreach (famID, famTbl in V.Profiles)
                {
                    foreach (archID, prof in famTbl)
                    {
                        if (prof.MountScaleMax < prof.MountScale || prof.SocketScale > 1.3201)
                            badProfileBounds += 1;
                    }
                }
                c.eq(badProfileBounds, 0, "all 48 visual profiles obey MountScaleMax >= MountScale and SocketScale <= 1.32");
                local badSocketCap = 0;
                foreach (mid in V.AllMountIDs)
                {
                    local fam = M.Mounts[mid].Family;
                    local lay = V.computeLayout(visActor, fam, false, mid);
                    if (lay.SocketScale > 1.3201 || lay.SocketScale < 1.10)
                        badSocketCap += 1;
                }
                c.eq(badSocketCap, 0, "all 39 tiered mounts stay within [1.10, 1.32] SocketScale cap");
                c.eq(V.computeLayout(visActor, "serpent", false, "gilded_necroserpent").Rider.Y, 29, "raised serpent seat");
                c.eq(V.computeLayout(visActor, "serpent", false, "gilded_necroserpent").Rider.X, -8, "serpent rider cleared from hood");
                // Check intact vs <=50% damaged saddle armor brush switch & enemy horizontal flip.
                local recVis = M.newRecord("knight_warhorse", { SkipTraits = true, Dur = 65, Variant = 2 });
                local halfPlate = M.Armors.knight_barding.Armor / 2;
                M.putArmor(recVis, M.newArmorRecord("knight_barding"));
                local unmounted = V.probeActorOffsets(visActor);
                local foot = unmounted.Offsets;
                local pose=V.getPoseTable("human",1.0), seen=0, bad=0;
                foreach(mid,mount in M.Mounts)
                {
                    if (!(mount.Family in V.SeatRadius)) continue;
                    ++seen;
                    local own=V.layoutFor("human",1.0,mount.Family,false,mid);
                    local enemy=V.layoutFor("human",1.0,mount.Family,true,mid);
                    local ref=V.layoutFor("human",1.0,mount.Family,false);
                    if (pose[mid][1]!=own.Rider.Y-own.Mount.Y || own.Rider.X!=-enemy.Rider.X ||
                        own.Rider.Y!=enemy.Rider.Y || own.Arms.Y-ref.Arms.Y!=own.SeatAdjust ||
                        own.Shield.Y-ref.Shield.Y!=own.SeatAdjust || own.Rider.Y-ref.Rider.Y!=own.SeatAdjust ||
                        own.Status.Y-ref.Status.Y!=own.SeatAdjust || own.SocketScale>1.3201) ++bad;
                    T.logPair("rider_fit",{mount=mid,seat=own.Rider.Y,rise=own.SeatAdjust});
                }
                c.eq(seen,70,"all production mounts have calibrated support");
                c.eq(bad,0,"camp, enemy and handheld anchor agreement");
                foreach(pair in [["nag","knight_warhorse"],["spider","giant_spider"],["dire_mount_wolf","hellwolf_king"],
                    ["wyvern_young","wyvern_tamed"],["cave_bat","sky_hunter_bat"],["desert_eagle","golden_eagle"]])
                    c.ok(pose[pair[0]][1]<pose[pair[1]][1],pair[1]+" taller seat");
                local seat = V.computeLayout(visActor, "horse", false, recVis.Mount);
                c.eq(seat.Rider.Y, 30, "scaled knight horse seat");
                c.eq(V.computeLayout(visActor, "camel", true).Rider.Y, 28, "mirrored camel seat");
                c.eq(V.computeLayout(visActor, "wolf", false).Rider.Y, 17, "wolf seat unchanged");
                M.attach(visActor, recVis);
                local snapIntact = V.probeActorOffsets(visActor);
                c.eq(snapIntact.Variant, 2, "visual probe records Variant 2");
                c.eq(snapIntact.MountSprites.pale_mount_front.Brush, "pale_mount_front_knight_warhorse_v2", "mounted front brush resolves Variant 2");
                c.eq(M.mountBarData(visActor).icon, "ui/items/mounts/pale_mount_knight_warhorse_v2_70x70.png", "mountBarData icon tracks Variant 2");
                foreach (id in ["body", "head", "armor", "helmet"])
                    c.eq(snapIntact.Offsets[id][1] - foot[id][1], seat.Rider.Y, "seat lift " + id);
                c.ok(::Math.abs(snapIntact.Scales.body - unmounted.Scales.body * 0.94) < 0.001, "torso fitted to saddle");
                c.eq(snapIntact.Scales.head, unmounted.Scales.head, "head scale unchanged");
                c.eq(snapIntact.Active, true, "visuals active while mounted");
                c.eq(visActor.m.ShakeLayers.len(), 3, "ShakeLayers keeps 3 BodyPart buckets (no orphaned index 3)");
                c.ok(visActor.m.ShakeLayers[::Const.BodyPart.Body].find("pale_mount_front") != null, "Body hit shake includes mount layers");
                c.eq(visActor.m.ShakeLayers[::Const.BodyPart.Head].find("pale_mount_front"), null, "Head hit shake excludes mount layers");
                c.ok(visActor.m.ShakeLayers[::Const.BodyPart.All].find("pale_mount_front") != null, "All-body shake includes mount layers");
                c.eq(snapIntact.MountSprites.pale_mount_hand.Visible, false, "spear and kite keep both hands clear");
                c.eq(snapIntact.MountSprites.pale_mount_tack.Brush, "pale_tack_knight_warhorse", "seat follows mount");
                c.eq(snapIntact.ArmorDamaged, false, "full knight barding renders intact brush");
                recVis.ArmorVal = halfPlate;
                V.refreshActor(visActor);
                local snapDmg = V.probeActorOffsets(visActor);
                c.eq(snapDmg.Scales.body, snapIntact.Scales.body, "refresh keeps torso scale");
                c.eq(snapDmg.ArmorDamaged, true, "half knight barding switches to damaged brush");
                foreach (kit in [
                    [null, null, "mail_hauberk", "mail"],
                    ["arming_sword", "shields/kite_shield", "mail_hauberk", "mail_short"],
                    ["fighting_spear", "shields/heater_shield", "mail_hauberk", ""],
                    ["longaxe", null, "mail_hauberk", ""],
                    ["billhook", null, "mail_hauberk", ""],
                    ["hunting_bow", null, "mail_hauberk", ""],
                    ["light_crossbow", null, "mail_hauberk", ""],
                    ["arming_sword", "tools/throwing_net", "mail_hauberk", ""],
                    ["arming_sword", null, "linen_tunic", "leather"],
                    ["arming_sword", null, "coat_of_plates", "iron"]
                ])
                {
                    T.equipLoadout(visActor, kit[0] == null ? null : "scripts/items/weapons/" + kit[0],
                        kit[1] == null ? null : "scripts/items/" + kit[1], "scripts/items/armor/" + kit[2], null);
                    local fitted = V.probeActorOffsets(visActor).MountSprites;
                    local hand = fitted.pale_mount_hand;
                    c.eq(hand.Visible ? hand.Brush : "", kit[3] == "" ? "" : "pale_rein_" + kit[3], "live swap " + kit[0] + " / " + kit[1]);
                    c.eq(fitted.pale_mount_armor_front.Brush, "pale_marmor_front_knight_barding_damaged", "swap keeps damage");
                }
                recVis.ArmorVal = halfPlate + 1;
                V.refreshActor(visActor);
                c.eq(V.probeActorOffsets(visActor).MountSprites.pale_mount_armor_front.Brush, "pale_marmor_front_knight_barding", "repair restores plate");
                M.detach(visActor);
                c.eq(visActor.getSprite("pale_mount_hand").Visible, false, "dismount hides grip");
                c.eq(visActor.getSprite("pale_mount_tack").Visible, false, "dismount hides tack");
                c.eq(V.probeActorOffsets(visActor).Scales.body, unmounted.Scales.body, "dismount restores torso");
                // Exercise every legal fit and both directions of the damage transition.
                T.equipLoadout(visActor, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
                foreach (mid in V.AllMountIDs)
                {
                    local testRec = M.newRecord(mid, { SkipTraits = true });
                    M.attach(visActor, testRec);
                    local mountLayers = V.probeActorOffsets(visActor).MountSprites;
                    local integrated=mid=="giant_spider" || mid=="undead_giant_spider";
                if (integrated) c.ok(!mountLayers.pale_mount_tack.Visible && mountLayers.pale_mount_saddle.Visible,"saddle baked into spider "+mid);
                else c.eq(mountLayers.pale_mount_tack.Brush, "pale_tack_" + mid, "seat " + mid);
                    c.eq(mountLayers.pale_mount_hand.Brush, "pale_rein_leather", "grip " + mid);
                    foreach (aid in V.AllArmorIDs)
                    {
                        if (M.checkArmor(mid, aid) != null) continue;
                        local family = M.Mounts[mid].Family;
                        local key = aid + (V.CrossFamilyBeastArmors.find(aid) != null ? "_" + family : "");
                        testRec.Armor = aid;
                        local limit = M.Armors[aid].Armor / 2;
                        local fullVal = M.Armors[aid].Armor;
                        foreach (val in [fullVal, limit + 1, limit, 1, 0, limit + 1])
                        {
                            testRec.ArmorVal = val;
                            V.refreshActor(visActor);
                            local layers = V.probeActorOffsets(visActor).MountSprites;
                            local expectedTail = val <= 0 ? "" : (key + (val <= limit ? "_damaged" : ""));
                            foreach (side in ["back", "front"])
                            {
                                local layer = layers["pale_mount_armor_" + side];
                                local expectedBrush = expectedTail == "" ? "" : ("pale_marmor_" + side + "_" + expectedTail);
                                if (integrated && aid=="giant_spider_chitin_armor")
                            {
                                local variant=M.clampVariant(mid,testRec.Variant);
                                local skin=(mid=="giant_spider"?0:4)+variant;
                                local combined=val>0?"fh_sp_"+skin+"_"+(val<=limit?2:1)+"_"+side:V.resolveMountLayerBrush(mid,side,variant);
                                c.ok(!layer.Visible && layers["pale_mount_"+side].Brush==combined,"integrated shell "+mid+" "+val+" "+side);
                            }
                            else c.eq(layer.Visible ? layer.Brush : "", expectedBrush, mid + " " + aid + " val=" + val + " " + side);
                            }
                        }
                    }
                    M.detach(visActor);
                }
                T.despawnUnit(visActor);

                local enemyVis = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, _arena.X + 6, _arena.Y + 4);
                M.attach(enemyVis, M.newRecord("ironmane_boar", { SkipTraits = true }));
                local snapEnemy = V.probeActorOffsets(enemyVis);
                c.eq(snapEnemy.Active, true, "enemy mounted visuals active");
                c.eq(snapEnemy.Flip, true, "enemy mirror follows faction");
                c.eq(snapEnemy.MountSprites.pale_mount_tack.Brush, "pale_tack_ironmane_boar", "enemy boar tack");
                T.despawnUnit(enemyVis);
            }

            // 2. Verify GhostTierChoices 4-option layout data (Tier 3 row index 1 has 4 branches) when tier_data is loaded.
            if ("GhostTierChoices" in S && S.GhostTierChoices != null && S.GhostTierChoices.len() >= 2)
            {
                local t3Choices = S.GhostTierChoices[1];
                c.eq(t3Choices.len(), 4, "GhostTierChoices[1] exposes 4 Tier-3 promotion choices (including spectral_knight)");
                c.ok(t3Choices.find("spectral_knight") != null, "GhostTierChoices[1] includes spectral_knight branch");
            }

            // 3. Tactical Charge Preview & PreferredLanding switching works independently of ::PaleSovereign.isActive().
            if ("UI" in M && M.UI != null)
            {
                local U = M.UI;
                local line = T.findStraightLine(_arena, 3);
                if (line != null)
                {
                    local rider = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, line.Tiles[0].SquareCoords.X, line.Tiles[0].SquareCoords.Y);
                    local foe = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Enemy, line.Tiles[3].SquareCoords.X, line.Tiles[3].SquareCoords.Y);
                    T.equipLoadout(rider, "scripts/items/weapons/arming_sword", null, "scripts/items/armor/linen_tunic", null);
                    T.equipLoadout(foe, "scripts/items/weapons/fighting_spear", null, "scripts/items/armor/linen_tunic", null);
                    M.attach(rider, M.newRecord("warhorse", { SkipTraits = true }));
                    rider.setActionPoints(9);
                    rider.setFatigue(0);
                    try { foe.setDiscovered(true); foe.m.IsHiddenToPlayer = false; } catch (eDisc) {}
                    T.revealArena(_arena.X + _arena.W / 2, _arena.Y + _arena.H / 2, 10);
                    T.ensureVisible(rider, foe.getTile());
                    try { rider.updateVisibilityForFaction(); rider.updateVisibilityForEntity(); } catch (eVisR) {}

                    local preview = U.buildChargePreview(rider, foe.getTile());
                    c.ok(preview != null && preview.valid == true && preview.planCount >= 1, "buildChargePreview returns valid plan with ram/brace preview (got=" + (preview == null ? "null" : ("valid:" + preview.valid + ",plans:" + preview.planCount + ",reason:" + ("blockReason" in preview ? preview.blockReason : ""))) + ")");
                    if (preview != null && preview.valid && preview.planCount >= 1)
                    {
                        local sk = rider.getSkills().getSkillByID(M.ChargeID);
                        local firstLanding = preview.plans[0].landingId;
                        c.ok(preview.plans[0].attackDirection >= 0 && preview.plans[0].attackDirection < 6, "hex attack direction");
                        local fatigueBefore = foe.getFatigue();
                        U.visiblePushStop(rider, foe, rider.getTile(), 1);
                        U.visiblePushStop(rider, foe, rider.getTile(), 2);
                        c.eq(foe.getFatigue(), fatigueBefore, "push previews leave fatigue unchanged");
                        local chosen = U.applyLandingChoice(rider, foe.getTile(), firstLanding, 0);
                        c.ok(chosen != null && sk.m.PreferredLanding == firstLanding, "applyLandingChoice writes PreferredLanding on charge skill");
                    }
                    // 悬停骑兵时的一行坐骑近况
                    M.attach(foe, M.newRecord("knight_warhorse", { SkipTraits = true }));
                    local line = M.riderLine(foe);
                    c.ok(line != null && line.find("骑士战马 95/95") == 0 && line.find("疲0/100") != null && line.find("可冲4格") != null, "enemy rider hover line: " + line);
                    c.ok(M.riderLine(rider) != null, "own rider hover line exists");

                    T.despawnUnit(rider);
                    T.despawnUnit(foe);
                }
            }
        });
        _next();
    };

    T.registerGroup(mod, "g7", {
        Title = "Camp Mount Prep UI Transactions, Skillbar & Charge Preview",
        Kind = "world",
        Scenario = "scenario.pale_sovereign",
        Seed = "CAVTESTG7",
        OnWorld = function( _ws, _done )
        {
            test_41_camp_panel_transactions(_ws, function()
            {
                local dummySpec = clone ::Const.World.Spawn.Troops.BanditThug;
                dummySpec.Faction <- ::Const.Faction.Enemy;
                dummySpec.Variant <- 0;
                T.startFlatCombat(_ws, "CavTest_G7", [dummySpec], function( _ts )
                {
                    local arena = T.prepareFlatArena(10, 7);
                    T.runSeq([
                        function(next) { test_39_skillbar_buttons_and_zero_extra(arena, next); },
                        function(next) { test_52_placeholders_and_ui_data(arena, next); }
                    ], function()
                    {
                        _done(_ts);
                    });
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
