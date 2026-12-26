// Active skill: Wing Buffet Takeoff — Giant solo flyer (4 AP / 26 self Fat) & T5 bone_dragon rider (4 AP / 26 mount Fat, 0 rider Fat) break-out takeoff (3T skill CD).
this.pale_wing_buffet_takeoff <- ::inherit("scripts/skills/skill", {
    m = {
        CooldownUntilRound = 0,
        MountFatCost = 26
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

    function isBoneDragonRider( _actor = null )
    {
        local actor = _actor != null ? _actor : this.getActorSafe();
        if (actor == null || !("Mounts" in ::PaleSovereign))
            return false;
        local M = ::PaleSovereign.Mounts;
        local st = M.getState(actor);
        return st != null && st.Riding && st.Mount != null && st.Mount.ID == "bone_dragon";
    }

    function onUpdate( _properties )
    {
        this.m.FatigueCost = this.isBoneDragonRider() ? 0 : 26;
    }

    function getFatigueCost()
    {
        if (this.isBoneDragonRider())
            return 0;
        return this.skill.getFatigueCost();
    }

    function getMountFatigueCost()
    {
        return this.isBoneDragonRider() ? this.m.MountFatCost : 0;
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
        local M = ::PaleSovereign.Mounts;
        local actor = this.getActorSafe();
        if (actor == null || !F.isEnabled() || !F.isFlyer(actor) || F.isAirborne(actor))
            return "当前不可使用";
        local onBoneDragon = this.isBoneDragonRider(actor);
        if (F.isFlyingRider(actor) && !onBoneDragon)
            return "只有冥渊骨龙或巨型独立飞行单位可施展振翼起飞";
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
        if (onBoneDragon)
        {
            local mState = M.getState(actor);
            if (mState == null || ("Overweight" in mState && mState.Overweight))
                return "护甲超重，无法起飞";
            if (mState.MountFat + this.m.MountFatCost > mState.MountFatMax)
                return "坐骑疲劳不足，无法起飞";
        }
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
        if (!F.isEnabled() || actor == null || !F.isFlyer(actor) || F.isAirborne(actor))
            return true;
        if (F.isFlyingRider(actor) && !this.isBoneDragonRider(actor))
            return true;
        return false;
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
        if (this.isBoneDragonRider())
        {
            ret.push({
                id = nextID++,
                type = "text",
                icon = "ui/icons/fatigue.png",
                text = "消耗坐骑疲劳 [b]" + this.m.MountFatCost + "[/b] 点（骑手 [b]0[/b] 疲劳）"
            });
        }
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
        local M = ::PaleSovereign.Mounts;
        local onBoneDragon = this.isBoneDragonRider(_user);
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

        local pushedTiles = [];
        foreach (entry in hostiles)
        {
            local e = entry.Entity;
            local t = entry.Tile;
            local ep = e.getCurrentProperties();
            local landedTile = t;
            if (!ep.IsImmuneToKnockBackAndGrab && !ep.IsRooted && t.hasNextTile(entry.Dir))
            {
                local pushTile = t.getNextTile(entry.Dir);
                if (pushTile.IsEmpty && pushTile.Type != ::Const.Tactical.TerrainType.Impassable && ::Math.abs(pushTile.Level - t.Level) <= 1)
                {
                    ::Tactical.getNavigator().teleport(e, pushTile, null, null, true);
                    landedTile = pushTile;
                }
            }
            pushedTiles.push(landedTile);
            if (!e.getSkills().hasSkill("effects.staggered"))
                e.getSkills().add(::new("scripts/skills/effects/staggered_effect"));
        }

        if (onBoneDragon)
            M.addMountFatigue(_user, this.m.MountFatCost);

        local round = ("Time" in ::getroottable() && ::Time != null) ? ::Time.getRound() : 1;
        local ok = F.performTakeOff(_user, {
            IgnoreGroundBlock = true,
            SkipGroundAoO = true,
            PayMountFatigue = false,
            CooldownTurns = 2
        });
        if (ok)
        {
            this.m.CooldownUntilRound = round + 3;
            if ("playFlightSkillFX" in ::PaleSovereign)
            {
                local mSt = M.getState(_user);
                local isUndead = onBoneDragon || (_user.getFlags() != null && _user.getFlags().has("undead")) || (mSt != null && mSt.Mount != null && ("Undead" in mSt.Mount && mSt.Mount.Undead));
                local famID = F.getFlyerFamilyID(_user);
                ::PaleSovereign.playFlightSkillFX("wing_buffet_takeoff", origin, origin, {
                    OnBoneDragon = onBoneDragon,
                    IsUndead = isUndead,
                    FamilyID = famID,
                    PushedTiles = pushedTiles
                });
            }
        }
        return ok;
    }
});
