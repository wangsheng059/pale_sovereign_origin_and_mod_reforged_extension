// Fortified Inquisition / Crusader forward siege camp spawned near a Pale Castle for Contract A4.
this.pale_inquisition_forward_camp_location <- ::inherit("scripts/entity/world/location", {
    m = {},

    function getDescription()
    {
        return "猎巫人与圣教讨伐军在古堡外围暗中构筑的前进营垒，木栅四周插满驱魔火炬与攻城拒马，正集结兵力伺机进犯古堡。";
    }

    function create()
    {
        this.location.create();
        this.m.TypeID = "location.pale_inquisition_forward_camp";
        this.m.LocationType = ::Const.World.LocationType.Lair;
        this.m.CombatLocation.Template[0] = "tactical.human_camp";
        this.m.CombatLocation.Fortification = ::Const.Tactical.FortificationType.Palisade;
        this.m.CombatLocation.CutDownTrees = true;
        this.m.IsShowingDefenders = true;
        this.m.IsShowingBanner = true;
        this.m.Resources = 260;
    }

    function onSpawned()
    {
        local names = [
            "净火前哨垒", "猎巫集结营", "驱魔先锋寨", "圣焰警戒堡", "银十字前哨", "断骨讨伐营"
        ];
        this.m.Name = ::World.EntityManager.getUniqueLocationName(names);
    }

    function onDropLootForPlayer( _lootTable )
    {
        this.location.onDropLootForPlayer(_lootTable);
        this.dropMoney(::Math.rand(400, 750), _lootTable);
        this.dropArmorParts(::Math.rand(15, 30), _lootTable);
        this.dropAmmo(::Math.rand(15, 35), _lootTable);
        this.dropMedicine(::Math.rand(8, 16), _lootTable);
        this.dropTreasure(::Math.rand(1, 2), [
            "loot/silver_bowl_item",
            "loot/signet_ring_item",
            "loot/ornate_tome_item",
            "tools/holy_water_item",
            "trade/copper_ingots_item"
        ], _lootTable);
    }

    function onInit()
    {
        this.location.onInit();
        local body = this.addSprite("body");
        body.setBrush("world_pale_crusader_outpost");
    }
});
