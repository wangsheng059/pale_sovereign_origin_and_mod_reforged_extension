this.pale_giant_spider <- ::inherit("scripts/skills/skill", {
    m = {},
    function create()
    {
        this.m.ID = "racial.pale_giant_spider";
        this.m.Name = "林沼无阻";
        this.m.Description = "森林、沼泽和崎岖地形的行动点数与移动疲劳值消耗减半。畏火，受到的火焰伤害增加 25%。";
        this.m.Icon = "skills/pale_spider_walker.png";
        this.m.IconDisabled = "skills/pale_spider_walker_sw.png";
        this.m.Type = ::Const.SkillType.Racial;
        this.m.IsActive = false;
        this.m.IsSerialized = false;
    }
    function onBeforeDamageReceived( attacker, skill, hit, p )
    {
        if (!::Elemental.enabled() && ::PaleSovereign.Mounts.isFireHit(skill,hit)) p.DamageReceivedTotalMult *= 1.25;
    }
});
