// DynamicSpawns registration for Pale Crusaders (queued in ::Hooks.QueueBucket.AfterHooks after >mod_reforged and >mod_dynamic_spawns).
local units = [
    {
        ID = "Unit.Pale.PaleCrusaderMonk",
        Troop = "PaleCrusaderMonk",
        Figure = "figure_pale_crusader_01"
    },
    {
        ID = "Unit.Pale.PaleCrusaderBattleMonk",
        Troop = "PaleCrusaderBattleMonk",
        Figure = "figure_pale_crusader_01",
        StartingResourceMin = 170
    },
    {
        ID = "Unit.Pale.PaleCrusaderOathbringer",
        Troop = "PaleCrusaderOathbringer",
        Figure = "figure_pale_crusader_02",
        StartingResourceMin = 210
    },
    {
        ID = "Unit.Pale.PaleCrusaderWitchHunter",
        Troop = "PaleCrusaderWitchHunter",
        Figure = "figure_pale_crusader_03"
    },
    {
        ID = "Unit.Pale.PaleCrusaderWitchHunterChamp",
        Troop = "PaleCrusaderWitchHunterChamp",
        Figure = "figure_pale_crusader_03",
        StartingResourceMin = 320
    },
    {
        ID = "Unit.Pale.PaleCrusaderPaladin",
        Troop = "PaleCrusaderPaladin",
        Figure = "figure_pale_crusader_02",
        StartingResourceMin = 180
    },
    {
        ID = "Unit.Pale.PaleCrusaderPaladinExemplar",
        Troop = "PaleCrusaderPaladinExemplar",
        Figure = "figure_pale_crusader_02",
        StartingResourceMin = 320
    },
    {
        ID = "Unit.Pale.PaleCrusaderPriest",
        Troop = "PaleCrusaderPriest",
        Figure = "figure_pale_crusader_01"
    },
    {
        ID = "Unit.Pale.PaleCrusaderHighPriest",
        Troop = "PaleCrusaderHighPriest",
        Figure = "figure_pale_crusader_02",
        StartingResourceMin = 330
    },
    // Northern Noble House coalition auxiliaries for Crusader roaming patrols & crusade armies
    {
        ID = "Unit.Pale.AuxNobleFootman",
        Troop = "Footman",
        Figure = "figure_pale_crusader_01"
    },
    {
        ID = "Unit.Pale.AuxNobleBillman",
        Troop = "Billman",
        Figure = "figure_pale_crusader_01"
    },
    {
        ID = "Unit.Pale.AuxNobleArbalester",
        Troop = "Arbalester",
        Figure = "figure_pale_crusader_01"
    },
    {
        ID = "Unit.Pale.AuxNobleStandardBearer",
        Troop = "StandardBearer",
        Figure = "figure_pale_crusader_02",
        StartingResourceMin = 185,
        HardMax = 1
    },
    {
        ID = "Unit.Pale.AuxNobleSergeant",
        Troop = "Sergeant",
        Figure = "figure_pale_crusader_02",
        StartingResourceMin = 185,
        HardMax = 1
    },
    {
        ID = "Unit.Pale.AuxNobleFootmanHeavy",
        Troop = "RF_FootmanHeavy",
        Figure = "figure_pale_crusader_02",
        StartingResourceMin = 280
    },
    {
        ID = "Unit.Pale.AuxNobleBillmanHeavy",
        Troop = "RF_BillmanHeavy",
        Figure = "figure_pale_crusader_02",
        StartingResourceMin = 280
    },
    {
        ID = "Unit.Pale.AuxNobleArbalesterHeavy",
        Troop = "RF_ArbalesterHeavy",
        Figure = "figure_pale_crusader_02",
        StartingResourceMin = 280
    },
    {
        ID = "Unit.Pale.AuxNobleManAtArms",
        Troop = "RF_ManAtArms",
        Figure = "figure_pale_crusader_02",
        StartingResourceMin = 300
    },
    {
        ID = "Unit.Pale.AuxNobleGreatsword",
        Troop = "Greatsword",
        Figure = "figure_pale_crusader_02",
        StartingResourceMin = 340
    },
    {
        ID = "Unit.Pale.AuxNobleFencer",
        Troop = "RF_Fencer",
        Figure = "figure_pale_crusader_02",
        StartingResourceMin = 350,
        HardMax = 1
    },
    {
        ID = "Unit.Pale.AuxNobleMarshal",
        Troop = "RF_Marshal",
        Figure = "figure_pale_crusader_03",
        StartingResourceMin = 360,
        HardMax = 1
    },
    // Southern City-State coalition auxiliaries for Crusader roaming patrols & crusade armies
    {
        ID = "Unit.Pale.AuxSouthernConscript",
        Troop = "Conscript",
        Figure = "figure_pale_crusader_01"
    },
    {
        ID = "Unit.Pale.AuxSouthernPolearm",
        Troop = "ConscriptPolearm",
        Figure = "figure_pale_crusader_01"
    },
    {
        ID = "Unit.Pale.AuxSouthernGunner",
        Troop = "Gunner",
        Figure = "figure_pale_crusader_02",
        StartingResourceMin = 175
    },
    {
        ID = "Unit.Pale.AuxSouthernAssassin",
        Troop = "Assassin",
        Figure = "figure_pale_crusader_02",
        StartingResourceMin = 230,
        HardMax = 2
    },
    {
        ID = "Unit.Pale.AuxSouthernOfficer",
        Troop = "Officer",
        Figure = "figure_pale_crusader_02",
        StartingResourceMin = 260,
        HardMax = 2
    }
];

