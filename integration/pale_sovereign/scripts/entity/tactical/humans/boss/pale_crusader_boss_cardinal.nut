// HQ Boss 2: Cardinal Sebastian (红衣主教 · 塞巴斯蒂安)
// Wields full Legendary 3-piece set: Radiant Scepter + Cardinal Flame-Gilded Vestment + Supreme Tiara; full-battlefield T4 Sanctuary Aura, full Commander suite + Art of War + Holy Seal, immune to capture.
this.pale_crusader_boss_cardinal <- ::inherit("scripts/entity/tactical/human", {
    m = {},
    function create()
    {
        this.m.Type = ::Const.EntityType.PaleCrusaderBossCardinal;
        this.m.BloodType = ::Const.BloodType.Red;
        this.m.XP = ::Const.Tactical.Actor.PaleCrusaderBossCardinal.XP;
        this.m.Name = "红衣主教 · 塞巴斯蒂安";
        this.m.IsGeneratingKillName = false;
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
        b.setValues(::Const.Tactical.Actor.PaleCrusaderBossCardinal);
        b.TargetAttractionMult = 3.0;
        b.IsImmuneToDisarm = true;
        this.m.ActionPoints = b.ActionPoints;
        this.m.Hitpoints = b.Hitpoints;
        this.m.CurrentProperties = clone b;
        this.setAppearance();
        this.getSprite("socket").setBrush("bust_base_pale_crusader");
        this.getSprite("miniboss").setBrush("bust_miniboss");
        this.m.IsMiniboss = true;
        this.getFlags().set("PaleCrusaderBoss", true);

        this.m.Skills.add(::new("scripts/skills/racial/pale_crusader_bane_undead_racial"));
        local aura = ::new("scripts/skills/effects/pale_crusader_aura_t4_effect");
        aura.m.Radius = 99; // Full-battlefield Sanctuary Aura!
        this.m.Skills.add(aura);

        this.m.Skills.add(::new("scripts/skills/actives/pale_crusader_holy_seal_skill"));

        local bless = ::new("scripts/skills/actives/pale_crusader_blessing_skill");
        bless.m.IsHighPriest = true;
        this.m.Skills.add(bless);

        local sanct = ::new("scripts/skills/actives/pale_crusader_sanctify_skill");
        sanct.m.IsHighPriest = true;
        sanct.m.ExtraDamageMult = 1.25;
        this.m.Skills.add(sanct);

        local mercy=::new("scripts/skills/actives/pale_crusader_redemption_skill");
        mercy.m.MaxUses=3;
        mercy.m.UsesLeft=3;
        this.m.Skills.add(mercy);

        // Full Commander suite + Art of War + Faction-safe Iron Orders & Reward/Punish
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
        this.m.Skills.add(::new("scripts/skills/perks/perk_hold_out"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_underdog"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_vigilant"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_poise"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_second_wind"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_exude_confidence"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rotation"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_footwork"));
    }

    function assignRandomEquipment()
    {
        local scepter = ::new("scripts/items/weapons/legendary/pale_crusader_radiant_scepter");
        scepter.m.IsDroppedAsLoot = false;
        this.m.Items.equip(scepter);
        ::Reforged.Skills.addPerkGroupOfWeapon(this, scepter, 7);

        local vest = ::new("scripts/items/armor/legendary/pale_crusader_cardinal_vestment");
        vest.m.IsDroppedAsLoot = false;
        this.m.Items.equip(vest);

        local tiara = ::new("scripts/items/helmets/legendary/pale_crusader_cardinal_tiara");
        tiara.m.IsDroppedAsLoot = false;
        this.m.Items.equip(tiara);
    }

    function makeMiniboss()
    {
        return false;
    }
});
