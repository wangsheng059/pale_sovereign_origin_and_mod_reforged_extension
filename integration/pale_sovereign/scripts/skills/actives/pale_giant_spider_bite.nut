this.pale_giant_spider_bite <- ::inherit("scripts/skills/skill", {
    m = {},
    function create()
    {
        this.m.ID = "actives.pale_giant_spider_bite";
        this.m.Name = "巨蛛毒咬";
        this.m.Description = "以一对毒牙撕咬敌人。造成生命伤害后施加高阶蛛毒，每回合损失 8 点生命值，主动值 −10。";
        this.m.Icon = "skills/pale_giant_spider_bite.png";
        this.m.IconDisabled = "skills/pale_giant_spider_bite_sw.png";
        this.m.Overlay = "pale_giant_spider_bite";
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.OffensiveTargeted;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsAttack = true;
        this.m.IsUsingHitchance = true;
        this.m.ActionPointCost = 4;
        this.m.FatigueCost = 12;
        this.m.MinRange = 1;
        this.m.MaxRange = 1;
        this.m.DirectDamageMult = 0.35;
        this.m.InjuriesOnBody = ::Const.Injury.PiercingBody;
        this.m.InjuriesOnHead = ::Const.Injury.PiercingHead;
    }
    function getTooltip() { return this.skill.getDefaultTooltip(); }
    function onAnySkillUsed( skill, target, p )
    {
        if (skill == this)
        {
            p.DamageRegularMin = 35;
            p.DamageRegularMax = 55;
            p.DamageArmorMult = 1.0;
        }
    }
    function onUse( a, tile ) { return this.attackEntity(a,tile.getEntity()); }
    function onTargetHit( skill, target, part, hp, armor )
    {
        if (skill == this && hp > 0 && target != null && !::MSU.isNull(target) && target.isAlive() && !target.isDying())
            ::PaleSovereign.giveSpiderPoison(target,true);
    }
});
