// 2-turn Flagellate Fervor for T2 Penitent Monk: +9 MeleeSkill, +13% Damage, immune to Wavering/Breaking/Fleeing.
this.pale_crusader_flagellate_fervor_effect <- ::inherit("scripts/skills/skill", {
    m = { TurnsLeft = 2 },
    function create()
    {
        this.m.ID = "effects.pale_crusader_flagellate_fervor";
        this.m.Name = "苦修狂热";
        this.m.Description = "剧痛彻底点燃了苦修士的狂信战意：近战技能 +9、造成伤害 +13%、免疫士气动摇。";
        this.m.Icon = "skills/pale_crusader_flagellate.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = true;
        this.m.IsSerialized = false;
    }

    function onUpdate( _properties )
    {
        _properties.MeleeSkill += 9;
        _properties.DamageTotalMult *= 1.13;
        try
        {
            foreach (st in [::Const.MoraleState.Wavering, ::Const.MoraleState.Breaking, ::Const.MoraleState.Fleeing])
            {
                if (_properties.MV_ForbiddenMoraleStates.find(st) == null)
                    _properties.MV_ForbiddenMoraleStates.push(st);
            }
        }
        catch (e) {}
    }

    function onTurnEnd()
    {
        if (--this.m.TurnsLeft <= 0)
            this.removeSelf();
    }
});
