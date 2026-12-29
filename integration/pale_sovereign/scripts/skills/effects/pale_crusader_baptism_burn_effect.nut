// 2-turn Holy Baptism burn on undead from Paladin's Mercy / Holy Smite: 20 direct holy damage per turn end.
this.pale_crusader_baptism_burn_effect <- ::inherit("scripts/skills/skill", {
    m = {
        TurnsLeft = 2,
        BurnDamage = 10
    },
    function create()
    {
        this.m.ID = "effects.pale_crusader_baptism_burn";
        this.m.Name = "圣洗礼";
        this.m.Description = "净世圣光渗入死灵骨髓与灵体，每回合结束造成 10 点无视护甲的圣灼伤害。";
        this.m.Icon = "skills/pale_crusader_mercy.png";
        this.m.Type = ::Const.SkillType.StatusEffect | ::Const.SkillType.DamageOverTime;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = true;
        this.m.IsSerialized = false;
    }

    function getDamage()
    {
        return this.m.BurnDamage;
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
