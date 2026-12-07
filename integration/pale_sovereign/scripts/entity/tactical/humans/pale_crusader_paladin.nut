// T3+ Paladin / Templar Knight (圣殿骑士, champion-eligible): +25% Holy Bane, Minor Ward, Wrath (3), Mercy, Iron Juggernaut.
this.pale_crusader_paladin <- ::inherit("scripts/entity/tactical/human", {
    m = {
        ForceShieldMode = false
    },
    function create()
    {
        this.m.Type = ::Const.EntityType.PaleCrusaderPaladin;
        this.m.BloodType = ::Const.BloodType.Red;
        this.m.XP = ::Const.Tactical.Actor.PaleCrusaderPaladin.XP;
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
        b.setValues(::Const.Tactical.Actor.PaleCrusaderPaladin);
        this.m.ActionPoints = b.ActionPoints;
        this.m.Hitpoints = b.Hitpoints;
        this.m.CurrentProperties = clone b;
        this.setAppearance();
        this.getSprite("socket").setBrush("bust_base_pale_crusader");

        this.m.Skills.add(::new("scripts/skills/racial/pale_crusader_bane_undead_racial"));
        this.m.Skills.add(::new("scripts/skills/traits/pale_crusader_ward_minor_trait"));
        local wrath = ::new("scripts/skills/effects/pale_crusader_wrath_effect");
        wrath.m.MaxStacks = 3;
        wrath.m.ArmorDmgPerStack = 0.08;
        wrath.m.InitPerStack = 4;
        this.m.Skills.add(wrath);
        this.m.Skills.add(::new("scripts/skills/actives/pale_crusader_mercy_skill"));

        this.m.Skills.add(::new("scripts/skills/perks/perk_bgp_iron_juggernaut"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_battle_forged"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_man_of_steel"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_bulwark"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_rebuke"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_exude_confidence"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_pattern_recognition"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_steel_brow"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_taunt"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rotation"));
    }

    function assignRandomEquipment()
    {
        local useShield = this.m.ForceShieldMode || (::Math.rand(1, 100) <= 50);
        local mh = this.m.Items.getItemAtSlot(::Const.ItemSlot.Mainhand);
        if (mh == null)
        {
            if (useShield)
            {
                local oneH = ["weapons/pale_crusader_sword", "weapons/pale_crusader_warhammer", "weapons/pale_crusader_mace"];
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
            if (mh.isItemType(::Const.Items.ItemType.OneHanded))
            {
                if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Offhand))
                    this.m.Items.equip(::new("scripts/items/shields/pale_crusader_kite_shield"));
                this.m.Skills.add(::new("scripts/skills/perks/perk_shield_expert"));
                this.m.Skills.add(::new("scripts/skills/perks/perk_rf_line_breaker"));
                this.m.Skills.add(::new("scripts/skills/perks/perk_rf_double_strike"));
            }
            else
            {
                this.m.Skills.add(::new("scripts/skills/perks/perk_bgp_armor_breaker"));
                this.m.Skills.add(::new("scripts/skills/perks/perk_rf_formidable_approach"));
            }
        }

        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
            this.m.Items.equip(::new("scripts/items/armor/pale_crusader_paladin_plate"));
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
            this.m.Items.equip(::new("scripts/items/helmets/pale_crusader_paladin_helm"));
    }

    function makeMiniboss()
    {
        if (!this.actor.makeMiniboss())
            return false;
        this.getSprite("miniboss").setBrush("bust_miniboss");

        local namedW = [
            "weapons/named/named_pale_crusader_sword",
            "weapons/named/named_pale_crusader_warhammer",
            "weapons/named/named_pale_crusader_greatsword"
        ];
        local namedDef = [
            "shields/named/named_pale_crusader_kite_shield",
            "armor/named/named_pale_crusader_paladin_plate",
            "helmets/named/named_pale_crusader_paladin_helm"
        ];
        if (::Math.rand(1, 100) <= 60)
            this.m.Items.equip(::new("scripts/items/" + namedW[::Math.rand(0, namedW.len() - 1)]));
        if (::Math.rand(1, 100) <= 65 || this.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand))
            this.m.Items.equip(::new("scripts/items/" + namedDef[::Math.rand(0, namedDef.len() - 1)]));

        this.m.Skills.add(::new("scripts/skills/perks/perk_killing_frenzy"));
        return true;
    }
});
