// T3+ Battle Monk (圣战武僧, champion-eligible): Penitent Iron Heart + Graceful Evasion + Ascetic Discipline + Arena Veteran.
this.pale_crusader_battle_monk <- ::inherit("scripts/entity/tactical/human", {
    m = {},
    function create()
    {
        this.m.Type = ::Const.EntityType.PaleCrusaderBattleMonk;
        this.m.BloodType = ::Const.BloodType.Red;
        this.m.XP = ::Const.Tactical.Actor.PaleCrusaderBattleMonk.XP;
        this.human.create();
        this.m.Faces = ::Const.Faces.AllMale;
        this.m.Hairs = ::Const.Hair.CommonMale;
        this.m.HairColors = ::Const.HairColors.All;
        this.m.Beards = ::Const.Beards.Tidy;
        this.m.AIAgent = ::new("scripts/ai/tactical/agents/pale_crusader_monk_agent");
        this.m.AIAgent.setActor(this);
    }

    function onInit()
    {
        this.human.onInit();
        local b = this.m.BaseProperties;
        b.setValues(::Const.Tactical.Actor.PaleCrusaderBattleMonk);
        this.m.ActionPoints = b.ActionPoints;
        this.m.Hitpoints = b.Hitpoints;
        this.m.CurrentProperties = clone b;
        this.setAppearance();
        this.getSprite("socket").setBrush("bust_base_pale_crusader");

        this.m.Skills.add(::new("scripts/skills/traits/pale_crusader_penitent_resolve_trait"));
        this.m.Skills.add(::new("scripts/skills/actives/pale_crusader_cleanse_ally_skill"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_bgp_ascetic_discipline"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_bgp_graceful_evasion"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_bgp_arena_veteran"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_nimble"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_dodge"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_relentless"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_steel_brow"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_fortified_mind"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_vengeful_spite"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_double_strike"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_fresh_and_furious"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_quick_hands"));
    }

    function assignRandomEquipment()
    {
        local mh = this.m.Items.getItemAtSlot(::Const.ItemSlot.Mainhand);
        if (mh == null)
        {
            local wList = [
                "weapons/pale_crusader_flail",
                "weapons/pale_crusader_mace",
                "weapons/pale_crusader_monk_staff"
            ];
            mh = ::new("scripts/items/" + wList[::Math.rand(0, wList.len() - 1)]);
            this.m.Items.equip(mh);
        }
        if (mh != null)
        {
            ::Reforged.Skills.addPerkGroupOfWeapon(this, mh, 7);
            if (mh.isWeaponType(::Const.Items.WeaponType.Flail))
                this.m.Skills.add(::new("scripts/skills/perks/perk_rf_whirling_death"));
            else
                this.m.Skills.add(::new("scripts/skills/perks/perk_rf_concussive_strikes"));
            if (mh.isItemType(::Const.Items.ItemType.OneHanded))
                this.m.Skills.add(::new("scripts/skills/perks/perk_duelist"));
        }

        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
            this.m.Items.equip(::new("scripts/items/armor/pale_crusader_battle_monk_coat"));
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
            this.m.Items.equip(::new("scripts/items/helmets/pale_crusader_battle_monk_cap"));

        if (::Math.rand(1, 100) <= 50)
            this.m.Items.addToBag(::new("scripts/items/tools/holy_water_item"));
    }

    function makeMiniboss()
    {
        if (!this.actor.makeMiniboss())
            return false;
        this.getSprite("miniboss").setBrush("bust_miniboss");

        local namedWeapons = [
            "weapons/named/named_pale_crusader_flail",
            "weapons/named/named_pale_crusader_mace",
            "weapons/named/named_pale_crusader_monk_staff"
        ];
        local namedGear = [
            "armor/named/named_pale_crusader_battle_monk_coat",
            "helmets/named/named_pale_crusader_battle_monk_cap"
        ];
        if (::Math.rand(1, 100) <= 65)
            this.m.Items.equip(::new("scripts/items/" + namedWeapons[::Math.rand(0, namedWeapons.len() - 1)]));
        if (::Math.rand(1, 100) <= 65 || this.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand))
            this.m.Items.equip(::new("scripts/items/" + namedGear[::Math.rand(0, namedGear.len() - 1)]));

        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_unstoppable"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_killing_frenzy"));
        return true;
    }
});
