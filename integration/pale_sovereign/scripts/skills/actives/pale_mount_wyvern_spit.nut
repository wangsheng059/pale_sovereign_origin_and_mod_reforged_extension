// Mounted Wyvern Innate Skill: (4 AP, 14 mount fatigue, 1T CD, range 1-3 air / 1-2 ground,
// uses rider RangedSkill + 10, no +5 high-angle bonus, T2 26-36 / T3 32-44 / T4 38-52, 32% direct, 95% armor + pale_wyvern_poison_effect)
this.pale_mount_wyvern_spit <- ::inherit("scripts/skills/skill", {
    m = {
        CooldownLeft = 0
    },

    function create()
    {
        this.m.ID = "actives.pale_mount_wyvern_spit";
        this.m.Name = "喷吐毒液";
        this.m.Description = "驱使双足飞龙张口喷出腥臭腐蚀毒液。升空时射程提升至 3 格（落地 2 格），命中非毒免目标施加 3 回合【双足飞龙剧毒】。";
        this.m.Icon = "skills/pale_mount_wyvern_spit.png";
        this.m.IconDisabled = "skills/pale_mount_wyvern_spit_sw.png";
        this.m.Overlay = "pale_mount_wyvern_spit";
        this.m.SoundOnUse = [
            "sounds/enemies/dlc2/giant_spider_poison_01.wav",
            "sounds/enemies/dlc2/giant_spider_poison_02.wav"
        ];
        this.m.SoundOnHit = [
            "sounds/combat/acid_flask_impact_01.wav",
            "sounds/combat/acid_flask_impact_02.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.OffensiveTargeted + 12;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsStacking = false;
        this.m.IsAttack = true;
        this.m.IsRanged = true;
        this.m.IsWeaponSkill = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.IsShowingProjectile = false;
        this.m.IsUsingHitchance = true;
        this.m.IsDoingForwardMove = false;
        this.m.InjuriesOnBody = ::Const.Injury.PiercingBody;
        this.m.InjuriesOnHead = ::Const.Injury.PiercingHead;
        if (this.m.DamageType == null)
            this.m.DamageType = ::MSU.Class.DamageType();
        this.m.DamageType.clear();
        this.m.DamageType.add(::Const.Damage.DamageType.Piercing);
        this.m.DirectDamageMult = 0.32;
        this.m.ActionPointCost = 4;
        this.m.FatigueCost = 0;
        this.m.MinRange = 1;
        this.m.MaxRange = 2;
        this.m.MaxLevelDifference = 4;

        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign)
        {
            if ("registerSkillLayerRule" in ::PaleSovereign.Flight)
                ::PaleSovereign.Flight.registerSkillLayerRule(this.m.ID, "ranged_single");
            if ("NoHighAngleShotBonusSkills" in ::PaleSovereign.Flight)
                ::PaleSovereign.Flight.NoHighAngleShotBonusSkills[this.m.ID] <- true;
        }
    }

    function addResources()
    {
        this.skill.addResources();
        if ("PaleSovereign" in ::getroottable() && "addFlightSkillFXResources" in ::PaleSovereign)
            ::PaleSovereign.addFlightSkillFXResources();
    }

    function getRider()
    {
        local container = this.getContainer();
        if (container == null || ::MSU.isNull(container))
            return null;
        local actor = container.getActor();
        if (actor == null || ::MSU.isNull(actor))
            return null;
        return actor instanceof ::WeakTableRef ? actor.get() : actor;
    }

    function getState()
    {
        local actor = this.getRider();
        return actor == null ? null : ::PaleSovereign.Mounts.getState(actor);
    }

    function isHidden()
    {
        local state = this.getState();
        if (state == null || !state.Riding || state.Family == null || state.Family.ID != "wyvern")
            return true;
        if (state.Mount != null && state.Mount.ID == "bone_dragon")
            return true;
        return false;
    }

    function getMountFatigueCost()
    {
        return 14;
    }

    function getFatigueCost()
    {
        return 0;
    }

    function getDamageBounds()
    {
        local state = this.getState();
        local tier = (state != null && state.Mount != null) ? state.Mount.Tier : 2;
        if (tier >= 4)
            return { Min = 38, Max = 52 };
        if (tier == 3)
            return { Min = 32, Max = 44 };
        return { Min = 26, Max = 36 };
    }

    function onAfterUpdate( _properties )
    {
        local actor = this.getRider();
        local airborne = actor != null && "Flight" in ::PaleSovereign && ::PaleSovereign.Flight.isAirborne(actor);
        this.m.MaxRange = airborne ? 3 : 2;
    }

    function onCombatStarted()
    {
        this.m.CooldownLeft = 0;
    }

    function onTurnStart()
    {
        if (this.m.CooldownLeft > 0)
            this.m.CooldownLeft -= 1;
    }

    function isUsable()
    {
        if (this.isHidden())
            return false;
        if (this.m.CooldownLeft > 0)
            return false;
        local actor = this.getRider();
        if (actor == null)
            return false;
        if (::PaleSovereign.Mounts.getMountFatigueAvailable(actor) < this.getMountFatigueCost())
            return false;
        // Head-stunned rider aloft can still fire mount innate skills ( 2.9.2); full body stun cannot.
        if (actor.getCurrentProperties().IsStunned && !actor.getSkills().hasSkill("effects.pale_rider_stunned_aloft"))
            return false;
        if (this.getActionPointCost() > actor.getActionPoints())
            return false;
        return true;
    }

    function getTooltip()
    {
        local ret = this.getDefaultUtilityTooltip();
        local bounds = this.getDamageBounds();
        local mFat = this.getMountFatigueCost();
        ret.push({
            id = 6,
            type = "text",
            icon = "ui/icons/vision.png",
            text = "射程为 " + ::MSU.Text.colorPositive("" + this.getMaxRange()) + " 格（升空 3 格 / 地面 2 格）"
        });
        ret.push({
            id = 7,
            type = "text",
            icon = "ui/icons/fatigue.png",
            text = "消耗坐骑疲劳 " + ::MSU.Text.colorNegative("" + mFat) + " 点（骑手 0 疲劳）"
        });
        ret.push({
            id = 8,
            type = "text",
            icon = "ui/icons/regular_damage.png",
            text = "造成 " + ::MSU.Text.colorDamage(bounds.Min + " – " + bounds.Max) + " 点毒液伤害（32% 穿甲，95% 护甲伤害，基础命中 +10%）"
        });
        ret.push({
            id = 9,
            type = "text",
            icon = "ui/icons/special.png",
            text = "命中施加 3 回合【双足飞龙剧毒】（每回合 10 点毒伤，主动值 −10）"
        });
        local actor = this.getRider();
        if (this.m.CooldownLeft > 0)
            ret.push({ id = 11, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative("还需冷却 " + this.m.CooldownLeft + " 回合") });
        else if (actor != null && ::PaleSovereign.Mounts.getMountFatigueAvailable(actor) < mFat)
            ret.push({ id = 11, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative("不能使用：" + ::PaleSovereign.Mounts.mountTiredText(actor, mFat)) });
        return ret;
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (_skill != this)
            return;
        local actor = this.getRider();
        if (actor != null)
        {
            local weapon = actor.getItems().getItemAtSlot(::Const.ItemSlot.Mainhand);
            if (weapon != null && weapon != -1 && weapon.isItemType(::Const.Items.ItemType.Weapon))
            {
                _properties.DamageRegularMin -= weapon.m.RegularDamage;
                _properties.DamageRegularMax -= weapon.m.RegularDamageMax;
                if (weapon.m.ArmorDamageMult > 0.0)
                    _properties.DamageArmorMult /= weapon.m.ArmorDamageMult;
                _properties.DamageDirectAdd -= weapon.m.DirectDamageAdd;
                _properties.HitChance[::Const.BodyPart.Head] -= weapon.m.ChanceToHitHead;
            }
        }
        local bounds = this.getDamageBounds();
        _properties.DamageRegularMin += bounds.Min;
        _properties.DamageRegularMax += bounds.Max;
        _properties.DamageArmorMult *= 0.95;
        _properties.RangedSkill += 10;
    }

    function onTargetHit( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
    {
        if (_skill != this || _targetEntity == null || ::MSU.isNull(_targetEntity) || !_targetEntity.isAlive() || _targetEntity.isDying())
            return;
        if (!_targetEntity.getCurrentProperties().IsImmuneToPoison)
        {
            _targetEntity.getSkills().add(::new("scripts/skills/effects/pale_wyvern_poison_effect"));
        }
    }

    function onUse( _user, _targetTile )
    {
        local state = this.getState();
        if (state == null || !state.Riding || !_targetTile.IsOccupiedByActor)
            return false;
        local target = _targetTile.getEntity();
        this.m.CooldownLeft = 1;
        ::PaleSovereign.Mounts.addMountFatigue(_user, this.getMountFatigueCost());

        if (!_user.isHiddenToPlayer() || _targetTile.IsVisibleForPlayer)
        {
            local brush = ::doesBrushExist("pale_proj_wyvern_venom") ? "pale_proj_wyvern_venom" : ::Const.ProjectileSprite[::Const.ProjectileType.Rock][0];
            try { ::Tactical.spawnProjectileEffect(brush, _user.getTile(), _targetTile, 1.0, 1.25, true, false); } catch (_e) {}
        }
        if ("PaleSovereign" in ::getroottable() && "playFlightSkillFX" in ::PaleSovereign)
            ::PaleSovereign.playFlightSkillFX("wyvern_spit", _user.isPlacedOnMap() ? _user.getTile() : null, _targetTile);

        local hit = this.attackEntity(_user, target);
        _user.getSkills().update();
        return hit;
    }
});