if ("DynamicSpawns" in ::getroottable())
{
    local registeredUnitIDs = {};
    foreach (u in units)
    {
        if (!(u.Troop in ::Const.World.Spawn.Troops))
            continue;
        if (!("Cost" in u))
            u.Cost <- ::Const.World.Spawn.Troops[u.Troop].Cost;
        ::DynamicSpawns.Public.registerUnit(u);
        registeredUnitIDs[u.ID] <- true;
    }

    local function hasDSUnit( _id )
    {
        if (_id in registeredUnitIDs)
            return true;
        try { return ::DynamicSpawns.Units.findById(_id) != null; } catch (e) {}
        return false;
    }

    local nobleWeighted = [];
    foreach (entry in [
        [2.3, "Unit.Pale.AuxNobleFootman"],
        [1.7, "Unit.Pale.AuxNobleBillman"],
        [1.3, "Unit.Pale.AuxNobleArbalester"],
        [0.55, "Unit.Pale.AuxNobleStandardBearer"],
        [0.65, "Unit.Pale.AuxNobleSergeant"],
        [2.3, "Unit.Pale.AuxNobleFootmanHeavy"],
        [1.7, "Unit.Pale.AuxNobleBillmanHeavy"],
        [1.4, "Unit.Pale.AuxNobleArbalesterHeavy"],
        [1.2, "Unit.Pale.AuxNobleManAtArms"],
        [1.0, "Unit.Pale.AuxNobleGreatsword"],
        [0.55, "Unit.Pale.AuxNobleFencer"],
        [0.55, "Unit.Pale.AuxNobleMarshal"],
        [1.0, "Unit.RF.Knight"],
        [0.75, "Unit.RF.RF_KnightAnointed"]
    ])
    {
        if (hasDSUnit(entry[1]))
            nobleWeighted.push(entry);
    }

    local southernWeighted = [];
    foreach (entry in [
        [2.5, "Unit.Pale.AuxSouthernConscript"],
        [1.8, "Unit.Pale.AuxSouthernPolearm"],
        [1.5, "Unit.Pale.AuxSouthernGunner"],
        [0.95, "Unit.Pale.AuxSouthernAssassin"],
        [1.25, "Unit.Pale.AuxSouthernOfficer"],
        [0.35, "Unit.RF.Mortar"]
    ])
    {
        if (hasDSUnit(entry[1]))
            southernWeighted.push(entry);
    }

    local unitBlocks = [
        {
            ID = "UnitBlock.Pale.CrusaderMonkLine",
            TierWidth = 2,
            DynamicDefs = {
                Units = [
                    { BaseID = "Unit.Pale.PaleCrusaderMonk" },
                    { BaseID = "Unit.Pale.PaleCrusaderBattleMonk" }
                ]
            }
        },
        {
            ID = "UnitBlock.Pale.CrusaderPaladinLine",
            TierWidth = 2,
            DynamicDefs = {
                Units = [
                    { BaseID = "Unit.Pale.PaleCrusaderPaladin" },
                    { BaseID = "Unit.Pale.PaleCrusaderOathbringer" },
                    { BaseID = "Unit.Pale.PaleCrusaderPaladinExemplar" }
                ]
            }
        },
        {
            ID = "UnitBlock.Pale.CrusaderPaladinEarly",
            DynamicDefs = {
                Units = [
                    { BaseID = "Unit.Pale.PaleCrusaderPaladin" },
                    { BaseID = "Unit.Pale.PaleCrusaderOathbringer" }
                ]
            }
        },
        {
            ID = "UnitBlock.Pale.CrusaderWitchHunters",
            TierWidth = 2,
            DynamicDefs = {
                Units = [
                    { BaseID = "Unit.Pale.PaleCrusaderWitchHunter" },
                    { BaseID = "Unit.Pale.PaleCrusaderWitchHunter" },
                    { BaseID = "Unit.Pale.PaleCrusaderWitchHunterChamp" }
                ]
            }
        },
        {
            ID = "UnitBlock.Pale.CrusaderClergy",
            TierWidth = 2,
            DynamicDefs = {
                Units = [
                    { BaseID = "Unit.Pale.PaleCrusaderPriest" },
                    { BaseID = "Unit.Pale.PaleCrusaderHighPriest" }
                ]
            }
        },
        {
            ID = "UnitBlock.Pale.AuxNorthernNoble",
            DynamicDefs = {
                Units = ::MSU.Class.WeightedContainer(nobleWeighted)
            }
        },
        {
            ID = "UnitBlock.Pale.AuxSouthernCity",
            DynamicDefs = {
                Units = ::MSU.Class.WeightedContainer(southernWeighted)
            }
        }
    ];

    local parties = [
        {
            // Roaming patrol: 40%-70% Pale Crusaders + 30%-60% Northern Noble & Southern City-State auxiliaries.
            ID = "PaleCrusaderPatrol",
            HardMin = 9,
            HardMax = 20,
            DefaultFigure = "figure_pale_crusader_01",
            StaticDefs = {
                Units = [
                    { BaseID = "Unit.Pale.PaleCrusaderPriest" }
                ]
            },
            DynamicDefs = {
                UnitBlocks = [
                    { BaseID = "UnitBlock.Pale.CrusaderMonkLine", RatioMin = 0.16, RatioMax = 0.34 },
                    { BaseID = "UnitBlock.Pale.CrusaderWitchHunters", RatioMin = 0.08, RatioMax = 0.20 },
                    { BaseID = "UnitBlock.Pale.CrusaderPaladinEarly", RatioMin = 0.10, RatioMax = 0.24 },
                    { BaseID = "UnitBlock.Pale.AuxNorthernNoble", RatioMin = 0.16, RatioMax = 0.33, DeterminesFigure = false },
                    { BaseID = "UnitBlock.Pale.AuxSouthernCity", RatioMin = 0.14, RatioMax = 0.27, DeterminesFigure = false }
                ]
            }
        },
        {
            // Pure Crusader small camp garrison (HardMax expanded 14 -> 19 for Day 120+ scaling).
            ID = "PaleCrusaderOutpostSmall",
            HardMin = 10,
            HardMax = 19,
            DefaultFigure = "figure_pale_crusader_01",
            StaticDefs = {
                Units = [
                    { BaseID = "Unit.Pale.PaleCrusaderPriest" },
                    { BaseID = "Unit.Pale.PaleCrusaderPaladin" }
                ]
            },
            DynamicDefs = {
                UnitBlocks = [
                    { BaseID = "UnitBlock.Pale.CrusaderMonkLine", RatioMin = 0.30, RatioMax = 0.55 },
                    { BaseID = "UnitBlock.Pale.CrusaderWitchHunters", RatioMin = 0.18, RatioMax = 0.32 },
                    { BaseID = "UnitBlock.Pale.CrusaderPaladinEarly", RatioMin = 0.15, RatioMax = 0.35 }
                ]
            }
        },
        {
            // Pure Crusader large camp garrison (HardMax expanded 22 -> 28 for Day 120+ scaling).
            ID = "PaleCrusaderBastion",
            HardMin = 16,
            HardMax = 28,
            DefaultFigure = "figure_pale_crusader_02",
            StaticDefs = {
                Units = [
                    { BaseID = "Unit.Pale.PaleCrusaderPaladin" },
                    { BaseID = "Unit.Pale.PaleCrusaderOathbringer" }
                ]
            },
            DynamicDefs = {
                UnitBlocks = [
                    { BaseID = "UnitBlock.Pale.CrusaderMonkLine", RatioMin = 0.22, RatioMax = 0.42 },
                    { BaseID = "UnitBlock.Pale.CrusaderPaladinLine", RatioMin = 0.25, RatioMax = 0.45 },
                    { BaseID = "UnitBlock.Pale.CrusaderWitchHunters", RatioMin = 0.15, RatioMax = 0.28 },
                    { BaseID = "UnitBlock.Pale.CrusaderClergy", HardMin = 1, HardMax = 2 }
                ]
            }
        },
        {
            // Roaming Crusade Army: 40%-70% Pale Crusaders + 30%-60% Northern Noble & Southern City-State auxiliaries (HardMax expanded 22 -> 28).
            ID = "PaleCrusaderCrusade",
            HardMin = 15,
            HardMax = 28,
            DefaultFigure = "figure_pale_crusader_02",
            StaticDefs = {
                Units = [
                    { BaseID = "Unit.Pale.PaleCrusaderHighPriest" },
                    { BaseID = "Unit.Pale.PaleCrusaderPaladinExemplar" },
                    { BaseID = "Unit.Pale.PaleCrusaderOathbringer" }
                ]
            },
            DynamicDefs = {
                UnitBlocks = [
                    { BaseID = "UnitBlock.Pale.CrusaderPaladinLine", RatioMin = 0.12, RatioMax = 0.26 },
                    { BaseID = "UnitBlock.Pale.CrusaderWitchHunters", RatioMin = 0.08, RatioMax = 0.18 },
                    { BaseID = "UnitBlock.Pale.CrusaderMonkLine", RatioMin = 0.10, RatioMax = 0.22 },
                    { BaseID = "UnitBlock.Pale.CrusaderClergy", HardMin = 0, HardMax = 1 },
                    { BaseID = "UnitBlock.Pale.AuxNorthernNoble", RatioMin = 0.17, RatioMax = 0.33, DeterminesFigure = false },
                    { BaseID = "UnitBlock.Pale.AuxSouthernCity", RatioMin = 0.13, RatioMax = 0.27, DeterminesFigure = false }
                ]
            }
        },
        {
            // Pure Crusader elite Inquisition hunter squad (HardMax expanded 18 -> 24 for Day 120+ scaling).
            ID = "PaleCrusaderInquisition",
            HardMin = 13,
            HardMax = 24,
            DefaultFigure = "figure_pale_crusader_03",
            StaticDefs = {
                Units = [
                    { BaseID = "Unit.Pale.PaleCrusaderWitchHunterChamp" },
                    { BaseID = "Unit.Pale.PaleCrusaderHighPriest" },
                    { BaseID = "Unit.Pale.PaleCrusaderPaladinExemplar" },
                    { BaseID = "Unit.Pale.PaleCrusaderOathbringer" }
                ]
            },
            DynamicDefs = {
                UnitBlocks = [
                    { BaseID = "UnitBlock.Pale.CrusaderWitchHunters", RatioMin = 0.18, RatioMax = 0.32 },
                    { BaseID = "UnitBlock.Pale.CrusaderPaladinLine", RatioMin = 0.20, RatioMax = 0.38 },
                    { BaseID = "UnitBlock.Pale.CrusaderMonkLine", RatioMin = 0.22, RatioMax = 0.45 }
                ]
            }
        }
    ];

    foreach (ub in unitBlocks)
        ::DynamicSpawns.Public.registerUnitBlock(ub);
    foreach (p in parties)
        ::DynamicSpawns.Public.registerParty(p);
}
