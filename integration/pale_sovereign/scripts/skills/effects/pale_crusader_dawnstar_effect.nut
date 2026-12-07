// Effect granted by legendary 2H sword "净世晨星": +10 Fatigue recovery & morale boost on kill.
this.pale_crusader_dawnstar_effect <- ::inherit("scripts/skills/skill", {
    m = {},
    function create()
    {
        this.m.ID = "effects.pale_crusader_dawnstar";
        this.m.Name = "晨星破晓";
        this.m.Description = "每次斩杀敌人立即恢复 10 点疲劳值并提振士气。";
        this.m.Icon = "skills/pale_crusader_holy_smite.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsHidden = true;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = false;
        this.m.IsSerialized = false;
    }

    function onTargetKilled( _targetEntity, _skill )
    {
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || !actor.isAlive())
            return;
        actor.setFatigue(::Math.max(0, actor.getFatigue() - 10));
        if (actor.getMoraleState() != ::Const.MoraleState.Ignore)
            actor.checkMorale(1, 10);
        actor.setDirty(true);
    }
});
