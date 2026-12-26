// Active skill: Eagle Mark — Raptor family airborne mark (2 AP / 0 Fat, -10 RDef, 1 active mark per caster).
this.pale_eagle_mark <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = "actives.pale_eagle_mark";
        this.m.Name = "巨鹰标记";
        this.m.Description = "驱使高空盘旋的巨鹰死死锁定一名敌军，使其远程防御降低 10 点（对投网与远程武器均生效）。同一施法者只能维持 1 个标记，落地或阵亡后自动解除。";
        this.m.Icon = "skills/pale_eagle_mark.png";
        this.m.IconDisabled = "skills/pale_eagle_mark_sw.png";
        this.m.Overlay = "pale_eagle_mark";
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.UtilityTargeted + 9;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsTargetingActor = true;
        this.m.IsStacking = false;
        this.m.IsAttack = false;
        this.m.IsWeaponSkill = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.IsUsingHitchance = false;
        this.m.IsVisibleTileNeeded = false;
        this.m.ActionPointCost = 2;
        this.m.FatigueCost = 0;
        this.m.MinRange = 1;
        this.m.MaxRange = 8;
        this.m.MaxLevelDifference = 9;
    }

    function addResources()
    {
        this.skill.addResources();
        if ("PaleSovereign" in ::getroottable() && "addFlightSkillFXResources" in ::PaleSovereign)
            ::PaleSovereign.addFlightSkillFXResources();
    }

    function getActorSafe()
    {
        local container = this.getContainer();
        if (container == null || ::MSU.isNull(container))
            return null;
        local actor = container.getActor();
        if (actor == null || ::MSU.isNull(actor))
            return null;
        return actor instanceof ::WeakTableRef ? actor.get() : actor;
    }

    function getMaxRange()
    {
        local actor = this.getActorSafe();
        if (actor == null)
            return this.m.MaxRange;
        return ::Math.max(this.m.MaxRange, actor.getCurrentProperties().getVision());
    }

    function isHidden()
    {
        if (!("Flight" in ::PaleSovereign))
            return true;
        local F = ::PaleSovereign.Flight;
        local actor = this.getActorSafe();
        if (!F.isEnabled() || actor == null || !F.isAirborne(actor))
            return true;
        return F.getFlyerFamilyID(actor) != "raptor";
    }

    function isUsable()
    {
        if (this.isHidden())
            return false;
        local F = ::PaleSovereign.Flight;
        local actor = this.getActorSafe();
        local riderStunned = actor != null && actor.getSkills().hasSkill(F.RiderStunnedAloftID);
        local prevFlag = F.AllowWhitelistedStunSkill;
        if (riderStunned)
            F.AllowWhitelistedStunSkill = true;
        local ok = this.skill.isUsable();
        F.AllowWhitelistedStunSkill = prevFlag;
        return ok;
    }

    function use( _targetTile, _forFree = false )
    {
        local F = ::PaleSovereign.Flight;
        local actor = this.getActorSafe();
        local riderStunned = actor != null && actor.getSkills().hasSkill(F.RiderStunnedAloftID);
        local prevFlag = F.AllowWhitelistedStunSkill;
        if (riderStunned)
            F.AllowWhitelistedStunSkill = true;
        local ok = this.skill.use(_targetTile, _forFree);
        F.AllowWhitelistedStunSkill = prevFlag;
        return ok;
    }

    function onVerifyTarget( _originTile, _targetTile )
    {
        if (_originTile == null || _targetTile == null || !_targetTile.IsOccupiedByActor)
            return false;
        local actor = this.getActorSafe();
        if (actor == null || !::PaleSovereign.Flight.isAirborne(actor))
            return false;
        if (actor.isAlliedWithPlayer() && !_targetTile.IsVisibleForPlayer)
            return false;
        local target = _targetTile.getEntity();
        if (target == null || ::MSU.isNull(target) || !target.isAlive() || target.isAlliedWith(actor))
            return false;
        return _originTile.getDistanceTo(_targetTile) <= this.getMaxRange();
    }

    function getTooltip()
    {
        local ret = this.getDefaultUtilityTooltip();
        ret.push({
            id = 10,
            type = "text",
            icon = "ui/icons/ranged_defense.png",
            text = "目标远程防御 " + ::MSU.Text.colorNegative("−10") + "（可对地面或空中敌军施放，不叠加）"
        });
        ret.push({
            id = 11,
            type = "text",
            icon = "ui/icons/special.png",
            text = "同一施法者只能维持 [b]1[/b] 个标记；维持高空飞行期间持续生效，落地、迫降、阵亡或切换目标即消失"
        });
        return ret;
    }

    function onUse( _user, _targetTile )
    {
        if (_targetTile == null || !_targetTile.IsOccupiedByActor)
            return false;
        local target = _targetTile.getEntity();
        if (target == null || ::MSU.isNull(target) || !target.isAlive())
            return false;
        local ok = ::PaleSovereign.Flight.applyEagleMark(_user, target);
        if (ok && "PaleSovereign" in ::getroottable() && "playFlightSkillFX" in ::PaleSovereign)
            ::PaleSovereign.playFlightSkillFX("eagle_mark", _user.isPlacedOnMap() ? _user.getTile() : null, _targetTile);
        return ok;
    }
});
