// Goblin T1 Night Poison-Bow Bat Rider #4: (40 HP, 95/15 Fat, 60 MSk, 70 RSk, 140 Ini, 260 XP, night-vision, T1 cave_bat)
this.goblin_bat_rider <- ::inherit("scripts/entity/tactical/goblin", {
    m = {
        PaleRiderVariant = 0
    },

    function setAppearance()
    {
        if (this.m.Items != null)
        {
            this.m.Items.updateAppearance();
        }
    }

    function create()
    {
        this.m.Type = "GoblinBatRider" in ::Const.EntityType ? ::Const.EntityType.GoblinBatRider : ::Const.EntityType.GoblinAmbusher;
        this.m.XP = 260;
        this.goblin.create();
        this.m.Name = "地精暗洞蝠骑手";
        this.m.AIAgent = ::new("scripts/ai/tactical/agents/goblin_ranged_agent");
        this.m.AIAgent.setActor(this);
        this.m.PaleRiderVariant = ::Math.rand(0, 3);
    }

    function onInit()
    {
        this.goblin.onInit();
        local b = this.m.BaseProperties;
        b.Hitpoints = 40;
        b.Bravery = 58;
        b.Stamina = 95;
        b.MeleeSkill = 60;
        b.RangedSkill = 70;
        b.MeleeDefense = 12;
        b.RangedDefense = 12;
        b.Initiative = 140;
        b.ActionPoints = 9;
        b.FatigueRecoveryRate = 15;
        b.Vision = 7;
        b.TargetAttractionMult = 1.1;
        b.IsAffectedByNight = false;

        this.m.ActionPoints = b.ActionPoints;
        this.m.Hitpoints = b.Hitpoints;
        this.m.CurrentProperties = clone b;
        this.m.ActionPointCosts = ::Const.DefaultMovementAPCost;
        this.m.FatigueCosts = ::Const.DefaultMovementFatigueCost;

        local vStr = "0" + (this.m.PaleRiderVariant + 1);
        this.getSprite("head").setBrush("bust_goblin_01_head_0" + ::Math.rand(1, 3));
        this.getSprite("quiver").Visible = true;
        local trim = this.hasSprite("surcoat") ? this.getSprite("surcoat") : this.addSprite("surcoat");
        if (::doesBrushExist("pale_rider_goblin_bat_rider_" + vStr))
            trim.setBrush("pale_rider_goblin_bat_rider_" + vStr);
        local mask = this.hasSprite("head_detail") ? this.getSprite("head_detail") : this.addSprite("head_detail");
        if (::doesBrushExist("pale_rider_goblin_bat_rider_mask_" + vStr))
            mask.setBrush("pale_rider_goblin_bat_rider_mask_" + vStr);

        this.addDefaultStatusSprites();
        this.setAppearance();
        this.getFlags().set("pale_rider_variant", this.m.PaleRiderVariant);

        this.m.Skills.add(::new("scripts/skills/racial/goblin_ambusher_racial"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_nimble"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_dodge"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_anticipation"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_mastery_bow"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_hip_shooter"));
    }

    function assignRandomEquipment()
    {
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand))
        {
            local bow = ::Math.rand(1, 100) <= 50
                ? "scripts/items/weapons/greenskins/goblin_heavy_bow"
                : "scripts/items/weapons/greenskins/goblin_bow";
            this.m.Items.equip(::new(bow));
        }
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Ammo))
        {
            local quiver = ::new("scripts/items/ammo/quiver_of_arrows");
            quiver.m.IsDroppedAsLoot = false;
            this.m.Items.equip(quiver);
        }
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
        {
            local sidearm = ::Math.rand(1, 100) <= 60
                ? "scripts/items/weapons/greenskins/goblin_notched_blade"
                : "scripts/items/weapons/greenskins/goblin_spear";
            this.m.Items.addToBag(::new(sidearm));
        }

        // Strict light armor weight 6..12
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
        {
            local bodyScript = ::MSU.Class.WeightedContainer([
                [2, "scripts/items/armor/greenskins/goblin_light_armor"],
                [2, "scripts/items/armor/greenskins/goblin_medium_armor"],
                [1, "scripts/items/armor/greenskins/goblin_heavy_armor"]
            ]).roll();
            this.m.Items.equip(::new(bodyScript));
        }
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
        {
            local headScript = ::Math.rand(1, 100) <= 60
                ? "scripts/items/helmets/greenskins/goblin_light_helmet"
                : "scripts/items/helmets/greenskins/goblin_heavy_helmet";
            this.m.Items.equip(::new(headScript));
        }
    }

    function attachFlightMountIfNeeded()
    {
        if (!("PaleSovereign" in ::getroottable()) || !("Mounts" in ::PaleSovereign) || !("Flight" in ::PaleSovereign))
            return;
        local M = ::PaleSovereign.Mounts;
        local F = ::PaleSovereign.Flight;
        if (!F.isEnabled() || M.isMounted(this) || !("cave_bat" in M.Mounts))
            return;

        foreach (p in [
            "scripts/skills/perks/perk_pale_mounted_archery",
            "scripts/skills/perks/perk_pale_wheel_about"
        ])
        {
            local sk = ::new(p);
            if (!this.m.Skills.hasSkill(sk.getID()))
                this.m.Skills.add(sk);
        }
        if (this.m.IsMiniboss && !this.m.Skills.hasSkill("perk.pale_mounted_combat"))
        {
            this.m.Skills.add(::new("scripts/skills/perks/perk_pale_mounted_combat"));
        }

        local rec = M.newRecord("cave_bat", { Source = "enemy", FactoryGiven = true, Champ=M.Enemies.bloodlineFor(this,"goblin_bat_rider"), TraitChampion=M.Enemies.isActorChampion(this), Variant = this.m.PaleRiderVariant });
        if ((this.m.IsMiniboss || ::Math.rand(1, 100) <= 50) && ("bat_leather_harness" in M.Armors))
        {
            M.putArmor(rec, M.newArmorRecord("bat_leather_harness", { Source = "enemy", Variant = this.m.PaleRiderVariant }));
        }
        local st = M.attach(this, rec, { Unit = "goblin_bat_rider", IsEnemyMount = true });
        if (st != null)
            st.Record.Dur = st.Record.DurMax;
    }

    function makeMiniboss()
    {
        if (!this.goblin.makeMiniboss())
            return false;
        this.getSprite("miniboss").setBrush("bust_miniboss_greenskins");

        local curMain = this.m.Items.getItemAtSlot(::Const.ItemSlot.Mainhand);
        if (curMain == null || !curMain.isItemType(::Const.Items.ItemType.Named))
        {
            if (curMain != null)
                this.m.Items.unequip(curMain);
            local curOff = this.m.Items.getItemAtSlot(::Const.ItemSlot.Offhand);
            if (curOff != null)
                this.m.Items.unequip(curOff);
            this.m.Items.equip(::new("scripts/items/weapons/named/named_goblin_heavy_bow"));
        }

        if (!this.m.Skills.hasSkill("perk.rf_target_practice"))
            this.m.Skills.add(::new("scripts/skills/perks/perk_rf_target_practice"));
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && ::PaleSovereign.Mounts.isMounted(this))
        {
            if (!this.m.Skills.hasSkill("perk.pale_mounted_combat"))
                this.m.Skills.add(::new("scripts/skills/perks/perk_pale_mounted_combat"));
        }
        this.m.Skills.update();
        return true;
    }

    function onSpawned()
    {
        this.goblin.onSpawned();
        this.attachFlightMountIfNeeded();
    }
});
