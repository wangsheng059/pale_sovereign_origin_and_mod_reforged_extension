// T4+ Paladin Exemplar (圣光裁决骑士, champion-eligible): +25% Holy Bane, Full Ward, 1-round Undying Saint, Wrath (5), Vengeance (6), Holy Smite, Inspiration, Devastating Blow, Sword Saint.
this.pale_crusader_paladin_exemplar <- ::inherit("scripts/entity/tactical/human", {
    m = {},
    function create()
    {
        this.m.Type = ::Const.EntityType.PaleCrusaderPaladinExemplar;
        this.m.BloodType = ::Const.BloodType.Red;
        this.m.XP = ::Const.Tactical.Actor.PaleCrusaderPaladinExemplar.XP;
        this.human.create();
        this.m.Faces = ::Const.Faces.AllMale;
        this.m.Hairs = ::Const.Hair.CommonMale;
        this.m.HairColors = ::Const.HairColors.Young;
        this.m.Beards = ::Const.Beards.Tidy;
        this.m.AIAgent = ::new("scripts/ai/tactical/agents/pale_crusader_paladin_agent");
        this.m.AIAgent.setActor(this);
    }

    function onInit()
    {
        this.human.onInit();
        local b = this.m.BaseProperties;
        b.setValues(::Const.Tactical.Actor.PaleCrusaderPaladinExemplar);
        this.m.ActionPoints = b.ActionPoints;
        this.m.Hitpoints = b.Hitpoints;
        this.m.CurrentProperties = clone b;
        this.setAppearance();
        this.getSprite("socket").setBrush("bust_base_pale_crusader");

        this.m.Skills.add(::new("scripts/skills/racial/pale_crusader_bane_undead_racial"));
        this.m.Skills.add(::new("scripts/skills/traits/pale_crusader_ward_full_trait"));

        local wrath = ::new("scripts/skills/effects/pale_crusader_wrath_effect");
        wrath.m.MaxStacks = 5;
        wrath.m.ArmorDmgPerStack = 0.10;
        wrath.m.InitPerStack = 5;
        this.m.Skills.add(wrath);

        local veng = ::new("scripts/skills/effects/pale_crusader_vengeance_effect");
        veng.m.MaxStacks = 6;
        this.m.Skills.add(veng);

        this.m.Skills.add(::new("scripts/skills/actives/pale_crusader_holy_smite_skill"));
        this.m.Skills.add(::new("scripts/skills/actives/pale_crusader_inspiration_skill"));

        this.m.Skills.add(::new("scripts/skills/perks/perk_bgp_iron_juggernaut"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_pale_crusader_undying_saint")); // Strictly 1-round frenzy!
        this.m.Skills.add(::new("scripts/skills/perks/perk_bgp_arena_veteran"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_battle_forged"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_man_of_steel"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_bulwark"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_rebuke"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_retribution"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_vanquisher"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_battle_fervor"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_the_rush_of_battle"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_finesse"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_fresh_and_furious"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_decisive"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_steel_brow"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rotation"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_taunt"));
    }

    function assignRandomEquipment()
    {
        local mh = this.m.Items.getItemAtSlot(::Const.ItemSlot.Mainhand);
        if (mh == null)
        {
            if (::Math.rand(1, 100) <= 35)
            {
                local oneH = ["weapons/pale_crusader_sword", "weapons/pale_crusader_warhammer"];
                mh = ::new("scripts/items/" + oneH[::Math.rand(0, oneH.len() - 1)]);
            }
            else
            {
                local twoH = ["weapons/pale_crusader_greatsword", "weapons/pale_crusader_great_hammer"];
                mh = ::new("scripts/items/" + twoH[::Math.rand(0, twoH.len() - 1)]);
            }
            this.m.Items.equip(mh);
        }

        if (mh != null)
        {
            ::Reforged.Skills.addPerkGroupOfWeapon(this, mh, 7);
            if (mh.isWeaponType(::Const.Items.WeaponType.Sword))
                this.m.Skills.add(::new("scripts/skills/perks/perk_bgp_sword_saint"));

            if (mh.isItemType(::Const.Items.ItemType.OneHanded))
            {
                if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Offhand))
                    this.m.Items.equip(::new("scripts/items/shields/pale_crusader_tower_shield"));
                this.m.Skills.add(::new("scripts/skills/perks/perk_shield_expert"));
                this.m.Skills.add(::new("scripts/skills/perks/perk_rf_line_breaker"));
            }
            else
            {
                this.m.Skills.add(::new("scripts/skills/perks/perk_bgp_armor_breaker"));
                this.m.Skills.add(::new("scripts/skills/perks/perk_bgp_devastating_blow"));
                this.m.Skills.add(::new("scripts/skills/perks/perk_rf_formidable_approach"));
            }
        }

        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
            this.m.Items.equip(::new("scripts/items/armor/pale_crusader_exemplar_plate"));
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
            this.m.Items.equip(::new("scripts/items/helmets/pale_crusader_exemplar_helm"));
    }

    function makeMiniboss()
    {
        if (!this.actor.makeMiniboss())
            return false;
        this.getSprite("miniboss").setBrush("bust_miniboss");

        local namedW = [
            "weapons/named/named_pale_crusader_greatsword",
            "weapons/named/named_pale_crusader_great_hammer",
            "weapons/named/named_pale_crusader_warhammer",
            "weapons/named/named_pale_crusader_sword"
        ];
        local namedDef = [
            "shields/named/named_pale_crusader_tower_shield",
            "armor/named/named_pale_crusader_exemplar_plate",
            "helmets/named/named_pale_crusader_exemplar_helm"
        ];
        if (::Math.rand(1, 100) <= 65)
            this.m.Items.equip(::new("scripts/items/" + namedW[::Math.rand(0, namedW.len() - 1)]));
        if (::Math.rand(1, 100) <= 65 || this.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand))
            this.m.Items.equip(::new("scripts/items/" + namedDef[::Math.rand(0, namedDef.len() - 1)]));

        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_unstoppable"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_berserk"));
        return true;
    }
});
