// Cavalry Test Group G15: Phase P5 All 43 World-Map Random Events Functional, Prose, Options, Rewards, Cooldowns, Banshee Orthogonality & CoherentUI Banner Suite (§5.4 & §8.2 P5).
// Covers #132..#136:
//   #132: All 43 event.pale_evt_* scripts registered in ::World.Events, non-empty Chinese titles, multi-day cooldowns,
//         43 unique 640x256 banner filenames, 0 collisions with existing 36 pale_* events, and 0 banned #142 terms.
//   #133: Force-fire ALL 43 events & EVERY unlocked option (~125 option branches):
//         onPrepare + onPrepareVariables + Screen A getMainText (250-400 CJK chars incl. both un-ascended & ascended Lich
//         prose branches on #21 pale_evt_mentor_sky_gaze), every Option getResult(ev) -> Screen B outcome prose & reward/effect
//         application, Group-A acquisition verification (#1 tamed_eagle/desert_eagle + eagle_feathers, #2 carrion_vulture +
//         ash_vulture_feathers, #3 pegasus + Pale-only undead_pegasus, #11 wyvern_scales), and clean onClear() teardown.
//   #134: #12 event.pale_evt_night_scavengers ("暗洞蝠与亡灵鸦的夜林拾遗") strict Banshee follower orthogonality:
//         verifies 0 mutation to player_party.getVisionRadius() (day & night) and Banshee wary-distance parameters across
//         Banshee L0 and L5, while confirming Banshee >= 1 activates dedicated wail prose and suppresses the 25% bandit scratch.
//   #135: Live onUpdateScore() gating checks: PaleFlight_Enabled == false zeroes flight-dependent events, non-Pale origin
//         (S.isActive() == false) zeroes Group D/E/F Mentor events while allowing Group A acquisition events, and #38
//         event.pale_evt_mentor_lich_cloak enforces Ascended Lich requirement + one-time unique PaleEvt.MentorLichCloakFired lock.
//   #136: Live CoherentUI image loading verification across all 43 coui://gfx/ui/events/pale/*.jpg event banners (640x256, 0 missing).

local mod = ::Hooks.register("z_tmp_cavalry_test_g15", "1.0.0", "Cavalry Test Group G15 P5 Events");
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
    q.onCavTestP34UIResult <- function( _report )
    {
        if ("CavTest" in ::getroottable())
            ::CavTest.LastP34UIReport <- _report;
    };
});

