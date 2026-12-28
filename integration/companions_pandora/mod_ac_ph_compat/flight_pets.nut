// Consolidated P3 + P4-1..P4-4 Flying Pet Library Registration strictly at indices 95+ (§3.4 & §6.3).
// Loaded in AfterHooks, and invoked ONLY after mod_local_necromancy_companions has registered indices 23..94
// so legacy pet indices 0..94 never shift by even 1 slot!
//
// Enforces V4.2 tamed/bound pet balance:
// - 100% template base Hitpoints (zero x0.60 HP cut) + 0 extra BasicQuirks (only species innate abilities);
// - Living wild flying beasts receive effects.ac_tamed_restraint (-15% default on non-HP 7 positive stats);
// - Undead / Soul-Furnace flying pets (vampiric_bat, rf_draugr_frost_raven, pale_barrow_crows, BGP_* undead flyers)
//   receive effects.bgp_bound_restraint (-15% default on non-HP 7 positive stats);
// - Preserves visual Variant (0..3 -> 1..4) on tame and across unleash / saddle / unsaddle;
// - MaxPerCompany = 2 for each flying pet species.

::AC_PH_Compat.FlightPetsRegistered <- false;
::AC_PH_Compat.FlightBoundPetTypes <- {};

::AC_PH_Compat.makeFlightPetIconFn <- function( _speciesKey )
{
    return function( _variant )
    {
        local v = (typeof _variant == "integer") ? _variant : 1;
        local vsuf = (v <= 1) ? "" : ("_v" + ::Math.min(3, v - 1));
        return "accessory/companions/pale_pet_" + _speciesKey + vsuf + "_70x70.png";
    };
};

