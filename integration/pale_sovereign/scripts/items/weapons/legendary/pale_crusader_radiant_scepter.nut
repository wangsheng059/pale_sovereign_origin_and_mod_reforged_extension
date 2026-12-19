// Boss 2 Cardinal Sebastian's Legendary Scepter: 圣廷辉耀大权杖 (Guaranteed drop from HQ loot table; worn copy sets IsDroppedAsLoot = false)
this.pale_crusader_radiant_scepter <- ::inherit("scripts/items/weapons/pale_crusader_high_censer_staff", {
    m = {},

    function create()
    {
        this.pale_crusader_high_censer_staff.create();
        this.m.ID = "weapon.pale_crusader_radiant_scepter";
        this.m.Name = "圣廷辉耀大权杖";
        this.m.Description = "红衣主教塞巴斯蒂安所持的圣廷至高权杖，日轮圣体环中永燃不熄的圣焰映照整座净世圣廷，令周遭战阵心神稳固、疲惫尽消。";
        this.m.IconLarge = "pale/pc_radiant_scepter_140.png";
        this.m.Icon = "pale/pc_radiant_scepter_70.png";
        this.m.ArmamentIcon = "icon_pc_radiant_scepter";
        this.m.ItemType = this.m.ItemType | ::Const.Items.ItemType.Named | ::Const.Items.ItemType.Legendary;
        this.m.IsDroppedAsLoot = true;
        this.m.IsIndestructible = true;
        this.m.Value = 15000;
        this.m.Condition = 120.0;
        this.m.ConditionMax = 120.0;
        this.m.RegularDamage = 76;
        this.m.RegularDamageMax = 99;
        this.m.DirectDamageMult = 0.50;
        this.m.ArmorDamageMult = 1.45;
        this.m.PaleBraveryBonus = 18;
        this.m.PaleRDefBonus = 8;
    }

    function onEquip()
    {
        this.pale_crusader_high_censer_staff.onEquip();
        this.addSkill(::new("scripts/skills/effects/pale_crusader_radiant_scepter_effect"));
    }

    function getTooltip()
    {
        local ret = this.polehammer.getTooltip();
        local extra = [
            { icon = "ui/icons/ranged_defense.png", text = "远程防御 [color=" + ::Const.UI.Color.PositiveValue + "]+" + this.m.PaleRDefBonus + "[/color]" },
            { icon = "ui/icons/fatigue.png", text = "每回合开始令自身及周围 [color=" + ::Const.UI.Color.PositiveValue + "]2[/color] 格内友军恢复 [color=" + ::Const.UI.Color.PositiveValue + "]3[/color] 点疲劳值" },
            { icon = "ui/icons/bravery.png", text = "辉耀微光：周围 [color=" + ::Const.UI.Color.PositiveValue + "]4[/color] 格内友军决心 [color=" + ::Const.UI.Color.PositiveValue + "]+6[/color]（不叠加）" }
        ];
        return ::PaleSovereign.appendConsecratedTooltip(this, ret, this.m.PaleBraveryBonus, extra);
    }

    function onPaleDesecrate()
    {
        this.m.PaleBraveryBonus = 0;
    }
});
