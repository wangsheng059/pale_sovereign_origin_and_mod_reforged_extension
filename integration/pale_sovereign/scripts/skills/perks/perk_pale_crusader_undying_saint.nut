// Crusader-exclusive 1-round Undying Saint (leaves player's 2-round perk.bgp_undying_saint untouched).
this.perk_pale_crusader_undying_saint <- ::inherit("scripts/skills/skill", {
    m = {
        BraveryToReduction = 0.001,
        MaxReduction = 0.20,
        IsSpent = false
    },
    function create()
    {
        this.m.ID = "perk.pale_crusader_undying_saint";
        this.m.Name = "圣教不灭圣徒";
        this.m.Description = "坚定的净世信仰将决心化作护体圣辉（所受总伤害减免当前决心 × 0.1%，上限 20%）；首次遭受致命重创时锁住最后一口气，进入持续 1 回合的免死狂热。";
        this.m.Icon = "ui/perks/perk_pale_crusader_undying_saint.png";
        this.m.Type = ::Const.SkillType.Perk;
        this.m.Order = ::Const.SkillOrder.Perk;
    }

    function getTooltip()
    {
        local pct = ::Math.round(this.getReduction() * 1000) / 10.0;
        return [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/special.png", text = "当前所受总伤害减免 [color=" + ::Const.UI.Color.PositiveValue + "]−" + pct + "%[/color]（当前决心 × 0.1%，上限 20%）" },
            { id = 11, type = "text", icon = "ui/icons/health.png", text = this.m.IsSpent ? ::MSU.Text.colorNegative("本场免死狂热已触发") : "首次致命伤保留 1 点生命值并进入持续 1 回合的【圣教不灭狂热】" }
        ];
    }

    function getReduction()
    {
        local bravery = 0;
        try { bravery = this.getContainer().getActor().getCurrentProperties().getBravery(); } catch (e) { bravery = 0; }
        return ::Math.minf(this.m.MaxReduction, ::Math.maxf(0.0, bravery * this.m.BraveryToReduction));
    }

    function onBeforeDamageReceived( _attacker, _skill, _hitInfo, _properties )
    {
        _properties.DamageReceivedTotalMult *= 1.0 - this.getReduction();
    }

    function tryCheatDeath()
    {
        if (this.m.IsSpent)
            return false;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor))
            return false;
        this.m.IsSpent = true;
        actor.setHitpoints(1);
        actor.getSkills().add(::new("scripts/skills/effects/pale_crusader_undying_frenzy_effect"));
        if (!actor.isHiddenToPlayer())
            ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(actor) + " 高呼圣号拒绝倒下，触发 1 回合【不灭狂热】！");
        return true;
    }

    function onCombatStarted()
    {
        this.m.IsSpent = false;
    }

    function onCombatFinished()
    {
        this.skill.onCombatFinished();
        this.m.IsSpent = false;
    }
});