::AC_PH_Compat.registerFlightPets95Plus <- function()
{
    if (this.FlightPetsRegistered)
        return;
    if (!("Const" in ::getroottable()) || !("Companions" in ::Const) || !("Library" in ::Const.Companions) || !("TypeList" in ::Const.Companions))
        return;

    local C = ::Const.Companions;
    // Safety guard: never append before necro_ac_library.nut has populated indices 23..94 (length >= 95)!
    if (C.Library.len() < 95)
        return;
    this.FlightPetsRegistered = true;

    local actorStatsOf = function( _actorKey, _fallbackHP, _fallbackStam, _fallbackBrav, _fallbackInit, _fallbackMSk, _fallbackRSk, _fallbackMDef, _fallbackRDef )
    {
        if ("Tactical" in ::Const && "Actor" in ::Const.Tactical && (_actorKey in ::Const.Tactical.Actor))
        {
            local d = ::Const.Tactical.Actor[_actorKey];
            return {
                Hitpoints = ::Math.max(1, ::Math.floor(d.Hitpoints * ::AC_PH_Compat.PetHpMult)),
                Stamina = d.Stamina,
                Bravery = d.Bravery,
                Initiative = d.Initiative,
                MeleeSkill = d.MeleeSkill,
                RangedSkill = d.RangedSkill,
                MeleeDefense = d.MeleeDefense,
                RangedDefense = d.RangedDefense
            };
        }
        return {
            Hitpoints = _fallbackHP,
            Stamina = _fallbackStam,
            Bravery = _fallbackBrav,
            Initiative = _fallbackInit,
            MeleeSkill = _fallbackMSk,
            RangedSkill = _fallbackRSk,
            MeleeDefense = _fallbackMDef,
            RangedDefense = _fallbackRDef
        };
    };

    local livingSpecs = [
        {
            TypeKey = "WildWyvernYoung",
            EntityKey = "WildWyvernYoung",
            Species = "wild_wyvern_young",
            ID = "accessory.pale_pet_wild_wyvern_young",
            Name = "驯服的双足飞龙幼龙",
            LeashName = "双足飞龙幼龙脚链",
            Desc = "一头自荒野岩巢收服的双足飞龙幼龙，可在战斗中放出腾空助战，也可在坐骑面板 1 对 1 上鞍转为 2 阶「驯化双足飞龙幼龙」（7 级以上升为 3 阶）。",
            Value = 1600,
            Strength = 35,
            SkillIcon = "skills/pale_wyvern_bite.png",
            SkillIconSW = "skills/pale_wyvern_bite_sw.png",
            Sounds = ["sounds/enemies/lindwurm_idle_01.wav", "sounds/enemies/lindwurm_idle_02.wav"],
            Fallback = [340, 145, 68, 125, 66, 60, 10, 8],
            Level11Quirks = ["scripts/skills/perks/perk_rf_menacing", "scripts/skills/perks/perk_rf_feral_rage"]
        },
        {
            TypeKey = "WildWyvern",
            EntityKey = "WildWyvern",
            Species = "wild_wyvern",
            ID = "accessory.pale_pet_wild_wyvern",
            Name = "驯服的双足飞龙",
            LeashName = "双足飞龙重铁链",
            Desc = "一头凶悍庞大的成年荒野双足飞龙，可在战斗中放出振翼压阵，也可在坐骑面板直接上鞍转为 3 阶「驯化双足飞龙」。",
            Value = 3000,
            Strength = 55,
            SkillIcon = "skills/pale_wyvern_bite.png",
            SkillIconSW = "skills/pale_wyvern_bite_sw.png",
            Sounds = ["sounds/enemies/lindwurm_idle_01.wav", "sounds/enemies/lindwurm_idle_02.wav"],
            Fallback = [580, 175, 82, 115, 76, 66, 14, 8],
            Level11Quirks = ["scripts/skills/perks/perk_rf_menacing", "scripts/skills/perks/perk_rf_formidable_approach", "scripts/skills/perks/perk_rf_feral_rage"]
        },
        {
            TypeKey = "WildGryphon",
            EntityKey = "WildGryphon",
            Species = "wild_gryphon",
            ID = "accessory.pale_pet_wild_gryphon",
            Name = "驯服的荒野狮鹫",
            LeashName = "狮鹫皮套缰链",
            Desc = "一头自雪山高崖驯服的荒野狮鹫，鹰喙与狮爪威力惊人，可在战斗中放出腾空猎杀，也可上鞍转为「驯化狮鹫」（冠军或 7 级以上升为 4 阶皇家狮鹫）。",
            Value = 3100,
            Strength = 58,
            SkillIcon = "skills/pale_gryphon_claw.png",
            SkillIconSW = "skills/pale_gryphon_claw_sw.png",
            Sounds = ["sounds/pale/flight/gryphon_idle_01.wav", "sounds/pale/flight/gryphon_idle_02.wav"],
            Fallback = [600, 170, 85, 120, 78, 0, 16, 8],
            Level11Quirks = ["scripts/skills/perks/perk_rf_menacing", "scripts/skills/perks/perk_rf_formidable_approach", "scripts/skills/perks/perk_rf_bully"]
        },
        {
            TypeKey = "WildEagle",
            EntityKey = "WildEagle",
            Species = "wild_eagle",
            ID = "accessory.pale_pet_wild_eagle",
            Name = "驯服的荒野巨鹰",
            LeashName = "巨鹰厚皮护臂",
            Desc = "一头目光如炬的荒野巨鹰，可在战斗中放出施加「巨鹰标记」指引远程集火，也可上鞍转为「驯化巨鹰」（冠军或 7 级以上升为 3 阶黄金巨鹰）。",
            Value = 1250,
            Strength = 26,
            SkillIcon = "skills/pale_eagle_peck.png",
            SkillIconSW = "skills/pale_eagle_peck_sw.png",
            Sounds = ["sounds/pale/flight/eagle_idle_01.wav", "sounds/pale/flight/eagle_idle_02.wav"],
            Fallback = [210, 130, 62, 140, 68, 0, 16, 12],
            Level11Quirks = ["scripts/skills/perks/perk_battle_flow", "scripts/skills/perks/perk_rf_calculated_strikes"]
        },
        {
            TypeKey = "FrostEagle",
            EntityKey = "FrostEagle",
            Species = "frost_eagle",
            ID = "accessory.pale_pet_frost_eagle",
            Name = "驯服的寒岭巨鹰",
            LeashName = "寒岭巨鹰护臂",
            Desc = "一头来自极北冻土的寒岭白羽巨鹰，可在战斗中放出掠袭敌阵，也可上鞍转为免雪地惩罚的「驯化寒岭巨鹰」（冠军或 7 级以上升为 3 阶黄金巨鹰）。",
            Value = 1450,
            Strength = 30,
            SkillIcon = "skills/pale_eagle_peck.png",
            SkillIconSW = "skills/pale_eagle_peck_sw.png",
            Sounds = ["sounds/pale/flight/eagle_idle_01.wav", "sounds/pale/flight/eagle_idle_02.wav"],
            Fallback = [240, 140, 68, 135, 72, 0, 16, 12],
            Level11Quirks = ["scripts/skills/perks/perk_battle_flow", "scripts/skills/perks/perk_rf_calculated_strikes"]
        },
        {
            TypeKey = "BPAshVulture",
            EntityKey = "BPAshVulture",
            Species = "bp_ash_vulture",
            ID = "accessory.pale_pet_bp_ash_vulture",
            Name = "驯服的荒野腐鹫",
            LeashName = "腐鹫铁环脚绊",
            Desc = "一头食腐耐热的荒漠腐鹫，可在战斗中放出争食尸体与抖落余烬，也可上鞍转为「葬沙腐鹫」。",
            Value = 1100,
            Strength = 22,
            SkillIcon = "skills/pale_vulture_bite.png",
            SkillIconSW = "skills/pale_vulture_bite_sw.png",
            Sounds = ["sounds/pale/flight/vulture_idle_01.wav", "sounds/pale/flight/vulture_idle_02.wav"],
            Fallback = [185, 125, 58, 125, 64, 62, 12, 10],
            Level11Quirks = ["scripts/skills/perks/perk_rf_survival_instinct"]
        }
    ];

    local undeadDirectSpecs = [
        {
            TypeKey = "PaleBarrowCrows",
            EntityKey = "PaleBarrowCrows",
            Species = "pale_barrow_crows",
            ID = "accessory.pale_pet_pale_barrow_crows",
            Name = "荒坟鸦群",
            LeashName = "聚鸦骨哨",
            Desc = "由古堡 2 级魂炉聚拢或自荒冢收缚的成群死鸦，可在战斗中放出高空侦察、啄眼致盲敌方射手（体型过小，严禁作为坐骑上鞍）。",
            Value = 950,
            Strength = 15,
            SkillIcon = "skills/pale_crow_blind.png",
            SkillIconSW = "skills/pale_crow_blind_sw.png",
            Sounds = ["sounds/pale/flight/crow_swarm_idle_01.wav", "sounds/pale/flight/crow_swarm_idle_02.wav"],
            Fallback = [115, 120, 999, 138, 60, 0, 18, 18],
            TameableUndead = true
        },
        {
            TypeKey = "VampiricBat",
            EntityKey = "VampiricBat",
            Species = "vampiric_bat",
            ID = "accessory.pale_pet_vampiric_bat",
            Name = "受缚吸血巨蝠",
            LeashName = "血蝠封魂匣",
            Desc = "以死灵秘术收缚的古墓吸血巨蝠，夜间滞空消耗降低 3 点，可放出施展吸血撕咬与血啸，也可上鞍转为「血翼巨蝠」。",
            Value = 1350,
            Strength = 18,
            SkillIcon = "skills/pale_bat_bite.png",
            SkillIconSW = "skills/pale_bat_bite_sw.png",
            Sounds = ["sounds/pale/flight/bat_idle_01.wav", "sounds/pale/flight/bat_idle_02.wav"],
            Fallback = [95, 130, 999, 145, 66, 0, 18, 15],
            TameableUndead = true
        },
        {
            TypeKey = "RFDraugrFrostRaven",
            EntityKey = "RFDraugrFrostRaven",
            Species = "rf_draugr_frost_raven",
            ID = "accessory.pale_pet_rf_draugr_frost_raven",
            Name = "受缚霜翼渡鸦",
            LeashName = "寒鸦魂匣",
            Desc = "自北境古墓收缚的死灵寒鸦，双翼裹挟墓穴寒霜，可在战斗中放出施展寒鸦凄鸣削弱敌军（体型过小，严禁作为坐骑上鞍）。",
            Value = 1100,
            Strength = 17,
            SkillIcon = "skills/pale_frost_raven_cry.png",
            SkillIconSW = "skills/pale_frost_raven_cry_sw.png",
            Sounds = ["sounds/pale/flight/raven_idle_01.wav", "sounds/pale/flight/raven_idle_02.wav"],
            Fallback = [120, 120, 999, 140, 64, 0, 16, 16],
            TameableUndead = true
        }
    ];

    local spiderSpec={
        TypeKey = "WildGiantSpider", EntityKey = "WildGiantSpider", Species = "wild_giant_spider", ID = "accessory.pale_pet_wild_giant_spider",
        Name = "驯服的暗洞巨蛛", LeashName = "巨蛛束索", Desc = "可放出作战，也可上鞍，成为一头三阶暗洞巨蛛。",
        Value = 1750, Strength = 58, SkillIcon = "skills/pale_giant_spider_bite.png", SkillIconSW = "skills/pale_giant_spider_bite_sw.png",
        Sounds = ["sounds/enemies/dlc2/giant_spider_hurt_01.wav"], Fallback = [310,140,85,128,76,0,16,14],
        Level11Quirks = ["scripts/skills/perks/perk_nine_lives","scripts/skills/perks/perk_crippling_strikes"]
    };
    local appendLiving=function(sp)
    {
        if (!(sp.TypeKey in C.TypeList))
        {
            local tIdx = C.Library.len();
            C.TypeList[sp.TypeKey] <- tIdx;
            local fb = sp.Fallback;
            local spName = sp.Name;
            local spIcon = sp.SkillIcon;
            local spIconSW = sp.SkillIconSW;
            C.Library.push({
                ID = sp.ID,
                Type = tIdx,
                Name = function() { return spName; },
                NameUnleashed = sp.LeashName,
                Description = sp.Desc,
                DescriptionUnleashed = sp.Species == "wild_giant_spider" ? "暗洞巨蛛正在战斗。" : sp.LeashName + "（该飞兽已放至战场上空）。",
                IconLeashed = ::AC_PH_Compat.makeFlightPetIconFn(sp.Species),
                IconUnleashed = "tools/hound_01_leash_70x70.png",
                Value = sp.Value,
                PartyStrength = sp.Strength,
                MaxPerCompany = 2,
                Variant = function() { return ::Math.rand(1, 4); },
                BasicQuirks = [],
                BasicAttributes = actorStatsOf(sp.EntityKey, fb[0], fb[1], fb[2], fb[3], fb[4], fb[5], fb[6], fb[7]),
                PreferredAttribute = ::Const.Attributes.MeleeSkill,
                Script = "scripts/companions/types/companions_pale_" + sp.Species,
                ArmorScript = null,
                UnleashSounds = sp.Sounds,
                InventorySounds = [sp.Sounds[0]],
                Unleash = {
                    Script = "scripts/companions/onequip/companions_unleash",
                    Icon = function( _v ) { return spIcon; },
                    IconDisabled = function( _v ) { return spIconSW; },
                    Overlay = "",
                    onActorDied = true
                },
                Leash = {
                    Script = "scripts/companions/onequip/companions_leash",
                    Icon = function( _v ) { return spIcon; },
                    IconDisabled = function( _v ) { return spIconSW; },
                    Overlay = ""
                }
            });
            if (this.RestrainedBeastKeys.find(sp.TypeKey) == null)
                this.RestrainedBeastKeys.push(sp.TypeKey);
            if ("BeastQuirks" in this && sp.Level11Quirks.len() > 0)
                this.BeastQuirks[tIdx] <- sp.Level11Quirks;
        }
    };
    foreach (sp in livingSpecs) appendLiving.call(this,sp);

    foreach (sp in undeadDirectSpecs)
    {
        if (!(sp.TypeKey in C.TypeList))
        {
            local tIdx = C.Library.len();
            C.TypeList[sp.TypeKey] <- tIdx;
            this.FlightBoundPetTypes[tIdx] <- true;
            local fb = sp.Fallback;
            local spName = sp.Name;
            local spIcon = sp.SkillIcon;
            local spIconSW = sp.SkillIconSW;
            C.Library.push({
                ID = sp.ID,
                Type = tIdx,
                Name = function() { return spName; },
                NameUnleashed = sp.LeashName,
                Description = sp.Desc,
                DescriptionUnleashed = sp.LeashName + "（受缚飞兽已在战场腾空助战）。",
                IconLeashed = ::AC_PH_Compat.makeFlightPetIconFn(sp.Species),
                IconUnleashed = "tools/bgp_necro_vessel_empty_70x70.png",
                Value = sp.Value,
                PartyStrength = sp.Strength,
                MaxPerCompany = 2,
                Variant = function() { return ::Math.rand(1, 4); },
                BasicQuirks = [],
                BasicAttributes = actorStatsOf(sp.EntityKey, fb[0], fb[1], fb[2], fb[3], fb[4], fb[5], fb[6], fb[7]),
                PreferredAttribute = ::Const.Attributes.MeleeSkill,
                Script = "scripts/companions/types/companions_pale_" + sp.Species,
                ArmorScript = null,
                UnleashSounds = sp.Sounds,
                InventorySounds = [sp.Sounds[0]],
                Unleash = {
                    Script = "scripts/companions/onequip/companions_unleash",
                    Icon = function( _v ) { return spIcon; },
                    IconDisabled = function( _v ) { return spIconSW; },
                    Overlay = "",
                    onActorDied = true
                },
                Leash = {
                    Script = "scripts/companions/onequip/companions_leash",
                    Icon = function( _v ) { return spIcon; },
                    IconDisabled = function( _v ) { return spIconSW; },
                    Overlay = ""
                }
            });
        }
    }

    // Also register undead-bound BGP_<species> entries at 95+ for tamed/bound undead versions of the 6 living flying beasts
    // so necromancers can bind undead flying beasts into coffins and 1:1 saddle them at §3.4 undead flight fees!
    if ("BGP" in ::getroottable() && ::BGP != null && "NecroPet" in ::BGP && ::BGP.NecroPet != null)
    {
        local appendBound=function(sp)
        {
            local bgpKey = "BGP_" + sp.Species;
            if (!(bgpKey in C.TypeList))
            {
                local tIdx = C.Library.len();
                C.TypeList[bgpKey] <- tIdx;
                this.FlightBoundPetTypes[tIdx] <- true;
                local fb = sp.Fallback;
                local dName = "亡灵" + sp.Name.slice("驯服的".len());
                local wrapperScript = "scripts/entity/tactical/bgp_undead/bgp_undead_" + sp.Species;
                local petScript = "scripts/companions/types/companions_bgp_pale_" + sp.Species;
                C.Library.push({
                    ID = "accessory.bgp_pet_" + sp.Species,
                    Type = tIdx,
                    Name = function() { return dName; },
                    NameUnleashed = "棺椁",
                    Description = sp.Species == "wild_giant_spider" ? "一具封存着亡灵暗洞巨蛛的木棺。可上鞍转为骸骨巨蛛。" : "一具封存着受死灵法术束缚的【" + dName + "】的木棺。可在战斗中放出腾空助战，也可在坐骑面板 1 对 1 上鞍转为同种亡灵飞行坐骑。",
                    DescriptionUnleashed = "棺盖已启，受缚的亡灵野兽正在为你而战。",
                    IconLeashed = sp.Species == "wild_giant_spider" ? ::AC_PH_Compat.makeFlightPetIconFn("undead_giant_spider") : function( _v ) { return "tools/bgp_necro_vessel_70x70.png"; },
                    IconUnleashed = "tools/bgp_necro_vessel_empty_70x70.png",
                    Value = 1500,
                    PartyStrength = sp.Strength,
                    MaxPerCompany = 2,
                    Variant = function() { return ::Math.rand(1, 4); },
                    BasicQuirks = [],
                    BasicAttributes = actorStatsOf(sp.EntityKey, fb[0], fb[1], 999, fb[3], fb[4], fb[5], fb[6], fb[7]),
                    PreferredAttribute = ::Const.Attributes.MeleeSkill,
                    Script = petScript,
                    ArmorScript = null,
                    UnleashSounds = sp.Sounds,
                    InventorySounds = ["sounds/combat/armor_leather_impact_03.wav"],
                    Unleash = {
                        Script = "scripts/companions/onequip/companions_unleash",
                        Icon = function( _v ) { return "skills/bgp_necro_unleash.png"; },
                        IconDisabled = function( _v ) { return "skills/bgp_necro_unleash_sw.png"; },
                        Overlay = "",
                        onActorDied = true
                    },
                    Leash = {
                        Script = "scripts/companions/onequip/companions_leash",
                        Icon = function( _v ) { return "skills/bgp_necro_unleash.png"; },
                        IconDisabled = function( _v ) { return "skills/bgp_necro_unleash_sw.png"; },
                        Overlay = ""
                    }
                });
                ::BGP.NecroPet.Types[wrapperScript] <- tIdx;
                ::BGP.NecroPet.OwnTypes[tIdx] <- true;
                ::BGP.NecroPet.TypeDefs[tIdx] <- {
                    Short = sp.Species,
                    Display = dName,
                    Name = dName,
                    Category = "beast",
                    Preferred = ::Const.Attributes.MeleeSkill,
                    Wrapper = wrapperScript,
                    Pet = petScript
                };
                if ("Necro" in ::BGP && "RaiseMap" in ::BGP.Necro)
                    ::BGP.Necro.RaiseMap[petScript] <- wrapperScript;
                if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Coffins" in ::PaleSovereign.Mounts)
                {
                    ::PaleSovereign.Mounts.Coffins.PrototypeRules[sp.Species] <- {
                        Role = "mount",
                        Group = "",
                        Category = "beast",
                        Reason = dName + "本身可上鞍，不可再配骑"
                    };
                }
            }
        };
        foreach (sp in livingSpecs) appendBound.call(this,sp);

        // Strictly AFTER index 109 (indices 110..114): append the 5 new greenskin flight/shaman undead coffin entries
        // following necro_ac_library.nut's exact coffin pattern, leaving indices 0..109 100% untouched.
        local greenskinFlightCoffins = [
            { Short = "orc_shaman",        Display = "兽人萨满死灵",       Category = "orc",    Preferred = ::Const.Attributes.RangedSkill, Role = "none",  Group = "",                 Reason = "兽人萨满死灵保留步战施法，不开放配骑" },
            { Short = "orc_sky_raider",    Display = "兽人翼袭手死灵",     Category = "orc",    Preferred = ::Const.Attributes.MeleeSkill,  Role = "rider", Group = "orc_wyvern_light", Reason = "" },
            { Short = "orc_wyvern_rider",  Display = "兽人飞龙骑手死灵",   Category = "orc",    Preferred = ::Const.Attributes.MeleeSkill,  Role = "rider", Group = "orc_wyvern",       Reason = "" },
            { Short = "goblin_bat_rider",  Display = "地精暗洞蝠骑手死灵", Category = "goblin", Preferred = ::Const.Attributes.RangedSkill, Role = "rider", Group = "goblin",           Reason = "" },
            { Short = "goblin_sky_hunter", Display = "地精猎空蝠骑死灵",   Category = "goblin", Preferred = ::Const.Attributes.MeleeSkill,  Role = "rider", Group = "goblin",           Reason = "" }
        ];
        foreach (gd in greenskinFlightCoffins)
        {
            local gKey = "BGP_" + gd.Short;
            local gWrapper = "scripts/entity/tactical/bgp_undead/bgp_undead_" + gd.Short;
            local gPet = "scripts/entity/tactical/bgp_pet/bgp_pet_" + gd.Short;
            if (!(gKey in C.TypeList))
            {
                local gIdx = C.Library.len();
                C.TypeList[gKey] <- gIdx;
                local gDisp = gd.Display;
                local catLabel = ("Necro" in ::BGP && "CategoryNames" in ::BGP.Necro && gd.Category in ::BGP.Necro.CategoryNames) ? ::BGP.Necro.CategoryNames[gd.Category] : "亡灵";
                local gVal = ("Values" in ::BGP.NecroPet && gd.Category in ::BGP.NecroPet.Values) ? ::BGP.NecroPet.Values[gd.Category] : 1200;
                local gCap = ("MaxPerCompany" in ::BGP.NecroPet) ? ::BGP.NecroPet.MaxPerCompany : 6;
                C.Library.push({
                    ID = "accessory.bgp_pet_" + gd.Short,
                    Type = gIdx,
                    Name = function() { return gDisp; },
                    NameUnleashed = "棺椁",
                    Description = "一具以铜箍封紧的木棺，里面封着一个被死灵法术束缚的" + catLabel + "（" + gDisp + "）。可在战斗中放出，让它为你而战；它会像宠物一样积累经验、成长，并学会新的特质。战团所有成员皆可装备（含常驻亡灵与锁魂者）。",
                    DescriptionUnleashed = "棺盖已启，棺中空空。原本受缚于此的亡灵正在战场上为你而战。",
                    IconLeashed = function( _v ) { return "tools/bgp_necro_vessel_70x70.png"; },
                    IconUnleashed = "tools/bgp_necro_vessel_empty_70x70.png",
                    Value = gVal,
                    PartyStrength = 20,
                    MaxPerCompany = gCap,
                    Variant = function() { return 1; },
                    BasicQuirks = [],
                    BasicAttributes = { Hitpoints = 60, Stamina = 100, Bravery = 50, Initiative = 80, MeleeSkill = 55, RangedSkill = 0, MeleeDefense = 5, RangedDefense = 5 },
                    PreferredAttribute = gd.Preferred,
                    Script = gPet,
                    ArmorScript = null,
                    UnleashSounds = ["sounds/enemies/necromancer_01.wav", "sounds/enemies/necromancer_02.wav", "sounds/enemies/necromancer_03.wav"],
                    InventorySounds = ["sounds/combat/armor_leather_impact_03.wav"],
                    Unleash = {
                        Script = "scripts/companions/onequip/companions_unleash",
                        Icon = function( _v ) { return "skills/bgp_necro_unleash.png"; },
                        IconDisabled = function( _v ) { return "skills/bgp_necro_unleash_sw.png"; },
                        Overlay = "",
                        onActorDied = true
                    },
                    Leash = {
                        Script = "scripts/companions/onequip/companions_leash",
                        Icon = function( _v ) { return "skills/bgp_necro_unleash.png"; },
                        IconDisabled = function( _v ) { return "skills/bgp_necro_unleash_sw.png"; },
                        Overlay = ""
                    }
                });
            }
            local gTypeIdx = C.TypeList[gKey];
            local defObj = {
                Short = gd.Short,
                Display = gd.Display,
                Name = gd.Display,
                Category = gd.Category,
                Preferred = gd.Preferred,
                Wrapper = gWrapper,
                Pet = gPet
            };
            ::BGP.NecroPet.Types[gWrapper] <- gTypeIdx;
            ::BGP.NecroPet.OwnTypes[gTypeIdx] <- true;
            ::BGP.NecroPet.TypeDefs[gTypeIdx] <- defObj;
            if ("Necro" in ::BGP && "RaiseMap" in ::BGP.Necro)
                ::BGP.Necro.RaiseMap[gPet] <- gWrapper;
            if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Coffins" in ::PaleSovereign.Mounts)
            {
                local FR = ::PaleSovereign.Mounts.Coffins.FamilyRules;
                if (!("orc_wyvern_light" in FR)) FR.orc_wyvern_light <- { wyvern = [2, 2] };
                if (!("orc_wyvern" in FR)) FR.orc_wyvern <- { wyvern = [2, 4], boar = [2, 3] };
                ::PaleSovereign.Mounts.Coffins.PrototypeRules[gd.Short] <- {
                    Role = gd.Role,
                    Group = gd.Group,
                    Category = gd.Category,
                    Reason = gd.Reason
                };
            }
        }

        // The flight roster is contiguous. Ground creatures follow the registered tail.
        appendLiving.call(this,spiderSpec);
        appendBound.call(this,spiderSpec);

        // Preserve exact 0..3 PaleFlyerVariant and Champion lineage ("ch" = "1" + ac_ph_champion_* quirk)
        // when binding a raised bgp_undead_<species> flyer (or taming an undead beast) via fillFromEntity!
        if ("FlightChampionOrder" in ::AC_PH_Compat && "SerializeQuirksByID" in C)
        {
            foreach (ck in ::AC_PH_Compat.FlightChampionOrder)
            {
                local cid = ::AC_PH_Compat.getChampionQuirkID(ck);
                if (cid in C.SerializeQuirksByID)
                    continue;
                C.SerializeQuirks.push(cid);
                C.DeserializeQuirks.push(::AC_PH_Compat.getChampionQuirkScript(ck));
                C.SerializeQuirksByID[cid] <- C.SerializeQuirks.len() - 1;
            }
        }

        if ("fillFromEntity" in ::BGP.NecroPet && !("PaleFlightFillWrapped" in ::BGP.NecroPet))
        {
            ::BGP.NecroPet.PaleFlightFillWrapped <- true;
            local origFillFlight = ::BGP.NecroPet.fillFromEntity;
            ::BGP.NecroPet.fillFromEntity = function( _item, _e )
            {
                origFillFlight.call(this, _item, _e);
                if (_item == null || _e == null)
                    return;
                local fv = null;
                try
                {
                    if ("getFlyerVariant" in _e)
                        fv = _e.getFlyerVariant();
                    else if (_e.getFlags() != null && _e.getFlags().has("pale_flyer_variant"))
                        fv = _e.getFlags().getAsInt("pale_flyer_variant");
                }
                catch (eFV) { fv = null; }
                if (fv != null)
                {
                    local v0 = ::Math.max(0, ::Math.min(3, fv.tointeger()));
                    try { _item.m.Variant = v0 + 1; } catch (eV1) {}
                    try { _item.updateCompanion(); } catch (eV2) {}
                    if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Pets" in ::PaleSovereign.Mounts)
                    {
                        ::PaleSovereign.Mounts.Pets.setPetMetaField(_item, "fv", "" + v0);
                        ::PaleSovereign.Mounts.Pets.setPetMetaField(_item, "mv", "" + v0);
                    }
                }

                local isChamp = false;
                try { if (_e.m.IsMiniboss == true) isChamp = true; } catch (eC0) {}
                if (!isChamp) { try { if ("isMiniboss" in _e && _e.isMiniboss()) isChamp = true; } catch (eC1) {} }
                if (!isChamp)
                {
                    try
                    {
                        local fl = _e.getFlags();
                        if (fl != null && ((fl.has("PaleWasChampion") && fl.get("PaleWasChampion"))
                            || fl.has("isChampionDirewolf") || fl.has("isChampionSpider")
                            || fl.has("isChampionSerpent") || fl.has("isChampionGhoul")
                            || fl.has("isChampionLindwurm") || fl.has("isChampionMummy_confirmed")))
                        {
                            isChamp = true;
                        }
                    }
                    catch (eC2) {}
                }
                if (!isChamp)
                {
                    try
                    {
                        local es = ::IO.scriptFilenameByHash(_e.ClassNameHash);
                        if (es != null && es.find("_champion") != null)
                            isChamp = true;
                    }
                    catch (eC3) {}
                }
                if (isChamp)
                {
                    local cKey = null;
                    try { cKey = ::AC_PH_Compat.getChampionKey(_e); } catch (eCK) { cKey = null; }
                    if (cKey != null && ("m" in _item) && ("Quirks" in _item.m) && _item.m.Quirks != null)
                    {
                        local cScript = ::AC_PH_Compat.getChampionQuirkScript(cKey);
                        if (_item.m.Quirks.find(cScript) == null)
                            _item.m.Quirks.push(cScript);
                    }
                    if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Pets" in ::PaleSovereign.Mounts)
                    {
                        try { ::PaleSovereign.Mounts.Pets.setPetMetaField(_item, "ch", "1"); } catch (eChM) {}
                    }
                }
            };
        }
    }

    // Wrap C.resolveTameType so living Beastmasters/brothers can tame the 6 wild living flying beasts,
    // and necromancers with perk.bgp_necro_grandmaster can tame VampiricBat, RFDraugrFrostRaven, and PaleBarrowCrows!
    if (!(spiderSpec.TypeKey in C.TypeList)) appendLiving.call(this,spiderSpec);
    local prevResolve = C.resolveTameType;
    C.resolveTameType = function( _entity )
    {
        if (_entity == null || ::MSU.isNull(_entity) || _entity.getFlags().has("FH_NoCapture") || _entity.getFlags().get("FH_Summoned") == true) return null;
        local ret = prevResolve.call(this, _entity);
        if (ret != null || _entity == null)
            return ret;
        try
        {
            if (!_entity.isAlive() || _entity.getFlags().has("PaleSummoned") || _entity.getFlags().has("PaleFormationSummon"))
                return null;
            local et = _entity.getType();
            local ET = ::Const.EntityType;
            local TL = ::Const.Companions.TypeList;
            if (("WildWyvernYoung" in ET) && et == ET.WildWyvernYoung) return TL.WildWyvernYoung;
            if (("WildWyvern" in ET) && et == ET.WildWyvern) return TL.WildWyvern;
            if (("WildGryphon" in ET) && et == ET.WildGryphon) return TL.WildGryphon;
            if (("WildGiantSpider" in ET) && et == ET.WildGiantSpider && !_entity.getFlags().has("undead")) return TL.WildGiantSpider;
            if (("WildEagle" in ET) && et == ET.WildEagle) return TL.WildEagle;
            if (("FrostEagle" in ET) && et == ET.FrostEagle) return TL.FrostEagle;
            if (("BPAshVulture" in ET) && et == ET.BPAshVulture) return TL.BPAshVulture;

            local tamer = ("BGP" in ::getroottable() && "NecroPet" in ::BGP) ? ::BGP.NecroPet.TamingActor : null;
            if (tamer != null && tamer.getSkills().hasSkill("perk.bgp_necro_grandmaster"))
            {
                if (("VampiricBat" in ET) && et == ET.VampiricBat) return TL.VampiricBat;
                if (("RFDraugrFrostRaven" in ET) && et == ET.RFDraugrFrostRaven) return TL.RFDraugrFrostRaven;
                if (("PaleBarrowCrows" in ET) && et == ET.PaleBarrowCrows) return TL.PaleBarrowCrows;
            }
        }
        catch (eRes) {}
        return null;
    };
};

