this.pale_fh_gilded_scimitar <- ::inherit("scripts/items/weapons/scimitar", {
    m = { FH_Protected = false, NoSoulInheritClone = false },
    function create()
    {
        this.scimitar.create();
        this.m.ID = "weapon.pale_fh_gilded_scimitar";
        this.m.Name = "鎏金沙海弯刀";
        this.m.Description = "对已中毒或流血者伤害 +15%。沙地或崎岖地形近战命中 +5。每回合首次击杀恢复自身 8 点疲劳值。";
        this.m.ItemType = this.m.ItemType | ::Const.Items.ItemType.Named | ::Const.Items.ItemType.Legendary;
        this.m.IconLarge = "pale/pale_fh_gilded_scimitar_140.png";
        this.m.Icon = "pale/pale_fh_gilded_scimitar_70.png";
        this.m.ArmamentIcon = "icon_pale_fh_gilded_scimitar";
        this.m.Value = 15000;
        this.m.ConditionMax = 100.0;
        this.m.Condition = this.m.ConditionMax;
        this.m.RegularDamage = 55;
        this.m.RegularDamageMax = 68;
        this.m.ArmorDamageMult = 0.95;
        this.m.DirectDamageMult = 0.30;
        this.m.StaminaModifier = -8;
    }
    function onEquip()
    {
        this.scimitar.onEquip();
        local e = ::new("scripts/skills/effects/pale_fh_weapon_effect");
        e.m.Kind = "gilded_scimitar";
        this.addSkill(e);
    }
});
