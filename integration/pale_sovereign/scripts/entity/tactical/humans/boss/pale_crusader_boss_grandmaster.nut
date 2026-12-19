// HQ Boss 1: Grandmaster Valerian (圣廷大团长 · 瓦勒里安)
// Wields full Legendary 3-piece set: Dawnstar Sword + Eternal Plate + Eternal Seraph Helm; 1-round Undying Saint, Vengeance (8), Wrath (5), Sword Saint, Devastating Blow, immune to capture.
this.pale_crusader_boss_grandmaster <- ::inherit("scripts/entity/tactical/human", {
    m = {},
    function create()
    {
        this.m.Type = ::Const.EntityType.PaleCrusaderBossGrandmaster;
        this.m.BloodType = ::Const.BloodType.Red;
        this.m.XP = ::Const.Tactical.Actor.PaleCrusaderBossGrandmaster.XP;
        this.m.Name = "圣廷大团长 · 瓦勒里安";
        this.m.IsGeneratingKillName = false;
        this.human.create();
        this.m.Faces = ::Const.Faces.AllMale;
        this.m.Hairs = ::Const.Hair.CommonMale;
        this.m.HairColors = ::Const.HairColors.Old;
        this.m.Beards = ::Const.Beards.Tidy;
        this.m.AIAgent = ::new("scripts/ai/tactical/agents/pale_crusader_paladin_agent");
        this.m.AIAgent.setActor(this);
    }

    function onInit()
    {
        this.human.onInit();
        local b = this.m.BaseProperties;
        b.setValues(::Const.Tactical.Actor.PaleCrusaderBossGrandmaster);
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
        this.m.Skills.add(::new("scripts/skills/traits/pale_crusader_ward_full_trait"));

        local wrath = ::new("scripts/skills/effects/pale_crusader_wrath_effect");
        wrath.m.MaxStacks = 5;
        wrath.m.ArmorDmgPerStack = 0.10;
        wrath.m.InitPerStack = 5;
        this.m.Skills.add(wrath);

        local veng = ::new("scripts/skills/effects/pale_crusader_vengeance_effect");
        veng.m.MaxStacks = 8;
        this.m.Skills.add(veng);

        this.m.Skills.add(::new("scripts/skills/actives/pale_crusader_holy_smite_skill"));
        this.m.Skills.add(::new("scripts/skills/actives/pale_crusader_inspiration_skill"));

        this.m.Skills.add(::new("scripts/skills/perks/perk_bgp_iron_juggernaut"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_pale_crusader_undying_saint")); // Strictly 1-round frenzy!
        this.m.Skills.add(::new("scripts/skills/perks/perk_bgp_arena_veteran"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_bgp_sword_saint"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_bgp_armor_breaker"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_bgp_devastating_blow"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_battle_forged"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_man_of_steel"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_bulwark"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_rebuke"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_retribution"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_vanquisher"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_unstoppable"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_formidable_approach"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_battle_fervor"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_decisive"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_killing_frenzy"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_steel_brow"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_hold_out"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rotation"));
    }

    function assignRandomEquipment()
    {
        // Pristine copies of all 9 guaranteed HQ legendaries (3 full Boss 3-piece sets) are awarded in pale_crusader_hq_location.onDropLootForPlayer
        // so worn copies set IsDroppedAsLoot = false to avoid duplicate drops under BGP_ForceEnemyLoot.
        local sword = ::new("scripts/items/weapons/legendary/pale_crusader_dawnstar_sword");
        sword.m.IsDroppedAsLoot = false;
        this.m.Items.equip(sword);
        ::Reforged.Skills.addPerkGroupOfWeapon(this, sword, 7);

        local plate = ::new("scripts/items/armor/legendary/pale_crusader_eternal_plate");
        plate.m.IsDroppedAsLoot = false;
        this.m.Items.equip(plate);

        local helm = ::new("scripts/items/helmets/legendary/pale_crusader_eternal_helm");
        helm.m.IsDroppedAsLoot = false;
        this.m.Items.equip(helm);
    }

    function makeMiniboss()
    {
        return false;
    }
});
