// HQ Boss 3: Chief Witch Hunter Malcolm (首席猎巫人 · 马尔科姆)
// Wields full Legendary 3-piece set: Judgement Crossbow + Judgement Trench-Coat + Hawkeye Judgement Hat; "诉罪" (-22/-22, strictly 2 uses per battle!), Heretic Bane, One Strike, Marksmanship, immune to capture.
this.pale_crusader_boss_chief_witch_hunter <- ::inherit("scripts/entity/tactical/human", {
    m = {},
    function create()
    {
        this.m.Type = ::Const.EntityType.PaleCrusaderBossChiefWitchHunter;
        this.m.BloodType = ::Const.BloodType.Red;
        this.m.XP = ::Const.Tactical.Actor.PaleCrusaderBossChiefWitchHunter.XP;
        this.m.Name = "首席猎巫人 · 马尔科姆";
        this.m.IsGeneratingKillName = false;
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
        b.setValues(::Const.Tactical.Actor.PaleCrusaderBossChiefWitchHunter);
        b.Vision = 9;
        b.IsImmuneToDisarm = true;
        this.m.ActionPoints = b.ActionPoints;
        this.m.Hitpoints = b.Hitpoints;
        this.m.CurrentProperties = clone b;
        this.setAppearance();
        this.getSprite("socket").setBrush("bust_base_pale_crusader");
        this.getSprite("miniboss").setBrush("bust_miniboss");
        this.m.IsMiniboss = true;
        this.getFlags().set("PaleCrusaderBoss", true);

        this.m.Skills.add(::new("scripts/skills/traits/pale_crusader_heretic_bane_trait"));
        local indict = ::new("scripts/skills/actives/pale_crusader_indictment_skill");
        indict.m.MaxUses = 2; // Strictly 2 uses per battle per finalized spec!
        indict.m.UsesLeft = 2;
        indict.m.Penalty = 20;
        this.m.Skills.add(indict);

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
        this.m.Skills.add(::new("scripts/skills/perks/perk_killing_frenzy"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_quick_hands"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_footwork"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_nimble"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_steel_brow"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_decisive"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_second_wind"));
    }

    function assignRandomEquipment()
    {
        // Note: equip Judgement Crossbow after actor already has actives.pale_crusader_indictment so it doesn't duplicate the skill.
        local xbow = ::new("scripts/items/weapons/legendary/pale_crusader_judgement_crossbow");
        xbow.m.IsDroppedAsLoot = false;
        this.m.Items.equip(xbow);
        ::Reforged.Skills.addPerkGroupOfWeapon(this, xbow, 7);

        this.m.Items.equip(::new("scripts/items/ammo/quiver_of_bolts"));

        local coat = ::new("scripts/items/armor/legendary/pale_crusader_judgement_coat");
        coat.m.IsDroppedAsLoot = false;
        this.m.Items.equip(coat);

        local hat = ::new("scripts/items/helmets/legendary/pale_crusader_judgement_hat");
        hat.m.IsDroppedAsLoot = false;
        this.m.Items.equip(hat);

        this.m.Items.addToBag(::new("scripts/items/weapons/pale_crusader_sword"));
    }

    function makeMiniboss()
    {
        return false;
    }
});
