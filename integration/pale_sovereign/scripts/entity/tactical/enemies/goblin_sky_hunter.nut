// Goblin T2 Anti-Air Interceptor #5: (45 HP, 100/18 Fat, 72 MSk, 74 RSk, 148 Ini, 360 XP, 30%/50%/20% loadouts, T2 sky_hunter_bat + bat_leather_harness)
this.goblin_sky_hunter <- ::inherit("scripts/entity/tactical/goblin", {
    m = {
        PaleRiderVariant = 0,
        LoadoutRollOverride = null,
        SelectedLoadout = ""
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
        this.m.Type = "GoblinSkyHunter" in ::Const.EntityType ? ::Const.EntityType.GoblinSkyHunter : ::Const.EntityType.GoblinFighter;
        this.m.XP = 360;
        this.goblin.create();
        this.m.Name = "地精猎空蝠骑";
        this.m.AIAgent = ::new("scripts/ai/tactical/agents/goblin_melee_agent");
        this.m.AIAgent.setActor(this);
        this.m.PaleRiderVariant = ::Math.rand(0, 3);
    }

    function onInit()
    {
        this.goblin.onInit();
        local b = this.m.BaseProperties;
        b.Hitpoints = 45;
        b.Bravery = 68;
        b.Stamina = 100;
        b.MeleeSkill = 72;
        b.RangedSkill = 74;
        b.MeleeDefense = 16;
        b.RangedDefense = 30;
        b.Initiative = 148;
        b.ActionPoints = 9;
        b.FatigueRecoveryRate = 18;
        b.Vision = 8;
        b.IsAffectedByNight = false;

        this.m.ActionPoints = b.ActionPoints;
        this.m.Hitpoints = b.Hitpoints;
        this.m.CurrentProperties = clone b;
        this.m.ActionPointCosts = ::Const.DefaultMovementAPCost;
        this.m.FatigueCosts = ::Const.DefaultMovementFatigueCost;

        local vStr = "0" + (this.m.PaleRiderVariant + 1);
        this.getSprite("head").setBrush("bust_goblin_01_head_0" + ::Math.rand(1, 3));
        local trim = this.hasSprite("surcoat") ? this.getSprite("surcoat") : this.addSprite("surcoat");
        if (::doesBrushExist("bust_goblin_sky_hunter_trim_" + vStr))
            trim.setBrush("bust_goblin_sky_hunter_trim_" + vStr);

        this.addDefaultStatusSprites();
        this.setAppearance();
        this.getFlags().set("pale_rider_variant", this.m.PaleRiderVariant);

        this.m.Skills.add(::new("scripts/skills/perks/perk_nimble"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_dodge"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_crippling_strikes"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_skirmisher"));
    }

    function applyLoadout( _roll )
    {
        if (_roll <= 30)
        {
            // 30%: Spear + Reinforced Net + Angler + Kingfisher
            this.m.SelectedLoadout = "spear_net";
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand))
                this.m.Items.equip(::new("scripts/items/weapons/greenskins/goblin_spear"));
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Offhand))
                this.m.Items.equip(::new("scripts/items/tools/reinforced_throwing_net"));
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
                this.m.Items.addToBag(::new("scripts/items/tools/throwing_net"));

            this.m.Skills.add(::new("scripts/skills/perks/perk_rf_angler"));
            this.m.Skills.add(::new("scripts/skills/perks/perk_rf_kingfisher"));
            this.m.AIAgent = ::new("scripts/ai/tactical/agents/goblin_melee_agent");
            this.m.AIAgent.setActor(this);
        }
        else if (_roll <= 80)
        {
            // 50%: Poison Bow + Bag Spear + Ambusher Racial + Bow Mastery + Target Practice + Hip Shooter
            this.m.SelectedLoadout = "poison_bow";
            this.getSprite("quiver").Visible = true;
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand))
            {
                local bow = ::Math.rand(1, 100) <= 65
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
                this.m.Items.addToBag(::new("scripts/items/weapons/greenskins/goblin_spear"));

            this.m.Skills.add(::new("scripts/skills/racial/goblin_ambusher_racial"));
            this.m.Skills.add(::new("scripts/skills/perks/perk_mastery_bow"));
            this.m.Skills.add(::new("scripts/skills/perks/perk_rf_target_practice"));
            this.m.Skills.add(::new("scripts/skills/perks/perk_rf_hip_shooter"));
            this.m.AIAgent = ::new("scripts/ai/tactical/agents/goblin_ranged_agent");
            this.m.AIAgent.setActor(this);
        }
        else
        {
            // 20%: Goblin Pike (2-tile reach) + Polearm Mastery + Long Reach + Leverage
            this.m.SelectedLoadout = "pike";
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand))
                this.m.Items.equip(::new("scripts/items/weapons/greenskins/goblin_pike"));
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
                this.m.Items.addToBag(::new("scripts/items/weapons/greenskins/goblin_notched_blade"));
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
                this.m.Items.addToBag(::new("scripts/items/tools/throwing_net"));

            this.m.Skills.add(::new("scripts/skills/perks/perk_mastery_polearm"));
            this.m.Skills.add(::new("scripts/skills/perks/perk_rf_long_reach"));
            this.m.Skills.add(::new("scripts/skills/perks/perk_rf_leverage"));
            this.m.AIAgent = ::new("scripts/ai/tactical/agents/goblin_melee_agent");
            this.m.AIAgent.setActor(this);
        }
        this.getFlags().set("pale_sky_hunter_loadout", this.m.SelectedLoadout);
    }

    function assignRandomEquipment()
    {
        // Strict light armor weight 8..12
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
        {
            local bodyScript = ::Math.rand(1, 100) <= 50
                ? "scripts/items/armor/greenskins/goblin_medium_armor"
                : "scripts/items/armor/greenskins/goblin_heavy_armor";
            this.m.Items.equip(::new(bodyScript));
        }
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
        {
            this.m.Items.equip(::new("scripts/items/helmets/greenskins/goblin_heavy_helmet"));
        }

        local roll = this.m.LoadoutRollOverride != null ? this.m.LoadoutRollOverride : ::Math.rand(1, 100);
        this.applyLoadout(roll);
    }

    function attachFlightMountIfNeeded()
    {
        if (!("PaleSovereign" in ::getroottable()) || !("Mounts" in ::PaleSovereign) || !("Flight" in ::PaleSovereign))
            return;
        local M = ::PaleSovereign.Mounts;
        local F = ::PaleSovereign.Flight;
        if (!F.isEnabled() || M.isMounted(this) || !("sky_hunter_bat" in M.Mounts))
            return;

        foreach (p in [
            "scripts/skills/perks/perk_pale_mounted_archery",
            "scripts/skills/perks/perk_pale_wheel_about",
            "scripts/skills/perks/perk_pale_mounted_combat"
        ])
        {
            local sk = ::new(p);
            if (!this.m.Skills.hasSkill(sk.getID()))
                this.m.Skills.add(sk);
        }

        local rec = M.newRecord("sky_hunter_bat", { Source = "enemy", FactoryGiven = true, Variant = this.m.PaleRiderVariant });
        if ("bat_leather_harness" in M.Armors)
        {
            M.putArmor(rec, M.newArmorRecord("bat_leather_harness", { Source = "enemy", Variant = this.m.PaleRiderVariant }));
        }
        local st = M.attach(this, rec, { Unit = "goblin_sky_hunter", IsEnemyMount = true });
        if (st != null)
            st.Record.Dur = st.Record.DurMax;
    }

    function makeMiniboss()
    {
        if (!this.goblin.makeMiniboss())
            return false;
        this.getSprite("miniboss").setBrush("bust_miniboss_greenskins");
        this.m.Skills.add(::new("scripts/skills/perks/perk_relentless"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_overwhelm"));
        this.m.Skills.update();
        return true;
    }

    function onSpawned()
    {
        this.goblin.onSpawned();
        this.attachFlightMountIfNeeded();
    }
});
