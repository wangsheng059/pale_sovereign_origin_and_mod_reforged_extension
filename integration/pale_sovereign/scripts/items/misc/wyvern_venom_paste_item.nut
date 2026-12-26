// Taxidermist Consumable #10: (in-battle weapon coating: 4 hits x 10 dmg x 3T poison + -10 Initiative)
this.wyvern_venom_paste_item <- ::inherit("scripts/items/item", {
    m = {},

    function create()
    {
        this.item.create();
        this.m.ID = "misc.wyvern_venom_paste";
        this.m.Name = "飞龙剧毒涂膏";
        this.m.Description = "将飞龙毒腺与灰烬黑羽文火熬炼收膏装罐而成的剧毒油膏。战斗中涂抹于兵刃或箭矢之上，不仅能持续蚀烂血肉，更能麻痹猎物的神经反应。";
        this.m.Icon = "consumables/wyvern_venom_paste.png";
        this.m.SlotType = ::Const.ItemSlot.Bag;
        this.m.ItemType = ::Const.Items.ItemType.Misc | ::Const.Items.ItemType.Tool;
        this.m.IsAllowedInBag = true;
        this.m.IsDroppedAsLoot = true;
        this.m.Value = 850;
    }

    function getTooltip()
    {
        local result = [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 66, type = "text", text = this.getValueString() },
            { id = 3, type = "image", image = this.getIcon() },
            { id = 10, type = "text", icon = "ui/icons/special.png", text = "放入背包后可在战斗中涂抹武器：接下来 " + ::MSU.Text.colorPositive("4") + " 次造成生命值伤害的武器命中施加【双足飞龙剧毒】（每回合 " + ::MSU.Text.colorDamage("10") + " 点毒伤，持续 3 回合，主动值 " + ::MSU.Text.colorNegative("−10") + "）" },
            { id = 11, type = "text", icon = "ui/icons/action_points.png", text = "第一轮涂抹不消耗行动点数，之后消耗 3 行动点数" }
        ];
        return result;
    }

    function playInventorySound( _eventType )
    {
        ::Sound.play("sounds/bottle_01.wav", ::Const.Sound.Volume.Inventory);
    }

    function onPutIntoBag()
    {
        this.onEquip();
    }

    function onEquip()
    {
        this.item.onEquip();
        local skill = ::new("scripts/skills/actives/coat_with_wyvern_venom_skill");
        skill.setItem(this);
        this.addSkill(skill);
    }
});
