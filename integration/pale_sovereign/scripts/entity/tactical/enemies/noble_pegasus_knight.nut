// Noble T3 Medium-Armor Poise Flying Rider #7: (90 HP, 125/15 Fat, 82 MSk, 50 RSk, 18 MDef, 460 XP,
// armor weight 33..35 for full Poise, 40% Heavy/War Lance + Tier A pg.rf_spear, T3 royal_pegasus + mail_barding/linen_caparison)
this.noble_pegasus_knight <- ::inherit("scripts/entity/tactical/human", {
    m = {
        PaleRiderVariant = 0,
        HasLanceLoadout = false
    },

    function create()
    {
        this.m.Type = "NoblePegasusKnight" in ::Const.EntityType ? ::Const.EntityType.NoblePegasusKnight : ::Const.EntityType.Footman;
        this.m.BloodType = ::Const.BloodType.Red;
        this.m.XP = 460;
        this.human.create();
        this.m.Name = "贵族飞马骑士";
        this.m.Faces = ::Const.Faces.AllMale;
        this.m.Hairs = ::Const.Hair.Military;
        this.m.HairColors = ::Const.HairColors.Old;
        this.m.Beards = ::Const.Beards.Tidy;
        this.m.AIAgent = ::new("scripts/ai/tactical/agents/military_melee_agent");
        this.m.AIAgent.setActor(this);
        this.m.PaleRiderVariant = ::Math.rand(0, 3);
    }

    function onInit()
    {
        this.human.onInit();
        local b = this.m.BaseProperties;
        b.Hitpoints = 90;
        b.Bravery = 85;
        b.Stamina = 125;
        b.MeleeSkill = 82;
        b.RangedSkill = 50;
        b.MeleeDefense = 18;
        b.RangedDefense = 10;
        b.Initiative = 118;
        b.ActionPoints = 9;
        b.FatigueRecoveryRate = 15;
        b.Vision = 7;

        this.m.ActionPoints = b.ActionPoints;
        this.m.Hitpoints = b.Hitpoints;
        this.m.CurrentProperties = clone b;
        this.setAppearance();
        this.getSprite("socket").setBrush("bust_base_military");

        local vStr = "0" + (this.m.PaleRiderVariant + 1);
        local adorn = this.hasSprite("rf_surcoat_adornment") ? this.getSprite("rf_surcoat_adornment") : this.addSprite("rf_surcoat_adornment");
        if (::doesBrushExist("bust_noble_pegasus_knight_trim_" + vStr))
            adorn.setBrush("bust_noble_pegasus_knight_trim_" + vStr);
        this.getFlags().set("pale_rider_variant", this.m.PaleRiderVariant);

        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_poise"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_finesse"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_battle_fervor"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_steel_brow"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rotation"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_en_garde"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_pattern_recognition"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_tempo"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_the_rush_of_battle"));
    }

    function grantFullSpearTierA()
    {
        foreach (p in [
            "scripts/skills/perks/perk_rf_through_the_gaps",
            "scripts/skills/perks/perk_mastery_spear",
            "scripts/skills/perks/perk_rf_king_of_all_weapons"
        ])
        {
            local sk = ::new(p);
            if (!this.m.Skills.hasSkill(sk.getID()))
                this.m.Skills.add(sk);
        }
    }

    function assignRandomEquipment()
    {
        local banner = (!::Tactical.isActive() || ::Tactical.State.isScenarioMode()) ? 3 : ::World.FactionManager.getFaction(this.getFaction()).getBanner();
        this.m.Surcoat = banner;
        this.getSprite("surcoat").setBrush("surcoat_" + (banner < 10 ? "0" + banner : banner));

        // Paired medium armor + helmet keeping total armor weight 33..35 for full Reforged Poise
        local armorPick = ::Math.rand(1, 100);
        if (armorPick <= 50)
        {
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
                this.m.Items.equip(::new("scripts/items/armor/rf_breastplate")); // -24
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
            {
                local helm = ::new("scripts/items/helmets/noble_pegasus_winged_helm"); // -11 => 35
                helm.setVariant(this.m.PaleRiderVariant + 1);
                this.m.Items.equip(helm);
            }
        }
        else if (armorPick <= 75)
        {
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
                this.m.Items.equip(::new("scripts/items/armor/rf_breastplate")); // -24
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
                this.m.Items.equip(::new("scripts/items/helmets/rf_half_closed_sallet")); // -10 => 34
        }
        else
        {
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
                this.m.Items.equip(::new("scripts/items/armor/rf_brigandine_shirt")); // -21
            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
                this.m.Items.equip(::new("scripts/items/helmets/rf_conical_billed_helmet")); // -12 => 33
        }

        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Offhand))
        {
            local sh = ::new("scripts/items/shields/faction_heater_shield");
            sh.setFaction(banner);
            this.m.Items.equip(sh);
        }

        if (::Math.rand(1, 100) <= 40)
        {
            this.m.HasLanceLoadout = true;
            local lanceScript = ::Math.rand(1, 100) <= 60
                ? "scripts/items/weapons/pale_heavy_lance"
                : "scripts/items/weapons/pale_war_lance";
            if (this.m.IsMiniboss)
            {
                lanceScript = ::Math.rand(1, 100) <= 25
                    ? "scripts/items/weapons/named/named_pale_heavy_lance"
                    : "scripts/items/weapons/pale_heavy_lance";
            }
            local lance = ::new(lanceScript);
            this.m.Items.equip(lance);
            lance.setCondition(lance.getConditionMax());

            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
            {
                local backup = ::Math.rand(1, 100) <= 60
                    ? "scripts/items/weapons/noble_sword"
                    : "scripts/items/weapons/winged_mace";
                this.m.Items.addToBag(::new(backup));
            }
            this.grantFullSpearTierA();
        }
        else
        {
            local wScript = ::MSU.Class.WeightedContainer([
                [2, "scripts/items/weapons/noble_sword"],
                [2, "scripts/items/weapons/winged_mace"],
                [1, "scripts/items/weapons/warhammer"]
            ]).roll();
            this.m.Items.equip(::new(wScript));
            ::Reforged.Skills.addPerkGroupOfEquippedWeapon(this, 4);
            this.m.Skills.add(::new("scripts/skills/perks/perk_shield_expert"));
        }
    }

    function attachFlightMountIfNeeded()
    {
        if (!("PaleSovereign" in ::getroottable()) || !("Mounts" in ::PaleSovereign) || !("Flight" in ::PaleSovereign))
            return;
        local M = ::PaleSovereign.Mounts;
        local F = ::PaleSovereign.Flight;
        if (!F.isEnabled() || M.isMounted(this) || !("royal_pegasus" in M.Mounts))
            return;

        foreach (p in [
            "scripts/skills/perks/perk_pale_mounted_combat",
            "scripts/skills/perks/perk_pale_iron_hooves",
            "scripts/skills/perks/perk_pale_trample",
            "scripts/skills/perks/perk_pale_wheel_about"
        ])
        {
            local sk = ::new(p);
            if (!this.m.Skills.hasSkill(sk.getID()))
                this.m.Skills.add(sk);
        }

        local rec = M.newRecord("royal_pegasus", { Source = "enemy", FactoryGiven = true, Variant = this.m.PaleRiderVariant });
        local barding = (this.m.HasLanceLoadout && ::Math.rand(1, 100) <= 50) ? "linen_caparison" : "mail_barding";
        if (barding in M.Armors)
        {
            M.putArmor(rec, M.newArmorRecord(barding, { Source = "enemy" }));
        }
        local st = M.attach(this, rec, { Unit = "noble_pegasus_knight", IsEnemyMount = true });
        if (st != null)
            st.Record.Dur = st.Record.DurMax;
    }

    function makeMiniboss()
    {
        if (!this.actor.makeMiniboss())
            return false;
        this.getSprite("miniboss").setBrush("bust_miniboss");
        if (this.m.HasLanceLoadout)
        {
            local main = this.m.Items.getItemAtSlot(::Const.ItemSlot.Mainhand);
            if (main != null && !main.isItemType(::Const.Items.ItemType.Named))
            {
                this.m.Items.unequip(main);
                local champLance = ::new(::Math.rand(1, 100) <= 25
                    ? "scripts/items/weapons/named/named_pale_heavy_lance"
                    : "scripts/items/weapons/pale_heavy_lance");
                this.m.Items.equip(champLance);
                champLance.setCondition(champLance.getConditionMax());
            }
            this.grantFullSpearTierA();
        }
        this.m.Skills.add(::new("scripts/skills/perks/perk_killing_frenzy"));
        this.m.Skills.update();
        return true;
    }

    function onSpawned()
    {
        this.human.onSpawned();
        this.attachFlightMountIfNeeded();
    }
});
