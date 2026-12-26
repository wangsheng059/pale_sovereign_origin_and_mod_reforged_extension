// Exhaustion Forced Landing debuff (-2 AP on the forced-landing turn and -2 AP on the next turn, non-stacking).
this.pale_forced_landing_effect <- ::inherit("scripts/skills/skill", {
    m = {
        ActiveUntilRound = 0,
        ImmediateDeductRound = -1
    },

    function create()
    {
        this.m.ID = "effects.pale_forced_landing";
        this.m.Name = "失力迫降";
        this.m.Description = "坐骑疲劳值耗尽被迫降落，落地时阵脚不稳，本回合与下回合行动受限。";
        this.m.Icon = "skills/pale_forced_landing.png";
        this.m.IconDisabled = "skills/pale_forced_landing.png";
        this.m.IconMini = "pale_forced_landing_mini";
        this.m.Overlay = "pale_forced_landing";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsSerialized = false;
        this.m.IsRemovedAfterBattle = true;
    }

    function getActorSafe()
    {
        local container = this.getContainer();
        if (container == null || ::MSU.isNull(container))
            return null;
        local actor = container.getActor();
        if (actor == null || ::MSU.isNull(actor))
            return null;
        return actor instanceof ::WeakTableRef ? actor.get() : actor;
    }

    function applyPenaltyNow()
    {
        local round = ("Time" in ::getroottable() && ::Time != null) ? ::Time.getRound() : 1;
        this.m.ActiveUntilRound = round + 1;
        local actor = this.getActorSafe();
        if (actor != null && this.m.ImmediateDeductRound != round)
        {
            this.m.ImmediateDeductRound = round;
            actor.setActionPoints(::Math.max(0, actor.getActionPoints() - 2));
        }
    }

    function onAdded()
    {
        this.applyPenaltyNow();
    }

    function onRefresh()
    {
        this.applyPenaltyNow();
    }

    function onUpdate( _properties )
    {
        local round = ("Time" in ::getroottable() && ::Time != null) ? ::Time.getRound() : 1;
        if (round <= this.m.ActiveUntilRound)
            _properties.ActionPoints = ::Math.max(0, _properties.ActionPoints - 2);
    }

    function onTurnEnd()
    {
        local round = ("Time" in ::getroottable() && ::Time != null) ? ::Time.getRound() : 1;
        if (round >= this.m.ActiveUntilRound)
            this.removeSelf();
    }

    function getTurnsRemaining()
    {
        local round = ("Time" in ::getroottable() && ::Time != null) ? ::Time.getRound() : 1;
        return ::Math.max(1, this.m.ActiveUntilRound - round + 1);
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip();
        ret.push({
            id = 10,
            type = "text",
            icon = "ui/icons/action_points.png",
            text = ::MSU.Text.colorNegative("−2") + " 行动点（剩余 [b]" + this.getTurnsRemaining() + "[/b] 回合）"
        });
        return ret;
    }
});
