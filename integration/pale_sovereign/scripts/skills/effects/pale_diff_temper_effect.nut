// Late-game overflow stat tempering effect for non-boss hostile enemies under Pale Sovereign origin.
this.pale_diff_temper_effect <- ::inherit("scripts/skills/skill", {
    m = {
        Tier = 1,
        OverflowRes = 0
    },

    function create()
    {
        this.m.ID = "effects.pale_diff_temper";
        this.m.Name = "苍白宿敌淬炼";
        this.m.Description = "苍白阴影笼罩尘世，久经战阵的荒野与诸邦敌军愈发戒备强悍。";
        this.m.Icon = "skills/pale_doom_mark_status.png";
        this.m.IconDisabled = "skills/pale_doom_mark_status_sw.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsStacking = false;
        this.m.IsSerialized = false;
        this.m.IsRemovedAfterBattle = true;
    }

    function setTier( _tier, _overflowRes = 0 )
    {
        local t = 1;
        try { t = ::Math.max(1, ::Math.min(5, _tier.tointeger())); } catch (e) { t = 1; }
        this.m.Tier = t;
        local ov = 0;
        try { ov = ::Math.max(0, _overflowRes.tointeger()); } catch (e2) { ov = 0; }
        this.m.OverflowRes = ov;
    }

    function getName()
    {
        local numerals = ["", "I", "II", "III", "IV", "V"];
        local idx = ::Math.max(1, ::Math.min(5, this.m.Tier));
        return this.m.Name + " " + numerals[idx];
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip();
        local t = ::Math.max(1, ::Math.min(5, this.m.Tier));
        local hpPct = t * 3;
        ret.push({ id = 10, type = "text", icon = "ui/icons/health.png", text = ::MSU.Text.colorPositive("+" + hpPct + "%") + " 最大生命值" });
        ret.push({ id = 11, type = "text", icon = "ui/icons/melee_skill.png", text = ::MSU.Text.colorPositive("+" + t) + " 近战技能" });
        ret.push({ id = 12, type = "text", icon = "ui/icons/ranged_skill.png", text = ::MSU.Text.colorPositive("+" + t) + " 远程技能" });
        ret.push({ id = 13, type = "text", icon = "ui/icons/melee_defense.png", text = ::MSU.Text.colorPositive("+" + t) + " 近战防御" });
        ret.push({ id = 14, type = "text", icon = "ui/icons/ranged_defense.png", text = ::MSU.Text.colorPositive("+" + t) + " 远程防御" });
        return ret;
    }

    function onAdded()
    {
        local container = this.getContainer();
        if (container == null || ::MSU.isNull(container))
            return;
        local actor = container.getActor();
        if (actor == null || ::MSU.isNull(actor))
            return;
        local pct = 1.0;
        try { pct = actor.getHitpointsPct(); } catch (e) { pct = 1.0; }
        container.update();
        try
        {
            local maxHp = actor.getHitpointsMax();
            local newHp = ::Math.min(maxHp, ::Math.max(1, ::Math.round(maxHp * pct).tointeger()));
            actor.setHitpoints(newHp);
        }
        catch (e2) {}
    }

    function onUpdate( _properties )
    {
        local t = ::Math.max(1, ::Math.min(5, this.m.Tier));
        _properties.HitpointsMult *= (1.0 + t * 0.03);
        _properties.MeleeSkill += t;
        _properties.RangedSkill += t;
        _properties.MeleeDefense += t;
        _properties.RangedDefense += t;
    }
});
