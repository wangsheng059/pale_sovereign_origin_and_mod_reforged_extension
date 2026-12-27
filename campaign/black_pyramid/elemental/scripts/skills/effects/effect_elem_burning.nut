// ============================================================
// Elemental Reforged — Burning (Fire DoT)
// ============================================================

this.effect_elem_burning <- ::inherit("scripts/skills/skill", {
    m = { Count = 1, TurnsLeft = 3 },

    function create()
    {
        this.m.ID          = "effects.elem_burning";
        this.m.Name        = ::Elemental.L("Burning", "Горение", "燃烧");
        this.m.KilledString = ::Elemental.L("burned alive", "сгорел заживо", "被活活烧死");
        this.m.Icon        = "skills/status_effect_116.png";
        this.m.IconMini    = "status_effect_116_mini";
        this.m.Type        = this.Const.SkillType.StatusEffect;
        this.m.Order       = this.Const.SkillOrder.Perk;   // SkillOrder.StatusEffect в игре нет (как у ванильных эффектов)
        this.m.IsRemovedAfterBattle = true;
        this.m.IsActive    = false;
        this.m.IsStacking  = false;
    }

    function getName()
    {
        return ::Elemental.L("Burning", "Горение", "燃烧") + " (x" + this.m.Count + ")";
    }

    function getDescription()
    {
        local actor  = this.getContainer() != null ? this.getContainer().getActor() : null;
        local dmgPer = 5;
        if (actor != null)
            dmgPer = this.m.Count * (5 + this.Math.floor(actor.getHitpointsMax() * 0.01));

        local ret = ::Elemental.L(
            "The target is engulfed in flame. At the start of each turn, suffers [color=#D14116]" + dmgPer
            + "[/color] fire damage (5 + 1% of max HP per stack) and [color=" + this.Const.UI.Color.NegativeValue + "]-30%[/color] reduced healing. "
            + "Duration: [color=#D14116]" + this.m.TurnsLeft + "[/color] turns, refreshed by fire hits. Max 9 stacks.",

            "Цель охвачена пламенем. В начале каждого хода получает [color=#D14116]" + dmgPer
            + "[/color] урона огнём (5 + 1% макс. здоровья за стак) и на [color=" + this.Const.UI.Color.NegativeValue + "]-30%[/color] меньше исцеляется. "
            + "Длительность: [color=#D14116]" + this.m.TurnsLeft + "[/color] хода, обновляется попаданиями огнём. Максимум 9 стаков.",
            "目标被火焰吞没。每个回合开始时，受到 [color=#D14116]" + dmgPer
            + "[/color] 点火焰伤害（每层 5 + 最大生命值的1%），并且治疗效果 [color=" + this.Const.UI.Color.NegativeValue + "]-30%[/color]。"
            + "持续时间：[color=#D14116]" + this.m.TurnsLeft + "[/color] 回合，被火焰命中时刷新。最多9层。");

        ret += ::Elemental.Charge.effectSourceText("Fire");
        return ret;
    }

    function onUpdate( _properties )
    {
        // NOTE: HealingReceivedMult doesn't exist in vanilla BB props.
        // Actual heal reduction requires a setHitpoints hook (Phase 5+).
    }

    function applyDamage()
    {
        if (this.getContainer() == null) return;
        local actor = this.getContainer().getActor();
        if (actor == null || !actor.isAlive() || actor.isDying()) return;

        local dmg = this.m.Count * (5 + this.Math.floor(actor.getHitpointsMax() * 0.01));
        this.Tactical.EventLog.log(
            this.Const.UI.getColorizedEntityName(actor)
            + ::Elemental.L(
                " takes [color=#D14116]" + dmg + "[/color] damage from Burning",
                "受到[color=#D14116]" + dmg + "[/color]点燃烧伤害")
        );
        // Лорхранитель / Девять жизней спасают от смерти от Горения
        local hpBefore = actor.getHitpoints();
        if ("BP_applyDirectHPDamage" in ::getroottable())
            ::BP_applyDirectHPDamage(actor, dmg, null, null, null, true);
        else
            actor.setHitpoints(this.Math.max(0, hpBefore - dmg));
        // выжил чудом: как ваниль снимает DoT, Горение тоже гаснет
        if (actor.getHitpoints() > 0 && hpBefore - dmg <= 0) { actor.setDirty(true); this.removeSelf(); return; }

        if (actor.getHitpoints() <= 0)
        {
            if (!actor.isHiddenToPlayer() && this.m.KilledString != "")
                this.Tactical.EventLog.logEx(
                    this.Const.UI.getColorizedEntityName(actor) + " " + this.m.KilledString
                );
            actor.kill(null, null, this.Const.FatalityType.None, true);
            return;
        }
        actor.setDirty(true);

        this.m.TurnsLeft--;
        if (this.m.TurnsLeft <= 0) this.removeSelf();
    }

    function onTurnStart()
    {
        this.Time.scheduleEvent(this.TimeUnit.Virtual, 200,
            function(_e) { if (_e != null) _e.applyDamage(); }.bindenv(this),
            this
        );
    }

    function refresh()   { this.m.TurnsLeft = 3; }

    function addStack()
    {
        this.m.Count = this.Math.min(9, this.m.Count + 1);
        this.refresh();
    }

    function onDeath( ... ) { this.removeSelf(); }
});
