this.pale_court_mist <- ::inherit("scripts/skills/skill", {
    m = { Uses = 2, Cooldown = 0, LastRound = -1 },
    function create()
    {
        this.m.ID = "actives.pale_court_mist";
        this.m.Name = "王庭毒幕";
        this.m.Description = "2 回合内，毒幕随国王移动。3 格内本阵营活体地精近战防御、远程防御各 +5，决心 +10。";
        this.m.Icon = "skills/pale_court_mist.png";
        this.m.IconDisabled = "skills/pale_court_mist_sw.png";
        this.m.Overlay = "pale_court_mist";
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.UtilityTargeted;
        this.m.IsActive = true;
        this.m.IsTargeted = false;
        this.m.IsAttack = false;
        this.m.IsAOE = true;
        this.m.IsUsingHitchance = false;
        this.m.IsVisibleTileNeeded = false;
        this.m.ActionPointCost = 4;
        this.m.FatigueCost = 25;
        this.m.MinRange = 0;
        this.m.MaxRange = 0;
        this.m.MaxLevelDifference = 8;
    }
    function onCombatStarted() { this.m.Uses = 2; this.m.Cooldown = 0; this.m.LastRound = -1; }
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
        return ::PaleSovereign.FH.canInvoke(a,"court_mist");
    }
    function onVerifyTarget( origin, tile )
    {
        if (!this.m.IsTargeted) return true;
        return tile != null && origin.getDistanceTo(tile) <= 0 && tile.IsOccupiedByActor && !tile.getEntity().isAlliedWith(this.getContainer().getActor()) && !::PaleSovereign.isUndeadTarget(tile.getEntity());
    }
    function onUse( a, tile )
    {
        if (!::PaleSovereign.FH.invoke(a,"court_mist",tile)) return false;
        --this.m.Uses;
        this.m.Cooldown = 4;
        this.m.LastRound = ::Time.getRound();
        return true;
    }
});
