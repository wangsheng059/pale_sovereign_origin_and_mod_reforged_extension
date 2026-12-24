// Recoil from Battle Monk adjacent melee dodge: -5 MeleeSkill until next attack or turn end.
this.pale_crusader_recoil_daze_effect <- ::inherit("scripts/skills/skill", {
    m = {
        // The missed skill that caused this. The attacker is told of that same miss right afterwards.
        CausedBy = null
    },
    function create()
    {
        this.m.ID = "effects.pale_crusader_recoil_daze";
        this.m.Name = "圣戒反震";
        this.m.Description = "攻击被圣战武僧贴身卸力反震，手腕发麻，下一次出招准头受损。";
        this.m.Icon = "skills/status_effect_87.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = true;
        this.m.IsSerialized = false;
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/melee_skill.png", text = "下一次攻击前近战技能 [color=" + ::Const.UI.Color.NegativeValue + "]−5[/color]" }
        ];
    }

    function onUpdate( _properties )
    {
        _properties.MeleeSkill -= 5;
    }

    function onTargetHit( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
    {
        this.removeSelf();
    }

    function onTargetMissed( _skill, _targetEntity )
    {
        local cause = this.m.CausedBy;
        this.m.CausedBy = null;
        if (cause == null || _skill == null || _skill.getID() != cause)
            this.removeSelf();
    }

    function onTurnEnd()
    {
        this.removeSelf();
    }
});