// Apply effects.bgp_bound_restraint on undead/soulbound 95+ flying pets when unleashed,
// and preserve exact flyer Variant (0..3 -> 1..4) when tamed!
::AC_PH_Compat.applyFlightBoundRestraint <- function( _actor )
{
    if (_actor == null || ::MSU.isNull(_actor))
        return;
    local item = null;
    try { item = _actor.m.Item; } catch (e0) { item = null; }
    if (item != null && (item instanceof ::WeakTableRef))
        item = item.get();
    if (item == null || ::MSU.isNull(item) || !("getType" in item))
        return;
    local t = null;
    try { t = item.getType(); } catch (e1) { t = null; }
    if (t == null || !(t in this.FlightBoundPetTypes))
        return;
    try
    {
        if (!_actor.getFlags().has("undead"))
            _actor.getFlags().add("undead");
        local skills = _actor.getSkills();
        if (skills != null && !skills.hasSkill("effects.bgp_bound_restraint"))
            skills.add(::new("scripts/skills/effects/bgp_bound_restraint_effect"));
    }
    catch (e2) {}
};

::AC_PH_Compat.HooksMod.hook("scripts/companions/player/companions_tame", function(q)
{
    q.onUse = @(__original) function( _user, _targetTile )
    {
        local target = _targetTile != null ? _targetTile.getEntity() : null;
        local flyerVar = null;
        local wasTargetChamp = false;
        local champKey = null;
        if (target != null)
        {
            try
            {
                if ("getFlyerVariant" in target)
                    flyerVar = target.getFlyerVariant();
                else if (target.getFlags().has("pale_flyer_variant"))
                    flyerVar = target.getFlags().getAsInt("pale_flyer_variant");
            }
            catch (eV) { flyerVar = null; }
            try { champKey = ::AC_PH_Compat.getChampionKey(target); } catch (eCK0) { champKey = null; }
            wasTargetChamp = (champKey != null);
            if (!wasTargetChamp)
            {
                try { if (target.m.IsMiniboss == true) wasTargetChamp = true; } catch (eC0) {}
            }
            if (!wasTargetChamp)
            {
                try { if ("isMiniboss" in target && target.isMiniboss()) wasTargetChamp = true; } catch (eC1) {}
            }
            if (!wasTargetChamp)
            {
                try
                {
                    local tfl = target.getFlags();
                    if (tfl != null && tfl.has("PaleWasChampion") && tfl.get("PaleWasChampion"))
                        wasTargetChamp = true;
                }
                catch (eC2) {}
            }
        }

        local actor = this.getContainer().getActor();
        local beforeAcc = null;
        local stashBefore = [];
        try { beforeAcc = actor.getItems().getItemAtSlot(::Const.ItemSlot.Accessory); } catch (e0) {}
        try
        {
            foreach (it in ::World.Assets.getStash().getItems())
                if (it != null) stashBefore.push(it);
        }
        catch (e1) {}

        local ret = __original(_user, _targetTile);
        if (flyerVar == null)
            return ret;

        local tamed = false;
        try { tamed = target != null && !target.isAlive(); } catch (e2) { tamed = false; }
        if (!tamed)
            return ret;

        local newPet = null;
        try
        {
            local acc = actor.getItems().getItemAtSlot(::Const.ItemSlot.Accessory);
            if (acc != null && acc != beforeAcc && ("getType" in acc) && acc.getType() != null)
                newPet = acc;
        }
        catch (e3) {}
        if (newPet == null)
        {
            try
            {
                foreach (it in ::World.Assets.getStash().getItems())
                    if (it != null && stashBefore.find(it) == null && ("getType" in it) && it.getType() != null)
                    {
                        newPet = it;
                        break;
                    }
            }
            catch (e4) {}
        }

        if (newPet != null)
        {
            local v0 = ::Math.max(0, ::Math.min(3, flyerVar.tointeger()));
            try { newPet.m.Variant = v0 + 1; } catch (e5) {}
            try { newPet.updateCompanion(); } catch (e6) {}
            if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Pets" in ::PaleSovereign.Mounts)
            {
                ::PaleSovereign.Mounts.Pets.setPetMetaField(newPet, "fv", "" + v0);
                ::PaleSovereign.Mounts.Pets.setPetMetaField(newPet, "mv", "" + v0);
                if (wasTargetChamp)
                    ::PaleSovereign.Mounts.Pets.setPetMetaField(newPet, "ch", "1");
            }
            if (champKey != null && ("m" in newPet) && ("Quirks" in newPet.m) && newPet.m.Quirks != null)
            {
                local cScript = ::AC_PH_Compat.getChampionQuirkScript(champKey);
                if (newPet.m.Quirks.find(cScript) == null)
                    newPet.m.Quirks.push(cScript);
            }
            local pt = null;
            try { pt = newPet.getType(); } catch (e7) { pt = null; }
            if (pt != null && (pt in ::AC_PH_Compat.FlightBoundPetTypes) && "BGP" in ::getroottable() && "NecroPet" in ::BGP && "applyTamingUndeadDebuff" in ::BGP.NecroPet)
            {
                try { ::BGP.NecroPet.applyTamingUndeadDebuff(actor); } catch (e8) {}
            }
        }
        return ret;
    };
});

// Attempt immediate registration if necro_ac_library already ran; otherwise mod_pale_sovereign AfterHooks runs it right after necro_ac_library!
::AC_PH_Compat.registerFlightPets95Plus();
