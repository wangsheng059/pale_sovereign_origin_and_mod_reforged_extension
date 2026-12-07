// T2+ Penitent Monk (苦修僧侣): Nimble fanatic skirmisher with Flagellate, Ascetic Discipline, and 40% Holy Water.
this.pale_crusader_monk <- ::inherit("scripts/entity/tactical/human", {
    m = {},
    function create()
    {
        this.m.Type = ::Const.EntityType.PaleCrusaderMonk;
        this.m.BloodType = ::Const.BloodType.Red;
        this.m.XP = ::Const.Tactical.Actor.PaleCrusaderMonk.XP;
        this.human.create();
        this.m.Faces = ::Const.Faces.AllMale;
        this.m.Hairs = ::Const.Hair.UntidyMale;
        this.m.HairColors = ::Const.HairColors.All;
        this.m.Beards = ::Const.Beards.Untidy;
        this.m.AIAgent = ::new("scripts/ai/tactical/agents/pale_crusader_monk_agent");
        this.m.AIAgent.setActor(this);
    }

    function onInit()
    {
        this.human.onInit();
        local b = this.m.BaseProperties;
        b.setValues(::Const.Tactical.Actor.PaleCrusaderMonk);
        this.m.ActionPoints = b.ActionPoints;
        this.m.Hitpoints = b.Hitpoints;
        this.m.CurrentProperties = clone b;
        this.setAppearance();
        this.getSprite("socket").setBrush("bust_base_pale_crusader");

        this.m.Skills.add(::new("scripts/skills/traits/pale_crusader_monk_stoic_trait"));
        this.m.Skills.add(::new("scripts/skills/actives/pale_crusader_flagellate_skill"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_bgp_ascetic_discipline"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_nimble"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_dodge"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_survival_instinct"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_rf_wear_them_down"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_fortified_mind"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_pathfinder"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_backstabber"));
        this.m.Skills.add(::new("scripts/skills/perks/perk_quick_hands"));
    }

    function assignRandomEquipment()
    {
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Mainhand))
        {
            local wList = [
                "weapons/pale_crusader_mace",
                "weapons/pale_crusader_monk_staff",
                "weapons/flail",
                "weapons/morning_star"
            ];
            local w = ::new("scripts/items/" + wList[::Math.rand(0, wList.len() - 1)]);
            this.m.Items.equip(w);
            ::Reforged.Skills.addPerkGroupOfWeapon(this, w, 5);
        }
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Body))
            this.m.Items.equip(::new("scripts/items/armor/pale_crusader_monk_robe"));
        if (this.m.Items.hasEmptySlot(::Const.ItemSlot.Head))
            this.m.Items.equip(::new("scripts/items/helmets/pale_crusader_monk_hood"));

        if (::Math.rand(1, 100) <= 40)
            this.m.Items.addToBag(::new("scripts/items/tools/holy_water_item"));
    }
});
