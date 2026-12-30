// Item 5 live UI acceptance scaffold:
// Part A (World): tooltip hide/restore on closing Faction Intel, full-stash trades (northTrade/northCraft/tribal),
// long contract titles & long place names, populated allies/footLineup/northCraft layout metrics.
// Part B (Tactical): real Coherent GT resistance UI (wide 8-col, narrow 4+4 compact, icons, +/-/0%/immune,
// hover hint & mouseleave hide, ShowBreakdown toggle without persistence, Enabled=false, mount row, player tooltip).
local mod = ::Hooks.register("z_tmp_cavalry_test_g183", "1.0.0", "V4.6 UI and resistance acceptance");
local tipPin = null;
mod.hook("scripts/states/world_state", function(q)
{
    q.autosave = @(__original) function() {};
    q.saveCampaign = @(__original) function(...) {};
    q.onUpdate = @(__original) function()
    {
        local ret = __original();
        if (tipPin != null && !this.isInputLocked())
        {
            this.m.LastTileHovered = tipPin.Tile;
            this.m.LastEntityHovered = tipPin.Entity;
        }
        return ret;
    };
});
mod.queue([">mod_msu", ">mod_reforged", ">mod_pale_sovereign", ">mod_conquest", ">mod_stronghold", ">mod_elemental_reforged"], function()
{
    ::Hooks.registerJS("ui/mods/z_tmp_cavalry_fast_ui.js");
    ::include("cavalry_tests/common");
    local T = ::CavTest, S = ::PaleSovereign, F = S.FH, M = S.Mounts, E = ::Elemental;

    // While Step A1 pins a world entity for tooltip verification, suppress background world_state cursor-hover
    // mouseLeaveTile/mouseHoverTile/mouseEnterTile calls so MSU.NestedTooltip's SHOW timer isn't cancelled every frame.
    // ::Tooltip.hide() remains completely unblocked so F.openPanel() genuinely hides the live tooltip.
    mod.hook("scripts/ui/screens/tooltip/modules/tooltip", function(q)
    {
        q.mouseLeaveTile = @(__original) function()
        {
            if (tipPin != null) return;
            return __original();
        };
        q.mouseHoverTile = @(__original) function(...)
        {
            if (tipPin != null) return;
            local args = [this];
            args.extend(vargv);
            return __original.acall(args);
        };
        q.mouseEnterTile = @(__original) function(...)
        {
            if (tipPin != null) return;
            local args = [this];
            args.extend(vargv);
            return __original.acall(args);
        };
    });

    T.registerGroup(mod, "g183", {
        Title = "V4.6 UI and resistance acceptance", Kind = "world", Scenario = "scenario.pale_sovereign", Seed = "CAVTESTG15", Affixes = false,
        OnWorld = function(world, done)
        {
            local c = T.newChecker(), screen = world.getEventScreen(), user = world.getPlayer(), stash = ::World.Assets.getStash();
            local camp = F.site(F.getHub("barbarian")), campId = camp.getID().tostring();
            local tribe = F.getHub("orc_mirefang"), tribeSite = F.site(tribe);
            local chief = F.hubs("north")[0], court = F.getHub("court"), z = F.frontierState();
            local savedNames = {}, fillerItems = [], refitSeedItems = [], finished = false;
            local bdSetting = E.Mod.ModSettings.getSetting("ElementalPhys_ShowBreakdown");
            local origBreakdown = bdSetting.getValue();
            local sparseSetting = E.Mod.ModSettings.getSetting("ElementalPhys_SparseTooltip");
            local origSparse = sparseSetting.getValue();
            local attrSetting = ::ModMaxiTooltips.Mod.ModSettings.getSetting("TacticalTooltip_Attributes");
            local origAttrMode = attrSetting.getValue();
            local origLockedElem = ("ElementalPhys" in F.D.Locked) ? F.D.Locked.ElementalPhys : true;

            local function restoreAll()
            {
                tipPin = null;
                try
                {
                    bdSetting.set(origBreakdown, true, false);
                }
                catch (e) {}
                try
                {
                    sparseSetting.set(origSparse, true, false);
                }
                catch (eSp) {}
                try
                {
                    attrSetting.set(origAttrMode, true, false);
                }
                catch (eAt) {}
                try { F.D.Locked.ElementalPhys = origLockedElem; } catch (e) {}
                foreach (obj, oldName in savedNames)
                {
                    try { obj.setName(oldName); } catch (e) {}
                }
                savedNames.clear();
                foreach (it in fillerItems)
                {
                    try { stash.remove(it); } catch (e) {}
                }
                fillerItems.clear();
                foreach (it in refitSeedItems)
                {
                    try { stash.remove(it); } catch (e) {}
                }
                refitSeedItems.clear();
                try { F.collectPrizes(); } catch (e) {}
            }

            local function finishWorld(ts = null)
            {
                if (finished) return;
                finished = true;
                restoreAll();
                T.CombatLockEnd = false;
                T.finishCase(1830, "test_1830_ui_and_resistance", c);
                if (ts != null) done(ts);
                else done();
            }

            local function approach(site)
            {
                local t = F.departure(site);
                user.setPos(t == null ? site.getPos() : t.Pos);
            }

            // Prepare rich world state for Part A.
            F.D.Day = 126;
            world.setPause(true);
            S.set("IntroPending", 0);
            ::World.Assets.addMoney(190000);
            ::World.Assets.addBusinessReputation(2500);
            F.D.Court.Proof = "头目";
            F.D.Court.Invited = true;
            F.signPact();
            F.opinion("ui183", "trust", [50, 10]);
            z.NorthRelation = 86;
            F.syncNorth();
            local bHub = F.getHub("barbarian");
            foreach (k, v in { MammothHerd = 80, FrostEaglePool = 40, TribalWarband = 40 })
                F.credit(bHub, k, v);
            foreach (k, v in { WyvernBrood = 40, WarbandStock = 40 })
                F.credit(tribe, k, v);
            z.Intimidation[tribe.Kind] = 100;
            local rec = F.tribeLedger(tribe.Kind);
            rec.Last = 126;
            rec.Choice = "pending";
            rec.Trade = 0;
            rec.LastChange = "摧毁附属设施 +8（第 126 天）";
            foreach (h in F.hubs())
            {
                local s = F.site(h);
                if (s != null) s.setDiscovered(true);
                foreach (child in h.Children)
                {
                    local cs = F.entity(child.ID);
                    if (cs != null) cs.setDiscovered(true);
                }
            }
            if (court != null) court.Route = "necropolis";
            approach(camp);
            ::World.uncoverFogOfWar(camp.getTile().Pos, 500.0);

            // Seed beast crafting and tribal trade materials so northCraft and tribal are populated.
            local seedMaterials = [
                "scripts/items/misc/mammoth_hide",
                "scripts/items/misc/mammoth_tusk",
                "scripts/items/misc/rock_unhold_core",
                "scripts/items/misc/wyvern_scales_item",
                "scripts/items/misc/wyvern_venom_gland_item",
                "scripts/items/misc/frost_eagle_plumes_item"
            ];
            local tradeMaterial = null;
            foreach (p in seedMaterials)
            {
                local it = ::new(p);
                stash.add(it);
                if (p == "scripts/items/misc/wyvern_scales_item") tradeMaterial = it;
            }

            // ================================================================
            // Part B: Tactical Coherent GT resistance UI probes (runs after Part A).
            // ================================================================
            local function startTacticalPart()
            {
                T.CombatLockEnd = true;
                local enemy = ::Const.Faction.Enemy;
                local dummy = clone ::Const.World.Spawn.Troops.BanditThug;
                dummy.Faction <- enemy;
                dummy.Variant <- 0;

                T.startFlatCombat(world, "FH_Check_183", [dummy], function(ts)
                {
                    local tacScreen = ::Tactical.State.m.TacticalScreen;
                    local ar = T.prepareFlatArena(12, 9), x = ar.X + 4, y = ar.Y + 4;
                    local cam = ::Tactical.getCamera();
                    local spawned = [];

                    local function cleanupTac()
                    {
                        try { tacScreen.m.JSHandle.asyncCall("fhResistHide", null); } catch (e) {}
                        foreach (a in spawned)
                        {
                            if (a == null || ::MSU.isNull(a)) continue;
                            if (M.isMounted(a)) M.detach(a);
                            T.despawnUnit(a);
                        }
                        spawned.clear();
                    }

                    local function finishTac()
                    {
                        cleanupTac();
                        finishWorld(ts);
                    }

                    try
                    {
                        // 1. Ironscar Ravager (+25 phys, +5 magic, -15 fire, 0%, -15 necro) + 2 stack statuses.
                        local ravager = T.spawnUnit("scripts/entity/tactical/enemies/orc_ironscar_ravager", enemy, x, y, false);
                        F.frontAttributes(ravager, "orc_ironscar_ravager");
                        F.frontEquipment(ravager, "orc_ironscar_ravager");
                        local burn = E.counter(ravager, "elem_burning", "燃烧", 2);
                        burn.m.Layers.push(2);
                        burn.m.Layers.push(2);
                        local acid = E.counter(ravager, "elem_acid", "酸蚀", 5);
                        acid.m.Layers.push(2);
                        ravager.getSkills().update();
                        spawned.push(ravager);

                        // 2. Flamewing Wyvern Boss (Fire immune glyph).
                        local wyvern = T.spawnUnit("scripts/entity/tactical/enemies/bp_flamewing_wyvern_boss", enemy, x + 2, y, false);
                        wyvern.getSkills().update();
                        spawned.push(wyvern);

                        // 3. Mounted Khan on War Mammoth + Iron Spiked Barding (verifies mount row id=8781 & no mount phys resist).
                        local khan = T.spawnUnit("scripts/entity/tactical/enemies/barbarian_khan_boss", enemy, x + 4, y, false);
                        F.frontAttributes(khan, "barbarian_khan_boss");
                        F.frontEquipment(khan, "barbarian_khan_boss");
                        local mRec = M.newRecord("war_mammoth", { SkipTraits = true, Source = "ui183" });
                        M.putArmor(mRec, M.newArmorRecord("mammoth_iron_spiked_barding", { Source = "ui183" }));
                        M.attach(khan, mRec);
                        khan.getSkills().update();
                        spawned.push(khan);

                        // 4. Ghost with Pale Ghost Ward charges (verifies ward charges, sparse 3-cell bar, zero armor & Ignore morale hidden).
                        local ghost = T.spawnUnit("scripts/entity/tactical/enemies/ghost", enemy, x, y - 2, false);
                        ghost.getSkills().add(::new("scripts/skills/effects/pale_ghost_ward_effect"));
                        ghost.getSkills().update();
                        spawned.push(ghost);

                        // 4b. Unarmored bandit thug (all 0% resistances, zero head/body armor, human morale) for sparse empty hide + Attributes=None check.
                        local bareThug = T.spawnUnit("scripts/entity/tactical/enemies/bandit_thug", enemy, x + 2, y - 2, false);
                        foreach (slot in [::Const.ItemSlot.Head, ::Const.ItemSlot.Body, ::Const.ItemSlot.Offhand])
                        {
                            local oldIt = bareThug.getItems().getItemAtSlot(slot);
                            if (oldIt != null) bareThug.getItems().unequip(oldIt);
                        }
                        bareThug.getSkills().update();
                        spawned.push(bareThug);

                        // 5. Player brother with a weapon oil / elemental attack skill for .focused & A1 player tooltip check.
                        local bros = ::Tactical.Entities.getInstancesOfFaction(::Const.Faction.Player);
                        local bro = bros.len() > 0 ? bros[0] : null;
                        local focusSkill = null;
                        if (bro != null)
                        {
                            local wep = bro.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
                            if (wep == null)
                            {
                                wep = ::new("scripts/items/weapons/arming_sword");
                                bro.getItems().equip(wep);
                            }
                            foreach (sk in bro.getSkills().getAllSkillsOfType(::Const.SkillType.Active))
                            {
                                if (sk.isAttack()) { focusSkill = sk; break; }
                            }
                        }

                        T.lightArena();
                        cam.zoomTo(1.03, 2.0);
                        cam.setPos(ravager.getTile().Pos);

                        // Verify default SparseTooltip setting is true before overriding per-case.
                        c.eq(origSparse, true, "ElementalPhys_SparseTooltip defaults to true");

                        local cases = [
                            { Tag = "resist_wide_off", Actor = ravager, Skill = focusSkill, Narrow = false, ShowBreakdown = false, Sparse = false, AttrMode = "All", Enabled = true, Hover = 3, KeepHint = true },
                            { Tag = "resist_wide_on", Actor = ravager, Skill = focusSkill, Narrow = false, ShowBreakdown = true, Sparse = false, AttrMode = "All", Enabled = true, Hover = 0, KeepHint = true },
                            { Tag = "resist_narrow", Actor = ravager, Skill = focusSkill, Narrow = true, ShowBreakdown = true, Sparse = false, AttrMode = "All", Enabled = true, Hover = 1, KeepHint = true },
                            { Tag = "resist_immune", Actor = wyvern, Skill = null, Narrow = false, ShowBreakdown = true, Sparse = false, AttrMode = "All", Enabled = true, Hover = 2, KeepHint = true },
                            { Tag = "resist_mount", Actor = khan, Skill = null, Narrow = false, ShowBreakdown = false, Sparse = false, AttrMode = "All", Enabled = true, Hover = 0, KeepHint = true },
                            { Tag = "resist_ward", Actor = ghost, Skill = null, Narrow = false, ShowBreakdown = true, Sparse = false, AttrMode = "All", Enabled = true, Hover = 0, KeepHint = true },
                            { Tag = "resist_sparse_ghost", Actor = ghost, Skill = null, Narrow = true, ShowBreakdown = false, Sparse = true, AttrMode = "All", Enabled = true, Hover = 0, KeepHint = true },
                            { Tag = "resist_sparse_zero", Actor = bareThug, Skill = null, Narrow = true, ShowBreakdown = false, Sparse = true, AttrMode = "None", Enabled = true, Hover = -1, KeepHint = false },
                            { Tag = "resist_disabled", Actor = ravager, Skill = null, Narrow = false, ShowBreakdown = false, Sparse = false, AttrMode = "All", Enabled = false, Hover = -1, KeepHint = false }
                        ];
                        if (bro != null)
                            cases.push({ Tag = "resist_player", Actor = bro, Skill = focusSkill, Narrow = false, ShowBreakdown = true, Sparse = false, AttrMode = "All", Enabled = true, Hover = 0, KeepHint = true });

                        local rIdx = 0, runResist = null;
                        tacScreen.fhResistReport <- function(res)
                        {
                            if (rIdx >= cases.len()) return;
                            local cur = cases[rIdx];
                            try
                            {
                                c.eq(res.tag, cur.Tag, "resist probe order");
                                c.eq(res.error, "", "resist probe error " + cur.Tag + " " + res.error);
                                c.ok(!res.legacyPredict, "no legacy attack prediction text " + cur.Tag);
                                c.eq(res.tipCount, 0, "Plan 2 removed persistent .fh-res-tip " + cur.Tag);
                                c.eq(res.badValueStyle, 0, "black 13px resistance values in 36px columns " + cur.Tag);
                                c.ok(res.summaryText.find("右键锁定后悬停图标看明细") == null, "Plan 2 no tutorial text in box " + cur.Tag);
                                if (res.gridIconCount > 0)
                                    c.eq(res.badGridIconSize, 0, "Plan 4 collapsed grid icons 30x30 " + cur.Tag);
                                T.logPair("fh_resist_ui", {
                                    tag = cur.Tag, compact = res.compact, parentW = res.parentWidth,
                                    rows = res.rowCount, cells = res.cellCount, stacks = res.stackCount,
                                    layout = res.rowLayout, missing = res.missingIcons, badSize = res.badIconSize,
                                    iconW = res.iconWidth, iconH = res.iconHeight,
                                    columnW = res.columnWidth, valuePx = res.valueFont, badStyle = res.badValueStyle,
                                    gridIcons = res.gridIconCount, badGrid = res.badGridIconSize,
                                    hasAttr = res.hasAttrList, bars = res.barIds,
                                    overflow = res.overflowX, strong = res.strongCount, weak = res.weakCount,
                                    neutral = res.neutralCount, focused = res.focusedCount,
                                    hintVis = res.hintVisible, hintHid = res.hintHidOnLeave,
                                    keys = res.keys, values = res.values, mount = res.mountText
                                });

                                if (!cur.Enabled)
                                {
                                    c.ok(res.cellCount < 8, "ElementalPhys_Enabled=false hides zero channels (" + res.cellCount + ")");
                                    c.eq(res.missingIcons, 0, "disabled mode icons loaded");
                                }
                                else if (cur.Tag == "resist_sparse_zero")
                                {
                                    c.eq(res.boxCount, 0, "Plan 3 sparse hides entire resistance box on all-0% bare unit");
                                    c.ok(!res.hasAttrList, "Plan 2 TacticalTooltip_Attributes=None hides attribute list");
                                    c.eq(res.barIds.find("50"), null, "Plan 2 hides zero-max head armor bar on bare unit");
                                    c.eq(res.barIds.find("51"), null, "Plan 2 hides zero-max body armor bar on bare unit");
                                    c.ok(res.barIds.find("52") != null && res.barIds.find("53") != null, "bare human keeps HP and morale bars");
                                }
                                else if (cur.Tag == "resist_sparse_ghost")
                                {
                                    c.eq(res.boxCount, 1, "Plan 3 sparse renders resistance box on ghost");
                                    c.eq(res.cellCount, 3, "Plan 3 sparse renders only 3 non-zero/immune cells on ghost");
                                    c.eq(res.keys, "physical,fire,holy", "Plan 3 sparse ghost keys physical,fire,holy");
                                    c.eq(res.neutralCount, 0, "Plan 3 sparse hides 0% neutral cells");
                                    c.eq(res.rowCount, 1, "Plan 3 sparse 3 cells fit in 1 row");
                                    c.eq(res.rowLayout, "one_group", "Plan 3 sparse 3 cells single group");
                                    c.eq(res.missingIcons, 0, "Plan 3 sparse icons loaded");
                                    c.eq(res.badIconSize, 0, "Plan 3 sparse resistance icons 11x11");
                                    c.eq(res.overflowX, 0, "Plan 3 sparse no horizontal overflow");
                                    c.ok(res.hasAttrList, "Plan 2 TacticalTooltip_Attributes=All shows attribute list");
                                    c.eq(res.barIds.find("50"), null, "Plan 2 hides zero-max head armor bar on ghost");
                                    c.eq(res.barIds.find("51"), null, "Plan 2 hides zero-max body armor bar on ghost");
                                    c.eq(res.barIds.find("53"), null, "Plan 2 hides MoraleState.Ignore morale bar on ghost");
                                    c.ok(res.hintVisible && res.hintHidOnLeave, "Plan 3 sparse hover hint shows and hides");
                                }
                                else
                                {
                                    c.eq(res.boxCount, 1, "resistance box rendered " + cur.Tag);
                                    c.eq(res.cellCount, 8, "8 resistance columns " + cur.Tag);
                                    c.eq(res.keys, "physical,magic,fire,ice,thunder,acid,holy,necro", "8 icon keys order " + cur.Tag);
                                    c.eq(res.missingIcons, 0, "all resistance & stack icons loaded " + cur.Tag);
                                    c.eq(res.badIconSize, 0, "all resistance icons 11x11 " + cur.Tag);
                                    c.eq(res.overflowX, 0, "no horizontal overflow " + cur.Tag);
                                    if (cur.ShowBreakdown)
                                        c.ok(res.summaryText.find("来源：") != null, "A1 ShowBreakdown=true shows persistent summary " + cur.Tag);
                                    else
                                        c.ok(res.summaryText.find("来源：") == null, "A1 ShowBreakdown=false hides persistent summary " + cur.Tag);
                                    if (cur.Narrow)
                                    {
                                        c.ok(res.compact, "narrow tooltip uses .compact " + cur.Tag);
                                        c.eq(res.rowLayout, "two_rows", "narrow 4+4 two rows " + cur.Tag);
                                    }
                                    else
                                    {
                                        c.ok(!res.compact, "wide tooltip is not .compact " + cur.Tag);
                                        c.eq(res.rowLayout, "single_row", "wide 8-column single row " + cur.Tag);
                                    }
                                    c.ok(res.hintVisible, "hover shows .fh-res-hint " + cur.Tag);
                                    c.ok(res.hintHidOnLeave, "mouseleave hides .fh-res-hint " + cur.Tag);

                                    if (cur.Tag == "resist_wide_off")
                                    {
                                        c.ok(res.strongCount >= 1 && res.weakCount >= 1, "positive and negative classes on ravager");
                                        c.ok(res.stackCount >= 2, "status stack badges rendered on ravager");
                                        c.ok(res.hintText.find("冰霜抗性") != null, "ice snowflake hover shows Chinese name");
                                        c.ok(res.hintText.find("先天") == null, "ShowBreakdown=false hides source lines");
                                        if (focusSkill != null) c.ok(res.focusedCount >= 1, "selected attack highlights channel");
                                    }
                                    if (cur.Tag == "resist_wide_on")
                                    {
                                        c.ok(res.hintText.find("物理抗性") != null, "physical shield hover shows Chinese name");
                                        c.ok(res.hintText.find("先天") != null, "ShowBreakdown=true shows innate breakdown");
                                        c.ok(res.hintText.find("酸蚀") != null, "ShowBreakdown=true shows status breakdown");
                                    }
                                    if (cur.Tag == "resist_narrow")
                                    {
                                        c.ok(res.hintText.find("魔法抗性") != null && res.hintText.find("六系已计入魔法抗性") != null, "magic hover explains 6-school folding");
                                    }
                                    if (cur.Tag == "resist_immune")
                                    {
                                        c.ok(res.values.find("⊘") != null && res.hintText.find("免疫") != null, "wyvern fire immunity glyph and hover");
                                    }
                                    if (cur.Tag == "resist_mount")
                                    {
                                        c.ok(res.mountText.find("战争猛犸") != null, "Plan 2 mounted khan merges riderLine with mount name");
                                        c.ok(res.mountText.find("冰+40%") != null && res.mountText.find("雷−15%") != null, "Plan 2 riderLine merges non-zero mount elemental resistances");
                                        c.ok(res.mountText.find("物理") == null, "Plan 2 riderLine excludes mount physical resistance");
                                    }
                                    if (cur.Tag == "resist_ward")
                                    {
                                        c.ok(res.strongCount >= 1 && res.weakCount >= 1 && res.neutralCount >= 1, "positive/negative/zero classes on ghost ward");
                                        c.ok(res.hintText.find("灵体物理护盾") != null, "ghost ward charges shown in physical hover");
                                    }
                                    if (cur.Tag == "resist_player")
                                    {
                                        c.eq(res.focusedCount, 0, "A1 friendly player tooltip suppresses attack highlight");
                                    }
                                }

                                // Capture screenshots for visual inspection (wide/narrow/sparse/mount/immune/disabled/player).
                                local captureTags = ["resist_wide_off", "resist_wide_on", "resist_narrow", "resist_immune", "resist_mount", "resist_sparse_ghost", "resist_sparse_zero", "resist_disabled", "resist_player"];
                                local doCapture = captureTags.find(cur.Tag) != null;
                                if (doCapture) T.logPair("screen_capture", { page = cur.Tag });
                                ++rIdx;
                                ::Time.scheduleEvent(::TimeUnit.Real, doCapture ? 1900 : 450, runResist, null);
                            }
                            catch (e)
                            {
                                c.ok(false, "resist check " + cur.Tag + " " + e);
                                finishTac();
                            }
                        };

                        runResist = function(_)
                        {
                            try
                            {
                                if (rIdx >= cases.len()) { finishTac(); return; }
                                local cur = cases[rIdx];
                                bdSetting.set(cur.ShowBreakdown, true, false);
                                sparseSetting.set(cur.Sparse, true, false);
                                attrSetting.set(cur.AttrMode, true, false);
                                F.D.Locked.ElementalPhys = cur.Enabled;
                                local data = cur.Actor.getTooltip(cur.Skill);
                                c.ok(data != null && data.len() > 0, "built tooltip data " + cur.Tag);
                                if (cur.Tag == "resist_mount")
                                {
                                    foreach (row in data)
                                    {
                                        c.ok(!("id" in row) || row.id != 8781, "Plan 2 removed standalone id=8781 mount resistance row");
                                        if ("id" in row && row.id >= 200 && row.id < 300 && "text" in row && typeof row.text == "string")
                                            c.eq(row.text.find("骑乘："), null, "Plan 2 deduplicates racial.pale_mounted from Effects");
                                    }
                                }
                                if (cur.Tag == "resist_wide_off")
                                {
                                    foreach (row in data)
                                        if ("id" in row && row.id >= 200 && row.id < 300 && "text" in row && typeof row.text == "string")
                                            c.ok(row.text.find("燃烧") == null && row.text.find("酸蚀") == null, "Plan 2 deduplicates elem_burning/elem_acid from Effects");
                                }
                                if (cur.Tag == "resist_player")
                                {
                                    foreach (row in data) c.ok(!("id" in row) || row.id != 8782, "A1 player tooltip suppresses cross-layer red warning");
                                }
                                tacScreen.m.JSHandle.asyncCall("fhResistProbe", {
                                    tag = cur.Tag,
                                    narrow = cur.Narrow,
                                    hoverIndex = cur.Hover,
                                    keepHint = cur.KeepHint,
                                    data = data
                                });
                            }
                            catch (e)
                            {
                                c.ok(false, "runResist " + rIdx + " " + e);
                                finishTac();
                            }
                        };

                        ::Time.scheduleEvent(::TimeUnit.Real, 1000, runResist, null);
                    }
                    catch (e)
                    {
                        c.ok(false, "g183 tactical setup " + e);
                        finishTac();
                    }
                });
            }

            // ================================================================
            // Part A: World UI — tooltip recovery, full-stash trade, long names & populated pages.
            // ================================================================
            local layoutPages = [
                ["full_stash_northTrade", "northTrade", "北地换物场", campId, ""],
                ["full_stash_northCraft", "northCraft", "北地剥制师", campId, ""],
                ["full_stash_tribal", "tribal", "部落往来", tribe.UID, ""],
                ["long_jobs", "jobs", "合同与求援", "", ""],
                ["long_sites", "sites", "据点与设施", "", ""],
                ["long_allies", "allies", "占领与随军", "", ""],
                ["long_footLineup", "footLineup", "徒步应战", campId, ""],
                ["a6_facilities", "facilities", "附属设施", chief.UID, ""],
                ["c2_northBlood", "northBlood", "血盟荣典", campId, ""],
                ["a2_ironRefit", "ironRefit", "黑铁改兵", campId, ""]
            ];
            local lIdx = 0, runLayout = null, tipStage = 0;

            local function fillStashCompletely()
            {
                local guard = 0;
                while (stash.hasEmptySlot() && guard < 400)
                {
                    local it = ::new("scripts/items/accessory/bandage_item");
                    stash.add(it);
                    fillerItems.push(it);
                    ++guard;
                }
                c.ok(!stash.hasEmptySlot(), "stash filled completely (" + fillerItems.len() + " fillers)");
            }

            local function releaseFillerSlots()
            {
                foreach (it in fillerItems) stash.remove(it);
                fillerItems.clear();
                c.ok(stash.hasEmptySlot(), "filler slots cleared");
            }

            screen.fhLayoutReport <- function(data)
            {
                if (lIdx >= layoutPages.len()) return;
                local row = layoutPages[lIdx], tag = row[0];
                try
                {
                    c.eq(data.page, tag, "layout page order");
                    c.ok(data.nodes > 0 && data.error == "", "layout metrics " + tag + " " + data.error);
                    c.ok(data.rows > 0, "populated rows " + tag + " (rows=" + data.rows + ")");
                    T.logPair("fh_metrics_183", {
                        view = tag, rows = data.rows, nodes = data.nodes,
                        clip = data.clip, short = data.short, missing = data.missing, types = data.types
                    });
                    if (data.sample != "") ::logInfo("[FH_BOUNDS_183] " + tag + " " + data.sample);
                    c.eq(data.short, 0, "no truncated labels " + tag + " " + data.types);
                    c.eq(data.missing, 0, "no missing artwork " + tag);
                    c.eq(data.clip, 0, "no clipped controls " + tag + " " + data.types);
                    T.logPair("screen_capture", { page = tag });
                    ++lIdx;
                    ::Time.scheduleEvent(::TimeUnit.Real, 2000, runLayout, null);
                }
                catch (e)
                {
                    c.ok(false, "layout report " + tag + " " + e);
                    finishWorld();
                }
            };

            runLayout = function(_)
            {
                try
                {
                    if (lIdx >= layoutPages.len())
                    {
                        F.uiFinish();
                        releaseFillerSlots();
                        foreach (obj, oldName in savedNames) obj.setName(oldName);
                        savedNames.clear();
                        if ("ui183" in z.Contracts) { delete z.Contracts.ui183; delete z.Job; }
                        ::Time.scheduleEvent(::TimeUnit.Real, 700, function(_) { startTacticalPart(); }, null);
                        return;
                    }
                    local row = layoutPages[lIdx], tag = row[0], view = row[1];

                    if (tag == "full_stash_northTrade")
                    {
                        approach(camp);
                        fillStashCompletely();
                        // Exercise real full-stash trades: item, mount armor (pending), mount (pending).
                        local pendBefore = M.getPending().len();
                        local pFur = F.northPrice(F.NorthGoods.fur);
                        local pHar = F.northPrice(F.NorthGoods.harness);
                        local pEle = F.northPrice(F.NorthGoods.elephant);
                        c.ok(F.northTrade(camp, "fur", false, pFur), "full-stash northTrade item");
                        c.ok(F.northTrade(camp, "harness", false, pHar), "full-stash northTrade mount armor");
                        c.ok(F.northTrade(camp, "elephant", false, pEle), "full-stash northTrade mount");
                        c.ok(M.getPending().len() >= pendBefore + 2, "full-stash mount & barding safely queued to pending");
                    }
                    else if (tag == "full_stash_tribal")
                    {
                        approach(tribeSite);
                        // Exercise real full-stash tribalTribute and tribalTrade without silent loss.
                        local tribRes = F.tribalTribute(tribe);
                        c.ok(tribRes == true, "full-stash tribalTribute succeeded");
                        local tKey = "tribute." + tribe.Kind;
                        if (tKey in F.D.Rewards)
                        {
                            c.ok(F.D.Rewards[tKey].State == "reserved_pending" || F.D.Rewards[tKey].State == "delivered", "tribute safely tracked");
                            c.eq(F.D.Rewards[tKey].Parts.len(), 3, "A3 mirefang tribute pack holds 1 egg + 2 oils");
                        }
                        if (tradeMaterial != null)
                        {
                            local trRes = F.tribalTrade(tribe, tradeMaterial, false);
                            c.ok(trRes == true, "full-stash tribalTrade succeeded");
                        }
                        // Reset cooldown/choice just for visual rendering of populated tribal panel.
                        rec.Choice = "pending";
                        rec.Trade = 0;
                    }
                    else if (tag == "long_jobs")
                    {
                        releaseFillerSlots();
                        local delivered = F.collectPrizes();
                        T.logPair("full_stash_collect", { delivered = delivered });
                        approach(camp);
                        // Stress-test long contract titles and extra-long Chinese settlement/hub names.
                        savedNames[camp] <- camp.getName();
                        camp.setName("极北冰原霜鬃大帐联合防线前沿补给总营");
                        savedNames[tribeSite] <- tribeSite.getName();
                        tribeSite.setName("腐鳞毒沼氏族双足飞龙峭壁巨巢外围泥沼祭坛");
                        local spec = F.FrontSpecs.bc4;
                        z.Job <- "ui183";
                        z.Contracts.ui183 <- {
                            State = "active", Key = "bc4", UID = "ui183",
                            Title = spec.Name + " · 极北冻河崩雷联合围剿防线最终军令",
                            Goal = spec.Goal + "，并在腐鳞毒沼氏族双足飞龙峭壁巨巢外围完成补给护送",
                            Target = camp.getID(), End = 152, Pay = spec.Pay,
                            Bonus = "大汗首通战利品与自由攻打共用，完成后同步结算北地血盟声望。",
                            North = true, Advance = 600
                        };
                    }
                    else if (tag == "long_footLineup")
                    {
                        if (F.Window == null && !F.openPanel(null, "front")) throw "reopen panel for footLineup";
                        F.Window.Picks.clear();
                        F.Window.Form = "pit";
                    }
                    else if (tag == "a6_facilities")
                    {
                        foreach (obj, oldName in savedNames) obj.setName(oldName);
                        savedNames.clear();
                        if ("ui183" in z.Contracts) { delete z.Contracts.ui183; delete z.Job; }
                    }
                    else if (tag == "c2_northBlood")
                    {
                        approach(camp);
                    }
                    else if (tag == "a2_ironRefit")
                    {
                        approach(camp);
                        local ing = ::new("scripts/items/misc/orc_black_iron_ingot");
                        local axe = ::new("scripts/items/weapons/greenskins/orc_axe");
                        stash.add(ing); stash.add(axe);
                        refitSeedItems.push(ing); refitSeedItems.push(axe);
                    }

                    if (F.Window == null && !F.openPanel(null, "front")) throw "open panel " + tag;
                    if (!F.windowPage(view, row[2], row[3], row[4], false)) throw "windowPage failed " + tag;
                    local m = F.displayWindow();
                    c.ok(m.rows.len() > 0, "squirrel rows populated " + tag);
                    if (tag == "a6_facilities")
                    {
                        local sawReward = false;
                        foreach (r in m.rows) if ("body" in r && r.body.find("拆毁回报") != null) sawReward = true;
                        c.ok(sawReward, "A6 facilities rows render demolish reward preview");
                    }
                    if (tag == "c2_northBlood") c.eq(m.rows.len(), 4, "C2 northBlood renders 2 aid squads + 2 arena modes");
                    if (tag == "a2_ironRefit") c.ok(m.rows.len() >= 1, "A2 ironRefit renders eligible orc weapon row");
                    c.ok(F.uiPush("openFactionMap", m), "openFactionMap " + tag);
                    c.ok(F.uiPush("fhCheckLayout", tag), "fhCheckLayout " + tag);
                }
                catch (e)
                {
                    c.ok(false, "runLayout " + lIdx + " " + e);
                    finishWorld();
                }
            };

            local tipTarget = camp;
            local tipMode = "tile-entity";

            local function queryTargetTip(target)
            {
                local out = { Mode = "none", Data = null, Diag = "" };
                if (target == null) return out;
                local tid = target.getID();
                // World-map settlements/locations/parties use contentType "tile-entity" -> onQueryEntityTooltipData([id, true]).
                try
                {
                    local d = ::Tooltip.onQueryEntityTooltipData([tid, true]);
                    if (d != null && typeof d == "array" && d.len() > 0)
                    {
                        out.Mode = "tile-entity";
                        out.Data = d;
                        return out;
                    }
                    out.Diag += "entArr=" + (d == null ? "null" : ("len" + d.len())) + ";";
                }
                catch (e1) { out.Diag += "entArrErr=" + e1 + ";"; }
                try
                {
                    local d2 = ::Tooltip.onQueryEntityTooltipData(tid, true);
                    if (d2 != null && typeof d2 == "array" && d2.len() > 0)
                    {
                        out.Mode = "tile-entity";
                        out.Data = d2;
                        return out;
                    }
                    out.Diag += "ent2=" + (d2 == null ? "null" : ("len" + d2.len())) + ";";
                }
                catch (e2) { out.Diag += "ent2Err=" + e2 + ";"; }
                try
                {
                    local d3 = ::Tooltip.onQueryTileTooltipData();
                    if (d3 != null && typeof d3 == "array" && d3.len() > 0)
                    {
                        out.Mode = "tile";
                        out.Data = d3;
                        return out;
                    }
                    out.Diag += "tile=" + (d3 == null ? "null" : ("len" + d3.len())) + ";";
                }
                catch (e3) { out.Diag += "tileErr=" + e3 + ";"; }
                local evs = null;
                try { evs = ::TooltipScreen.m.TooltipEvents; } catch (eEv) {}
                if (evs != null)
                {
                    foreach (fn in ["strategic_queryEntityTooltipData", "world_queryEntityTooltipData", "general_queryEntityTooltipData"])
                    {
                        if (fn in evs)
                        {
                            try
                            {
                                local d4 = evs[fn](tid, true);
                                if (d4 != null && typeof d4 == "array" && d4.len() > 0)
                                {
                                    out.Mode = "tile-entity";
                                    out.Data = d4;
                                    out.Diag += fn + "=ok;";
                                    return out;
                                }
                            }
                            catch (e4) { out.Diag += fn + "Err=" + e4 + ";"; }
                        }
                    }
                    foreach (fn in ["strategic_queryTileTooltipData", "world_queryTileTooltipData", "general_queryTileTooltipData"])
                    {
                        if (fn in evs)
                        {
                            try
                            {
                                local d5 = evs[fn]();
                                if (d5 != null && typeof d5 == "array" && d5.len() > 0)
                                {
                                    out.Mode = "tile";
                                    out.Data = d5;
                                    out.Diag += fn + "=ok;";
                                    return out;
                                }
                            }
                            catch (e5) { out.Diag += fn + "Err=" + e5 + ";"; }
                        }
                    }
                }
                return out;
            }

            local function pinAndQueryWorldTip(stageTag)
            {
                local candidates = [camp];
                try
                {
                    local towns = ::World.EntityManager.getSettlements();
                    if (towns != null && towns.len() > 0) candidates.push(towns[0]);
                }
                catch (eT) {}
                local best = { Mode = "none", Data = null, Diag = "" };
                foreach (cand in candidates)
                {
                    if (cand == null) continue;
                    ::World.uncoverFogOfWar(cand.getTile().Pos, 500.0);
                    try { cand.setDiscovered(true); } catch (eD) {}
                    try { cand.setVisibleInFogOfWar(true); } catch (eV) {}
                    tipPin = { Tile = cand.getTile(), Entity = cand };
                    world.m.LastTileHovered = cand.getTile();
                    world.m.LastEntityHovered = cand;
                    local q = queryTargetTip(cand);
                    best = q;
                    if (q.Data != null && q.Data.len() > 0)
                    {
                        tipTarget = cand;
                        tipMode = q.Mode;
                        ::World.getCamera().setPos(cand.getPos());
                        break;
                    }
                }
                T.logPair("world_tip_query", {
                    stage = stageTag,
                    mode = best.Mode,
                    rows = best.Data != null ? best.Data.len() : 0,
                    targetId = tipTarget != null ? tipTarget.getID() : -1,
                    diag = best.Diag
                });
                return best;
            }

            // Step A1: Verify world-map tooltip hides when opening Faction Intel and restores after closing.
            screen.fhWorldTipReport <- function(res)
            {
                try
                {
                    c.ok(res.ok && res.error == "", "world tip probe " + res.tag + " " + res.error);
                    T.logPair("world_tip_state", {
                        tag = res.tag, visible = res.visible, textLen = res.textLen,
                        source = ("source" in res) ? res.source : "",
                        stackLen = ("stackLen" in res) ? res.stackLen : -1,
                        sample = res.sample
                    });
                    if (tipStage == 0)
                    {
                        c.ok(res.visible && res.textLen > 0, "world tooltip visible before opening intel");
                        T.logPair("screen_capture", { page = "world_tip_before" });
                        tipStage = 1;
                        ::Time.scheduleEvent(::TimeUnit.Real, 1200, function(_)
                        {
                            c.ok(F.openPanel(null, "front"), "open intel panel hides world tooltip");
                            F.uiPush("fhWorldTipProbe", { mode = "check", tag = "world_tip_during_intel" });
                        }, null);
                    }
                    else if (tipStage == 1)
                    {
                        c.ok(!res.visible, "world tooltip hidden while intel panel is open");
                        tipStage = 2;
                        ::Time.scheduleEvent(::TimeUnit.Real, 500, function(_)
                        {
                            F.uiFinish();
                            c.ok(!world.isInputLocked(), "world unlocked after closing intel");
                            // Wait briefly so closeFactionMap finishes removing .fh-world-mode before re-hovering map.
                            ::Time.scheduleEvent(::TimeUnit.Real, 300, function(_)
                            {
                                local qRestored = pinAndQueryWorldTip("restored");
                                c.ok(qRestored.Data != null && qRestored.Data.len() > 0, "world tooltip query non-empty after closing intel");
                                F.uiPush("fhWorldTipProbe", {
                                    mode = "show", tag = "world_tip_restored",
                                    tipMode = tipMode, entityId = tipTarget != null ? tipTarget.getID() : null
                                });
                            }, null);
                        }, null);
                    }
                    else if (tipStage == 2)
                    {
                        c.ok(res.visible && res.textLen > 0, "world tooltip restored after closing intel");
                        T.logPair("screen_capture", { page = "world_tip_restored" });
                        tipStage = 3;
                        ::Time.scheduleEvent(::TimeUnit.Real, 1400, function(_)
                        {
                            tipPin = null;
                            world.m.LastTileHovered = null;
                            world.m.LastEntityHovered = null;
                            F.uiPush("fhWorldTipProbe", { mode = "hide", tag = "world_tip_cleanup" });
                        }, null);
                    }
                    else
                    {
                        ::Time.scheduleEvent(::TimeUnit.Real, 400, runLayout, null);
                    }
                }
                catch (e)
                {
                    c.ok(false, "world tip stage " + tipStage + " " + e);
                    finishWorld();
                }
            };

            ::Time.scheduleEvent(::TimeUnit.Real, 1800, function(_)
            {
                local qBefore = pinAndQueryWorldTip("before");
                c.ok(qBefore.Data != null && qBefore.Data.len() > 0, "world tooltip query non-empty before opening intel");
                c.ok(F.uiPush("fhWorldTipProbe", {
                    mode = "show", tag = "world_tip_before",
                    tipMode = tipMode, entityId = tipTarget != null ? tipTarget.getID() : null
                }), "trigger initial world tooltip");
            }, null);
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