mod.queue([">mod_msu", ">mod_local_rules", ">mod_modular_vanilla", ">mod_reforged", ">mod_pale_sovereign"], function()
{
    ::include("cavalry_tests/common");
    local T = ::CavTest;
    local S = ::PaleSovereign;
    local M = S.Mounts;
    local F = S.Flight;

    local ALL_43_P5_EVENTS = [
        // Group A (3): Flying Mount World Acquisition
        { ID = "event.pale_evt_eagle_eyrie",                    Banner = "evt_flight_eagle_eyrie.jpg",          MinCD = 35.0, Group = "A" },
        { ID = "event.pale_evt_sand_vulture",                   Banner = "evt_flight_sand_vulture.jpg",         MinCD = 35.0, Group = "A" },
        { ID = "event.pale_evt_wounded_pegasus",                Banner = "evt_flight_wounded_pegasus.jpg",      MinCD = 80.0, Group = "A" },
        // Group B (9): Pet / Flying Mount x Undead / Living Daily Interactions
        { ID = "event.pale_evt_wings_fright",                   Banner = "evt_flight_wings_fright.jpg",         MinCD = 20.0, Group = "B" },
        { ID = "event.pale_evt_bone_chewer",                    Banner = "evt_pet_bone_chewer.jpg",             MinCD = 20.0, Group = "B" },
        { ID = "event.pale_evt_consecrated_refusal",            Banner = "evt_mount_consecrated_refusal.jpg",   MinCD = 25.0, Group = "B" },
        { ID = "event.pale_evt_bone_wing_watch",                Banner = "evt_flight_bone_watch.jpg",           MinCD = 20.0, Group = "B" },
        { ID = "event.pale_evt_grooming_bones",                 Banner = "evt_mount_grooming_bones.jpg",        MinCD = 20.0, Group = "B" },
        { ID = "event.pale_evt_rain_rotted_wings",              Banner = "evt_flight_rain_rotted.jpg",          MinCD = 20.0, Group = "B" },
        { ID = "event.pale_evt_raptor_vs_vulture",              Banner = "evt_flight_raptor_vulture.jpg",       MinCD = 20.0, Group = "B" },
        { ID = "event.pale_evt_wyvern_molt",                    Banner = "evt_flight_wyvern_molt.jpg",          MinCD = 35.0, Group = "B" },
        { ID = "event.pale_evt_night_scavengers",               Banner = "evt_flight_night_scavengers.jpg",     MinCD = 20.0, Group = "B" },
        // Group C (5): Ground Mount Family Interactions
        { ID = "event.pale_evt_camel_startles_horse",           Banner = "evt_mount_camel_horse.jpg",           MinCD = 20.0, Group = "C" },
        { ID = "event.pale_evt_stubborn_boar",                  Banner = "evt_mount_stubborn_boar.jpg",         MinCD = 20.0, Group = "C" },
        { ID = "event.pale_evt_spider_silk_morning",            Banner = "evt_mount_spider_silk.jpg",           MinCD = 20.0, Group = "C" },
        { ID = "event.pale_evt_serpent_shedding",               Banner = "evt_mount_serpent_shed.jpg",          MinCD = 20.0, Group = "C" },
        { ID = "event.pale_evt_hellhound_wolf_howl",            Banner = "evt_mount_hellhound_howl.jpg",        MinCD = 20.0, Group = "C" },
        // Group D (9): Necromancer Mentor x Pets / Flying & Ground Mounts
        { ID = "event.pale_evt_mentor_crow_seal",               Banner = "evt_mentor_crow_seal.jpg",            MinCD = 20.0, Group = "D" },
        { ID = "event.pale_evt_mentor_desk_pet",                Banner = "evt_mentor_desk_pet.jpg",             MinCD = 20.0, Group = "D" },
        { ID = "event.pale_evt_mentor_bone_cracks",             Banner = "evt_mentor_bone_cracks.jpg",          MinCD = 25.0, Group = "D" },
        { ID = "event.pale_evt_mentor_sky_gaze",                Banner = "evt_mentor_sky_gaze.jpg",             MinCD = 25.0, Group = "D" },
        { ID = "event.pale_evt_mentor_holy_stare",              Banner = "evt_mentor_holy_stare.jpg",           MinCD = 25.0, Group = "D" },
        { ID = "event.pale_evt_mentor_nightmare_hooves",        Banner = "evt_mentor_nightmare_hooves.jpg",     MinCD = 20.0, Group = "D" },
        { ID = "event.pale_evt_mentor_wolfking_howl",           Banner = "evt_mentor_wolfking_howl.jpg",        MinCD = 20.0, Group = "D" },
        { ID = "event.pale_evt_mentor_serpent_obelisk",         Banner = "evt_mentor_serpent_obelisk.jpg",      MinCD = 20.0, Group = "D" },
        { ID = "event.pale_evt_mentor_boar_cellar",             Banner = "evt_mentor_boar_cellar.jpg",          MinCD = 20.0, Group = "D" },
        // Group E (10): Necromancer Mentor x Undead Subordinates
        { ID = "event.pale_evt_mentor_soulbound_ink",           Banner = "evt_mentor_soulbound_ink.jpg",        MinCD = 20.0, Group = "E" },
        { ID = "event.pale_evt_mentor_snow_wall",               Banner = "evt_mentor_snow_wall.jpg",            MinCD = 20.0, Group = "E" },
        { ID = "event.pale_evt_mentor_empty_mug",               Banner = "evt_mentor_empty_mug.jpg",            MinCD = 20.0, Group = "E" },
        { ID = "event.pale_evt_mentor_t2_ghost",                Banner = "evt_mentor_t2_ghost.jpg",             MinCD = 20.0, Group = "E" },
        { ID = "event.pale_evt_mentor_headless_oath",           Banner = "evt_mentor_headless_oath.jpg",        MinCD = 20.0, Group = "E" },
        { ID = "event.pale_evt_mentor_skeleton_lord",           Banner = "evt_mentor_skeleton_lord.jpg",        MinCD = 20.0, Group = "E" },
        { ID = "event.pale_evt_mentor_t3_ghost",                Banner = "evt_mentor_t3_ghost.jpg",             MinCD = 20.0, Group = "E" },
        { ID = "event.pale_evt_mentor_heavy_zombie",            Banner = "evt_mentor_heavy_zombie.jpg",         MinCD = 20.0, Group = "E" },
        { ID = "event.pale_evt_mentor_swift_spar",              Banner = "evt_mentor_swift_spar.jpg",           MinCD = 20.0, Group = "E" },
        { ID = "event.pale_evt_mentor_ranged_skeleton",         Banner = "evt_mentor_ranged_skeleton.jpg",      MinCD = 20.0, Group = "E" },
        // Group F (7): Necromancer Mentor x Living Mercenaries (LivingCraftDefs)
        { ID = "event.pale_evt_mentor_afterlife_pact",          Banner = "evt_mentor_afterlife_pact.jpg",       MinCD = 25.0, Group = "F" },
        { ID = "event.pale_evt_mentor_lich_cloak",              Banner = "evt_mentor_lich_cloak.jpg",           MinCD = 900.0, Group = "F" },
        { ID = "event.pale_evt_mentor_tailor_anatomist",        Banner = "evt_mentor_tailor_anatomist.jpg",     MinCD = 20.0, Group = "F" },
        { ID = "event.pale_evt_mentor_smith_miner_mason",       Banner = "evt_mentor_smith_miner.jpg",          MinCD = 20.0, Group = "F" },
        { ID = "event.pale_evt_mentor_historian_peddler_noble", Banner = "evt_mentor_historian_noble.jpg",      MinCD = 20.0, Group = "F" },
        { ID = "event.pale_evt_mentor_executioner_manhunter",   Banner = "evt_mentor_executioner.jpg",          MinCD = 20.0, Group = "F" },
        { ID = "event.pale_evt_mentor_groom_saddles",           Banner = "evt_mentor_groom_saddles.jpg",        MinCD = 20.0, Group = "F" }
    ];
    // The five new stories have a dedicated resource fixture in g126.
    local ALL_EVENTS=clone ALL_43_P5_EVENTS;
    ALL_EVENTS.extend([
        { ID="event.pale_evt_gryphon_nest_pride", Banner="evt_mount_gryphon_pride.jpg", MinCD=32.0 },
        { ID="event.pale_evt_hyena_bone_pit", Banner="evt_mount_hyena_bones.jpg", MinCD=28.0 },
        { ID="event.pale_evt_high_wind_trial", Banner="evt_flight_high_wind.jpg", MinCD=30.0 },
        { ID="event.pale_evt_cavalry_tilt_drill", Banner="evt_mount_tilt_drill.jpg", MinCD=32.0 },
        { ID="event.pale_evt_ashen_shrine_test", Banner="evt_undead_ashen_shrine.jpg", MinCD=20.0 }
    ]);

    local BANNED_TERMS = ["焰翼", "报丧女妖", "地狱灵犬", "幽灵骑士", "巫妖镜像", "北境墓穴巨汉", "亡灵地精", "干尸木乃伊", "冥铁骨龙"];

    local function setFlightSettingInMemory( _id, _val )
    {
        local setting = S.MSU.ModSettings.getSetting(_id);
        setting.setPersistence(false);
        setting.set(_val, false, false);
    }

    local function hasBannedTerm( _str )
    {
        if (typeof _str != "string" || _str == "")
            return null;
        foreach (bt in BANNED_TERMS)
            if (_str.find(bt) != null)
                return bt;
        return null;
    }

    // Count UTF-8 non-ASCII CJK characters (Hanzi + CJK punctuation) after stripping %var% placeholders and BBCode tags.
    local function countChineseChars( _text )
    {
        if (typeof _text != "string" || _text == "")
            return 0;
        local n = _text.len();
        local cnt = 0;
        local i = 0;
        while (i < n)
        {
            local b = _text[i] & 0xFF;
            if (b == '%')
            {
                local j = i + 1;
                while (j < n && ((_text[j] & 0xFF) < 0x80) && _text[j] != '%' && _text[j] != ' ' && _text[j] != '\n')
                    ++j;
                if (j < n && _text[j] == '%' && j > i + 1)
                {
                    i = j + 1;
                    continue;
                }
            }
            if (b == '[')
            {
                local close = _text.find("]", i + 1);
                if (close != null && close - i <= 48)
                {
                    i = close + 1;
                    continue;
                }
            }
            if (b >= 0xE0 && b <= 0xEF && i + 2 < n)
            {
                cnt += 1;
                i += 3;
            }
            else if (b >= 0xC0 && b <= 0xDF && i + 1 < n)
            {
                i += 2;
            }
            else if (b >= 0xF0 && i + 3 < n)
            {
                i += 4;
            }
            else
            {
                i += 1;
            }
        }
        return cnt;
    }

    local function refillTestCompanyResources()
    {
        local stash = ::World.Assets.getStash();
        if (stash.getCapacity() < 220)
            stash.resize(220);
        // Keep >= 30 free slots so reward items/mounts always fit cleanly!
        while (stash.getNumberOfEmptySlots() < 30 && stash.getCapacity() < 400)
            stash.resize(stash.getCapacity() + 40);

        ::World.Assets.m.Money = 80000;
        ::World.Assets.m.ArmorParts = 250;
        ::World.Assets.m.Medicine = 250;
        ::World.Assets.m.Ammo = 250;
        S.set("Reserve", 150);

        if (::World.Assets.getFood() < 60)
        {
            for (local fi = 0; fi < 4; ++fi)
                stash.add(::new("scripts/items/supplies/cured_rations_item"));
            ::World.Assets.updateFood();
        }
    }

    local function populateFullP5TestCompany()
    {
        refillTestCompanyResources();
        local roster = ::World.getPlayerRoster();
        local stash = ::World.Assets.getStash();

        // Ensure Mentor is mounted on a flying mount for #21 pale_evt_mentor_sky_gaze!
        local chief = S.chief();
        if (chief != null)
        {
            chief.m.Level = 12;
            chief.getBaseProperties().Bravery = 95;
            M.bind(chief, M.newRecord("nether_bone_wyvern", { SkipTraits = true, Dur = 110 }));
        }

        // Add diverse living mercenaries covering Group A/B/C/F background & trait branches!
        local livingBgs = [
            "hunter_background",
            "caravan_hand_background",
            "tailor_background",
            "apprentice_background",
            "historian_background",
            "manhunter_background",
            "monk_background"
        ];
        foreach (idx, bgFile in livingBgs)
        {
            local bro = roster.create("scripts/entity/tactical/player");
            bro.setStartValuesEx([bgFile], false);
            bro.m.Level = 6;
            if (idx == 0 && !bro.getSkills().hasSkill("trait.craven"))
                bro.getSkills().add(::new("scripts/skills/traits/craven_trait"));
            if (idx == 1)
                M.bind(bro, M.newRecord("warhorse", { SkipTraits = true, Armor = "linen_caparison", ArmorVal = 20 }));
            if (idx == 2)
                M.bind(bro, M.newRecord("camel", { SkipTraits = true }));
        }

        // Add diverse permanent undead subordinates covering Group B/D/E branches (Skeleton, Zombie, T2/T3 Ghost, Headless, Soulbound, FormerLiving)!
        // Every Tier > 1 Branch key MUST exist in S.TierBranches (combat.nut:515 indexes this.TierBranches[key] when PaleTier > 1).
        local udSpecs = [
            { Bg = "scripts/skills/backgrounds/pale_skeleton_background", Tier = 3, Branch = "barrow_knight", Former = true, Mount = "bone_warhorse" },
            { Bg = "scripts/skills/backgrounds/pale_skeleton_background", Tier = 1, Branch = "", Ranged = true, Mount = null },
            { Bg = "scripts/skills/backgrounds/pale_skeleton_background", Tier = 3, Branch = "tomb_blademaster", Mount = null },
            { Bg = "scripts/skills/backgrounds/pale_zombie_background",   Tier = 3, Branch = "corpse_colossus", Mount = null },
            { Bg = "scripts/skills/backgrounds/pale_zombie_background",   Tier = 3, Branch = "headless_rider", Headless = true, Mount = "hellfire_destrier" },
            { Bg = "scripts/skills/backgrounds/pale_skeleton_background", Tier = 1, Branch = "", Soulbound = "legion", Mount = null },
            { Bg = "scripts/skills/backgrounds/pale_ghost_background",    Tier = 2, Branch = "wailing_wraith", Ghost = true, Mount = null },
            { Bg = "scripts/skills/backgrounds/pale_ghost_background",    Tier = 3, Branch = "mourning_banshee", Ghost = true, Mount = null }
        ];
        foreach (us in udSpecs)
        {
            local u = roster.create("scripts/entity/tactical/player");
            u.setStartValuesEx(["vagabond_background"], false);
            u.getFlags().add("undead");
            u.getFlags().set("PalePermanentUndead", true);
            u.m.Level = 9;
            if ("Ranged" in us && us.Ranged)
                u.getBaseProperties().RangedSkill = 75;
            try
            {
                u.getSkills().removeByType(::Const.SkillType.Background);
                local bg = ::new(us.Bg);
                bg.m.PaleTier = us.Tier;
                bg.m.PaleBranch = us.Branch;
                if ("Ranged" in us && us.Ranged)
                    bg.m.PaleRanged = true;
                u.getSkills().add(bg);
            }
            catch (eBg) {}
            if ("Former" in us && us.Former)
                u.getFlags().set("PaleFormerLiving", true);
            if ("Headless" in us && us.Headless)
                u.getFlags().set("PaleHeadless", true);
            if ("Soulbound" in us)
                u.getFlags().set("PaleSoulbound", us.Soulbound);
            if ("Ghost" in us && us.Ghost)
            {
                u.getFlags().set("PaleGhost", true);
                try { u.getSkills().add(::new("scripts/skills/racial/pale_ghost_racial")); } catch (eGR) {}
            }
            if (us.Mount != null && (us.Mount in M.Mounts))
                M.bind(u, M.newRecord(us.Mount, { SkipTraits = true }));
            u.getSkills().update();
        }

        // Stock representative ground + living/undead/holy flying mounts in stash (slightly damaged so repair options exercise real delta)!
        foreach (mid in [
            "sanctum_gryphon", "sanctum_pegasus", "unicorn",
            "wyvern_young", "wyvern_tamed", "undead_wyvern", "dread_gryphon",
            "golden_eagle", "bone_eagle", "carrion_vulture", "ash_vulture",
            "cave_bat", "vampiric_bat_mount",
            "ironmane_boar", "rotten_boar", "spider", "undead_spider",
            "serpent_mount", "gilded_necroserpent", "nightmare", "hellwolf_king", "hellhound"
        ])
        {
            if (mid in M.Mounts)
            {
                local rec = M.newRecord(mid, { SkipTraits = true });
                rec.Dur = ::Math.max(10, rec.DurMax - 15);
                M.storeRecord(rec, true);
            }
        }

        // Stock living & bound flying pets in stash!
        if ("Companions" in ::Const && "TypeList" in ::Const.Companions)
        {
            local TL = ::Const.Companions.TypeList;
            foreach (pk in ["PaleBarrowCrows", "RFDraugrFrostRaven", "VampiricBat", "WildWyvernYoung", "WildEagle"])
            {
                if (pk in TL)
                {
                    local petIt = ::new("scripts/items/accessory/wardog_item");
                    petIt.setType(TL[pk]);
                    stash.add(petIt);
                }
            }
        }
    }

    local function findScreenByID( _ev, _id )
    {
        foreach (scr in _ev.m.Screens)
            if (scr.ID == _id)
                return scr;
        return null;
    }

    // -------------------------------------------------------------------------
    // #132: Registration, Titles, Cooldowns, Unique Banners, Zero Collisions & #142 Terminology Audit
    // -------------------------------------------------------------------------
    local function test_132_all_43_p5_events_registration_cooldowns_and_prose_audit()
    {
        T.caseRun(132, "test_132_all_43_p5_events_registration_cooldowns_and_prose_audit", function(c)
        {
            c.eq(ALL_43_P5_EVENTS.len(), 43, "manifest enumerates all 43 P5 events");
            local spd = ::World.getTime().SecondsPerDay;
            local seenIDs = {};
            local seenBanners = {};
            local seenTitles = {};

            // Verify existing pre-P5 pale_* events remain intact without ID collision
            local preExistingPaleEvents = 0;
            foreach (ev in ::World.Events.m.Events)
            {
                local id = ev.getID();
                if (id.find("event.pale_") == 0 && id.find("event.pale_evt_") != 0)
                    preExistingPaleEvents += 1;
            }
            c.ok(preExistingPaleEvents >= 20, "pre-existing pale_* events remain intact alongside P5 (count=" + preExistingPaleEvents + ")");

            foreach (spec in ALL_EVENTS)
            {
                local ev = ::World.Events.getEvent(spec.ID);
                c.ok(ev != null, spec.ID + " registered in ::World.Events");
                if (ev == null)
                    continue;
                c.eq(spec.ID in seenIDs, false, spec.ID + " has unique event ID");
                seenIDs[spec.ID] <- true;

                c.ok(typeof ev.m.Title == "string" && ev.m.Title.len() >= 6, spec.ID + " has non-empty Chinese Title (" + ev.m.Title + ")");
                c.eq(ev.m.Title in seenTitles, false, spec.ID + " has unique Title (" + ev.m.Title + ")");
                seenTitles[ev.m.Title] <- true;

                c.eq(ev.m.Banner, spec.Banner, spec.ID + " Banner matches §5.4 (" + spec.Banner + ")");
                c.eq(spec.Banner in seenBanners, false, spec.Banner + " is dedicated 1:1 to " + spec.ID);
                seenBanners[spec.Banner] <- spec.ID;

                local cdDays = ev.m.Cooldown / spd;
                c.ok(cdDays >= spec.MinCD - 0.01, spec.ID + " Cooldown (" + cdDays + "d) >= " + spec.MinCD + "d");
                c.eq(hasBannedTerm(ev.m.Title), null, spec.ID + " Title has 0 banned #142 terms");
            }
            c.eq(seenBanners.len(), 48, "48 distinct base event illustrations");
        });
    }

    // -------------------------------------------------------------------------
    // #133: Force-Fire All 43 Events x Every Unlocked Option, Rewards, Dual Sky-Gaze Prose & Cleanup
    // -------------------------------------------------------------------------
    local function test_133_force_fire_all_43_events_every_option_rewards_and_cleanup()
    {
        T.caseRun(133, "test_133_force_fire_all_43_events_every_option_rewards_and_cleanup", function(c)
        {
            populateFullP5TestCompany();

            local countStashMounts = function( _mountID )
            {
                return M.Content.stashMountItems(@(it, r) r != null && r.Mount == _mountID && !r.Wreck).len();
            };
            local countStashItemsByID = function( _itemID )
            {
                local cnt = 0;
                foreach (it in ::World.Assets.getStash().getItems())
                    if (it != null && it.getID() == _itemID)
                        cnt += 1;
                return cnt;
            };

            // 1. Verify #21 pale_evt_mentor_sky_gaze dual prose branches (Un-ascended human vs Ascended Lich) BEFORE ascending Mentor!
            local skyEv = ::World.Events.getEvent("event.pale_evt_mentor_sky_gaze");
            c.ok(skyEv != null, "event.pale_evt_mentor_sky_gaze loaded");
            if (skyEv != null)
            {
                local origAsc = S.isAscended;
                S.isAscended = @() false;
                local txtHuman = skyEv.getMainText();
                S.isAscended = @() true;
                local txtLich = skyEv.getMainText();
                S.isAscended = origAsc;
                c.ok(txtHuman != txtLich, "pale_evt_mentor_sky_gaze renders distinct un-ascended vs ascended Lich main prose");
                c.inRange(countChineseChars(txtHuman), 250, 400, "sky_gaze un-ascended prose within 250-400 Chinese chars");
                c.inRange(countChineseChars(txtLich), 250, 400, "sky_gaze ascended Lich prose within 250-400 Chinese chars");
            }

            // 2. Force-fire ALL 43 events and execute EVERY option branch!
            local origIsAscended = S.isAscended;
            S.isAscended = @() true; // Enable #38 mentor_lich_cloak & ascended bonuses during full sweep
            local totalOptionsExecuted = 0;
            local eagleBefore = countStashMounts("tamed_eagle") + countStashMounts("desert_eagle");
            local eagleFeatherBefore = countStashItemsByID("misc.eagle_feathers");
            local vultureBefore = countStashMounts("carrion_vulture");
            local ashFeatherBefore = countStashItemsByID("misc.ash_vulture_feathers");
            local pegasusBefore = countStashMounts("pegasus");
            local udPegasusBefore = countStashMounts("undead_pegasus");
            local wyvScalesBefore = countStashItemsByID("misc.wyvern_scales");

            foreach (spec in ALL_43_P5_EVENTS)
            {
                local ev = ::World.Events.getEvent(spec.ID);
                if (ev == null)
                    continue;

                refillTestCompanyResources();
                ev.clear();
                ev.onPrepare();
                local vars = [];
                ev.onPrepareVariables(vars);
                c.ok(vars.len() >= 4, spec.ID + " populates template variables");

                local scrA = findScreenByID(ev, "A");
                local scrB = findScreenByID(ev, "B");
                c.ok(scrA != null && scrB != null, spec.ID + " has Screen A and Screen B");
                if (scrA == null || scrB == null)
                    continue;

                scrA.start(ev);
                local imgTag = "[img]gfx/ui/events/pale/" + ev.encounterBanner() + "[/img]";
                c.ok(scrA.Text.find(imgTag) == 0, spec.ID + " Screen A prepends exact banner tag " + imgTag);

                local mainText = ev.getMainText();
                local cjkCount = countChineseChars(mainText);
                c.inRange(cjkCount, 250, 400, spec.ID + " main prose length (" + cjkCount + ") within [250, 400]");
                c.eq(hasBannedTerm(mainText), null, spec.ID + " main prose has 0 banned #142 terms");

                local optCount = scrA.Options.len();
                c.ok(optCount >= 2, spec.ID + " unlocks >= 2 choice options (got " + optCount + ")");

                for (local oi = 0; oi < optCount; ++oi)
                {
                    refillTestCompanyResources();
                    ev.clear();
                    ev.onPrepare();
                    scrA.start(ev);
                    if (oi >= scrA.Options.len())
                        break;
                    local opt = scrA.Options[oi];
                    c.ok(typeof opt.Text == "string" && opt.Text.len() >= 4, spec.ID + " opt#" + oi + " has non-empty Chinese label");
                    c.eq(hasBannedTerm(opt.Text), null, spec.ID + " opt#" + oi + " label has 0 banned terms");

                    local nextId = opt.getResult(ev);
                    c.eq(nextId, "B", spec.ID + " opt#" + oi + " transitions cleanly to Screen B");
                    c.ok(typeof ev.m.Message == "string" && ev.m.Message.len() >= 20, spec.ID + " opt#" + oi + " produces non-empty outcome narrative");
                    c.eq(hasBannedTerm(ev.m.Message), null, spec.ID + " opt#" + oi + " outcome has 0 banned terms");

                    scrB.start(ev);
                    c.ok(scrB.Text.find(imgTag) == 0, spec.ID + " Screen B prepends exact banner tag");
                    c.ok(scrB.Options.len() == 1 && scrB.Options[0].getResult(ev) == 0, spec.ID + " Screen B exits cleanly with result 0");
                    totalOptionsExecuted += 1;
                }

                ev.clear();
                c.ok(ev.m.Bro1 == null && ev.m.Bro2 == null && ev.m.MountEntry == null && ev.m.PetEntry == null, spec.ID + " onClear() resets transient refs");
            }
            S.isAscended = origIsAscended;

            c.ok(totalOptionsExecuted >= 115, "executed all unlocked option branches across 43 events (total=" + totalOptionsExecuted + ")");
            c.ok((countStashMounts("tamed_eagle") + countStashMounts("desert_eagle")) > eagleBefore, "#1 eagle_eyrie granted tamed_eagle / desert_eagle mount");
            c.ok(countStashItemsByID("misc.eagle_feathers") > eagleFeatherBefore, "#1 eagle_eyrie granted misc.eagle_feathers");
            c.ok(countStashMounts("carrion_vulture") > vultureBefore, "#2 sand_vulture granted carrion_vulture mount");
            c.ok(countStashItemsByID("misc.ash_vulture_feathers") > ashFeatherBefore, "#2 sand_vulture granted misc.ash_vulture_feathers");
            c.ok(countStashMounts("pegasus") > pegasusBefore, "#3 wounded_pegasus rescue option granted living pegasus mount");
            c.ok(countStashMounts("undead_pegasus") > udPegasusBefore, "#3 wounded_pegasus dark Pale option granted undead_pegasus mount");
            c.ok(countStashItemsByID("misc.wyvern_scales") > wyvScalesBefore, "#11 wyvern_molt granted misc.wyvern_scales");
        });
    }

    // -------------------------------------------------------------------------
    local function testEncounterOverflow()
    {
        T.caseRun(166, "shared_event_delivery_and_capped_deltas", function(c)
        {
            local ev = ::World.Events.getEvent("event.pale_evt_wyvern_molt");
            ev.clear();
            local stash = ::World.Assets.getStash(), filler = [];
            local scales = "misc/wyvern_scales_item", spice = "trade/spices_item";
            local count = function( id )
            {
                local n = 0;
                foreach (it in stash.getItems())
                    if (it != null && it.getID() == id) ++n;
                return n;
            };
            local paths = S.sharedRewardPaths();
            foreach (path in ["trade/salt_item", "misc/eagle_feathers_item", "loot/ancient_gold_coins_item",
                "weapons/ancient/ancient_sword", "loot/signet_ring_item", "trade/copper_ingots_item", "misc/pale_marrow_paste_item",
                "supplies/cured_venison_item", "misc/werewolf_pelt_item", spice, "misc/ash_vulture_feathers_item",
                "misc/serpent_skin_item", "misc/spider_silk_item", "misc/poison_gland_item", "shields/ancient/auxiliary_shield", scales])
                c.ok(paths.find(path) != null, "all origins can claim " + path);

            local before = count("misc.wyvern_scales");
            local slots = stash.getNumberOfEmptySlots();
            for (local i = 0; i < slots; ++i)
            {
                local it = ::new("scripts/items/misc/eagle_feathers_item");
                stash.add(it);
                filler.push(it);
            }
            c.ok(!stash.hasEmptySlot() && filler.len() >= 3, "filled stash");
            ev.giveItem(scales);
            ev.giveItem(scales);
            c.eq(S.get("Reward." + scales), 2, "two rewards queued");
            stash.remove(filler.pop());
            S.deliverRewardItems(stash, paths);
            c.ok(S.get("Reward." + scales) == 1 && count("misc.wyvern_scales") == before + 1, "single free slot");
            stash.remove(filler.pop());
            S.deliverAmbitionItems();
            c.ok(S.get("Reward." + scales) == 0 && count("misc.wyvern_scales") == before + 2, "mentor tick delivers remaining reward");
            // Pre-fix saves have only the per-path counter.
            S.set("Reward." + spice, 1);
            stash.remove(filler.pop());
            S.deliverRewardItems(stash, paths);
            c.ok(S.get("Reward." + spice) == 0 && !stash.hasEmptySlot(), "legacy non-mentor reward delivered");
            foreach (it in filler) stash.remove(it);
            S.deliverAmbitionItems();
            c.eq(count("misc.wyvern_scales"), before + 2, "no duplicate after retry");
            ev.m.Effects = [];
            local start = ::World.Assets.getAmmo();
            ev.addAsset("ammo", 500);
            local delta = ::World.Assets.getAmmo() - start;
            c.ok(delta < 500 && (delta <= 0 ? ev.m.Effects.len() == 0 : ev.m.Effects[0].text.find("]" + delta + "[/color]") != null),
                "result screen reports actual ammo delta " + delta);
            local bro = ::World.getPlayerRoster().getAll()[0], hp = bro.getHitpoints();
            bro.setHitpoints(1);
            ev.m.Effects = [];
            ev.lightScratch(bro);
            c.ok(bro.getHitpoints() == 1 && ev.m.Effects.len() == 0, "never announce damage that was clamped away");
            bro.setHitpoints(hp);
            ev.clear();
        });
    }

    // -------------------------------------------------------------------------
    // #134: #12 Night Scavengers Strict Banshee Follower Orthogonality (0 Vision / Wary Mutation)
    // -------------------------------------------------------------------------
    local function test_134_event_12_night_scavengers_banshee_follower_orthogonality()
    {
        T.caseRun(134, "test_134_event_12_night_scavengers_banshee_follower_orthogonality", function(c)
        {
            local ev = ::World.Events.getEvent("event.pale_evt_night_scavengers");
            c.ok(ev != null, "event.pale_evt_night_scavengers loaded");
            if (ev == null)
                return;

            local playerParty = ::World.State.getPlayer();
            local origFollowerLevel = S.followerLevel;
            local scrA = findScreenByID(ev, "A");

            // 1. With Banshee follower level == 0: snapshot getVisionRadius() before & after both options!
            S.followerLevel = function( _id ) { return 0; };
            local visL0Before = playerParty.getVisionRadius();
            local baseVisL0 = playerParty.m.VisionRadius;
            ev.clear();
            ev.onPrepare();
            scrA.start(ev);
            scrA.Options[0].getResult(ev);
            local msgNoBanshee = ev.m.Message;
            scrA.Options[1].getResult(ev);
            c.eq(playerParty.getVisionRadius(), visL0Before, "#12 night_scavengers leaves getVisionRadius() 100% unchanged at Banshee L0");
            c.eq(playerParty.m.VisionRadius, baseVisL0, "#12 night_scavengers leaves m.VisionRadius 100% unchanged at Banshee L0");
            c.eq(msgNoBanshee.find("女妖"), null, "#12 night_scavengers omits Banshee wail prose when Banshee follower absent");

            // 2. With Banshee follower level == 5: verify Banshee wail flavor prose & 0 ambush scratches across 20 rolls AND 0 vision/wary drift!
            S.followerLevel = function( _id ) { return _id == "banshee" ? 5 : 0; };
            local visL5Before = playerParty.getVisionRadius();
            local baseVisL5 = playerParty.m.VisionRadius;
            local waryLenBefore = ("WaryFactionTypes" in S) ? S.WaryFactionTypes.len() : -1;
            local anyScratchWithBanshee = 0;
            local lastMsgBanshee = "";
            for (local trial = 0; trial < 20; ++trial)
            {
                refillTestCompanyResources();
                ev.clear();
                ev.onPrepare();
                if (ev.m.Bro1 != null)
                    ev.m.Bro1.setHitpoints(ev.m.Bro1.getHitpointsMax());
                local hp0 = ev.m.Bro1 != null ? ev.m.Bro1.getHitpoints() : 0;
                scrA.start(ev);
                scrA.Options[0].getResult(ev);
                lastMsgBanshee = ev.m.Message;
                if (ev.m.Bro1 != null && ev.m.Bro1.getHitpoints() < hp0)
                    anyScratchWithBanshee += 1;
            }
            c.eq(anyScratchWithBanshee, 0, "Banshee follower suppresses bandit scratch ambush across 20 trials");
            c.ok(lastMsgBanshee.find("女妖") != null, "Banshee follower activates dedicated Banshee wail flavor text");
            c.eq(playerParty.getVisionRadius(), visL5Before, "#12 night_scavengers leaves getVisionRadius() 100% unchanged at Banshee L5");
            c.eq(playerParty.m.VisionRadius, baseVisL5, "#12 night_scavengers leaves m.VisionRadius 100% unchanged at Banshee L5");
            if (waryLenBefore >= 0)
                c.eq(S.WaryFactionTypes.len(), waryLenBefore, "#12 night_scavengers leaves Banshee WaryFactionTypes untouched");

            S.followerLevel = origFollowerLevel;
            ev.clear();
        });
    }

    // -------------------------------------------------------------------------
    // #135: Live onUpdateScore() Gating (Flight Toggle, Non-Pale Origin & #38 One-Time Lich Cloak)
    // -------------------------------------------------------------------------
    local function test_135_live_onupdatescore_gates_flight_toggle_origin_and_cooldown()
    {
        T.caseRun(135, "test_135_live_onupdatescore_gates_flight_toggle_origin_and_cooldown", function(c)
        {
            local pTile = ::World.State.getPlayer().getTile();
            local savedTerrain = pTile.Type;
            local origGetTime = ::World.getTime;
            local fakeDays = 60;
            local fakeIsDay = false;
            ::World.getTime = function()
            {
                local t = origGetTime.call(::World);
                return {
                    Days = fakeDays,
                    IsDaytime = fakeIsDay,
                    SecondsPerDay = t.SecondsPerDay,
                    Hours = t.Hours,
                    TimeOfDay = t.TimeOfDay
                };
            };

            try
            {
                // 1. PaleFlight_Enabled == false zeroes all flight-dependent events!
                setFlightSettingInMemory("PaleFlight_Enabled", false);
                pTile.Type = ::Const.World.TerrainType.Desert;
                fakeDays = 60;
                fakeIsDay = false;
                foreach (fid in ["event.pale_evt_eagle_eyrie", "event.pale_evt_sand_vulture", "event.pale_evt_wounded_pegasus",
                    "event.pale_evt_bone_wing_watch", "event.pale_evt_night_scavengers", "event.pale_evt_wyvern_molt"])
                {
                    local fev = ::World.Events.getEvent(fid);
                    if (fev != null)
                    {
                        fev.onUpdateScore();
                        c.eq(fev.m.Score, 0, fid + " scores 0 when PaleFlight_Enabled == false");
                    }
                }
                setFlightSettingInMemory("PaleFlight_Enabled", true);

                // 2. Non-Pale-Sovereign origin (S.isActive() == false): Group A all-origin events score > 0 on valid terrain,
                //    while Group D/E/F Mentor events strictly score 0!
                local origIsActive = S.isActive;
                S.isActive = @() false;
                ::World.Flags.set("PaleEvt.WoundedPegasusFired", 0);
                pTile.Type = ::Const.World.TerrainType.Desert;
                fakeDays = 60;
                fakeIsDay = true;
                local eagleEv = ::World.Events.getEvent("event.pale_evt_eagle_eyrie");
                local vultEv = ::World.Events.getEvent("event.pale_evt_sand_vulture");
                eagleEv.onUpdateScore();
                vultEv.onUpdateScore();
                c.ok(eagleEv.m.Score > 0, "Group-A eagle_eyrie scores > 0 in non-Pale origin on Desert (" + eagleEv.m.Score + ")");
                c.ok(vultEv.m.Score > 0, "Group-A sand_vulture scores > 0 in non-Pale origin on Desert (" + vultEv.m.Score + ")");

                pTile.Type = ::Const.World.TerrainType.Plains;
                local pegEv = ::World.Events.getEvent("event.pale_evt_wounded_pegasus");
                pegEv.onUpdateScore();
                c.ok(pegEv.m.Score > 0, "Group-A wounded_pegasus scores > 0 in non-Pale origin on Plains (" + pegEv.m.Score + ")");

                foreach (mid in ["event.pale_evt_consecrated_refusal", "event.pale_evt_mentor_crow_seal",
                    "event.pale_evt_mentor_sky_gaze", "event.pale_evt_mentor_t2_ghost", "event.pale_evt_mentor_lich_cloak",
                    "event.pale_evt_mentor_afterlife_pact", "event.pale_evt_mentor_groom_saddles"])
                {
                    local mev = ::World.Events.getEvent(mid);
                    if (mev != null)
                    {
                        mev.onUpdateScore();
                        c.eq(mev.m.Score, 0, mid + " strictly scores 0 when S.isActive() == false");
                    }
                }
                S.isActive = origIsActive;

                // 3. #38 event.pale_evt_mentor_lich_cloak: scores 0 before Ascension, scores > 0 once Ascended, and locks to 0 after firing once!
                local cloakEv = ::World.Events.getEvent("event.pale_evt_mentor_lich_cloak");
                local origIsAsc = S.isAscended;
                ::World.Flags.set("PaleEvt.MentorLichCloakFired", 0);
                S.isAscended = @() false;
                cloakEv.onUpdateScore();
                c.eq(cloakEv.m.Score, 0, "mentor_lich_cloak scores 0 before Mentor ascends to Lich");

                S.isAscended = @() true;
                cloakEv.onUpdateScore();
                c.ok(cloakEv.m.Score > 0, "mentor_lich_cloak scores > 0 once Mentor is Ascended (" + cloakEv.m.Score + ")");
                cloakEv.onPrepare(); // sets PaleEvt.MentorLichCloakFired = 1
                cloakEv.clear();
                cloakEv.onUpdateScore();
                c.eq(cloakEv.m.Score, 0, "mentor_lich_cloak one-time lock prevents second trigger");
                S.isAscended = origIsAsc;
            }
            catch (e135)
            {
                ::World.getTime = origGetTime;
                pTile.Type = savedTerrain;
                throw e135;
            }

            ::World.getTime = origGetTime;
            pTile.Type = savedTerrain;
        });
    }

    // -------------------------------------------------------------------------
    // #136: Live CoherentUI Image Load Check Across All 43 640x256 Event Banners
    // -------------------------------------------------------------------------
    local function test_136_coherent_ui_all_43_p5_event_banners_640x256_load_check( _ts, _next )
    {
        local c = T.newChecker();
        local tscr = _ts.m.TacticalScreen;
        local urls = [];
        foreach (spec in ALL_EVENTS)
        {
            urls.push("coui://gfx/ui/events/pale/" + spec.Banner);
            local ev=::World.Events.getEvent(spec.ID);
            local picked=spec.ID=="event.pale_evt_ashen_shrine_test"?spec.Banner:ev.encounterBanner();
            if (picked!=spec.Banner) urls.push("coui://gfx/ui/events/pale/"+picked);
        }
        c.eq(urls.len(),64,"all shared event variants and base banners");

        T.LastP34UIReport <- null;
        tscr.m.JSHandle.asyncCall("cavTestProbeP34UI", { urls = urls });

        local tries = 0;
        local poll = null;
        poll = function( _tag )
        {
            tries += 1;
            if (T.LastP34UIReport != null || tries >= 100)
            {
                local rep = T.LastP34UIReport;
                c.ok(rep != null && rep.ok == true, "CoherentUI P5 banner probe returned ok == true");
                if (rep != null && rep.ok)
                {
                    c.eq(rep.totalUrls, urls.len(), "probed all 48 event banner URLs");
                    c.eq(rep.loadedUrls, urls.len(), "all 48 event banner JPGs loaded in CoherentUI (failedSample=" + rep.failedSample + ")");
                    c.eq(rep.failedCount, 0, "0 failed P5 event banner JPGs");
                    c.eq(rep.minWidth, 640, "all 48 event banners have minWidth == 640");
                }
                T.finishCase(136, "test_136_coherent_ui_all_43_p5_event_banners_640x256_load_check", c);
                _next();
                return;
            }
            ::Time.scheduleEvent(::TimeUnit.Real, 40, poll, null);
        };
        ::Time.scheduleEvent(::TimeUnit.Real, 50, poll, null);
    }

    // -------------------------------------------------------------------------
    // #137: Resurrected Undead Unhold 0-Friendly-Fire Live Regression (#183/#190) & Allied Greenskin Facing + OrcShaman Icon (#188/#191)
    // -------------------------------------------------------------------------
    local function test_137_undead_unhold_friendly_fire_and_greenskin_facing_regression( _arena, _next )
    {
        local c = T.newChecker();
        local ox = _arena.X + 2, oy = _arena.Y + 2;

        local function disableVSE( _u )
        {
            if (_u == null || ::MSU.isNull(_u)) return;
            try { _u.getSkills().removeByID("special.visual_skill_effect"); } catch (eV) {}
        }
        local function safeRemove( _u )
        {
            if (_u == null || ::MSU.isNull(_u)) return;
            local ok = false;
            try { ok = _u.isAlive() && !_u.isDying(); } catch (eA) { ok = false; }
            if (!ok) return;
            try { M.detach(_u); } catch (eD) {}
            T.despawnUnit(_u);
        }

        // 1. Allied left-native Orc & Goblin rider facing + OrcShaman orientation brush (#188 / #191):
        foreach (gk in ["orc_wyvern_rider", "orc_sky_raider", "orc_shaman", "goblin_bat_rider"])
        {
            local gu = T.spawnUnit("scripts/entity/tactical/enemies/" + gk, ::Const.Faction.Enemy, ox + 1, oy + 1, false);
            disableVSE(gu);
            try { gu.assignRandomEquipment(); } catch (eEq) {}
            gu.setFaction(::Const.Faction.Enemy);
            try { gu.onSpawned(); } catch (eSp) {}
            gu.getSkills().update();

            if (gk == "orc_shaman")
            {
                local iconBrush = ::Const.EntityIcon[gu.getType()];
                c.eq(::doesBrushExist(iconBrush), true, "OrcShaman EntityIcon brush exists (" + iconBrush + ")");
            }

            local enemyBodyFlip = gu.hasSprite("body") ? gu.getSprite("body").isFlippedHorizontally() : false;
            c.eq(enemyBodyFlip, false, gk + " as Enemy keeps left-native body unflipped (facing left)");
            if (M.isMounted(gu) && gu.hasSprite("pale_mount_back"))
                c.eq(gu.getSprite("pale_mount_back").isFlippedHorizontally(), true, gk + " as Enemy flips right-native mount to face left");

            gu.setFaction(::Const.Faction.PlayerAnimals);
            gu.getSkills().update();
            local allyBodyFlip = gu.hasSprite("body") ? gu.getSprite("body").isFlippedHorizontally() : false;
            c.eq(allyBodyFlip, true, gk + " when allied flips left-native body to face right");
            if (M.isMounted(gu) && gu.hasSprite("pale_mount_back"))
                c.eq(gu.getSprite("pale_mount_back").isFlippedHorizontally(), false, gk + " when allied keeps right-native mount facing right (0 double-flip)");
            safeRemove(gu);
        }

        // 2. All 5 bgp_undead_unhold* variants use bgp_undead_unhold_agent (0 ai_roam) & flip right on PlayerAnimals (#183 / #190):
        foreach (uk in ["bgp_undead_unhold", "bgp_undead_unhold_armored", "bgp_undead_unhold_bog", "bgp_undead_unhold_frost", "bgp_undead_unhold_frost_armored"])
        {
            local uu = T.spawnUnit("scripts/entity/tactical/bgp_undead/" + uk, ::Const.Faction.PlayerAnimals, ox + 2, oy + 2, false);
            disableVSE(uu);
            uu.setFaction(::Const.Faction.PlayerAnimals);
            c.ok(uu.getAIAgent() != null && uu.getAIAgent().getID() != ::Const.AI.Agent.ID.Unhold || uu.getAIAgent().getBehavior(::Const.AI.Behavior.ID.Roam) == null,
                uk + " has zero ai_roam Barbarian thrall frenzy behavior");
            if (uu.hasSprite("body"))
                c.eq(uu.getSprite("body").isFlippedHorizontally(), true, uk + " on PlayerAnimals flips body horizontally to face right");
            safeRemove(uu);
        }

        // Losing the barbarian beastmaster must not turn a raised or bound
        // armored Unhold into an enemy, even without a whip after round one.
        local getRound = ::Time.getRound, fault = null;
        ::Time.getRound = function() { return 5; };
        try
        {
            foreach (family in ["bgp_undead", "bgp_pet"])
                foreach (kind in ["unhold_armored", "unhold_frost_armored"])
                {
                    local name = family + "_" + kind;
                    local giant = T.spawnUnit("scripts/entity/tactical/" + family + "/" + name,
                        ::Const.Faction.PlayerAnimals, ox + 2, oy + 2, false);
                    disableVSE(giant);
                    ::Math.seedRandom(13709);
                    for (local i = 0; i < 4; ++i)
                    {
                        giant.m.HasBeenWhipped = false;
                        giant.onTurnStart();
                        c.eq(giant.getFaction(), ::Const.Faction.PlayerAnimals, name + " stays allied without a whip");
                        giant.onTurnEnd();
                    }
                    safeRemove(giant);
                }
        }
        catch (e) { fault = e; }
        ::Time.getRound = getRound;
        if (fault != null) throw fault;

        // 3. Direct sweep_skill & fling_back_skill ally-safety check when enemy is flanked by PlayerAnimals zombie & Player Mentor!
        local centerTile = ::Tactical.getTileSquare(ox + 4, oy + 3);
        local uArm = T.spawnUnit("scripts/entity/tactical/bgp_undead/bgp_undead_unhold_armored", ::Const.Faction.PlayerAnimals, ox + 4, oy + 3, false);
        disableVSE(uArm);
        uArm.setFaction(::Const.Faction.PlayerAnimals);
        uArm.getBaseProperties().MeleeSkill = 500;
        uArm.getSkills().update();

        // Place Enemy at dir 1, Allied Zombie at dir 0 (adjacent to both Unhold & Enemy), and Player Mentor at dir 2 (adjacent to both Unhold & Enemy)!
        local tFoe = centerTile.getNextTile(1);
        local tZom = centerTile.getNextTile(0);
        local tMen = centerTile.getNextTile(2);
        local sFoe = T.spawnUnit("scripts/entity/tactical/enemies/bandit_raider", ::Const.Faction.Enemy, tFoe.SquareCoords.X, tFoe.SquareCoords.Y, false);
        local sZom = T.spawnUnit("scripts/entity/tactical/enemies/zombie", ::Const.Faction.PlayerAnimals, tZom.SquareCoords.X, tZom.SquareCoords.Y, false);
        local sMen = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, tMen.SquareCoords.X, tMen.SquareCoords.Y, false);
        disableVSE(sFoe); disableVSE(sZom); disableVSE(sMen);
        sFoe.getBaseProperties().Hitpoints = 250; sFoe.setHitpoints(250); sFoe.getBaseProperties().MeleeDefense = -200; sFoe.getSkills().update();
        sZom.getBaseProperties().Hitpoints = 120; sZom.setHitpoints(120); sZom.getSkills().update();
        sMen.getBaseProperties().Hitpoints = 120; sMen.setHitpoints(120); sMen.getSkills().update();
        T.ensureVisible(uArm, tFoe); T.ensureVisible(uArm, tZom); T.ensureVisible(uArm, tMen);

        local sweepSk = uArm.getSkills().getSkillByID("actives.sweep");
        local flingSk = uArm.getSkills().getSkillByID("actives.fling_back");
        c.ok(sweepSk != null, "bgp_undead_unhold_armored has actives.sweep");
        if (flingSk != null)
        {
            c.eq(flingSk.onVerifyTarget(centerTile, tZom), false, "allied Unhold fling_back rejects allied PlayerAnimals zombie");
            c.eq(flingSk.onVerifyTarget(centerTile, tMen), false, "allied Unhold fling_back rejects allied Player Mentor");
        }
        if (sweepSk != null)
        {
            c.eq(sweepSk.onVerifyTarget(centerTile, tZom), false, "allied Unhold sweep_skill rejects aiming directly at allied PlayerAnimals zombie");
            c.eq(sweepSk.onVerifyTarget(centerTile, tMen), false, "allied Unhold sweep_skill rejects aiming directly at allied Player Mentor");
            c.eq(sweepSk.onVerifyTarget(centerTile, tFoe), true, "allied Unhold sweep_skill accepts aiming at Enemy raider");
        }

        local zHP0 = sZom.getHitpoints(), mHP0 = sMen.getHitpoints(), fHP0 = sFoe.getHitpoints();
        local zTile0 = sZom.getTile().ID, mTile0 = sMen.getTile().ID;
        local prevSweepHC = sweepSk != null ? sweepSk.m.IsUsingHitchance : true;
        if (sweepSk != null)
        {
            sweepSk.m.IsUsingHitchance = false;
            uArm.setActionPoints(9);
            sweepSk.useForFree(tFoe);
        }

        ::Time.scheduleEvent(::TimeUnit.Real, 450, function( _tagSweep )
        {
            if (sweepSk != null)
            {
                sweepSk.m.IsUsingHitchance = prevSweepHC;
                c.ok(sFoe.getHitpoints() < fHP0, "allied Unhold sweep_skill damages Enemy raider in arc");
                c.eq(sZom.getHitpoints(), zHP0, "allied Unhold 3-tile sweep deals 0 HP damage to adjacent PlayerAnimals zombie");
                c.eq(sMen.getHitpoints(), mHP0, "allied Unhold 3-tile sweep deals 0 HP damage to adjacent Player Mentor");
                c.eq(sZom.getTile().ID, zTile0, "allied Unhold 3-tile sweep causes 0 knockback to adjacent PlayerAnimals zombie");
                c.eq(sMen.getTile().ID, mTile0, "allied Unhold 3-tile sweep causes 0 knockback to adjacent Player Mentor");
                c.eq(sZom.getSkills().hasSkill("effects.staggered"), false, "allied Unhold 3-tile sweep applies 0 stagger to adjacent PlayerAnimals zombie");
                c.eq(sMen.getSkills().hasSkill("effects.staggered"), false, "allied Unhold 3-tile sweep applies 0 stagger to adjacent Player Mentor");
            }
            safeRemove(uArm); safeRemove(sFoe); safeRemove(sZom); safeRemove(sMen);

            T.waitUntilIdle(function()
            {
                // 4. Multi-round live AI battle: bgp_undead_unhold_armored + bgp_undead_unhold + 3 resurrected zombies + AI Mentor vs 4 Enemy raiders!
        local tsb = ::Tactical.TurnSequenceBar;
        local savedParked = [];
        foreach (pu in ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (pu != null && !::MSU.isNull(pu) && pu.isAlive() && pu.isPlacedOnMap())
            {
                savedParked.push(pu);
                try { tsb.removeEntity(pu); } catch (eRP) {}
            }
        }
        try
        {
            if (::Tactical.CameraDirector != null && !("_g15FastCam" in ::Tactical.CameraDirector))
            {
                ::Tactical.CameraDirector._g15FastCam <- true;
                ::Tactical.CameraDirector.addMoveToTileEvent <- function( ... ) {};
                ::Tactical.CameraDirector.addJumpToTileEvent <- function( ... ) {};
                ::Tactical.CameraDirector.addMoveSlowlyToTileEvent <- function( ... ) {};
                ::Tactical.CameraDirector.addDelay <- function( ... ) {};
            }
        }
        catch (eCam) {}

        local allies = [], enemies = [];
        local liveU1 = T.spawnUnit("scripts/entity/tactical/bgp_undead/bgp_undead_unhold_armored", ::Const.Faction.PlayerAnimals, ox + 1, oy + 1, false);
        local liveU2 = T.spawnUnit("scripts/entity/tactical/bgp_undead/bgp_undead_unhold", ::Const.Faction.PlayerAnimals, ox + 1, oy + 3, false);
        local liveZ1 = T.spawnUnit("scripts/entity/tactical/enemies/zombie_yeoman", ::Const.Faction.PlayerAnimals, ox + 2, oy + 1, false);
        local liveZ2 = T.spawnUnit("scripts/entity/tactical/enemies/zombie_yeoman", ::Const.Faction.PlayerAnimals, ox + 2, oy + 2, false);
        local liveZ3 = T.spawnUnit("scripts/entity/tactical/enemies/zombie_yeoman", ::Const.Faction.PlayerAnimals, ox + 2, oy + 3, false);
        local liveMentor = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, ox, oy + 2, false);
        liveMentor.m.IsControlledByPlayer = false;
        local mAgent = ::new("scripts/ai/tactical/agents/military_melee_agent");
        try { mAgent.removeBehavior(::Const.AI.Behavior.ID.Retreat); } catch (eMR) {}
        mAgent.finalizeBehaviors();
        mAgent.setActor(liveMentor);
        liveMentor.setAIAgent(mAgent);
        allies.extend([liveU1, liveU2, liveZ1, liveZ2, liveZ3, liveMentor]);

        ::Math.seedRandom(13704);
        local friendlyHits = 0;
        local friendlySample = "";
        local enemyDmgTaken = 0;
        foreach (al in allies)
        {
            disableVSE(al);
            local origOD = al.onDamageReceived;
            al.onDamageReceived <- function( _attacker, _skill, _hitInfo )
            {
                if (_attacker != null && !::MSU.isNull(_attacker) && _attacker.isAlliedWith(::Const.Faction.Player))
                {
                    friendlyHits += 1;
                    if (friendlySample == "")
                        friendlySample = _attacker.getName() + "->" + this.getName() + ":" + (_skill != null ? _skill.getID() : "null");
                }
                return origOD.call(this, _attacker, _skill, _hitInfo);
            };
            try { if (tsb.findEntityByID(tsb.m.AllEntities, al.getID()) == null) tsb.addEntity(al); } catch (eAA) {}
        }

        for (local ei = 0; ei < 4; ++ei)
        {
            local ef = T.spawnUnit("scripts/entity/tactical/enemies/bandit_raider", ::Const.Faction.Enemy, ox + 3, oy + 1 + ei, false);
            disableVSE(ef);
            ef.getBaseProperties().Hitpoints = 180;
            ef.getSkills().update();
            ef.setHitpoints(180);
            local origEOD = ef.onDamageReceived;
            ef.onDamageReceived <- function( _attacker, _skill, _hitInfo )
            {
                local hpB = this.getHitpoints();
                local armB = this.getArmor(::Const.BodyPart.Body) + this.getArmor(::Const.BodyPart.Head);
                local ret = origEOD.call(this, _attacker, _skill, _hitInfo);
                enemyDmgTaken += ::Math.max(0, hpB - ::Math.max(0, this.getHitpoints())) + ::Math.max(0, armB - (this.getArmor(::Const.BodyPart.Body) + this.getArmor(::Const.BodyPart.Head)));
                return ret;
            };
            try { if (tsb.findEntityByID(tsb.m.AllEntities, ef.getID()) == null) tsb.addEntity(ef); } catch (eAE) {}
            enemies.push(ef);
        }

        T.revealArena(_arena.X + 4, _arena.Y + 3, 10);
        local startR = ::Time.getRound();
        try { ::Time.setVirtualSpeed(50.0); } catch (eSp) {}
        try { tsb.m.CurrentEntities = []; } catch (eCE) {}
        try { tsb.initNextRound(); } catch (eNR) { try { tsb.initNextTurn(true); } catch (eNT) {} }

        local polls = 0;
        local watch = null;
        watch = function( _t )
        {
            polls += 1;
            local aliveE = 0;
            foreach (e in enemies)
                if (e != null && !::MSU.isNull(e) && e.isAlive() && !e.isDying()) ++aliveE;
            if (aliveE == 0 || (::Time.getRound() - startR + 1) >= 4 || polls >= 220)
            {
                try { ::Time.setVirtualSpeed(1.0); } catch (eSp2) {}
                if (liveU1 != null && !::MSU.isNull(liveU1) && liveU1.isAlive())
                    c.eq(liveU1.getFaction(), ::Const.Faction.PlayerAnimals, "raised armored Unhold remains an ally in battle");
                c.eq(friendlyHits, 0, "0 friendly hits across multi-round resurrected Unhold + zombies + Mentor combat (" + friendlySample + ")");
                c.ok(enemyDmgTaken > 0, "resurrected Unholds & zombies actively attacked enemies (dmg=" + enemyDmgTaken + ")");
                foreach (al in allies)
                {
                    try { tsb.removeEntity(al); } catch (eRA) {}
                    safeRemove(al);
                }
                foreach (ef in enemies)
                {
                    try { tsb.removeEntity(ef); } catch (eRE) {}
                    safeRemove(ef);
                }
                foreach (sp in savedParked)
                {
                    if (sp != null && !::MSU.isNull(sp) && sp.isAlive() && sp.isPlacedOnMap())
                        try { if (tsb.findEntityByID(tsb.m.AllEntities, sp.getID()) == null) tsb.addEntity(sp); } catch (eRS) {}
                }
                T.finishCase(137, "test_137_undead_unhold_friendly_fire_and_greenskin_facing_regression", c);
                _next();
                return;
            }
            ::Time.scheduleEvent(::TimeUnit.Real, 100, watch, null);
        };
        ::Time.scheduleEvent(::TimeUnit.Real, 120, watch, null);
            });
        }, null);
    }

    // -------------------------------------------------------------------------
    // #138: Multi-Stage Skill Particle VFX (#192/#193) & 91 Mount/Barding 2-3 Sentence Lore Descriptions (#196)
    // -------------------------------------------------------------------------
    local function countPeriods( _str )
    {
        if (typeof _str != "string" || _str == "")
            return 0;
        local cnt = 0, pos = 0;
        while (true)
        {
            local idx = _str.find("。", pos);
            if (idx == null)
                break;
            cnt += 1;
            pos = idx + "。".len();
        }
        return cnt;
    }

    local function test_138_skill_particle_vfx_and_91_mount_barding_lore_descriptions( _arena )
    {
        T.caseRun(138, "test_138_skill_particle_vfx_and_92_mount_barding_lore_descriptions", function(c)
        {
            // 1. Audit all 64 mounts + 28 bardings (92 definitions) for a short one or two sentence description (long lore removed 2026-12-28):
            c.eq(M.Mounts.len(), 66, "M.Mounts contains all 66 mounts (39 ground + 27 flying)");
            c.eq(M.Armors.len(), 29, "M.Armors contains all 29 bardings (17 ground + 12 flying)");
            foreach (mid, mdef in M.Mounts)
            {
                local desc = ("Description" in mdef && typeof mdef.Description == "string") ? mdef.Description : "";
                local cjk = countChineseChars(desc);
                local periods = countPeriods(desc);
                c.ok(cjk >= 12 && cjk <= 70 && periods >= 1, "Mount " + mid + " has a short description (cjk=" + cjk + " periods=" + periods + ")");
                c.eq(hasBannedTerm(desc), null, "Mount " + mid + " description has 0 banned #142 terms");
            }
            foreach (aid, adef in M.Armors)
            {
                local desc = ("Description" in adef && typeof adef.Description == "string") ? adef.Description : "";
                local cjk = countChineseChars(desc);
                local periods = countPeriods(desc);
                c.ok(cjk >= 12 && cjk <= 70 && periods >= 1, "Barding " + aid + " has a short description (cjk=" + cjk + " periods=" + periods + ")");
                c.eq(hasBannedTerm(desc), null, "Barding " + aid + " description has 0 banned #142 terms");
            }

            // Wreck state description on pale_mount_item + Mount Management Panel summary payload:
            local wreckIt = ::new("scripts/items/misc/pale_mount_item");
            local wreckRec = M.newRecord("bone_warhorse", { SkipTraits = true, Wreck = true, Dur = 0 });
            wreckIt.setRecord(wreckRec);
            c.ok(wreckIt.getName().find("残骸") != null && wreckIt.getDescription().find("修复") != null,
                "Wreck pale_mount_item is named as a wreck and says where to repair it");
            if ("UI" in M && "formatRecordSummary" in M.UI)
            {
                local sumRec = M.UI.formatRecordSummary(M.newRecord("warhorse", { SkipTraits = true, Armor = "knight_barding", ArmorVal = 120 }));
                c.ok(("description" in sumRec) && typeof sumRec.description == "string" && countChineseChars(sumRec.description) >= 12,
                    "M.UI.formatRecordSummary exposes mount description to Mount Management Panel");
                c.ok(("armorDescription" in sumRec) && typeof sumRec.armorDescription == "string" && countChineseChars(sumRec.armorDescription) >= 12,
                    "M.UI.formatRecordSummary exposes armorDescription to Mount Management Panel");
            }

            // 2. Verify all 30 custom FX brushes referenced by flight_skill_fx.nut & flight_visuals.nut exist (#192/#193):
            c.eq("playFlightSkillFX" in S && typeof S.playFlightSkillFX == "function", true, "S.playFlightSkillFX registered");
            c.eq("addFlightSkillFXResources" in S && typeof S.addFlightSkillFXResources == "function", true, "S.addFlightSkillFXResources registered");
            S.addFlightSkillFXResources();

            local fxBrushes = [
                "pale_cfx_holy_ring", "pale_cfx_ember", "pale_cfx_mote", "pale_cfx_crimson_spark",
                "pale_cfx_purify_wisp", "pale_cfx_sunburst_sigil",
                "pale_proj_totem_gaze_splash", "pale_proj_wyvern_venom_splash", "pale_proj_vulture_ember_splash",
                "pale_fx_undead_wing_wisp", "pale_fx_undead_wing_cold_glow",
                "pale_fx_flamewing_breath_cone", "pale_fx_flamewing_ground_scorch",
                "pale_fx_ash_vulture_ember_aura", "pale_fx_bat_shriek_wave",
                "pale_fx_frost_raven_mist", "pale_fx_frost_eagle_rime", "pale_fx_crow_feathers_burst",
                "pale_fx_obsidian_shards", "pale_fx_crash_ring", "pale_fx_crash_crack",
                "pale_fx_shed_feather", "pale_fx_shed_membrane", "pale_fx_shed_bone",
                "pale_fx_takeoff_dust_snow", "pale_fx_takeoff_dust_sand", "pale_fx_takeoff_dust_grass"
            ];
            foreach (fb in fxBrushes)
                c.eq(::doesBrushExist(fb), true, "FX brush exists: " + fb);

            // 3. Exercise every S.playFlightSkillFX key + ground cavalry charge VFX listeners on visible tiles (0 Script/Brush errors):
            local ox = _arena.X + 2, oy = _arena.Y + 2;
            T.revealArena(ox + 2, oy + 2, 8);
            local t0 = ::Tactical.getTileSquare(ox + 1, oy + 2);
            local t1 = ::Tactical.getTileSquare(ox + 3, oy + 2);
            local t2 = ::Tactical.getTileSquare(ox + 4, oy + 2);
            local visProbe = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, ox + 1, oy + 2, false);
            T.ensureVisible(visProbe, t0);
            T.ensureVisible(visProbe, t1);
            T.ensureVisible(visProbe, t2);
            c.eq(t0.IsVisibleForPlayer && t1.IsVisibleForPlayer, true, "VFX test tiles are visible to player so canPlayTile() returns true");

            S.playFlightSkillFX("orc_ere_we_go", t0, null, { BuffedTiles = [t1, t2] });
            S.playFlightSkillFX("orc_skull_crack", t0, t1);
            S.playFlightSkillFX("orc_totem_gaze_shot", t0, t1);
            S.playFlightSkillFX("bone_dragon_breath", t0, t1, { Tiles = [t1, t2] });
            S.playFlightSkillFX("flamewing_breath", t0, t1, { Tiles = [t1, t2], TargetLayerAir = false });
            S.playFlightSkillFX("flamewing_breath", t0, t1, { Tiles = [t1], TargetLayerAir = true });
            S.playFlightSkillFX("wyvern_spit", t0, t1);
            S.playFlightSkillFX("vulture_ember", t0, t1);
            S.playFlightSkillFX("vulture_scavenge", t0, t1);
            S.playFlightSkillFX("bat_shriek", t0, t1);
            S.playFlightSkillFX("frost_raven_cry", t0, t1);
            S.playFlightSkillFX("crows_blind", t0, t1);
            S.playFlightSkillFX("eagle_mark", t0, t1);
            S.playFlightSkillFX("gargoyle_petrify", t0, t0);
            S.playFlightSkillFX("wing_buffet_takeoff", t0, null, { OnBoneDragon = true, IsUndead = true, FamilyID = "bone_dragon", PushedTiles = [t1, t2] });
            S.playFlightSkillFX("wing_buffet_takeoff", t0, null, { OnBoneDragon = false, IsUndead = false, FamilyID = "giant_bat", PushedTiles = [t1] });
            S.playFlightSkillFX("wing_buffet_takeoff", t0, null, { OnBoneDragon = false, IsUndead = false, FamilyID = "eagle", PushedTiles = [t1] });
            S.playFlightSkillFX("spectral_soul_impact", t0, t1);
            S.playFlightSkillFX("mount_web", t0, t1, { Poisoned = true });
            S.playFlightSkillFX("mount_serpent_bite", t0, t1);
            S.playFlightSkillFX("mount_devour", t0, t1);
            S.playFlightSkillFX("mount_bite", t0, t1, { MountID = "undead_direwolf", TargetBleeding = false });
            S.playFlightSkillFX("mount_bite", t0, t1, { MountID = "hellwolf_king", TargetBleeding = false });
            S.playFlightSkillFX("mount_bite", t0, t1, { MountID = "tamed_direwolf", TargetBleeding = true });
            S.playFlightSkillFX("wheel_about", t0, null, { Airborne = true, IsUndead = true, FamilyID = "wyvern" });
            S.playFlightSkillFX("wheel_about", t0, null, { Airborne = true, IsUndead = false, FamilyID = "giant_bat" });
            S.playFlightSkillFX("wheel_about", t0, null, { Airborne = false, IsUndead = false, FamilyID = "horse" });

            // Also fire charge.start / charge.ram / charge.hit event bus listeners across Spectral, Hellfire, Sacred, and Undead ground mounts:
            local dummyFoe = T.spawnUnit("scripts/entity/tactical/enemies/bandit_thug", ::Const.Faction.Enemy, ox + 3, oy + 2, false);
            try
            {
                M.emit("charge.start", { Charge = { Spectral = true, Tiles = [t0, t1], Target = dummyFoe, Plan = { PassedEnemies = [dummyFoe] } } });
                foreach (cmid in ["hellfire_destrier", "unicorn", "bone_warhorse"])
                {
                    local charge = { Spectral = false, Tiles = [t0, t1], Rider = visProbe, Target = dummyFoe,
                        State = M.newState(M.newRecord(cmid, { SkipTraits = true })), ChargeMode = "ground", Ram = { Total = 24 },
                        PincerTier = 1, Trample = 12, Blocked = false, Repelled = false };
                    foreach (evt in ["charge.start", "charge.ram", "charge.hit"])
                        M.emit(evt, { Charge = charge });
                }
            }
            catch (eChg)
            {
                c.ok(false, "charge VFX event bus threw exception: " + eChg);
            }
            T.despawnUnit(dummyFoe);
            T.despawnUnit(visProbe);
            c.ok(true, "all 27 playFlightSkillFX variants and 4 ground charge VFX listeners executed with 0 errors");

            // 4. Mount Upgrade & Bone-Bind Ceremony Animation Spec Builder & SuppressPromoAnim Guard (#228):
            c.eq("buildMountUpgradeAnimSpec" in S && typeof S.buildMountUpgradeAnimSpec == "function", true, "S.buildMountUpgradeAnimSpec registered");
            c.eq("triggerMountUpgradeAnimation" in S && typeof S.triggerMountUpgradeAnimation == "function", true, "S.triggerMountUpgradeAnimation registered");

            local specGround = S.buildMountUpgradeAnimSpec(M.newRecord("bone_nag", { SkipTraits = true }), M.newRecord("bone_warhorse", { SkipTraits = true }), "upgrade");
            c.ok(specGround != null && specGround.theme == "cyan" && specGround.isHigh == false && specGround.badge == "坐 骑 升 阶",
                "T1->T2 ground upgrade spec builds cyan 2-ring stage");
            c.ok(specGround.before != null && specGround.before.kind == "ground" && specGround.before.sheetIndex >= 0
                && specGround.after != null && specGround.after.kind == "ground" && specGround.after.sheetIndex >= 0,
                "Ground upgrade spec resolves 172x148 ground preview sheet indices + fallback icons");

            local specBind = S.buildMountUpgradeAnimSpec(M.newRecord("unicorn", { SkipTraits = true }), M.newRecord("nightmare", { SkipTraits = true, Armor = "nether_iron_barding" }), "bind");
            c.ok(specBind != null && specBind.theme == "violet" && specBind.isHigh == true && specBind.badge == "高 阶 重 铸"
                && specBind.after.armorID == "nether_iron_barding",
                "Unicorn->Nightmare bone-bind spec resolves violet T4 3-ring stage + factory barding");

            local specFlyUp = S.buildMountUpgradeAnimSpec(M.newRecord("undead_wyvern", { SkipTraits = true }), M.newRecord("nether_bone_wyvern", { SkipTraits = true }), "upgrade");
            c.ok(specFlyUp != null && specFlyUp.before.kind == "flight" && specFlyUp.before.stance == "folded"
                && specFlyUp.after.kind == "flight" && specFlyUp.after.stance == "spread" && specFlyUp.after.familyPreviewIndex >= 0,
                "Flying upgrade spec morphs folded before-pose into spread _air after-pose");

            local specDragon = S.buildMountUpgradeAnimSpec(M.newRecord("nether_bone_wyvern", { SkipTraits = true }), M.newRecord("bone_dragon", { SkipTraits = true }), "upgrade", { Count = 2 });
            c.ok(specDragon != null && specDragon.theme == "violet" && specDragon.isHigh == true && specDragon.badge == "传 奇 铸 龙"
                && specDragon.subtitle.find("冥铁骸骨飞龙 ×2  →  冥渊骨龙") != null && specDragon.subtitle.find("4 阶 → 5 阶") != null
                && specDragon.after.stance == "spread",
                "2-into-1 T5 bone_dragon spec builds 传奇铸龙 violet 3-ring spread-wing reveal");

            foreach (sp in [specGround, specBind, specFlyUp, specDragon])
            {
                foreach (fk in ["headerStart", "headerMorph", "badge", "title", "subtitle"])
                    c.eq(hasBannedTerm(sp[fk]), null, "Mount promo spec " + fk + " has 0 banned #142 terms");
            }

            local prevSuppress = S.SuppressPromoAnim;
            local prevQueueLen = ("PendingMountUpgradeAnims" in S) ? S.PendingMountUpgradeAnims.len() : 0;
            try
            {
                S.SuppressPromoAnim = true;
                local fired = S.triggerMountUpgradeAnimation(M.newRecord("bone_nag", { SkipTraits = true }), M.newRecord("bone_warhorse", { SkipTraits = true }), "upgrade");
                c.eq(fired, false, "S.triggerMountUpgradeAnimation returns false when S.SuppressPromoAnim == true");
                c.eq(S.PendingMountUpgradeAnims.len(), prevQueueLen, "S.SuppressPromoAnim prevents queueing pending mount upgrade anims during batch suites");
            }
            catch (eSup)
            {
                S.SuppressPromoAnim = prevSuppress;
                throw eSup;
            }
            S.SuppressPromoAnim = prevSuppress;

            // #376/#377/#378: +30 px global tactical overhead HP/armor bar & IconMini lift brushes + battle_art.nut remap:
            c.eq(::doesBrushExist("entityoverlay_top"), true, "ui.brush +30px entityoverlay_top loaded");
            c.eq(::doesBrushExist("entityoverlay_bottom"), true, "ui.brush +30px entityoverlay_bottom loaded");
            c.eq(::doesBrushExist("entityoverlay_bar_24"), true, "ui.brush +30px entityoverlay_bar_24 loaded");
            c.eq(::doesBrushExist("pale_lift_perk_rf_bulwark_mini"), true, "pale_ext_rf_ui_mini_lift.brush loaded (bulwark)");
            c.eq(::doesBrushExist("pale_lift_perk_rf_decisive_mini"), true, "pale_ext_rf_ui_mini_lift.brush loaded (decisive)");
            foreach (icon in ["manchatcher_effect_caught_mini", "druid_regrowth_mini", "perk_bp_poke_and_kite_mini",
                "perk_uc_rise_from_the_bones_mini", "ph_potion_barb_effect_mini"])
                c.ok(::doesBrushExist(icon) && ::doesBrushExist("pale_lift_" + icon), "campaign mini pair " + icon);
            local rfBulwark = ::new("scripts/skills/perks/perk_rf_bulwark");
            c.eq(rfBulwark.getIconMini(), "pale_lift_perk_rf_bulwark_mini", "battle_art.nut remaps external Reforged IconMini to pale_lift_*");
            c.eq(rfBulwark.m.IconMini, "perk_rf_bulwark_mini", "reading an icon keeps the source skill unchanged");
            rfBulwark.m.IconMini = "druid_regrowth_mini";
            c.eq(rfBulwark.getIconMini(), "pale_lift_druid_regrowth_mini", "dynamic mini uses its current brush");
            rfBulwark.m.IconMini = "pale_lift_druid_regrowth_mini";
            c.eq(rfBulwark.getIconMini(), rfBulwark.m.IconMini, "pre-lifted mini stays unchanged");
            rfBulwark.m.IconMini = "";
            c.eq(rfBulwark.getIconMini(), "", "empty mini stays hidden");
        });
    }

    // -------------------------------------------------------------------------
    // #139: mod_maxi_tooltips Scheme B Damage Preview Table Live Battle Verification (#238/#239/#240)
    // -------------------------------------------------------------------------
    local function joinTooltipHtml( _entries )
    {
        if (typeof _entries != "array")
            return "";
        local out = "";
        foreach (e in _entries)
        {
            if (typeof e != "table")
                continue;
            if ("text" in e && typeof e.text == "string")
                out += e.text + "\n";
            if ("children" in e && typeof e.children == "array")
            {
                foreach (ch in e.children)
                    if (typeof ch == "table" && "text" in ch && typeof ch.text == "string")
                        out += ch.text + "\n";
            }
        }
        return out;
    }

    local function stripTargetArmor( _actor )
    {
        local items = _actor.getItems();
        foreach (sl in [::Const.ItemSlot.Head, ::Const.ItemSlot.Body, ::Const.ItemSlot.Offhand])
        {
            local it = items.getItemAtSlot(sl);
            if (it != null)
                items.unequip(it);
        }
        _actor.getSkills().update();
    }

    local function equipMainWeapon( _actor, _weaponScript )
    {
        local items = _actor.getItems();
        foreach (sl in [::Const.ItemSlot.Mainhand, ::Const.ItemSlot.Offhand])
        {
            local it = items.getItemAtSlot(sl);
            if (it != null)
                items.unequip(it);
        }
        items.equip(::new("scripts/items/" + _weaponScript));
        _actor.getSkills().update();
    }

    local function test_139_maxi_tooltips_scheme_b_damage_preview_live( _arena )
    {
        T.caseRun(139, "test_139_maxi_tooltips_scheme_b_damage_preview_live", function(c)
        {
            c.eq("ModMaxiTooltips" in ::getroottable() && "TacticalTooltip" in ::ModMaxiTooltips, true, "ModMaxiTooltips.TacticalTooltip loaded");
            local mtt = ::ModMaxiTooltips.TacticalTooltip;

            // Config bugfix check: hit_factors_title -> "命中系数"
            local hfTitleSetting = ::ModMaxiTooltips.Mod.ModSettings.getSetting("hit_factors_title");
            c.ok(hfTitleSetting != null && hfTitleSetting.getName() == "命中系数",
                "zz_mod_config hit_factors_title fixed to 命中系数");

            local ox = _arena.X + 2, oy = _arena.Y + 3;
            T.revealArena(ox + 1, oy, 6);
            local tAtk = ::Tactical.getTileSquare(ox + 1, oy);
            local tDef = ::Tactical.getTileSquare(ox + 2, oy);

            local attacker = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, ox + 1, oy, false);
            local target = T.spawnUnit("scripts/entity/tactical/enemies/bandit_thug", ::Const.Faction.Enemy, ox + 2, oy, false);
            attacker.m.BaseProperties.MeleeSkill = 85;
            attacker.getSkills().update();
            T.ensureVisible(attacker, tAtk);
            T.ensureVisible(attacker, tDef);

            // 1) Unarmored single-hit (0/0 head & body armor, lethal range -> overview + header + 头/身 rows + '-' armor cells)
            stripTargetArmor(target);
            target.m.BaseProperties.Hitpoints = 45;
            target.setHitpoints(45);
            target.getSkills().update();
            equipMainWeapon(attacker, "weapons/noble_sword");
            local slash = attacker.getSkills().getSkillByID("actives.slash");
            c.ok(slash != null, "attacker has actives.slash");

            local rows1 = mtt.attack_info_tooltip(attacker, target, slash);
            local html1 = joinTooltipHtml(rows1);
            local idxActual1 = html1.find("实际击杀率");
            local idxCond1 = html1.find("命中后致死率");
            c.ok(idxActual1 != null && idxCond1 != null && idxActual1 < idxCond1,
                "Scenario 1 unarmored: top overview row displays 实际击杀率 on left and 命中后致死率 on right");
            c.ok(html1.find("maxi_tt_marginal_kill.png") != null && html1.find("maxi_tt_overall_kill_given_hit.png") != null
                && html1.find("maxi_tt_head_hit_chance.png") != null && html1.find("maxi_tt_body_hit_chance.png") != null,
                "Scenario 1 unarmored: embeds repainted marginal/conditional kill and head/body part icons");
            c.eq(html1.find("总击杀率"), null, "Scenario 1 unarmored: deprecated 总击杀率 absent");
            c.eq(html1.find("命中击杀率"), null, "Scenario 1 unarmored: deprecated 命中击杀率 absent");
            c.ok(html1.find("maxi-tt-header") != null
                && html1.find(">部位<") != null && html1.find(">概率<") != null
                && html1.find(">伤害<") != null && html1.find(">头甲<") != null
                && html1.find(">身甲<") != null && html1.find(">致死率<") != null,
                "Scenario 1 unarmored: mini table header contains 部位 | 概率 | 伤害 | 头甲 | 身甲 | 致死率");
            c.eq(html1.find(">几率<"), null, "Scenario 1 unarmored: unified 概率 terminology (no 几率 header)");
            c.eq(html1.find(">击杀<"), null, "Scenario 1 unarmored: table header uses 致死率 instead of 击杀");
            c.ok(html1.find(">头<") != null && html1.find(">身<") != null && html1.find("maxi-col--empty'>-<") != null,
                "Scenario 1 unarmored: 头/身 rows and muted '-' placeholders for 0 armor damage");
            local fullActorTT1 = joinTooltipHtml(target.getTooltip(slash));
            c.ok(fullActorTT1.find("实际击杀率") != null && fullActorTT1.find("命中后致死率") != null && fullActorTT1.find(">致死率<") != null,
                "Scenario 1 unarmored: full target.getTooltip(slash) embeds Scheme B/1 table");

            // 2) Heavy-armored target with both head & body armor damage
            target.getItems().equip(::new("scripts/items/helmets/full_helm"));
            target.getItems().equip(::new("scripts/items/armor/coat_of_plates"));
            target.m.BaseProperties.Hitpoints = 180;
            target.setHitpoints(180);
            target.getSkills().update();
            local rows2 = mtt.attack_info_tooltip(attacker, target, slash);
            local headRow2 = "", bodyRow2 = "";
            foreach (r2 in rows2)
            {
                if ("text" in r2 && r2.text.find(">头<") != null) headRow2 = r2.text;
                if ("text" in r2 && r2.text.find(">身<") != null) bodyRow2 = r2.text;
            }
            c.ok(headRow2.find("maxi-col--armor'>") != null && bodyRow2.find("maxi-col--armor'>") != null,
                "Scenario 2 heavy armor: 头 row shows head armor damage and 身 row shows body armor damage");

            // 3) Split Man two-handed axe (actives.split_man -> 劈裂 tag + dual armor columns on each row)
            equipMainWeapon(attacker, "weapons/greataxe");
            local splitMan = attacker.getSkills().getSkillByID("actives.split_man");
            c.ok(splitMan != null, "attacker equipped greataxe with actives.split_man");
            local rows3 = mtt.attack_info_tooltip(attacker, target, splitMan);
            local html3 = joinTooltipHtml(rows3);
            c.ok(html3.find(">劈裂<") != null && html3.find("maxi_tt_split_man_tag.png") != null
                && html3.find("maxi_tt_splitman_head_hit_chance.png") != null && html3.find("maxi_tt_splitman_body_hit_chance.png") != null,
                "Scenario 3 split_man: annotates 劈裂 tag + splitman icons");
            local headArmorCells3 = 0;
            foreach (r3 in rows3)
            {
                if ("text" in r3 && r3.text.find(">头<") != null)
                {
                    local p0 = r3.text.find("maxi-col--armor'>");
                    if (p0 != null && r3.text.find("maxi-col--armor'>", p0 + 10) != null)
                        headArmorCells3 = 2;
                }
            }
            c.eq(headArmorCells3, 2, "Scenario 3 split_man: primary+secondary splash populates both 头甲 and 身甲 columns");

            // 4) Multi-hit 3-headed flail (actives.cascade primary 3-hit attack -> 1击头 / 1击身 / 2击 / 3击; use ~55% sub-strike hit chance so 1/2/3-hit rows are all >= 8%)
            attacker.m.BaseProperties.MeleeSkill = 55;
            equipMainWeapon(attacker, "weapons/three_headed_flail");
            local multiSkill = attacker.getSkills().getSkillByID("actives.cascade");
            if (multiSkill == null)
                multiSkill = attacker.getSkills().getSkillByID("actives.hail");
            c.ok(multiSkill != null, "attacker equipped three_headed_flail multi-hit skill");
            local rows4 = mtt.attack_info_tooltip(attacker, target, multiSkill);
            local html4 = joinTooltipHtml(rows4);
            c.ok(html4.find(">1击头<") != null && html4.find(">1击身<") != null
                && html4.find(">2击<") != null && html4.find(">3击<") != null
                && html4.find("maxi_tt_multihit_head_hit_chance.png") != null && html4.find("maxi_tt_multihit_body_hit_chance.png") != null
                && html4.find("maxi_tt_num_hits_2.png") != null && html4.find("maxi_tt_num_hits_3.png") != null,
                "Scenario 4 multi-hit flail: renders 1击头, 1击身, 2击, 3击 row labels and multihit icons");
            attacker.m.BaseProperties.MeleeSkill = 85;

            // 5) Single-line merged '全部' mode (hit_chance tablesAreEqual bugfix on 0/0 headshot-immune target)
            equipMainWeapon(attacker, "weapons/noble_sword");
            slash = attacker.getSkills().getSkillByID("actives.slash");
            stripTargetArmor(target);
            target.m.BaseProperties.IsImmuneToHeadshots = true;
            target.m.BaseProperties.Hitpoints = 180;
            target.setHitpoints(180);
            target.getSkills().update();
            local rows5 = mtt.attack_info_tooltip(attacker, target, slash);
            local dataRowCount5 = 0;
            local mergedRow5 = "";
            foreach (r5 in rows5)
            {
                if ("text" in r5 && r5.text.find("maxi-tt-row") != null)
                {
                    dataRowCount5 += 1;
                    mergedRow5 = r5.text;
                }
            }
            c.eq(dataRowCount5, 1, "Scenario 5 single-line merge: collapses equal head/body rows into 1 row despite 25/75 hit_chance");
            c.ok(mergedRow5.find(">全部<") != null && mergedRow5.find(">100%<") != null && mergedRow5.find("maxi_tt_generic_hit_chance.png") != null,
                "Scenario 5 single-line merge: merged row displays 全部, generic hit icon, and 100% combined probability");
            target.m.BaseProperties.IsImmuneToHeadshots = false;

            // 6) Nine Lives ('! 九命猫') compatibility without altering kill-probability math
            target.m.BaseProperties.Hitpoints = 12;
            target.setHitpoints(12);
            target.getSkills().add(::new("scripts/skills/perks/perk_nine_lives"));
            target.getSkills().update();
            local rows6 = mtt.attack_info_tooltip(attacker, target, slash);
            local html6 = joinTooltipHtml(rows6);
            c.ok(html6.find("! 九命猫") != null && html6.find("maxi_tt_nine_lives_tag.png") != null
                && html6.find("实际击杀率") != null && html6.find("命中后致死率") != null && html6.find(">100%<") != null,
                "Scenario 6 Nine Lives: displays ! 九命猫 warning tag + icon while keeping pre-Nine-Lives kill% math intact");
            local actorTT6 = target.getTooltip(slash);
            local hasFactorWarn6 = false;
            foreach (e6 in actorTT6)
            {
                if (typeof e6 == "table" && "children" in e6 && typeof e6.children == "array")
                {
                    foreach (ch6 in e6.children)
                        if (typeof ch6 == "table" && ("icon" in ch6) && ch6.icon == "ui/tooltips/warning.png" && ("text" in ch6) && ch6.text.find("九命猫") != null)
                            hasFactorWarn6 = true;
                }
            }
            c.eq(hasFactorWarn6, true, "Scenario 6 Nine Lives: hit_factors warning icon 九命猫 entry also preserved");

            // 7) show_calculation_time footer row
            local calcSetting = ::ModMaxiTooltips.Mod.ModSettings.getSetting("show_calculation_time");
            calcSetting.setPersistence(false);
            local prevCalc = calcSetting.getValue();
            try
            {
                calcSetting.set(true, false, false);
                local rows7 = mtt.attack_info_tooltip(attacker, target, slash);
                local lastHtml7 = rows7.len() > 0 && ("text" in rows7[rows7.len() - 1]) ? rows7[rows7.len() - 1].text : "";
                c.ok(lastHtml7.find("maxi-tt-calc") != null && lastHtml7.find("maxi_tt_calculation_time.png") != null
                    && lastHtml7.find("计算耗时") != null && lastHtml7.find("ms") != null,
                    "Scenario 7 show_calculation_time: emits calculation-time footer row + hourglass icon at bottom");
            }
            catch (eCalc)
            {
                calcSetting.set(prevCalc, false, false);
                throw eCalc;
            }
            calcSetting.set(prevCalc, false, false);

            T.despawnUnit(target);
            T.despawnUnit(attacker);
        });
    }

    // -------------------------------------------------------------------------
    // #140: BBFusion Random Affixes + Body Armor Upgrades (setUpgrade / Swap / Damaged / Pre-Upgraded / Save-Load) Live Compat (#304/#306)
    // -------------------------------------------------------------------------
    local function checkArmorReloads(c)
    {
        foreach (path in ["armor/reinforced_mail_hauberk", "armor/named/named_noble_mail_armor", "helmets/full_helm", "helmets/named/wolf_helmet"])
        {
            local helmet = path.find("helmets/") == 0, script = "scripts/items/" + path;
            foreach (upgrade in ["", "metal_pauldrons_upgrade", "light_padding_replacement_upgrade"])
            {
                if (helmet && upgrade != "") continue;
                local item = ::new(script), bare = item.getConditionMax();
                item.getTooltip();
                local stats = item.BBFusionStats, field = helmet ? "HEAD" : "ARM";
                stats[field] = helmet ? 19 : 22;
                ::BBFusion.ApplyFusionArmorItem(item, stats, null);
                if (upgrade != "") item.setUpgrade(::new("scripts/items/armor_upgrades/" + upgrade));
                local delta = upgrade == "metal_pauldrons_upgrade" ? 40 : 0;
                local expected = bare + delta + stats[field], stamina = item.getStaminaModifier();
                local label = path + " " + upgrade;
                c.eq(item.getConditionMax(), expected, label + " initial total");
                item.setCondition(expected - 37);
                for (local i = 0; i < 4; ++i)
                {
                    // Simulate an older save made after three duplicate applications.
                    if (i == 3 && upgrade != "")
                    {
                        item.m.BBF_UpgCondDelta += 66;
                        item.m.ConditionMax += 66;
                    }
                    local stream = T.newMemStream();
                    item.onSerialize(stream);
                    stream.resetRead();
                    item = ::new(script);
                    item.onDeserialize(stream);
                    c.eq(stream.Pos, stream.Buf.len(), label + " stream fully consumed");
                    c.eq(item.getConditionMax(), expected, label + " maximum on load " + i);
                    item.getTooltip();
                    item.getTooltip();
                    c.eq(item.getCondition(), expected - 37, label + " damage retained");
                    c.eq(item.getConditionMax(), expected, label + " maximum after hover");
                    c.eq(item.getStaminaModifier(), stamina, label + " stamina retained");
                    c.eq(item.m.BBF_BaseConditionMax, bare, label + " bare value retained");
                    c.eq(item.BBFusionStats[field], stats[field], label + " same affix");
                    if (!helmet) c.eq(item.m.BBF_UpgCondDelta, delta, label + " attachment only");
                }
                if (upgrade != "")
                {
                    item.setUpgrade(null);
                    c.eq(item.getConditionMax(), bare + 22, label + " removal keeps one affix");
                }
            }
        }
    }

    local function test_140_bbfusion_armor_upgrade_affixes_compat_live( _arena )
    {
        T.caseRun(140, "test_140_bbfusion_armor_upgrade_affixes_compat_live", function(c)
        {
            c.eq("BBFusion" in ::getroottable() && "Armor" in ::BBFusion && "Diablo" in ::BBFusion, true, "BBFusion.Armor loaded");
            local ox = _arena.X + 2, oy = _arena.Y + 4;
            local wearer = T.spawnUnit("scripts/entity/tactical/humans/noble_footman", ::Const.Faction.Player, ox, oy, false);

            T.setRandomAffixes(true);
            try
            {
                ::BBFusion.Diablo.MSU.EnableRandomStats = true;

                checkArmorReloads(c);

                // 1) User screenshot exact repro: reinforced_mail_hauberk (210 / -26) hovered/equipped FIRST, then metal_pauldrons_upgrade attached!
                local arm1 = ::new("scripts/items/armor/reinforced_mail_hauberk");
                local pureCond1 = arm1.m.ConditionMax;    // 210
                local pureStam1 = arm1.m.StaminaModifier; // -26
                c.eq(pureCond1, 210, "reinforced_mail_hauberk base ConditionMax == 210");
                c.eq(pureStam1, -26, "reinforced_mail_hauberk base StaminaModifier == -26");

                wearer.getItems().equip(arm1);
                wearer.getSkills().update();
                arm1.getTooltip();
                c.ok("BBFusionStats" in arm1 && arm1.BBFusionStats != null, "BBFusion rolled stats on equipped reinforced_mail_hauberk");
                local armDelta1 = ("ARM" in arm1.BBFusionStats && arm1.BBFusionStats.ARM != null) ? arm1.BBFusionStats.ARM : 0;
                c.eq(arm1.getArmorMax(), pureCond1 + armDelta1, "pre-upgrade getArmorMax == 210 + BBF ARM (" + armDelta1 + ")");

                local pauldrons = ::new("scripts/items/armor_upgrades/metal_pauldrons_upgrade");
                local pCondD = pauldrons.m.ConditionModifier;
                local pStamD = -pauldrons.m.StaminaModifier;
                arm1.setUpgrade(pauldrons);
                arm1.getTooltip();
                wearer.getSkills().update();
                arm1.getTooltip(); // 2nd tooltip hover previously wiped upgrade back to 210 / -26!

                c.eq(arm1.m.BBF_BaseConditionMax, pureCond1, "BBF_BaseConditionMax stays pure un-upgraded 210");
                c.eq(arm1.m.BBF_BaseStaminaModifier, pureStam1, "BBF_BaseStaminaModifier stays pure un-upgraded -26");
                c.eq(arm1.getArmorMax(), pureCond1 + pCondD + armDelta1, "metal_pauldrons_upgrade ConditionMax preserved across getTooltip & update (" + arm1.getArmorMax() + ")");
                c.eq(arm1.getArmor(), pureCond1 + pCondD + armDelta1, "metal_pauldrons_upgrade full Condition preserved");
                c.eq(arm1.getStaminaModifier(), pureStam1 + pStamD, "metal_pauldrons_upgrade StaminaModifier preserved (" + arm1.getStaminaModifier() + ")");
                c.eq(wearer.getArmor(::Const.BodyPart.Body), pureCond1 + pCondD + armDelta1, "equipped actor combat Body armor reflects base + upgrade + BBF ARM");

                // 2) Swap to V4.0 flight wyvern_scales_upgrade AND multiplicative light_padding_replacement_upgrade (* 0.8 on pure -26 -> -21)!
                local wyvUpg = ::new("scripts/items/armor_upgrades/wyvern_scales_upgrade");
                local wCondD = wyvUpg.m.ConditionModifier;
                local wStamD = -wyvUpg.m.StaminaModifier;
                arm1.setUpgrade(wyvUpg);
                arm1.getTooltip();
                wearer.getSkills().update();
                c.eq(arm1.getArmorMax(), pureCond1 + wCondD + armDelta1, "swapped wyvern_scales_upgrade ConditionMax exact");
                c.eq(arm1.getStaminaModifier(), pureStam1 + wStamD, "swapped wyvern_scales_upgrade StaminaModifier exact");

                local lightPad = ::new("scripts/items/armor_upgrades/light_padding_replacement_upgrade");
                local expLightStam = (pureStam1 * 0.8).tointeger(); // vanilla BB integer truncation: (-26 * 0.8).tointeger() == -20
                arm1.setUpgrade(lightPad);
                arm1.getTooltip();
                wearer.getSkills().update();
                c.eq(arm1.getArmorMax(), pureCond1 + armDelta1, "swapped light_padding_replacement_upgrade ConditionMax == 210 + BBF ARM");
                c.eq(arm1.getStaminaModifier(), expLightStam, "light_padding_replacement_upgrade computes *0.8 against pure -26 base (" + expLightStam + ")");

                // 3) Damaged armor + attach upgrade: preserves missing durability without free-repair or wipe!
                arm1.setUpgrade(null);
                arm1.setArmor(arm1.getArmorMax() - 60);
                local curBeforeUpg = arm1.getArmor();
                local wyvUpg2 = ::new("scripts/items/armor_upgrades/wyvern_scales_upgrade");
                arm1.setUpgrade(wyvUpg2);
                arm1.getTooltip();
                wearer.getSkills().update();
                c.eq(arm1.getArmorMax(), pureCond1 + wCondD + armDelta1, "damaged armor + wyvern_scales ConditionMax exact");
                c.eq(arm1.getArmor(), curBeforeUpg + wCondD, "damaged armor + wyvern_scales adds only upgrade durability without free-repairing 60 damage");

                // 4) Pre-upgraded enemy/loot armor (setUpgrade BEFORE BBFusion rolls GetOrRollStats)!
                local preArm = ::new("scripts/items/armor/reinforced_mail_hauberk");
                local preUpg = ::new("scripts/items/armor_upgrades/metal_pauldrons_upgrade");
                preArm.setUpgrade(preUpg);
                preArm.getTooltip(); // triggers first BBFusion roll while already upgraded
                local preDelta = ("BBFusionStats" in preArm && preArm.BBFusionStats != null && "ARM" in preArm.BBFusionStats) ? preArm.BBFusionStats.ARM : 0;
                preArm.getTooltip();
                c.eq(preArm.m.BBF_BaseConditionMax, 210, "pre-upgraded armor recovers pure un-upgraded BBF_BaseConditionMax == 210");
                c.eq(preArm.m.BBF_BaseStaminaModifier, -26, "pre-upgraded armor recovers pure un-upgraded BBF_BaseStaminaModifier == -26");
                c.eq(preArm.getArmorMax(), 210 + pCondD + preDelta, "pre-upgraded armor retains 210 + upgrade + BBF ARM");
                c.eq(preArm.getStaminaModifier(), -26 + pStamD, "pre-upgraded armor retains -26 + upgrade stamina");

                // 5) #308 Eager One-Shot Bake (stash.add / equip / convertItemToUIData) & 1st-Hover == 2nd-Hover Exact Parity!
                c.eq("EnsureBakedOnce" in ::BBFusion, true, "BBFusion.EnsureBakedOnce registered (#308)");

                local serializeTooltip = function(_tt)
                {
                    local s = "";
                    if (typeof _tt == "array")
                    {
                        foreach (row in _tt)
                            if (typeof row == "table" && "text" in row && row.text != null)
                                s += row.text + "|";
                    }
                    return s;
                };

                // 5a. Stash eager bake BEFORE any hover/tooltip call (Named items have NamedMinTierID >= 2 -> 100% affix roll):
                local stash = ::World.Assets.getStash();
                local stashWep = ::new("scripts/items/weapons/named/named_sword");
                stash.add(stashWep);
                c.ok("BBFusionStats" in stashWep && stashWep.BBFusionStats != null, "stash.add eagerly rolls BBFusionStats on named_sword before any hover");
                local bakedKeyW1 = null;
                try { bakedKeyW1 = stashWep.m.BBF_BakedKey; } catch (eBK0) { bakedKeyW1 = null; }
                c.ok(bakedKeyW1 != null && bakedKeyW1 != "", "stash.add eagerly stamps BBF_BakedKey on named_sword");
                c.eq(stashWep.m.Condition, stashWep.m.ConditionMax, "freshly eager-baked named_sword keeps full Condition == ConditionMax");
                local wCondBeforeHover = stashWep.m.ConditionMax;
                local wDmgMaxBeforeHover = stashWep.m.RegularDamageMax;
                local wTt1 = serializeTooltip(stashWep.getTooltip());
                local wTt2 = serializeTooltip(stashWep.getTooltip());
                c.eq(wTt1, wTt2, "stash named_sword 1st hover tooltip == 2nd hover tooltip");
                c.eq(stashWep.m.ConditionMax, wCondBeforeHover, "stash named_sword ConditionMax already final before 1st hover");
                c.eq(stashWep.m.RegularDamageMax, wDmgMaxBeforeHover, "stash named_sword RegularDamageMax already final before 1st hover");
                c.eq(stashWep.m.BBF_BakedKey, bakedKeyW1, "BBF_BakedKey stays invariant across repeated hovers");
                local originalRoll = stashWep.BBFusionStats;
                ::BBFusion.Diablo.MSU.EnableRandomStats = false;
                c.eq(::BBFusion.EnsureBakedOnce(stashWep, "weapon"), null, "disabled affixes do not apply even to a warm item");
                local uiColdItem = ::new("scripts/items/armor/linen_tunic");
                c.eq(::BBFusion.EnsureBakedOnce(uiColdItem, "armor"), null, "disabled affixes do not roll a new item");
                c.ok(!("BBFusionStats" in uiColdItem) || uiColdItem.BBFusionStats == null, "cold item stayed unrolled");
                ::BBFusion.Diablo.MSU.EnableRandomStats = true;
                c.eq(::BBFusion.EnsureBakedOnce(stashWep), originalRoll, "reenabling preserves the existing named roll");
                c.eq(stashWep.m.BBF_BakedKey, bakedKeyW1, "toggle preserves weapon bake key");
                c.eq(stashWep.m.RegularDamageMax, wDmgMaxBeforeHover, "toggle preserves actual damage");
                stash.remove(stashWep);

                // 5b. Un-stashed brand-new weapon, body armor, helmet & shield: VERY 1st getTooltip() matches 2nd getTooltip() 1:1 (zero stale 1st-hover):
                foreach (freshPath in [
                    "scripts/items/weapons/named/named_sword",
                    "scripts/items/armor/named/named_noble_mail_armor",
                    "scripts/items/helmets/named/wolf_helmet",
                    "scripts/items/shields/named/named_wing_shield"
                ])
                {
                    local freshIt = ::new(freshPath);
                    local ttFirst = serializeTooltip(freshIt.getTooltip());
                    local ttSecond = serializeTooltip(freshIt.getTooltip());
                    c.ok(ttFirst.len() > 10, freshPath + " builds non-empty 1st tooltip");
                    c.eq(ttFirst, ttSecond, freshPath + " 1st-hover tooltip is 100% identical to 2nd-hover tooltip (#308)");
                }

                // 5c. Pre-hover UI card serialization (UIDataHelper.convertItemToUIData) eagerly bakes armor & tier on panel open:
                local uiArm = ::new("scripts/items/armor/named/named_noble_mail_armor");
                local rawUiBase = uiArm.m.ConditionMax;
                local uiData = ::UIDataHelper.convertItemToUIData(uiArm, true, ::Const.UI.ItemOwner.Stash);
                local uiBakedKey = null;
                try { uiBakedKey = uiArm.m.BBF_BakedKey; } catch (eUBK) { uiBakedKey = null; }
                local uiArmDelta = ("BBFusionStats" in uiArm && uiArm.BBFusionStats != null && "ARM" in uiArm.BBFusionStats && uiArm.BBFusionStats.ARM != null) ? uiArm.BBFusionStats.ARM : 0;
                c.ok(uiBakedKey != null && uiBakedKey != "" && uiArm.getArmorMax() == rawUiBase + uiArmDelta,
                    "convertItemToUIData eagerly bakes named armor durability before 1st hover (" + uiArm.getArmorMax() + " == " + rawUiBase + " + " + uiArmDelta + ")");
                c.ok(uiData != null && ("bbfTier" in uiData) && typeof uiData.bbfTier == "string" && uiData.bbfTier != "" && uiData.bbfTier != "common",
                    "convertItemToUIData exposes non-common bbfTier string on initial panel open (" + (uiData != null && "bbfTier" in uiData ? uiData.bbfTier : "null") + ")");
            }
            catch (eAff)
            {
                T.stopRandomAffixes();
                T.despawnUnit(wearer);
                throw eAff;
            }
            T.stopRandomAffixes();
            c.eq(::BBFusion.Diablo.MSU.EnableRandomStats, false, "BBFusion random affixes cleanly restored to off in test harness memory");
            T.despawnUnit(wearer);
        });
    }

    T.registerGroup(mod, "g15", {
        Title = "P5 All 43 World-Map Events, 43x 640x256 Banners, Banshee Orthogonality, VFX & 91 Mount/Barding Lore Suite",
        Kind = "world",
        Scenario = "scenario.pale_sovereign",
        Seed = "CAVTESTG15",
        OnWorld = function( _ws, _done )
        {
            T.CombatLockEnd = true;
            test_132_all_43_p5_events_registration_cooldowns_and_prose_audit();
            test_133_force_fire_all_43_events_every_option_rewards_and_cleanup();
            test_134_event_12_night_scavengers_banshee_follower_orthogonality();
            test_135_live_onupdatescore_gates_flight_toggle_origin_and_cooldown();
            testEncounterOverflow();

            local dummySpec = clone ::Const.World.Spawn.Troops.BanditThug;
            dummySpec.Faction <- ::Const.Faction.Enemy;
            dummySpec.Variant <- 0;

            T.startFlatCombat(_ws, "CavFlightP5_G15", [dummySpec], function( _ts )
            {
                T.enableTurbo50(_ts);
                local arena = T.prepareFlatArena(12, 8);
                test_136_coherent_ui_all_43_p5_event_banners_640x256_load_check(_ts, function()
                {
                    test_137_undead_unhold_friendly_fire_and_greenskin_facing_regression(arena, function()
                    {
                        test_138_skill_particle_vfx_and_91_mount_barding_lore_descriptions(arena);
                        test_139_maxi_tooltips_scheme_b_damage_preview_live(arena);
                        test_140_bbfusion_armor_upgrade_affixes_compat_live(arena);
                        T.disableTurbo50(_ts);
                        T.waitUntilIdle(function()
                        {
                            ::Time.scheduleEvent(::TimeUnit.Real, 120, function( _tEnd )
                            {
                                T.CombatLockEnd = false;
                                _done(_ts);
                            }, null);
                        });
                    });
                });
            });
        }
    });
}, ::Hooks.QueueBucket.VeryLate);
