// 1-round Undying Frenzy for Crusader T4 Paladin Exemplar & Boss Grandmaster (strictly 1 turn).
this.pale_crusader_undying_frenzy_effect <- ::inherit("scripts/skills/skill", {
    m = {
        TurnsLeft = 1,
        OldIsAbleToDie = true
    },
    function create()
    {
        this.m.ID = "effects.pale_crusader_undying_frenzy";
        this.m.Name = "圣教不灭狂热";
        this.m.Description = "圣火在残破躯壳内做最后一轮燃烧：持续 1 回合内免疫生命伤害、不受伤势影响且无法被杀死。";
        this.m.Icon = "skills/pale_crusader_undying_frenzy.png";
        this.m.IconMini = "pale_unbreakable_mini";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.Order = ::Const.SkillOrder.Perk;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = true;
        this.m.IsSerialized = false;
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title", text = this.getName() + "（持续 1 回合）" },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/health.png", text = "1 回合内不受任何生命值伤害且不会阵亡" }
        ];
    }

    function onAdded()
    {
        this.m.TurnsLeft = 1;
        local actor = this.getContainer().getActor();
        try
        {
            this.m.OldIsAbleToDie = actor.m.IsAbleToDie;
            actor.m.IsAbleToDie = false;
        }
        catch (e) {}
    }

    function onRemoved()
    {
        try
        {
            this.getContainer().getActor().m.IsAbleToDie = this.m.OldIsAbleToDie;
        }
        catch (e) {}
    }

    function onUpdate( _properties )
    {
        _properties.IsAffectedByInjuries = false;
        _properties.IsAffectedByFreshInjuries = false;
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        _properties.DamageReceivedRegularMult *= 0.0;
        _properties.DamageReceivedDirectMult *= 0.0;
    }

    function onTurnEnd()
    {
        if (--this.m.TurnsLeft <= 0)
            this.removeSelf();
    }
});
