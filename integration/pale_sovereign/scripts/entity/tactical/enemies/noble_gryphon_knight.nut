// Noble T4 Heavy Flying Rider #8: (120 HP, 130/15 Fat, 90 MSk, 55 RSk, 22 MDef, 100 Bravery, 620 XP,
// 30% Heavy Lance + Tier A pg.rf_spear, T4 royal_gryphon + gryphon_plate_barding)
this.noble_gryphon_knight <- ::inherit("scripts/entity/tactical/human", {
    m = {
        PaleRiderVariant = 0,
        HasLanceLoadout = false
    },

    function create()
    {
        this.m.Type = "NobleGryphonKnight" in ::Const.EntityType ? ::Const.EntityType.NobleGryphonKnight : ::Const.EntityType.Knight;
        this.m.BloodType = ::Const.BloodType.Red;
        this.m.XP = 620;
        this.human.create();
        this.m.Name = "贵族皇家狮鹫骑士";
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
        b.Hitpoints = 120;
        b.Bravery = 100;
        b.Stamina = 130;
        b.MeleeSkill = 90;
        b.RangedSkill = 55;
        b.MeleeDefense = 22;
        b.RangedDefense = 5;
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
        if (::doesBrushExist("bust_noble_gryphon_knight_trim_" + vStr))
            adorn.setBrush("bust_noble_gryphon_knight_trim_" + vStr);
        this.getFlags().set("pale_rider_variant", this.m.PaleRiderVariant);

        this.m.Skills.add(::new("scripts/skills/perks/perk_battle_forged"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_steel_brow"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_man_of_steel"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_battle_fervor"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_exude_confidence"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_pattern_recognition"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_the_rush_of_battle"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_killing_frenzy"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rotation"));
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

        // Heavy armor weight 45..49
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
        {
            local bodyScript = ::Math.rand(1, 100) <= 50
                ? "scripts/items/armor/rf_brigandine_harness"
                : "scripts/items/armor/rf_breastplate_armor";
            this.m.Items.equip(::new(bodyScript));
        }
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
        {
            local helmRoll = ::Math.rand(1, 100);
            if (this.m.IsMiniboss || helmRoll <= 60)
            {
                local helm = ::new("scripts/items/helmets/noble_gryphon_helm");
                helm.setVariant(this.m.PaleRiderVariant + 1);
                this.m.Items.equip(helm);
            }
            else if (helmRoll <= 80)
            {
                this.m.Items.equip(::new("scripts/items/helmets/rf_half_closed_sallet_with_mail"));
            }
            else
            {
                this.m.Items.equip(::new("scripts/items/helmets/rf_visored_bascinet"));
            }
        }

        local wRoll = ::Math.rand(1, 100);
        if (wRoll <= 30)
        {
            this.m.HasLanceLoadout = true;
            local lanceScript = "scripts/items/weapons/pale_heavy_lance";
            if (this.m.IsMiniboss && ::Math.rand(1, 100) <= 25)
                lanceScript = "scripts/items/weapons/named/named_pale_heavy_lance";
            local lance = ::new(lanceScript);
            this.m.Items.equip(lance);
            lance.setCondition(lance.getConditionMax());

            local sh = ::new("scripts/items/shields/faction_kite_shield");
            sh.setFaction(banner);
            this.m.Items.equip(sh);

            if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Bag))
            {
                local backup = ::Math.rand(1, 100) <= 50
                    ? "scripts/items/weapons/noble_sword"
                    : "scripts/items/weapons/warhammer";
                this.m.Items.addToBag(::new(backup));
            }
            this.m.Skills.add(::new("scripts/skills/perks/perk_shield_expert"));
            this.grantFullSpearTierA();
        }
        else if (wRoll <= 65)
        {
            local twoHand = ::Math.rand(1, 100) <= 55
                ? "scripts/items/weapons/greatsword"
                : "scripts/items/weapons/greataxe";
            this.m.Items.equip(::new(twoHand));
            ::Reforged.Skills.addPerkGroupOfEquippedWeapon(this, 4);
            this.m.Skills.add(::new("scripts/skills/perks/perk_reach_advantage"));
        }
        else
        {
            local oneHand = ::Math.rand(1, 100) <= 55
                ? "scripts/items/weapons/warhammer"
                : "scripts/items/weapons/noble_sword";
            this.m.Items.equip(::new(oneHand));
            local sh = ::new("scripts/items/shields/faction_kite_shield");
            sh.setFaction(banner);
            this.m.Items.equip(sh);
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
        if (!F.isEnabled() || M.isMounted(this) || !("royal_gryphon" in M.Mounts))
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

        local rec = M.newRecord("royal_gryphon", { Source = "enemy", FactoryGiven = true, Variant = this.m.PaleRiderVariant });
        if ("gryphon_plate_barding" in M.Armors)
        {
            M.putArmor(rec, M.newArmorRecord("gryphon_plate_barding", { Source = "enemy", Variant = this.m.PaleRiderVariant }));
        }
        local st = M.attach(this, rec, { Unit = "noble_gryphon_knight", IsEnemyMount = true });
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
            if (main != null && !main.isItemType(::Const.Items.ItemType.Named) && ::Math.rand(1, 100) <= 25)
            {
                this.m.Items.unequip(main);
                local champLance = ::new("scripts/items/weapons/named/named_pale_heavy_lance");
                this.m.Items.equip(champLance);
                champLance.setCondition(champLance.getConditionMax());
            }
            this.grantFullSpearTierA();
        }
        this.m.Skills.add(::new("scripts/skills/perks/perk_hold_out"));
        this.m.Skills.update();
        return true;
    }

    function onSpawned()
    {
        this.human.onSpawned();
        this.attachFlightMountIfNeeded();
    }
});
