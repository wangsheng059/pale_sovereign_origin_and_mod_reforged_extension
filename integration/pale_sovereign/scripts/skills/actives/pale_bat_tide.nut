this.pale_bat_tide <- ::inherit("scripts/skills/skill", {
    m = { Uses = 2, Cooldown = 0, LastRound = -1 },
    function create()
    {
        this.m.ID = "actives.pale_bat_tide";
        this.m.Name = "唤蝠潮";
        this.m.Description = "在 1 至 2 格内召来至多 2 只腾空吸血巨蝠。蝠群将在下一回合开始攻击。";
        this.m.Icon = "skills/pale_bat_tide.png";
        this.m.IconDisabled = "skills/pale_bat_tide_sw.png";
        this.m.Overlay = "pale_bat_tide";
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.UtilityTargeted;
        this.m.IsActive = true;
        this.m.IsTargeted = false;
        this.m.IsAttack = false;
        this.m.IsAOE = true;
        this.m.IsUsingHitchance = false;
        this.m.IsVisibleTileNeeded = false;
        this.m.ActionPointCost = 6;
        this.m.FatigueCost = 35;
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
        return ::PaleSovereign.FH.canInvoke(a,"bat_tide");
    }
    function onVerifyTarget( origin, tile )
    {
        if (!this.m.IsTargeted) return true;
        return tile != null && origin.getDistanceTo(tile) <= 0 && tile.IsOccupiedByActor && !tile.getEntity().isAlliedWith(this.getContainer().getActor()) && !::PaleSovereign.isUndeadTarget(tile.getEntity());
    }
    function onUse( a, tile )
    {
        if (!::PaleSovereign.FH.invoke(a,"bat_tide",tile)) return false;
        --this.m.Uses;
        this.m.Cooldown = 3;
        this.m.LastRound = ::Time.getRound();
        return true;
    }
});
