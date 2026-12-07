// Inquisitor Holy Seal (审判圣印) bestowed by T4 High Priest / Boss Cardinal onto Witch Hunter / Champion.
this.pale_crusader_seal_inquisitor_effect <- ::inherit("scripts/skills/skill", {
    m = {
        Granter = null
    },
    function create()
    {
        this.m.ID = "effects.pale_crusader_seal_inquisitor";
        this.m.Name = "审判圣印";
        this.m.Description = "受大审判官亲授审判圣印：远程技能 +10、远程穿甲伤害比例 +10%（授印者阵亡后下回合消散）。";
        this.m.Icon = "skills/pale_crusader_indictment.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = true;
        this.m.IsSerialized = false;
    }

    function setGranter( _actor )
    {
        this.m.Granter = ::MSU.asWeakTableRef(_actor);
    }

    function onUpdate( _properties )
    {
        _properties.RangedSkill += 10;
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (_skill != null && _skill.isRanged() && _skill.isAttack())
            _properties.DamageDirectAdd += 0.10;
    }

    function onTurnStart()
    {
        if (this.m.Granter == null || ::MSU.isNull(this.m.Granter) || !this.m.Granter.isAlive() || this.m.Granter.isDying())
            this.removeSelf();
    }
});
