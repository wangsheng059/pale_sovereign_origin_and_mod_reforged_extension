// T4+ Witch Hunter Champion (猎巫人冠军): always holds Heavy Crossbow + 0-AP "诉罪" (-20/-20) + "圣银穿心" + One Strike + Marksmanship.
this.pale_crusader_witch_hunter_champion <- ::inherit("scripts/entity/tactical/human", {
    m = {},
    function create()
    {
        this.m.Type = ::Const.EntityType.PaleCrusaderWitchHunterChamp;
        this.m.BloodType = ::Const.BloodType.Red;
        this.m.XP = ::Const.Tactical.Actor.PaleCrusaderWitchHunterChamp.XP;
        this.human.create();
        this.m.Faces = ::Const.Faces.AllMale;
        this.m.Hairs = ::Const.Hair.CommonMale;
        this.m.HairColors = ::Const.HairColors.Old;
        this.m.Beards = ::Const.Beards.Tidy;
        this.m.AIAgent = ::new("scripts/ai/tactical/agents/pale_crusader_witchhunter_agent");
        this.m.AIAgent.setActor(this);
    }

    function onInit()
    {
        this.human.onInit();
        local b = this.m.BaseProperties;
        b.setValues(::Const.Tactical.Actor.PaleCrusaderWitchHunterChamp);
        b.Vision = 8; // +1 from Inquisitor Hat = 9 total Vision
        this.m.ActionPoints = b.ActionPoints;
        this.m.Hitpoints = b.Hitpoints;
        this.m.CurrentProperties = clone b;
        this.setAppearance();
        this.getSprite("socket").setBrush("bust_base_pale_crusader");

        this.m.Skills.add(::new("scripts/skills/traits/pale_crusader_heretic_bane_trait"));
        this.m.Skills.add(::new("scripts/skills/actives/pale_crusader_indictment_skill"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_bgp_one_strike"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_bgp_crowd_favorite"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_mastery_crossbow"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_steady_brace"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_iron_sights"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_marksmanship"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_through_the_ranks"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_bullseye"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_entrenched"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_nailed_it"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_overwhelm"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_head_hunter"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_crippling_strikes"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_quick_hands"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_footwork"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_nimble"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_steel_brow"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_decisive"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_second_wind"));

        // Idempotent champion promotion (prevents double racial.champion if zbigmap054 also calls makeMiniboss).
        if (!this.m.IsMiniboss)
            this.makeMiniboss();
    }

    function assignRandomEquipment()
    {
        local mh = this.m.Items.getItemAtSlot(::Const.ItemSlot.Mainhand);
        if (mh == null)
        {
            mh = ::new("scripts/items/weapons/pale_crusader_inquisitor_crossbow");
            this.m.Items.equip(mh);
        }
        ::Reforged.Skills.addPerkGroupOfWeapon(this, mh, 7);

        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Ammo))
            this.m.Items.equip(::new("scripts/items/ammo/quiver_of_bolts"));
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
            this.m.Items.equip(::new("scripts/items/armor/pale_crusader_inquisitor_coat"));
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
            this.m.Items.equip(::new("scripts/items/helmets/pale_crusader_inquisitor_hat"));

        this.m.Items.addToBag(::new(::Math.rand(0, 1) == 0 ? "scripts/items/weapons/rondel_dagger" : "scripts/items/weapons/pale_crusader_sword"));
    }

    function makeMiniboss()
    {
        if (this.m.IsMiniboss || this.m.Skills.hasSkill("racial.champion"))
            return false;
        if (!this.actor.makeMiniboss())
            return false;
        this.getSprite("miniboss").setBrush("bust_miniboss");

        local r = ::Math.rand(1, 100);
        if (r <= 60)
            this.m.Items.equip(::new("scripts/items/weapons/named/named_pale_crusader_inquisitor_crossbow"));
        else if (r <= 80)
            this.m.Items.equip(::new("scripts/items/armor/named/named_pale_crusader_inquisitor_coat"));
        else
            this.m.Items.equip(::new("scripts/items/helmets/named/named_pale_crusader_inquisitor_hat"));
        return true;
    }
});
