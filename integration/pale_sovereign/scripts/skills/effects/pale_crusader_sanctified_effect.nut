// 2-turn Holy Fire burn from Sanctify: -7 MeleeDefense and 12 direct holy damage at turn end.
this.pale_crusader_sanctified_effect <- ::inherit("scripts/skills/skill", {
    m = {
        TurnsLeft = 2,
        BurnDamage = 12
    },
    function create()
    {
        this.m.ID = "effects.pale_crusader_sanctified";
        this.m.Name = "圣火灼烧";
        this.m.Description = "炽白圣火附骨燃烧，削弱架势并持续灼伤躯体。";
        this.m.Icon = "skills/pale_crusader_sanctify.png";
        this.m.Type = ::Const.SkillType.StatusEffect | ::Const.SkillType.DamageOverTime;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = true;
        this.m.IsSerialized = false;
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title", text = this.getName() + "（剩余 " + this.m.TurnsLeft + " 回合）" },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/melee_defense.png", text = "近战防御 −7，每回合结束时承受 " + this.m.BurnDamage + " 点无视护甲圣火伤害" }
        ];
    }

    function getDamage()
    {
        return this.m.BurnDamage;
    }

    function onUpdate( _properties )
    {
        _properties.MeleeDefense -= 7;
    }

    function onTurnEnd()
    {
        local actor = this.getContainer().getActor();
        if (actor != null && !::MSU.isNull(actor) && actor.isAlive() && !actor.isDying())
        {
            if (::Elemental.enabled()) ::Elemental.deal(actor,"FHSource" in this.m?this.m.FHSource:null,this,6,this.m.BurnDamage,"periodic",0,false);
            else ::PaleSovereign.directDamage(actor, this, actor, this.m.BurnDamage);
        }
        if (--this.m.TurnsLeft <= 0)
            this.removeSelf();
    }
});
