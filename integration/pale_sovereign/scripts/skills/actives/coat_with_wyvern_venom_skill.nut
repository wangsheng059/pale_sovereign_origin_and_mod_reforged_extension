// Active skill granted by Wyvern Venom Paste in bag: (3 AP, 0 AP on Round 1 per Reforged rule)
this.coat_with_wyvern_venom_skill <- ::inherit("scripts/skills/skill", {
    m = {
        Item = null
    },

    function setItem( _i )
    {
        this.m.Item = _i == null ? null : ::MSU.asWeakTableRef(_i);
    }

    function getItem()
    {
        return this.m.Item;
    }

    function create()
    {
        this.m.ID = "actives.coat_with_wyvern_venom";
        this.m.Name = "涂抹飞龙剧毒涂膏";
        this.m.Description = "在武器刃口或弹药上涂抹浓缩的飞龙剧毒涂膏。接下来 4 次造成生命值伤害的武器命中将施加【双足飞龙剧毒】。";
        this.m.Icon = "skills/pale_wyvern_spit.png";
        this.m.IconDisabled = "skills/pale_wyvern_spit_sw.png";
        this.m.Overlay = "active_70";
        this.m.SoundOnUse = [
            "sounds/combat/poison_applied_01.wav",
            "sounds/combat/poison_applied_02.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.Any;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = false;
        this.m.IsStacking = true;
        this.m.IsAttack = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.ActionPointCost = 3;
        this.m.FatigueCost = 5;
        this.m.MinRange = 0;
        this.m.MaxRange = 0;
    }

    function getTooltip()
    {
        local ret = [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 3, type = "text", text = this.getCostString() },
            { id = 7, type = "text", icon = "ui/icons/special.png", text = "接下来 " + ::MSU.Text.colorPositive("4") + " 次造成不低于 " + ::Const.Combat.MinDamageToApplyBleeding + " 点生命值伤害的武器命中施加【双足飞龙剧毒】（每回合 " + ::MSU.Text.colorDamage("10") + " 点毒伤，持续 3 回合，主动值 " + ::MSU.Text.colorNegative("−10") + "）" }
        ];
        return ret;
    }

    function onAfterUpdate( _properties )
    {
        this.m.ActionPointCost = (::Tactical.isActive() && ::Time.getRound() == 1) ? 0 : 3;
    }

    function isUsable()
    {
        if (!this.skill.isUsable())
            return false;
        local actor = this.getContainer().getActor();
        local weapon = actor.getMainhandItem();
        if (weapon == null)
            return false;
        return true;
    }

    function onUse( _user, _targetTile )
    {
        local existing = _user.getSkills().getSkillByID("effects.pale_wyvern_venom_coating");
        if (existing != null && !existing.isGarbage())
        {
            existing.resetCharges();
        }
        else
        {
            _user.getSkills().add(::new("scripts/skills/effects/pale_wyvern_venom_coating_effect"));
        }

        if (!_user.isHiddenToPlayer())
        {
            ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_user) + " 在武器上涂抹了飞龙剧毒涂膏");
        }

        local item = this.m.Item;
        if (item != null && !::MSU.isNull(item))
        {
            if (typeof item == "instance")
                item = item.get();
            if (item != null && item.getContainer() != null)
            {
                item.removeSelf();
            }
        }
        return true;
    }
});
