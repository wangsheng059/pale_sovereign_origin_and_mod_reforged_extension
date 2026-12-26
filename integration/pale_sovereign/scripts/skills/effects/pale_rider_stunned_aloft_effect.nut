// Rider head-stun aloft: rider is stunned in the saddle without crashing, preserving AP for mount innate skills & active landing.
this.pale_rider_stunned_aloft_effect <- ::inherit("scripts/skills/skill", {
    m = {
        TurnsLeft = 1
    },

    function create()
    {
        this.m.ID = "effects.pale_rider_stunned_aloft";
        this.m.Name = "鞍上震晕";
        this.m.Description = "骑手头部受击在鞍上震晕，无法亲自攻击、移动、等待或借机攻击，但坐骑仍可施放原生技能或主动落地。";
        this.m.Icon = "skills/pale_rider_stunned_aloft.png";
        this.m.IconDisabled = "skills/pale_rider_stunned_aloft.png";
        this.m.IconMini = "pale_rider_stunned_aloft_mini";
        this.m.Overlay = "pale_rider_stunned_aloft";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsSerialized = false;
        this.m.IsRemovedAfterBattle = true;
    }

    function setTurns( _t )
    {
        this.m.TurnsLeft = ::Math.max(1, _t);
    }

    function addTurns( _t )
    {
        this.m.TurnsLeft = ::Math.max(1, this.m.TurnsLeft + _t);
    }

    function getTurns()
    {
        return this.m.TurnsLeft;
    }

    function onUpdate( _properties )
    {
        if ("Flight" in ::PaleSovereign && ::PaleSovereign.Flight.AllowWhitelistedStunSkill)
            return;
        _properties.IsStunned = true;
    }

    function onTurnEnd()
    {
        if (--this.m.TurnsLeft <= 0)
            this.removeSelf();
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip();
        ret.push({ id = 10, type = "text", icon = "ui/icons/special.png", text = ::MSU.Text.colorNegative("骑手震晕") + "：禁止骑手武器/特技、移动、等待与借机攻击（剩余 [b]" + this.m.TurnsLeft + "[/b] 回合）" });
        ret.push({ id = 11, type = "text", icon = "ui/icons/special.png", text = "仍可使用坐骑原生技能或「落地」（落地后立即转为常规击晕并清空行动点）" });
        return ret;
    }
});
