// Weapon coating buff from Wyvern Venom Paste: next 4 HP-damaging weapon hits inflict pale_wyvern_poison_effect
this.pale_wyvern_venom_coating_effect <- ::inherit("scripts/skills/skill", {
    m = {
        AttacksLeft = 4
    },

    function create()
    {
        this.m.ID = "effects.pale_wyvern_venom_coating";
        this.m.Name = "涂抹飞龙剧毒";
        this.m.Description = "武器刃口与箭簇上涂满了粘稠腥苦的飞龙剧毒涂膏，下几次造成生命值伤害的攻击将令目标中剧毒。";
        this.m.Icon = "skills/pale_wyvern_poison.png";
        this.m.IconDisabled = "skills/pale_wyvern_poison.png";
        this.m.IconMini = "status_effect_54_mini";
        this.m.Overlay = "status_effect_54";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = true;
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/special.png", text = "接下来 " + ::MSU.Text.colorPositive("" + this.m.AttacksLeft) + " 次造成生命值伤害的武器命中将施加【双足飞龙剧毒】（每回合 " + ::MSU.Text.colorDamage("10") + " 点毒伤，持续 3 回合，主动值 " + ::MSU.Text.colorNegative("−10") + "）" }
        ];
    }

    function resetCharges()
    {
        this.m.AttacksLeft = 4;
    }

    function onTargetHit( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
    {
        if (this.m.AttacksLeft <= 0)
            return;
        if (_skill == null || !_skill.isAttack())
            return;
        local item = _skill.getItem();
        if (item == null || ::MSU.isNull(item))
            return;
        if (typeof item == "instance")
            item = item.get();
        if (item == null || !item.isItemType(::Const.Items.ItemType.Weapon))
            return;
        if (_damageInflictedHitpoints < ::Const.Combat.MinDamageToApplyBleeding)
            return;
        if (_targetEntity == null || ::MSU.isNull(_targetEntity))
            return;

        this.m.AttacksLeft -= 1;

        if (_targetEntity.isAlive() && !_targetEntity.isDying() && !_targetEntity.getCurrentProperties().IsImmuneToPoison)
        {
            _targetEntity.getSkills().add(::new("scripts/skills/effects/pale_wyvern_poison_effect"));
        }

        if (this.m.AttacksLeft <= 0)
        {
            this.removeSelf();
        }
    }
});
