// Enemy-safe Oath of Fortification for shield-bearing Crusader Oathbringers.
this.pale_co_fortification_trait <- ::inherit("scripts/skills/traits/character_trait", {
    m = {},
    function create()
    {
        this.character_trait.create();
        this.m.ID = "trait.pale_co_fortification";
        this.m.Name = "堡垒誓言";
        this.m.Description = "立誓如圣殿城垣般寸步不退，盾墙坚不可摧，盾击必令来敌踉跄失衡。";
        this.m.Icon = "ui/traits/trait_icon_80.png";
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/melee_defense.png", text = "盾牌技能疲劳消耗 −25%，【盾墙】额外提供 +5 近战防御与 +5 远程防御，【盾击】造成踉跄" }
        ];
    }

    function onUpdate( _properties )
    {
        if (this.getContainer().hasSkill("effects.shieldwall"))
        {
            _properties.MeleeDefense += 5;
            _properties.RangedDefense += 5;
        }
    }

    function onAfterUpdate( _properties )
    {
        foreach (sid in ["actives.shieldwall", "actives.knock_back", "actives.rf_line_breaker"])
        {
            local sk = this.getContainer().getSkillByID(sid);
            if (sk != null)
                sk.m.FatigueCostMult *= 0.75;
        }
    }

    function onCombatStarted()
    {
        local actor = this.getContainer().getActor();
        if (actor != null && !::MSU.isNull(actor) && actor.getAIAgent() != null)
        {
            try { actor.getAIAgent().m.Properties.BehaviorMult[::Const.AI.Behavior.ID.Defend] *= 1.4; } catch (e) {}
        }
    }

    function onTargetHit( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
    {
        if (_skill != null && (_skill.getID() == "actives.knock_back" || _skill.getID() == "actives.rf_line_breaker")
            && _targetEntity != null && !::MSU.isNull(_targetEntity) && _targetEntity.isAlive() && !_targetEntity.isDying())
        {
            if (!_targetEntity.getSkills().hasSkill("effects.staggered"))
                _targetEntity.getSkills().add(::new("scripts/skills/effects/staggered_effect"));
        }
    }
});
