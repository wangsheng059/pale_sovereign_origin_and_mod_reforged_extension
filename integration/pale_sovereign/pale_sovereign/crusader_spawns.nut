// DynamicSpawns registration for Pale Crusaders (queued in ::Hooks.QueueBucket.AfterHooks after >mod_dynamic_spawns).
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
    }
];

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
    }
];

local parties = [
    {
        ID = "PaleCrusaderPatrol",
        HardMin = 8,
        HardMax = 14,
        DefaultFigure = "figure_pale_crusader_01",
        StaticDefs = {
            Units = [
                { BaseID = "Unit.Pale.PaleCrusaderPriest" }
            ]
        },
        DynamicDefs = {
            UnitBlocks = [
                { BaseID = "UnitBlock.Pale.CrusaderMonkLine", RatioMin = 0.35, RatioMax = 0.60 },
                { BaseID = "UnitBlock.Pale.CrusaderWitchHunters", RatioMin = 0.15, RatioMax = 0.30 },
                { BaseID = "UnitBlock.Pale.CrusaderPaladinEarly", RatioMin = 0.15, RatioMax = 0.35 }
            ]
        }
    },
    {
        ID = "PaleCrusaderOutpostSmall",
        HardMin = 10,
        HardMax = 14,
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
        ID = "PaleCrusaderBastion",
        HardMin = 16,
        HardMax = 22,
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
        ID = "PaleCrusaderCrusade",
        HardMin = 15,
        HardMax = 22,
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
                { BaseID = "UnitBlock.Pale.CrusaderPaladinLine", RatioMin = 0.25, RatioMax = 0.45 },
                { BaseID = "UnitBlock.Pale.CrusaderWitchHunters", RatioMin = 0.18, RatioMax = 0.32 },
                { BaseID = "UnitBlock.Pale.CrusaderMonkLine", RatioMin = 0.20, RatioMax = 0.40 },
                { BaseID = "UnitBlock.Pale.CrusaderClergy", HardMin = 0, HardMax = 1 }
            ]
        }
    },
    {
        ID = "PaleCrusaderInquisition",
        HardMin = 13,
        HardMax = 18,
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

if ("DynamicSpawns" in ::getroottable())
{
    foreach (u in units)
    {
        if (!("Cost" in u))
            u.Cost <- ::Const.World.Spawn.Troops[u.Troop].Cost;
        ::DynamicSpawns.Public.registerUnit(u);
    }
    foreach (ub in unitBlocks)
        ::DynamicSpawns.Public.registerUnitBlock(ub);
    foreach (p in parties)
        ::DynamicSpawns.Public.registerParty(p);
}
