// Active skill: Wing Buffet Takeoff (振翼起飞) — Giant solo flyer break-out takeoff (4 AP / 26 Fat / 3T skill CD).
this.pale_wing_buffet_takeoff <- ::inherit("scripts/skills/skill", {
    m = {
        CooldownUntilRound = 0
    },

    function create()
    {
        this.m.ID = "actives.pale_wing_buffet_takeoff";
        this.m.Name = "振翼起飞";
        this.m.Description = "猛烈扇动巨翼将周身邻格地面敌军震退并使其踉跄（不造成伤害），无视地面围堵与借机攻击直接拔地升空。";
        this.m.Icon = "skills/pale_wing_buffet_takeoff.png";
        this.m.IconDisabled = "skills/pale_wing_buffet_takeoff_sw.png";
        this.m.Overlay = "pale_wing_buffet_takeoff";
        this.m.SoundOnUse = [
            "sounds/combat/dlc2/lunge_move_01.wav",
            "sounds/combat/dlc2/lunge_move_02.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.UtilityTargeted + 6;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = false;
        this.m.IsStacking = false;
        this.m.IsAttack = false;
        this.m.IsWeaponSkill = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.ActionPointCost = 4;
        this.m.FatigueCost = 26;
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

    function onCombatStarted()
    {
        this.m.CooldownUntilRound = 0;
    }

    function getCooldownLeft()
    {
        local round = ("Time" in ::getroottable() && ::Time != null) ? ::Time.getRound() : 1;
        return ::Math.max(0, this.m.CooldownUntilRound - round);
    }

    function getBlockReason()
    {
        if (!("Flight" in ::PaleSovereign))
            return "飞行系统未启用";
        local F = ::PaleSovereign.Flight;
        local actor = this.getActorSafe();
        if (actor == null || !F.isEnabled() || !F.isFlyer(actor) || F.isAirborne(actor))
            return "当前不可使用";
        if (F.hasWingInjury(actor))
            return "翼伤恢复前无法再次起飞";
        local p = actor.getCurrentProperties();
        if (p.IsRooted)
            return "被定身或套网时无法起飞";
        if (p.IsStunned)
            return "击晕时无法起飞";
        local cd = this.getCooldownLeft();
        if (cd > 0)
            return "技能冷却中（还剩 " + cd + " 回合）";
        local stanceCd = F.getStanceCooldownLeft(actor);
        if (stanceCd > 0)
            return "姿态切换冷却中（还剩 " + stanceCd + " 回合）";
        if (!actor.isPlacedOnMap() || !F.canHoverAt(actor.getTile(), actor))
            return "当前位置无法升空";
        return null;
    }

    function isHidden()
    {
        if (!("Flight" in ::PaleSovereign))
            return true;
        local F = ::PaleSovereign.Flight;
        local actor = this.getActorSafe();
        return !F.isEnabled() || actor == null || !F.isFlyer(actor) || F.isAirborne(actor);
    }

    function isUsable()
    {
        if (this.isHidden())
            return false;
        return this.getBlockReason() == null && this.skill.isUsable();
    }

    function getTooltip()
    {
        local ret = this.getDefaultUtilityTooltip();
        local nextID = 10;
        ret.push({
            id = nextID++,
            type = "text",
            icon = "ui/icons/special.png",
            text = "将周身邻格地面敌军击退 [b]1[/b] 格并附加「踉跄」（不造成伤害）"
        });
        ret.push({
            id = nextID++,
            type = "text",
            icon = "ui/icons/special.png",
            text = "无视 [b]3[/b] 人以上地面围堵且不触发地面借机攻击；冷却 [b]3[/b] 回合"
        });
        local block = this.getBlockReason();
        if (block != null)
        {
            ret.push({
                id = nextID++,
                type = "text",
                icon = "ui/tooltips/warning.png",
                text = ::MSU.Text.colorNegative(block)
            });
        }
        return ret;
    }

    function onUse( _user, _targetTile )
    {
        if (this.getBlockReason() != null || !_user.isPlacedOnMap())
            return false;
        local F = ::PaleSovereign.Flight;
        local origin = _user.getTile();

        // Push & stagger adjacent grounded hostiles without dealing damage.
        local hostiles = [];
        for (local dir = 0; dir < 6; ++dir)
        {
            if (!origin.hasNextTile(dir))
                continue;
            local t = origin.getNextTile(dir);
            if (!t.IsOccupiedByActor)
                continue;
            local e = t.getEntity();
            if (e == null || ::MSU.isNull(e) || !e.isAlive() || e.isAlliedWith(_user) || F.isAirborne(e))
                continue;
            if (::Math.abs(t.Level - origin.Level) > 1)
                continue;
            hostiles.push({ Entity = e, Tile = t, Dir = dir });
        }

        foreach (entry in hostiles)
        {
            local e = entry.Entity;
            local t = entry.Tile;
            local ep = e.getCurrentProperties();
            if (!ep.IsImmuneToKnockBackAndGrab && !ep.IsRooted && t.hasNextTile(entry.Dir))
            {
                local pushTile = t.getNextTile(entry.Dir);
                if (pushTile.IsEmpty && pushTile.Type != ::Const.Tactical.TerrainType.Impassable && ::Math.abs(pushTile.Level - t.Level) <= 1)
                {
                    ::Tactical.getNavigator().teleport(e, pushTile, null, null, true);
                }
            }
            if (!e.getSkills().hasSkill("effects.staggered"))
                e.getSkills().add(::new("scripts/skills/effects/staggered_effect"));
        }

        local round = ("Time" in ::getroottable() && ::Time != null) ? ::Time.getRound() : 1;
        local ok = F.performTakeOff(_user, {
            IgnoreGroundBlock = true,
            SkipGroundAoO = true,
            PayMountFatigue = false,
            CooldownTurns = 2
        });
        if (ok)
            this.m.CooldownUntilRound = round + 3;
        return ok;
    }
});
