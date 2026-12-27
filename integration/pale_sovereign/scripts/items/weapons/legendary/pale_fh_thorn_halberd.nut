this.pale_fh_thorn_halberd <- ::inherit("scripts/items/weapons/greenskins/goblin_pike", {
    m = { FH_Protected = false, NoSoulInheritClone = false },
    function create()
    {
        this.goblin_pike.create();
        this.m.ID = "weapon.pale_fh_thorn_halberd";
        this.m.Name = "王庭毒棘长戟";
        this.m.Description = "两格长柄。对已中毒者命中 +8，造成生命伤害时施加普通蛛毒。";
        this.m.ItemType = this.m.ItemType | ::Const.Items.ItemType.Named | ::Const.Items.ItemType.Legendary;
        this.m.IconLarge = "pale/pale_fh_thorn_halberd_140.png";
        this.m.Icon = "pale/pale_fh_thorn_halberd_70.png";
        this.m.ArmamentIcon = "icon_pale_fh_thorn_halberd";
        this.m.Value = 15000;
        this.m.ConditionMax = 100.0;
        this.m.Condition = this.m.ConditionMax;
        this.m.RegularDamage = 60;
        this.m.RegularDamageMax = 82;
        this.m.ArmorDamageMult = 1.05;
        this.m.DirectDamageMult = 0.32;
        this.m.StaminaModifier = -8;
    }
    function onEquip()
    {
        this.goblin_pike.onEquip();
        local e = ::new("scripts/skills/effects/pale_fh_weapon_effect");
        e.m.Kind = "thorn_halberd";
        this.addSkill(e);
    }
});
