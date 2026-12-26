// Taxidermist Shield #6: (+16 MDef / +22 RDef, 58 durability, -14 fatigue, reflects 1T 5-dmg poison on melee attackers)
this.wyvern_scale_shield <- ::inherit("scripts/items/shields/shield", {
    m = {},

    function create()
    {
        this.shield.create();
        this.m.ID = "shield.wyvern_scale_shield";
        this.m.Name = "双足飞龙鳞盾";
        this.m.Description = "以厚实的飞龙背鳞蒙面、盾缘镶有毒腺棘刺的圆弧猎盾。近身挥砍它的敌人极易被飞溅的毒刺划伤。";
        this.m.AddGenericSkill = true;
        this.m.ShowOnCharacter = true;
        this.m.Value = 1900;
        this.m.MeleeDefense = 16;
        this.m.RangedDefense = 22;
        this.m.StaminaModifier = -14;
        this.m.Condition = 58;
        this.m.ConditionMax = 58;
        this.m.ReachIgnore = 2;
        this.m.Variant = ::Math.rand(1, 4);
        this.updateVariant();
    }

    function updateVariant()
    {
        local v = this.m.Variant < 10 ? "0" + this.m.Variant : "" + this.m.Variant;
        this.m.Sprite = "shield_wyvern_scale_shield_" + v;
        this.m.SpriteDamaged = "shield_wyvern_scale_shield_" + v + "_damaged";
        this.m.ShieldDecal = "shield_wyvern_scale_shield_" + v + "_destroyed";
        this.m.IconLarge = "shields/inventory_wyvern_scale_shield_" + v + ".png";
        this.m.Icon = "shields/icon_wyvern_scale_shield_" + v + ".png";
    }

    function getTooltip()
    {
        local result = this.shield.getTooltip();
        result.push({
            id = 15,
            type = "text",
            icon = "ui/icons/special.png",
            text = "近战攻击命中持盾者时，攻击者受到 1 回合轻度毒伤（" + ::MSU.Text.colorDamage("5") + " 点）"
        });
        return result;
    }

    function onEquip()
    {
        this.shield.onEquip();
        this.addSkill(::new("scripts/skills/actives/shieldwall"));
        this.addSkill(::new("scripts/skills/actives/knock_back"));
        this.addSkill(::new("scripts/skills/effects/pale_wyvern_shield_thorns_effect"));
    }
});
