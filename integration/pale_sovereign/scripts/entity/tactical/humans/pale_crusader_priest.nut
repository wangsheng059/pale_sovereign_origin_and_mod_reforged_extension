// T3+ Crusader Priest (圣教牧师): rf_military_sergeant_agent backline caster + Commander perks + Art of War + T3 Aura + Blessing + Sanctify.
this.pale_crusader_priest <- ::inherit("scripts/entity/tactical/human", {
    m = {},
    function create()
    {
        this.m.Type = ::Const.EntityType.PaleCrusaderPriest;
        this.m.BloodType = ::Const.BloodType.Red;
        this.m.XP = ::Const.Tactical.Actor.PaleCrusaderPriest.XP;
        this.human.create();
        this.m.Faces = ::Const.Faces.AllMale;
        this.m.Hairs = ::Const.Hair.TidyMale;
        this.m.HairColors = ::Const.HairColors.Old;
        this.m.Beards = ::Const.Beards.Tidy;
        this.m.AIAgent = ::new("scripts/ai/tactical/agents/pale_crusader_priest_agent");
        this.m.AIAgent.setActor(this);
    }

    function onInit()
    {
        this.human.onInit();
        local b = this.m.BaseProperties;
        b.setValues(::Const.Tactical.Actor.PaleCrusaderPriest);
        b.TargetAttractionMult = 3.0;
        this.m.ActionPoints = b.ActionPoints;
        this.m.Hitpoints = b.Hitpoints;
        this.m.CurrentProperties = clone b;
        this.setAppearance();
        this.getSprite("socket").setBrush("bust_base_pale_crusader");

        this.m.Skills.add(::new("scripts/skills/racial/pale_crusader_bane_undead_racial"));
        this.m.Skills.add(::new("scripts/skills/effects/pale_crusader_aura_t3_effect"));
        this.m.Skills.add(::new("scripts/skills/actives/pale_crusader_blessing_skill"));
        this.m.Skills.add(::new("scripts/skills/actives/pale_crusader_sanctify_skill"));

        // Commander group + BGP Art of War (-1 AP, x0.7 Fat on command skills) + Faction-safe Iron Orders
        this.m.Skills.add(::new("scripts/skills/perks/perk_rally_the_troops"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_fortified_mind"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_inspiring_presence"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_command"));
        if (::Math.rand(0, 1) == 0)
            this.m.Skills.add(::new("scripts/skills/perks/perk_rf_hold_steady"));
        else
            this.m.Skills.add(::new("scripts/skills/perks/perk_rf_onslaught"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_bgp_art_of_war"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_pale_crusader_iron_orders"));

        // Defensive perks
        this.m.Skills.add(::new("scripts/skills/perks/perk_nimble"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_steel_brow"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_vigilant"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_poise"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rotation"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_footwork"));
    }

    function assignRandomEquipment()
    {
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand))
        {
            local w = ::new("scripts/items/weapons/pale_crusader_censer_staff");
            this.m.Items.equip(w);
            ::Reforged.Skills.addPerkGroupOfWeapon(this, w, 5);
        }
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
            this.m.Items.equip(::new("scripts/items/armor/pale_crusader_priest_vestment"));
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
            this.m.Items.equip(::new("scripts/items/helmets/pale_crusader_priest_mitre"));
    }
});
