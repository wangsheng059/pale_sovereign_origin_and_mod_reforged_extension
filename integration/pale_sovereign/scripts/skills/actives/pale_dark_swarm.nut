this.pale_dark_swarm <- ::inherit("scripts/skills/skill", {
    m = { Uses = 1, Cooldown = 0, LastRound = -1 },
    function create()
    {
        this.m.ID = "actives.pale_dark_swarm";
        this.m.Name = "暗洞虫群";
        this.m.Description = "驱使虫群扑向目标及相邻的非亡灵敌人，令其近战技能、远程技能各 −10，主动值 −15，持续 1 回合。";
        this.m.Icon = "skills/pale_dark_swarm.png";
        this.m.IconDisabled = "skills/pale_dark_swarm_sw.png";
        this.m.Overlay = "pale_dark_swarm";
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.UtilityTargeted;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsAttack = false;
        this.m.IsAOE = true;
        this.m.IsUsingHitchance = false;
        this.m.IsVisibleTileNeeded = false;
        this.m.ActionPointCost = 5;
        this.m.FatigueCost = 30;
        this.m.MinRange = 1;
        this.m.MaxRange = 4;
        this.m.MaxLevelDifference = 8;
    }
    function onCombatStarted() { this.m.Uses = 1; this.m.Cooldown = 0; this.m.LastRound = -1; }
    function onTurnStart()
    {
        if (this.m.LastRound == ::Time.getRound()) return;
        this.m.LastRound = ::Time.getRound();
        this.m.Cooldown = ::Math.max(0,this.m.Cooldown - 1);
    }
    function getTooltip()
    {
        local r = this.skill.getDefaultUtilityTooltip();
        r.push({ id = 10, type = "text", icon = "ui/icons/special.png", text = "还可施放 " + this.m.Uses + " 次" + (this.m.Cooldown > 0 ? "，还需等待 " + this.m.Cooldown + " 回合" : "") });
        return r;
    }
    function isUsable()
    {
        if (!this.skill.isUsable() || this.m.Uses <= 0 || this.m.Cooldown > 0) return false;
        local a = this.getContainer().getActor();
        if (a == null || ::MSU.isNull(a) || !a.isPlacedOnMap() || a.getCurrentProperties().IsStunned || a.getSkills().hasSkill("effects.sleeping")) return false;
        return ::PaleSovereign.FH.canInvoke(a,"dark_swarm");
    }
    function onVerifyTarget( origin, tile )
    {
        if (!this.m.IsTargeted) return true;
        return tile != null && origin.getDistanceTo(tile) <= 4 && tile.IsOccupiedByActor && !tile.getEntity().isAlliedWith(this.getContainer().getActor()) && !::PaleSovereign.isUndeadTarget(tile.getEntity());
    }
    function onUse( a, tile )
    {
        if (!::PaleSovereign.FH.invoke(a,"dark_swarm",tile)) return false;
        --this.m.Uses;
        this.m.Cooldown = 0;
        this.m.LastRound = ::Time.getRound();
        return true;
    }
});
