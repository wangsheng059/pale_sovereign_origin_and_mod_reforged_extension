// Legendary Pale Crusader Headquarters: 净世圣廷 (location.pale_crusader_hq)
// Exact 33-defender garrison (3 Unique Bosses + 30 elites including 6 guaranteed Champions),
// Sanctuary barrier mechanic, 2 guaranteed Soul Jades (Pale Sovereign origin only), 9 guaranteed Legendary Consecrated Items (all 3 Boss 3-piece sets), and Reliquary Chest loot.
this.pale_crusader_hq_location <- ::inherit("scripts/entity/world/location", {
    m = {},

    function getDescription()
    {
        return "依峭壁高地筑起的净世圣廷主堡垒。圣火铜盆沿石阶彻夜长明，圣廷大团长、红衣主教与首席猎巫人率领最精锐的圣殿军团在此坐镇，统辖北方诸邦的净世讨伐。";
    }

    function create()
    {
        this.location.create();
        this.m.TypeID = "location.pale_crusader_hq";
        this.m.LocationType = ::Const.World.LocationType.Lair | ::Const.World.LocationType.Unique;
        this.m.CombatLocation.Template[0] = "tactical.pale_crusader_hq";
        this.m.CombatLocation.Fortification = ::Const.Tactical.FortificationType.Walls;
        this.m.CombatLocation.CutDownTrees = true;
        this.m.CombatLocation.AdditionalRadius = 8;
        this.m.IsShowingDefenders = true;
        this.m.IsDespawningDefenders = false;
        this.m.IsShowingBanner = true;
        this.m.IsAttackable = true;
        this.m.VisibilityMult = 1.0;
        this.m.Resources = 750;
        this.m.OnEnter = "event.location.pale_crusader_hq_enter";
        this.m.OnDestroyed = "event.location.pale_crusader_hq_destroyed";
    }

    function onDiscovered()
    {
        this.location.onDiscovered();
        ::World.Flags.increment("LegendaryLocationsDiscovered", 1);
        if (::World.Flags.get("LegendaryLocationsDiscovered") >= 10)
            this.updateAchievement("FamedExplorer", 1, 1);
    }

    function onSpawned()
    {
        this.m.Name = "净世圣廷";
        this.location.onSpawned();
        this.m.Troops = [];

        local T = ::Const.World.Spawn.Troops;
        local C = ::Const.World.Common;

        // 3 Unique Legendary Bosses (3)
        C.addTroop(this, { Type = T.PaleCrusaderBossGrandmaster }, false, 0);
        C.addTroop(this, { Type = T.PaleCrusaderBossCardinal }, false, 0);
        C.addTroop(this, { Type = T.PaleCrusaderBossChiefWitchHunter }, false, 0);

        // 4 T4+ Paladin Exemplars (2 guaranteed Champions + 2 regular) -> running total 7
        for (local i = 0; i < 2; ++i)
            C.addTroop(this, { Type = T.PaleCrusaderPaladinExemplar }, false, 100);
        for (local i = 0; i < 2; ++i)
            C.addTroop(this, { Type = T.PaleCrusaderPaladinExemplar }, false, 0);

        // 1 T4+ High Priest / Grand Inquisitor (1 guaranteed Champion) -> running total 8
        C.addTroop(this, { Type = T.PaleCrusaderHighPriest }, false, 100);

        // 4 T3+ Paladins (frontline shieldwall) -> running total 12
        for (local i = 0; i < 4; ++i)
            C.addTroop(this, { Type = T.PaleCrusaderPaladin }, false, 0);

        // 5 T3+ Oathbringers (1 guaranteed Champion + 4 regular with 4 distinct Crusader Oaths) -> running total 17
        C.addTroop(this, { Type = T.PaleCrusaderOathbringer }, false, 100);
        for (local i = 0; i < 4; ++i)
            C.addTroop(this, { Type = T.PaleCrusaderOathbringer }, false, 0);

        // 2 T3+ Priests -> running total 19
        for (local i = 0; i < 2; ++i)
            C.addTroop(this, { Type = T.PaleCrusaderPriest }, false, 0);

        // 1 T4+ Regular Witch Hunter Champion -> running total 20
        C.addTroop(this, { Type = T.PaleCrusaderWitchHunterChamp }, false, 100);

        // 4 T3+ Witch Hunters (2 Crossbow + 2 Mercenary Melee) -> running total 24
        for (local i = 0; i < 4; ++i)
            C.addTroop(this, { Type = T.PaleCrusaderWitchHunter }, false, 0);

        // 5 T3+ Battle Monks (1 guaranteed Champion + 4 regular) -> running total 29
        C.addTroop(this, { Type = T.PaleCrusaderBattleMonk }, false, 100);
        for (local i = 0; i < 4; ++i)
            C.addTroop(this, { Type = T.PaleCrusaderBattleMonk }, false, 0);

        // 4 T2+ Penitent Monks -> exact total 33!
        for (local i = 0; i < 4; ++i)
            C.addTroop(this, { Type = T.PaleCrusaderMonk }, false, 0);

        this.getFlags().set("PaleHQ33Upgraded", 1);
        ::PaleSovereign.promoteWitchHunterChampsInTroops(this);
    }

    function onBeforeCombatStarted()
    {
        if ("FH" in ::PaleSovereign && "stampRoster" in ::PaleSovereign.FH && ::PaleSovereign.FH.stampRoster(this))
        {
            ::PaleSovereign.FH.recallBorder(::PaleSovereign.FH.of(this));
            ::PaleSovereign.FH.refreshLocation(::PaleSovereign.FH.of(this));
            if (this.m.Troops.len() > 0) this.location.onBeforeCombatStarted();
            ::PaleSovereign.ActiveHQBattle <- true;
            return;
        }
        if ("upgradeExistingCrusaderHQTo33" in ::PaleSovereign)
            ::PaleSovereign.upgradeExistingCrusaderHQTo33(this);
        this.location.onBeforeCombatStarted();
        ::PaleSovereign.ActiveHQBattle <- true;
    }

    function onDropLootForPlayer( _lootTable )
    {
        this.location.onDropLootForPlayer(_lootTable);
        if ("FH" in ::PaleSovereign && "stampRoster" in ::PaleSovereign.FH && ::PaleSovereign.FH.stampRoster(this)) return;

        // 1. Guaranteed 2 Ancient Soul Jades on first HQ fall (Pale Sovereign origin only)
        if (::PaleSovereign.isActive() && ::PaleSovereign.get("CrusaderHQJadeDropped") == 0)
        {
            ::PaleSovereign.set("CrusaderHQJadeDropped", 1);
            _lootTable.push(::new("scripts/items/misc/pale_jade_item"));
            _lootTable.push(::new("scripts/items/misc/pale_jade_item"));
        }

        // 2. Guaranteed 9 Legendary Consecrated Crusader Items (all 3 Boss complete 3-piece sets)
        // Boss 1 Grandmaster Valerian set
        _lootTable.push(::new("scripts/items/weapons/legendary/pale_crusader_dawnstar_sword"));
        _lootTable.push(::new("scripts/items/armor/legendary/pale_crusader_eternal_plate"));
        _lootTable.push(::new("scripts/items/helmets/legendary/pale_crusader_eternal_helm"));
        // Boss 2 Cardinal Sebastian set
        _lootTable.push(::new("scripts/items/weapons/legendary/pale_crusader_radiant_scepter"));
        _lootTable.push(::new("scripts/items/armor/legendary/pale_crusader_cardinal_vestment"));
        _lootTable.push(::new("scripts/items/helmets/legendary/pale_crusader_cardinal_tiara"));
        // Boss 3 Chief Witch Hunter Malcolm set
        _lootTable.push(::new("scripts/items/weapons/legendary/pale_crusader_judgement_crossbow"));
        _lootTable.push(::new("scripts/items/armor/legendary/pale_crusader_judgement_coat"));
        _lootTable.push(::new("scripts/items/helmets/legendary/pale_crusader_judgement_hat"));

        // 3. Reliquary Chest (圣廷密藏箱): 2500-4000 crowns + 2 high-tier armor attachments + supplies
        this.dropMoney(::Math.rand(2500, 4000), _lootTable);
        this.dropArmorParts(::Math.rand(35, 55), _lootTable);
        this.dropMedicine(::Math.rand(20, 35), _lootTable);
        this.dropAmmo(::Math.rand(50, 80), _lootTable);

        local upgrades = [
            "armor_upgrades/metal_plating_upgrade",
            "armor_upgrades/metal_pauldrons_upgrade",
            "armor_upgrades/horn_plate_upgrade",
            "armor_upgrades/light_padding_replacement_upgrade"
        ];
        for (local u = 0; u < 2; ++u)
        {
            try
            {
                _lootTable.push(::new("scripts/items/" + upgrades[::Math.rand(0, upgrades.len() - 1)]));
            }
            catch (e) {}
        }

        this.dropTreasure(3, [
            "loot/golden_chalice_item",
            "loot/ornate_tome_item",
            "loot/signet_ring_item",
            "loot/pale_gold_ingot_item"
        ], _lootTable);
    }

    function onInit()
    {
        this.location.onInit();
        local body = this.addSprite("body");
        body.setBrush("world_pale_crusader_hq");
    }
});
