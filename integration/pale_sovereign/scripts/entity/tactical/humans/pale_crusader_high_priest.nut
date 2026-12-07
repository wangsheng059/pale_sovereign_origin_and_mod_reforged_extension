// T4+ Grand Inquisitor (大审判官, champion-eligible): full Commander suite + Art of War + Iron Orders + Reward/Punish + Holy Seal + T4 Sanctuary Aura + Redemption/Blessing/Sanctify.
this.pale_crusader_high_priest <- ::inherit("scripts/entity/tactical/human", {
    m = {},
    function create()
    {
        this.m.Type = ::Const.EntityType.PaleCrusaderHighPriest;
        this.m.BloodType = ::Const.BloodType.Red;
        this.m.XP = ::Const.Tactical.Actor.PaleCrusaderHighPriest.XP;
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
        b.setValues(::Const.Tactical.Actor.PaleCrusaderHighPriest);
        b.TargetAttractionMult = 3.0;
        this.m.ActionPoints = b.ActionPoints;
        this.m.Hitpoints = b.Hitpoints;
        this.m.CurrentProperties = clone b;
        this.setAppearance();
        this.getSprite("socket").setBrush("bust_base_pale_crusader");

        this.m.Skills.add(::new("scripts/skills/racial/pale_crusader_bane_undead_racial"));
        this.m.Skills.add(::new("scripts/skills/effects/pale_crusader_aura_t4_effect"));
        this.m.Skills.add(::new("scripts/skills/actives/pale_crusader_holy_seal_skill"));

        local bless = ::new("scripts/skills/actives/pale_crusader_blessing_skill");
        bless.m.IsHighPriest = true;
        this.m.Skills.add(bless);

        local sanct = ::new("scripts/skills/actives/pale_crusader_sanctify_skill");
        sanct.m.IsHighPriest = true;
        this.m.Skills.add(sanct);

        this.m.Skills.add(::new("scripts/skills/actives/pale_crusader_redemption_skill"));

        // Full Reforged Commander suite + BGP Art of War + Faction-safe Iron Orders & Reward/Punish
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_supporter"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rally_the_troops"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_fortified_mind"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_inspiring_presence"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_command"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_shield_sergeant"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_hold_steady"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_onslaught"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_blitzkrieg"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_bgp_art_of_war"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_pale_crusader_iron_orders"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_pale_crusader_reward_punish"));

        // Self-defense perks
        this.m.Skills.add(::new("scripts/skills/perks/perk_nimble"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_steel_brow"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_vigilant"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_poise"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_second_wind"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_exude_confidence"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rotation"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_footwork"));
    }

    function assignRandomEquipment()
    {
        local mh = this.m.Items.getItemAtSlot(::Const.ItemSlot.Mainhand);
        if (mh == null)
        {
            mh = ::new("scripts/items/weapons/pale_crusader_high_censer_staff");
            this.m.Items.equip(mh);
        }
        ::Reforged.Skills.addPerkGroupOfWeapon(this, mh, 7);

        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
            this.m.Items.equip(::new("scripts/items/armor/pale_crusader_cardinal_plate"));
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
            this.m.Items.equip(::new("scripts/items/helmets/pale_crusader_cardinal_crown"));
    }

    function makeMiniboss()
    {
        if (!this.actor.makeMiniboss())
            return false;
        this.getSprite("miniboss").setBrush("bust_miniboss");

        local namedPool = [
            "weapons/named/named_pale_crusader_censer_staff",
            "armor/named/named_pale_crusader_cardinal_plate",
            "helmets/named/named_pale_crusader_cardinal_crown"
        ];
        this.m.Items.equip(::new("scripts/items/" + namedPool[::Math.rand(0, namedPool.len() - 1)]));
        if (::Math.rand(1, 100) <= 55)
            this.m.Items.equip(::new("scripts/items/" + namedPool[::Math.rand(0, namedPool.len() - 1)]));

        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_second_wind"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_underdog"));
        local aura = this.m.Skills.getSkillByID("effects.pale_crusader_aura_t4");
        if (aura != null)
            aura.m.Radius = 7;
        local sanct = this.m.Skills.getSkillByID("actives.pale_crusader_sanctify");
        if (sanct != null)
            sanct.m.ExtraDamageMult = 1.15;
        return true;
    }
});
