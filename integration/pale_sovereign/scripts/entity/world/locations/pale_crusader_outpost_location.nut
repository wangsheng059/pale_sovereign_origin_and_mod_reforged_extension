// Small near-town Pale Crusader camp (6-9 tiles from northern town, Resources 240-280, normal Lair for Camp Named + Soul Jade/Chain drops).
this.pale_crusader_outpost_location <- ::inherit("scripts/entity/world/location", {
    m = {},

    function getDescription()
    {
        return "圣教军依托北方城镇侧翼要道设立的戒备前哨营，木栅外立着祝圣火盆与银白十字旗，时刻监视荒野中的亡者踪迹。";
    }

    function create()
    {
        this.location.create();
        this.m.TypeID = "location.pale_crusader_outpost";
        this.m.LocationType = ::Const.World.LocationType.Lair;
        this.m.CombatLocation.Template[0] = "tactical.human_camp";
        this.m.CombatLocation.Fortification = ::Const.Tactical.FortificationType.Palisade;
        this.m.CombatLocation.CutDownTrees = true;
        this.m.IsShowingDefenders = true;
        this.m.IsShowingBanner = true;
        this.m.Resources = ::Math.rand(240, 280);
        this.setDefenderSpawnList(::Const.World.Spawn.PaleCrusaderOutpostSmall);

        this.m.NamedWeaponsList = clone ::Const.Items.NamedWeapons;
        this.m.NamedWeaponsList.extend(::PaleSovereign.CrusaderNamedWeapons);
        this.m.NamedShieldsList = clone ::Const.Items.NamedShields;
        this.m.NamedShieldsList.extend(::PaleSovereign.CrusaderNamedShields);
        this.m.NamedArmorsList = clone ::Const.Items.NamedArmors;
        this.m.NamedArmorsList.extend(::PaleSovereign.CrusaderNamedArmors);
        this.m.NamedHelmetsList = clone ::Const.Items.NamedHelmets;
        this.m.NamedHelmetsList.extend(::PaleSovereign.CrusaderNamedHelmets);
    }

    function onSpawned()
    {
        this.m.Name = ::World.EntityManager.getUniqueLocationName(::PaleSovereign.CrusaderNames.OutpostNames);
        ::PaleSovereign.refreshCrusaderCampLateResources(this, false);
        this.location.onSpawned();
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
        this.dropMoney(::Math.rand(350, 700), _lootTable);
        this.dropArmorParts(::Math.rand(15, 30), _lootTable);
        this.dropAmmo(::Math.rand(15, 35), _lootTable);
        this.dropMedicine(::Math.rand(8, 16), _lootTable);
        this.dropTreasure(::Math.rand(1, 2), [
            "loot/silver_bowl_item",
            "loot/signet_ring_item",
            "loot/ornate_tome_item",
            "tools/holy_water_item"
        ], _lootTable);
    }

    function onInit()
    {
        this.location.onInit();
        local body = this.addSprite("body");
        body.setBrush("world_pale_crusader_outpost");
    }
});
