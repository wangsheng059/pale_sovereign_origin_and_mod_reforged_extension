// Large near-town Pale Crusader camp (8-18 tiles from northern town, Resources 360-440, high-rate Camp Named + Soul Jade/Chain drops).
this.pale_crusader_bastion_location <- ::inherit("scripts/entity/world/location", {
    m = {},

    function getDescription()
    {
        return "一座石木混筑、旗帜森严的圣殿大营。成编制的圣骑士、执誓者与随军审判官在此驻扎整训，与北方领主遥相呼应。";
    }

    function create()
    {
        this.location.create();
        this.m.TypeID = "location.pale_crusader_bastion";
        this.m.LocationType = ::Const.World.LocationType.Lair;
        this.m.CombatLocation.Template[0] = "tactical.human_camp";
        this.m.CombatLocation.Fortification = ::Const.Tactical.FortificationType.Walls;
        this.m.CombatLocation.CutDownTrees = true;
        this.m.CombatLocation.AdditionalRadius = 4;
        this.m.IsShowingDefenders = true;
        this.m.IsShowingBanner = true;
        this.m.Resources = ::Math.rand(360, 440);
        this.setDefenderSpawnList(::Const.World.Spawn.PaleCrusaderBastion);

        this.m.NamedWeaponsList = clone ::PaleSovereign.CrusaderNamedWeapons;
        this.m.NamedWeaponsList.extend(::Const.Items.NamedWeapons);
        this.m.NamedShieldsList = clone ::PaleSovereign.CrusaderNamedShields;
        this.m.NamedShieldsList.extend(::Const.Items.NamedShields);
        this.m.NamedArmorsList = clone ::PaleSovereign.CrusaderNamedArmors;
        this.m.NamedArmorsList.extend(::Const.Items.NamedArmors);
        this.m.NamedHelmetsList = clone ::PaleSovereign.CrusaderNamedHelmets;
        this.m.NamedHelmetsList.extend(::Const.Items.NamedHelmets);
    }

    function onSpawned()
    {
        this.m.Name = ::World.EntityManager.getUniqueLocationName(::PaleSovereign.CrusaderNames.BastionNames);
        ::PaleSovereign.refreshCrusaderCampLateResources(this, false);
        this.location.onSpawned();
        if (::PaleSovereign.crusaderStage() >= 1 && ::Math.rand(1, 100) <= 50)
        {
            local hasWHC = false;
            foreach (tr in this.getTroops())
                if (("Script" in tr) && tr.Script.find("pale_crusader_witch_hunter_champion") != null)
                    hasWHC = true;
            if (!hasWHC)
                ::Const.World.Common.addTroop(this, { Type = ::Const.World.Spawn.Troops.PaleCrusaderWitchHunterChamp }, false, 100);
        }
        ::PaleSovereign.promoteWitchHunterChampsInTroops(this);
        this.getFlags().set("PaleRebuiltRes", this.m.Resources);
    }

    function onBeforeCombatStarted()
    {
        ::PaleSovereign.refreshCrusaderCampLateResources(this, true);
        this.location.onBeforeCombatStarted();
    }

    function onDropLootForPlayer( _lootTable )
    {
        this.location.onDropLootForPlayer(_lootTable);
        this.dropMoney(::Math.rand(700, 1300), _lootTable);
        this.dropArmorParts(::Math.rand(25, 50), _lootTable);
        this.dropAmmo(::Math.rand(30, 60), _lootTable);
        this.dropMedicine(::Math.rand(15, 30), _lootTable);
        this.dropTreasure(::Math.rand(2, 4), [
            "loot/silver_bowl_item",
            "loot/golden_chalice_item",
            "loot/ornate_tome_item",
            "loot/signet_ring_item",
            "tools/holy_water_item"
        ], _lootTable);
    }

    function onInit()
    {
        this.location.onInit();
        local body = this.addSprite("body");
        body.setBrush("world_pale_crusader_bastion");
    }
});
