// Item 4 live visual acceptance scaffold for V4.6 people, beasts, mammoths, bardings,
// flyers (HEAD +32 px HP-bar baseline), risen undead, pets, and corpse decals.
// Read-only with respect to saves and persistent settings; no common.nut/run_suite.py edits.
local mod = ::Hooks.register("z_tmp_cavalry_test_g182", "1.0.0", "V4.6 visual acceptance gallery");
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold"], function()
{
    ::Hooks.registerJS("ui/mods/z_tmp_cavalry_fast_ui.js");
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, F = S.FH, M = S.Mounts, Fl = S.Flight;

    T.registerGroup(mod, "g182", {
        Title = "V4.6 visual acceptance", Kind = "world", Scenario = "scenario.pale_sovereign", Seed = "CAVTESTG15", Affixes = false,
        OnWorld = function(world, done)
        {
            T.CombatLockEnd = true;
            local enemy = ::Const.Faction.Enemy, pets = ::Const.Faction.PlayerAnimals, playerSide = ::Const.Faction.Player;
            local dummy = clone ::Const.World.Spawn.Troops.BanditThug;
            dummy.Faction <- enemy;
            dummy.Variant <- 0;

            T.startFlatCombat(world, "FH_Check_182", [dummy], function(ts)
            {
                local c = T.newChecker(), ar = T.prepareFlatArena(16, 11);
                local x0 = ar.X + 2, y0 = ar.Y + 2;
                local center = ::Tactical.getTileSquare(x0 + 5, y0 + 2);
                local cam = ::Tactical.getCamera();
                local vis = M.Visuals;
                local units = [], petItems = [], anchorCache = {}, finished = false, render = null;
                local hasPaintPerson = ("paintPerson" in F);

                local function finish()
                {
                    if (finished) return;
                    finished = true;
                    T.finishCase(1820, "test_1820_v46_visual_gallery", c);
                    T.CombatLockEnd = false;
                    render = null;
                    done(ts);
                }

                // 0. Static runtime brush presence gate across people, gear, clan marks, beasts, and orientations.
                local requiredBrushes = [
                    "fh_unit_orc_scar_snatcher", "fh_unit_orc_bone_flayer", "fh_unit_orc_bone_flayer_axe",
                    "fh_unit_orc_bone_flayer_shield", "fh_unit_orc_ironscar_ravager", "fh_unit_orc_feral_boar_reaver",
                    "fh_unit_orc_crimson_chanter", "fh_unit_orc_bloodfang_boss", "fh_unit_orc_mirefang_boss",
                    "fh_unit_orc_skullsplitter_boss", "fh_unit_wildman_skald", "fh_unit_barbarian_wolf_marauder",
                    "fh_unit_barbarian_firstborn", "fh_unit_barbarian_frost_eagle_rider", "fh_unit_barbarian_khan_boss",
                    "fh_unit_skeleton_boss", "fh_unit_skeleton_boss_eternal",
                    "fh_unit_orc_scar_snatcher_risen", "fh_unit_orc_bone_flayer_risen", "fh_unit_orc_ironscar_ravager_risen",
                    "fh_unit_orc_feral_boar_reaver_risen", "fh_unit_orc_crimson_chanter_risen",
                    "fh_unit_wildman_skald_risen", "fh_unit_barbarian_wolf_marauder_risen",
                    "fh_unit_barbarian_firstborn_risen", "fh_unit_barbarian_frost_eagle_rider_risen",
                    "icon_fh_bone_cleaver", "icon_fh_bone_maul", "icon_fh_hook_axe", "icon_fh_hook_poleaxe",
                    "icon_fh_ritual_staff", "icon_fh_second_cleaver",
                    "shield_fh_bloodfang", "shield_fh_bloodfang_damaged", "shield_fh_mirefang",
                    "shield_fh_mirefang_damaged", "shield_fh_skullsplitter", "shield_fh_skullsplitter_damaged",
                    "fh_bloodfang_wreck", "fh_mirefang_wreck", "fh_skullsplitter_wreck",
                    "fh_clan_bloodfang_paint", "fh_clan_bloodfang_plate", "fh_clan_mirefang_paint", "fh_clan_mirefang_plate",
                    "fh_unit_wild_tundra_mammoth", "fh_unit_barbarian_tundra_mammoth",
                    "fh_unit_wild_undead_mammoth", "fh_unit_barbarian_undead_mammoth",
                    "fh_unit_granite_unhold", "fh_unit_granite_unhold_undead", "fh_unit_granite_unhold_fractured",
                    "fh_unit_mire_unhold", "fh_unit_mire_unhold_undead",
                    "fh_orc_scar_snatcher_orientation", "fh_wildman_skald_orientation",
                    "fh_wild_tundra_mammoth_orientation", "fh_wild_rock_unhold_orientation"
                ];
                local missingBrushes = 0;
                foreach (b in requiredBrushes)
                {
                    if (!::doesBrushExist(b))
                    {
                        ++missingBrushes;
                        c.ok(false, "missing brush " + b);
                    }
                }
                c.eq(missingBrushes, 0, "all V4.6 runtime brushes loaded");

                local function clearUnits()
                {
                    foreach (entry in units)
                    {
                        local a = entry.Actor;
                        if (a == null || ::MSU.isNull(a)) continue;
                        if (M.isMounted(a)) M.detach(a);
                        T.despawnUnit(a);
                    }
                    units.clear();
                    petItems.clear();
                }

                local function slotCoords(i, cols)
                {
                    return [x0 + 1 + 2 * (i % cols), y0 + 4 - 2 * (i / cols)];
                }

                local function refreshVisual(a)
                {
                    if (a == null || ::MSU.isNull(a)) return;
                    if (hasPaintPerson)
                    {
                        try { F.paintPerson(a); } catch (e) {}
                    }
                    try { F.paintBeast(a); } catch (e) {}
                    if (M.isMounted(a))
                    {
                        if (Fl.Visuals.isFlyingMountState(a, M.getState(a))) Fl.Visuals.refreshActor(a);
                        else vis.refreshActor(a);
                    }
                    a.setDirty(true);
                }

                local function attachMount(a, mountId, bardingId = "")
                {
                    local rec = M.newRecord(mountId, { SkipTraits = true, Source = "v46_test", FactoryGiven = (bardingId != "") });
                    if (bardingId != "")
                    {
                        c.ok(M.checkArmor(mountId, bardingId) == null, "barding legal " + mountId + "+" + bardingId);
                        c.ok(M.putArmor(rec, M.newArmorRecord(bardingId, { Source = "v46_test" })), "putArmor " + mountId + "+" + bardingId);
                    }
                    local st = M.attach(a, rec);
                    c.ok(st != null && st.Riding, "attached mount " + mountId + " to " + a.ClassName);
                    return st;
                }

                local function spawnActor(spec, i, cols, side)
                {
                    local pos = slotCoords(i, cols);
                    local folder = ("Folder" in spec) ? spec.Folder : "enemies";
                    local script = "scripts/entity/tactical/" + folder + "/" + spec.Script;
                    local a = T.spawnUnit(script, side, pos[0], pos[1], false);
                    if (a == null) throw "spawn failed " + script;
                    local f = a.getFlags();
                    if ("Tribe" in spec && spec.Tribe != "") f.set("FH_Tribe", spec.Tribe);
                    if ("Ascended" in spec && spec.Ascended)
                    {
                        F.frontAttributes(a, "skeleton_boss");
                        F.frontEquipment(a, "skeleton_boss");
                        f.set("FH_AscendedEmperor", true);
                        f.set("FH_EmperorPhase", ("Phase" in spec) ? spec.Phase : 1);
                    }
                    else if (folder == "enemies" && !("ControlPlain" in spec && spec.ControlPlain) && (spec.Script in F.FrontierSpecies || spec.Script in F.FrontierLeaders))
                    {
                        F.frontAttributes(a, spec.Script);
                        F.frontEquipment(a, spec.Script, ("Variant" in spec) ? spec.Variant : "");
                    }
                    else if (folder == "humans" && spec.Script == "barbarian_wolf_marauder")
                    {
                        F.frontAttributes(a, spec.Script);
                        F.frontEquipment(a, spec.Script);
                    }
                    if ("GiveShield" in spec && spec.GiveShield != "")
                    {
                        local oldOff = a.getItems().getItemAtSlot(::Const.ItemSlot.Offhand);
                        if (oldOff != null) a.getItems().unequip(oldOff);
                        F.give(a, "shields/" + spec.GiveShield, false, false);
                    }
                    if ("Mount" in spec && spec.Mount != "")
                    {
                        if (spec.Mount == "native_flight")
                        {
                            local troop = clone dummy;
                            troop.Script <- script;
                            troop.Faction <- side;
                            if ("attachFlightMountIfNeeded" in a) a.attachFlightMountIfNeeded();
                            ::Tactical.Entities.setupEntity(a, troop);
                        }
                        else
                        {
                            attachMount(a, spec.Mount, ("Barding" in spec) ? spec.Barding : "");
                        }
                    }
                    a.getSkills().update();
                    a.getSkills().onCombatStarted();
                    refreshVisual(a);
                    T.ensureVisible(a, a.getTile());
                    return a;
                }

                local function inspectActor(entry, page)
                {
                    local a = entry.Actor, tag = entry.Tag;
                    c.ok(a.isAlive() && a.isPlacedOnMap(), "live " + page + " " + tag);
                    local fields = "", bodyBrush = "", headBrush = "", armsBrush = "", shieldBrush = "";
                    local checkLayers = ["socket", "body", "head", "helmet", "armor", "injury", "injury_body",
                        "arms_icon", "shield_icon", "surcoat", "pale_mount_back", "pale_mount_front",
                        "pale_mount_armor_back", "pale_mount_armor_front", "pale_fly_shadow"];
                    foreach (lid in checkLayers)
                    {
                        if (!a.hasSprite(lid)) continue;
                        local sp = a.getSprite(lid);
                        if (!sp.HasBrush || !sp.Visible) continue;
                        local bn = sp.getBrush().Name;
                        if (lid == "body") bodyBrush = bn;
                        if (lid == "head") headBrush = bn;
                        if (lid == "arms_icon") armsBrush = bn;
                        if (lid == "shield_icon") shieldBrush = bn;
                        if (lid == "arms_icon" || lid == "shield_icon")
                            c.eq(sp.isFlippedHorizontally(), !a.isAlliedWithPlayer(), page + " " + tag + " right-native " + lid);
                        fields += lid + "=" + bn + (sp.isFlippedHorizontally() ? "-" : "+") + ",";
                    }
                    c.ok(bodyBrush != "", page + " " + tag + " visible body");
                    if (!("SingleBody" in entry && entry.SingleBody))
                        c.ok(headBrush != "", page + " " + tag + " visible head");
                    if ("ControlPlain" in entry && entry.ControlPlain)
                    {
                        c.ok(bodyBrush.find("fh_unit_") != 0, page + " " + tag + " plain control no fh_unit body");
                        c.ok(shieldBrush.find("shield_fh_") != 0, page + " " + tag + " plain control no clan shield");
                    }
                    else if (hasPaintPerson && "ExpectPeople" in entry && entry.ExpectPeople)
                    {
                        c.ok(bodyBrush.find("fh_unit_") == 0, page + " " + tag + " painted fh_unit body (" + bodyBrush + ")");
                    }
                    if ("ExpectBeast" in entry && entry.ExpectBeast)
                    {
                        c.ok(bodyBrush.find("fh_unit_") == 0, page + " " + tag + " beast fh_unit body (" + bodyBrush + ")");
                        c.eq(a.getSprite("body").isFlippedHorizontally(), !a.isAlliedWithPlayer(), page + " " + tag + " beast facing");
                    }
                    local st = M.getState(a), mountId = (st != null && st.Riding) ? st.Record.Mount : "none";
                    local lift = 0.0, bodyY = a.getSpriteOffset("body").Y, mountY = 0.0;
                    if (mountId != "none")
                    {
                        local look = vis.computeLayout(a, st.Family.ID, !a.isAlliedWithPlayer(), mountId);
                        mountY = a.getSpriteOffset("pale_mount_back").Y;
                        lift = mountY - look.Mount.Y;
                        c.ok(::Math.abs(bodyY - look.Rider.Y - lift) < 1.0, page + " " + tag + " seat coupling");
                        if (Fl.isAirborne(a)) c.ok(lift >= 13 && lift <= 30, page + " " + tag + " hover lift=" + lift);
                    }
                    T.logPair("v46_pose", {
                        page = page, tag = tag, side = a.isAlliedWithPlayer() ? "friend" : "enemy",
                        mount = mountId, air = Fl.isAirborne(a), hp = a.getHitpointsPct(),
                        bodyY = bodyY, mountY = mountY, lift = lift,
                        body = bodyBrush, head = headBrush, arms = armsBrush, shield = shieldBrush, parts = fields
                    });
                }

                // Page definitions:
                // 0: orcs_enemy, 1: orcs_friend, 2: north_undead_enemy, 3: north_undead_friend,
                // 4: mounted_enemy, 5: mounted_friend, 6: air_takeoff, 7: air_land_hurt,
                // 8: beasts_risen_hurt, 9: pets_released, 10: corpses_decals
                local pages = [
                    "orcs_enemy", "orcs_friend",
                    "north_undead_enemy", "north_undead_friend",
                    "mounted_enemy", "mounted_friend",
                    "air_takeoff", "air_land_hurt",
                    "beasts_risen_hurt", "pets_released", "corpses_decals"
                ];

                local orcSpecs = [
                    { Tag = "scar_snatcher", Script = "orc_scar_snatcher", Tribe = "orc_skullsplitter", ExpectPeople = true },
                    { Tag = "bone_flayer_dual", Script = "orc_bone_flayer", Variant = "dual", Tribe = "orc_skullsplitter", ExpectPeople = true },
                    { Tag = "bone_flayer_axe", Script = "orc_bone_flayer", Variant = "axe", Tribe = "orc_skullsplitter", ExpectPeople = true },
                    { Tag = "bone_flayer_shield", Script = "orc_bone_flayer", Variant = "shield", Tribe = "orc_skullsplitter", ExpectPeople = true },
                    { Tag = "ironscar_ravager", Script = "orc_ironscar_ravager", Tribe = "orc_skullsplitter", ExpectPeople = true },
                    { Tag = "feral_boar_reaver", Script = "orc_feral_boar_reaver", Tribe = "orc_skullsplitter", ExpectPeople = true },
                    { Tag = "crimson_chanter", Script = "orc_crimson_chanter", Tribe = "orc_skullsplitter", ExpectPeople = true },
                    { Tag = "bloodfang_boss", Script = "orc_bloodfang_boss", Tribe = "orc_bloodfang", ExpectPeople = true },
                    { Tag = "mirefang_boss", Script = "orc_mirefang_boss", Tribe = "orc_mirefang", ExpectPeople = true },
                    { Tag = "skullsplitter_boss", Script = "orc_skullsplitter_boss", Tribe = "orc_skullsplitter", ExpectPeople = true },
                    { Tag = "bloodfang_warrior", Script = "orc_warrior", Tribe = "orc_bloodfang", GiveShield = "greenskins/orc_light_shield" },
                    { Tag = "mirefang_warrior", Script = "orc_warrior", Tribe = "orc_mirefang", GiveShield = "greenskins/orc_light_shield" },
                    { Tag = "minor_orc_young_ctrl", Script = "orc_young", ControlPlain = true },
                    { Tag = "minor_orc_warrior_ctrl", Script = "orc_warrior", GiveShield = "greenskins/orc_light_shield", ControlPlain = true }
                ];

                local northUndeadSpecs = [
                    { Tag = "wildman_skald", Script = "wildman_skald", ExpectPeople = true },
                    { Tag = "wolf_marauder", Folder = "humans", Script = "barbarian_wolf_marauder", ExpectPeople = true },
                    { Tag = "barbarian_firstborn", Script = "barbarian_firstborn", ExpectPeople = true },
                    { Tag = "frost_eagle_rider_foot", Script = "barbarian_frost_eagle_rider", ExpectPeople = true },
                    { Tag = "barbarian_khan_foot", Script = "barbarian_khan_boss", ExpectPeople = true },
                    { Tag = "conqueror_p1", Script = "skeleton_boss", Ascended = true, Phase = 1, ExpectPeople = true },
                    { Tag = "conqueror_p2", Script = "skeleton_boss", Ascended = true, Phase = 2, ExpectPeople = true },
                    { Tag = "vanilla_skeleton_boss_ctrl", Script = "skeleton_boss", ControlPlain = true }
                ];

                local mountedSpecs = [
                    { Tag = "khan_war_mammoth_iron", Script = "barbarian_khan_boss", Mount = "war_mammoth", Barding = "mammoth_iron_spiked_barding" },
                    { Tag = "firstborn_tundra_hide", Script = "barbarian_firstborn", Mount = "tundra_mammoth", Barding = "mammoth_hide_war_harness" },
                    { Tag = "skel_undead_mammoth_bone", Script = "skeleton_heavy", Mount = "undead_mammoth", Barding = "nether_bone_mammoth_barding" },
                    { Tag = "conqueror_dread_mammoth", Script = "skeleton_boss", Ascended = true, Phase = 1, Mount = "dread_war_mammoth", Barding = "nether_bone_mammoth_barding" },
                    { Tag = "firstborn_tundra_bare", Script = "barbarian_firstborn", Mount = "tundra_mammoth" },
                    { Tag = "skel_undead_mammoth_bare", Script = "skeleton_heavy", Mount = "undead_mammoth" },
                    { Tag = "reaver_boar_saddle", Script = "orc_feral_boar_reaver", Tribe = "orc_skullsplitter", Mount = "war_boar", Barding = "bone_spike_boar_saddle" },
                    { Tag = "conqueror_nightmare_blackstone", Script = "skeleton_boss", Ascended = true, Phase = 2, Mount = "nightmare", Barding = "blackstone_imperial_barding" },
                    { Tag = "marauder_direwolf", Folder = "humans", Script = "barbarian_wolf_marauder", Mount = "tamed_direwolf" },
                    { Tag = "frost_eagle_rider_mounted", Script = "barbarian_frost_eagle_rider", Mount = "frost_eagle_mount" },
                    { Tag = "goblin_bat_rider_ground", Script = "goblin_bat_rider", Mount = "native_flight" },
                    { Tag = "goblin_sky_hunter_ground", Script = "goblin_sky_hunter", Mount = "native_flight" }
                ];

                local airAndWearSpecs = [
                    { Tag = "frost_eagle_rider_air_foe", Script = "barbarian_frost_eagle_rider", Mount = "frost_eagle_mount", Side = enemy, Flyer = true },
                    { Tag = "frost_eagle_rider_air_ally", Script = "barbarian_frost_eagle_rider", Mount = "frost_eagle_mount", Side = pets, Flyer = true },
                    { Tag = "goblin_bat_rider_air_foe", Script = "goblin_bat_rider", Mount = "native_flight", Side = enemy, Flyer = true },
                    { Tag = "goblin_sky_hunter_air_ally", Script = "goblin_sky_hunter", Mount = "native_flight", Side = pets, Flyer = true },
                    { Tag = "frost_eagle_air", Script = "frost_eagle", Side = enemy, Flyer = true, SingleBody = true },
                    { Tag = "flamewing_wyvern_air", Script = "bp_flamewing_wyvern_boss", Side = enemy, Flyer = true, SingleBody = true },
                    { Tag = "wear_war_mammoth_iron", Script = "barbarian_khan_boss", Mount = "war_mammoth", Barding = "mammoth_iron_spiked_barding", Side = enemy, WearMode = "half" },
                    { Tag = "wear_tundra_mammoth_hide", Script = "barbarian_firstborn", Mount = "tundra_mammoth", Barding = "mammoth_hide_war_harness", Side = enemy, WearMode = "zero" },
                    { Tag = "wear_dread_mammoth_bone", Script = "skeleton_heavy", Mount = "dread_war_mammoth", Barding = "nether_bone_mammoth_barding", Side = enemy, WearMode = "half" },
                    { Tag = "wear_reaver_boar_saddle", Script = "orc_feral_boar_reaver", Tribe = "orc_skullsplitter", Mount = "war_boar", Barding = "bone_spike_boar_saddle", Side = enemy, WearMode = "half" }
                ];

                ::Tactical.setBlockedTileHighlightsVisibility(false);
                cam.zoomTo(1.03, 2.0);

                render = function(idx)
                {
                    if (finished) return;
                    try
                    {
                        if (idx >= pages.len()) { finish(); return; }
                        local page = pages[idx];

                        if (page == "orcs_enemy")
                        {
                            clearUnits();
                            foreach (i, sp in orcSpecs)
                            {
                                local a = spawnActor(sp, i, 5, enemy);
                                units.push({ Actor = a, Tag = sp.Tag, ControlPlain = ("ControlPlain" in sp), ExpectPeople = ("ExpectPeople" in sp) });
                            }
                        }
                        else if (page == "orcs_friend" || page == "north_undead_friend" || page == "mounted_friend")
                        {
                            foreach (entry in units)
                            {
                                entry.Actor.setFaction(pets);
                                refreshVisual(entry.Actor);
                                T.ensureVisible(entry.Actor, entry.Actor.getTile());
                            }
                        }
                        else if (page == "north_undead_enemy")
                        {
                            clearUnits();
                            foreach (i, sp in northUndeadSpecs)
                            {
                                local a = spawnActor(sp, i, 4, enemy);
                                units.push({ Actor = a, Tag = sp.Tag, ControlPlain = ("ControlPlain" in sp), ExpectPeople = ("ExpectPeople" in sp) });
                            }
                        }
                        else if (page == "mounted_enemy")
                        {
                            clearUnits();
                            foreach (i, sp in mountedSpecs)
                            {
                                local a = spawnActor(sp, i, 4, enemy);
                                if (Fl.isAirborne(a)) Fl.landActor(a, "active", null, 0);
                                refreshVisual(a);
                                units.push({ Actor = a, Tag = sp.Tag });
                            }
                        }
                        else if (page == "air_takeoff")
                        {
                            clearUnits();
                            anchorCache.clear();
                            foreach (i, sp in airAndWearSpecs)
                            {
                                local a = spawnActor(sp, i, 5, sp.Side);
                                if ("Flyer" in sp && sp.Flyer && !Fl.isAirborne(a))
                                    Fl.enterAirborne(a, { Instant = false, IsTakeOff = true, CooldownTurns = 0, Reason = "takeoff" });
                                refreshVisual(a);
                                T.ensureVisible(a, a.getTile());
                                if ("WearMode" in sp)
                                    anchorCache[sp.Tag] <- { BodyY = a.getSpriteOffset("body").Y, MountY = a.getSpriteOffset("pale_mount_back").Y };
                                units.push({ Actor = a, Tag = sp.Tag, Flyer = ("Flyer" in sp), WearMode = ("WearMode" in sp ? sp.WearMode : ""), SingleBody = ("SingleBody" in sp) });
                            }
                        }
                        else if (page == "air_land_hurt")
                        {
                            foreach (entry in units)
                            {
                                local a = entry.Actor;
                                if (entry.Flyer)
                                {
                                    if (Fl.isAirborne(a)) Fl.landActor(a, "active", null, 0);
                                    a.setHitpoints(::Math.max(1, (a.getHitpointsMax() * 0.40).tointeger()));
                                    a.onUpdateInjuryLayer();
                                    Fl.refreshWingInjury(a, true);
                                    c.ok(!Fl.isAirborne(a), "landed " + entry.Tag);
                                }
                                else if (entry.WearMode != "")
                                {
                                    local st = M.getState(a);
                                    if (st != null && st.Riding)
                                    {
                                        st.Record.Dur = ::Math.max(1, (st.Record.DurMax * 0.45).tointeger());
                                        local maxArm = (st.Record.Armor != "" && st.Record.Armor in M.Armors) ? M.Armors[st.Record.Armor].Armor : 0;
                                        st.Record.ArmorVal = entry.WearMode == "zero" ? 0 : ::Math.max(1, (maxArm * 0.40).tointeger());
                                    }
                                    a.setHitpoints(::Math.max(1, (a.getHitpointsMax() * 0.45).tointeger()));
                                    a.onUpdateInjuryLayer();
                                }
                                refreshVisual(a);
                                T.ensureVisible(a, a.getTile());
                                if (entry.WearMode != "" && entry.Tag in anchorCache)
                                {
                                    local prev = anchorCache[entry.Tag];
                                    c.ok(::Math.abs(a.getSpriteOffset("body").Y - prev.BodyY) < 0.5, "barding wear body.Y invariant " + entry.Tag);
                                    c.ok(::Math.abs(a.getSpriteOffset("pale_mount_back").Y - prev.MountY) < 0.5, "barding wear mount.Y invariant " + entry.Tag);
                                }
                            }
                        }
                        else if (page == "beasts_risen_hurt")
                        {
                            clearUnits();
                            local liveBeasts = ["wild_tundra_mammoth", "barbarian_tundra_mammoth", "wild_rock_unhold", "orc_rock_unhold", "orc_bog_unhold"];
                            local undeadOrcs = ["orc_scar_snatcher", "orc_bone_flayer", "orc_ironscar_ravager", "orc_feral_boar_reaver", "orc_crimson_chanter"];
                            foreach (i, k in liveBeasts)
                            {
                                local a = spawnActor({ Tag = "live_" + k, Script = k }, i, 5, enemy);
                                a.setHitpoints(::Math.max(1, (a.getHitpointsMax() * 0.45).tointeger()));
                                local bodyMax = a.getArmorMax(::Const.BodyPart.Body);
                                if (bodyMax > 0) a.getBaseProperties().Armor[::Const.BodyPart.Body] = (bodyMax * 0.40).tointeger();
                                if (k == "wild_rock_unhold" || k == "orc_rock_unhold")
                                    ::Elemental.counter(a, "fh_rock_fracture", "岩壳震裂");
                                a.getSkills().update();
                                a.onUpdateInjuryLayer();
                                refreshVisual(a);
                                units.push({ Actor = a, Tag = "live_" + k, ExpectBeast = true });
                            }
                            foreach (i, k in liveBeasts)
                            {
                                local a = spawnActor({ Tag = "risen_" + k, Folder = "bgp_undead", Script = "bgp_undead_" + k }, 5 + i, 5, pets);
                                a.getFlags().set("FH_Species", k);
                                a.getFlags().set("FH_Raised", true);
                                a.setHitpoints(::Math.max(1, (a.getHitpointsMax() * 0.45).tointeger()));
                                a.onUpdateInjuryLayer();
                                refreshVisual(a);
                                units.push({ Actor = a, Tag = "risen_" + k, ExpectBeast = true });
                            }
                            foreach (i, k in undeadOrcs)
                            {
                                local a = spawnActor({ Tag = "risen_" + k, Folder = "bgp_undead", Script = "bgp_undead_" + k }, 10 + i, 5, pets);
                                a.getFlags().set("FH_Species", k);
                                a.getFlags().set("FH_Raised", true);
                                a.setHitpoints(::Math.max(1, (a.getHitpointsMax() * 0.45).tointeger()));
                                a.onUpdateInjuryLayer();
                                refreshVisual(a);
                                units.push({ Actor = a, Tag = "risen_" + k, ExpectPeople = true });
                            }
                        }
                        else if (page == "pets_released")
                        {
                            clearUnits();
                            local beastKeys = [
                                ["wild_tundra_mammoth", "WildTundraMammoth"],
                                ["barbarian_tundra_mammoth", "BarbarianTundraMammoth"],
                                ["wild_rock_unhold", "WildRockUnhold"],
                                ["orc_rock_unhold", "OrcRockUnhold"],
                                ["orc_bog_unhold", "OrcBogUnhold"]
                            ];
                            local undeadOrcPets = ["orc_scar_snatcher", "orc_bone_flayer", "orc_ironscar_ravager"];
                            foreach (i, pair in beastKeys)
                            {
                                local k = pair[0], typeKey = pair[1], pos = slotCoords(i, 5);
                                local it = ::new("scripts/items/accessory/wardog_item");
                                it.setType(::Const.Companions.TypeList[typeKey]);
                                petItems.push(it);
                                local a = T.spawnUnit("scripts/companions/types/companions_pale_" + k, pets, pos[0], pos[1], false);
                                c.ok(a != null, "spawn live pet " + k);
                                a.setItem(it);
                                a.setVariant(1);
                                a.applyCompanionScaling();
                                F.saveFrontierPet(it, a);
                                F.loadFrontierPet(a);
                                c.eq(a.getFlags().get("FH_Species"), k, "live pet species roundtrip " + k);
                                c.ok(a.getArmorMax(::Const.BodyPart.Body) > 0, "live pet hide restored " + k);
                                refreshVisual(a);
                                T.ensureVisible(a, a.getTile());
                                units.push({ Actor = a, Tag = "pet_live_" + k, ExpectBeast = true });
                            }
                            foreach (i, pair in beastKeys)
                            {
                                local k = pair[0], pos = slotCoords(5 + i, 5);
                                local it = ::new("scripts/items/accessory/wardog_item");
                                it.setType(::Const.Companions.TypeList["BGP_" + k]);
                                petItems.push(it);
                                local a = T.spawnUnit("scripts/entity/tactical/bgp_pet/bgp_pet_" + k, pets, pos[0], pos[1], false);
                                c.ok(a != null, "spawn undead beast pet " + k);
                                a.setItem(it);
                                a.getFlags().set("FH_Species", k);
                                a.getFlags().set("FH_Raised", true);
                                F.saveFrontierPet(it, a);
                                F.loadFrontierPet(a);
                                c.eq(a.getFlags().get("FH_Species"), k, "undead pet species roundtrip " + k);
                                refreshVisual(a);
                                T.ensureVisible(a, a.getTile());
                                units.push({ Actor = a, Tag = "pet_undead_" + k, ExpectBeast = true });
                            }
                            foreach (i, k in undeadOrcPets)
                            {
                                local pos = slotCoords(10 + i, 5);
                                local it = ::new("scripts/items/accessory/wardog_item");
                                it.setType(::Const.Companions.TypeList["BGP_" + k]);
                                petItems.push(it);
                                local a = T.spawnUnit("scripts/entity/tactical/bgp_pet/bgp_pet_" + k, pets, pos[0], pos[1], false);
                                c.ok(a != null, "spawn undead orc pet " + k);
                                a.setItem(it);
                                a.getFlags().set("FH_Species", k);
                                a.getFlags().set("FH_Tribe", "orc_skullsplitter");
                                a.getFlags().set("FH_Raised", true);
                                if (k == "orc_bone_flayer") a.getFlags().set("FH_ScarKit", "dual");
                                F.saveFrontierPet(it, a);
                                F.loadFrontierPet(a);
                                c.eq(a.getFlags().get("FH_Species"), k, "undead orc pet roundtrip " + k);
                                refreshVisual(a);
                                T.ensureVisible(a, a.getTile());
                                units.push({ Actor = a, Tag = "pet_undead_" + k, ExpectPeople = true });
                            }
                        }
                        else if (page == "corpses_decals")
                        {
                            clearUnits();
                            // Spawn dedicated armed killers with real crossbow & javelin items so MV skill hooks have valid getItem().
                            local killerBolt = T.spawnUnit("scripts/entity/tactical/player", playerSide, x0 - 1, y0 + 2, false);
                            killerBolt.getItems().equip(::new("scripts/items/weapons/crossbow"));
                            local boltSkill = killerBolt.getSkills().getSkillByID("actives.shoot_bolt");
                            local killerJav = T.spawnUnit("scripts/entity/tactical/player", playerSide, x0 - 1, y0 + 3, false);
                            killerJav.getItems().equip(::new("scripts/items/weapons/javelin"));
                            local javSkill = killerJav.getSkills().getSkillByID("actives.throw_javelin");
                            c.ok(boltSkill != null && javSkill != null, "corpse killers armed with crossbow & javelin skills");
                            units.push({ Actor = killerBolt, Tag = "corpse_killer_bolt" });
                            units.push({ Actor = killerJav, Tag = "corpse_killer_jav" });

                            local victimSpecs = [
                                { Tag = "corpse_snatcher_plain", Script = "orc_scar_snatcher", Fatality = ::Const.FatalityType.None, Killer = killerBolt, Skill = null },
                                { Tag = "corpse_ravager_decap", Script = "orc_ironscar_ravager", Fatality = ::Const.FatalityType.Decapitated, Killer = killerBolt, Skill = null },
                                { Tag = "corpse_bloodfang_bolt", Script = "orc_bloodfang_boss", Fatality = ::Const.FatalityType.None, Killer = killerBolt, Skill = boltSkill },
                                { Tag = "corpse_skald_jav", Script = "wildman_skald", Fatality = ::Const.FatalityType.None, Killer = killerJav, Skill = javSkill },
                                { Tag = "corpse_firstborn_guts", Script = "barbarian_firstborn", Fatality = ::Const.FatalityType.Disemboweled, Killer = killerBolt, Skill = null },
                                { Tag = "corpse_khan_plain", Script = "barbarian_khan_boss", Fatality = ::Const.FatalityType.None, Killer = killerBolt, Skill = null },
                                { Tag = "corpse_conqueror_plain", Script = "skeleton_boss", Ascended = true, Phase = 2, Fatality = ::Const.FatalityType.None, Killer = killerBolt, Skill = null },
                                { Tag = "corpse_mammoth_decap", Script = "wild_tundra_mammoth", Fatality = ::Const.FatalityType.Decapitated, Killer = killerBolt, Skill = null },
                                { Tag = "corpse_rock_unhold", Script = "orc_rock_unhold", Fatality = ::Const.FatalityType.None, Killer = killerBolt, Skill = null },
                                { Tag = "corpse_bog_unhold", Script = "orc_bog_unhold", Fatality = ::Const.FatalityType.Disemboweled, Killer = killerBolt, Skill = null },
                                { Tag = "corpse_risen_flayer", Folder = "bgp_undead", Script = "bgp_undead_orc_bone_flayer", Fatality = ::Const.FatalityType.Decapitated, Killer = killerBolt, Skill = null },
                                { Tag = "corpse_risen_mammoth", Folder = "bgp_undead", Script = "bgp_undead_wild_tundra_mammoth", Fatality = ::Const.FatalityType.None, Killer = killerBolt, Skill = null }
                            ];
                            foreach (i, vs in victimSpecs)
                            {
                                local v = spawnActor(vs, i, 4, enemy);
                                local vTile = v.getTile();
                                v.kill(vs.Killer, vs.Skill, vs.Fatality, true);
                                local corpse = (vTile != null && vTile.Properties.has("Corpse")) ? vTile.Properties.get("Corpse") : null;
                                local hasCorpse = corpse != null;
                                c.ok(hasCorpse, "corpse spawned " + vs.Tag);
                                T.logPair("v46_corpse", {
                                    tag = vs.Tag, fatality = vs.Fatality,
                                    corpse = (hasCorpse && "CorpseName" in corpse) ? corpse.CorpseName : "none"
                                });
                            }
                            T.despawnUnit(killerBolt);
                            T.despawnUnit(killerJav);
                            units.clear();
                        }

                        T.lightArena();
                        cam.zoomTo(1.03, 2.0);
                        cam.setPos(center.Pos);
                        ::Tooltip.hide();

                        ::Time.scheduleEvent(::TimeUnit.Real, idx == 0 ? 1500 : (page == "air_takeoff" ? 1450 : 1050), function(_)
                        {
                            try
                            {
                                if (page != "corpses_decals")
                                {
                                    foreach (entry in units) inspectActor(entry, page);
                                }
                                ::Tooltip.hide();
                                cam.setPos(center.Pos);
                                T.logPair("screen_capture", { page = page });
                                ::Time.scheduleEvent(::TimeUnit.Real, 2200, render, idx + 1);
                            }
                            catch (e)
                            {
                                c.ok(false, "g182 inspect " + page + " " + e);
                                finish();
                            }
                        }, null);
                    }
                    catch (e)
                    {
                        c.ok(false, "g182 render " + idx + " " + e);
                        finish();
                    }
                };

                ::Time.scheduleEvent(::TimeUnit.Real, 1200, render, 0);
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
