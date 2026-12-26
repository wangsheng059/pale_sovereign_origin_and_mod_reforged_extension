// T5 Bone Dragon Mount Innate Skill: Netherflame Dragon Breath (4 AP, 20 mount fatigue, 2T CD, range 1-3 air / 1-2 ground, 3-tile same-layer cone)
this.pale_mount_bone_dragon_breath <- ::inherit("scripts/skills/skill", {
    m = {
        CooldownLeft = 0,
        IsSpell = true,
        IsPaleNonPhysical = true
    },

    function create()
    {
        this.m.ID = "actives.pale_mount_bone_dragon_breath";
        this.m.Name = "冥焰龙息";
        this.m.Description = "驱使冥渊骨龙张开巨颚喷涌三格锥形幽冥魂焰，席卷锥形区域内同一高度层的敌军（不伤及友方亡灵），无视火焰与毒素免疫；命中非亡灵敌人时触发负面士气检定并施加 2 回合【衰弱】。";
        this.m.Icon = "skills/pale_mount_bone_dragon_breath.png";
        this.m.IconDisabled = "skills/pale_mount_bone_dragon_breath_sw.png";
        this.m.Overlay = "pale_mount_bone_dragon_breath";
        this.m.SoundOnUse = [
            "sounds/combat/dlc6/fire_lance_01.wav",
            "sounds/combat/dlc6/fire_lance_02.wav",
            "sounds/combat/dlc6/fire_lance_03.wav",
            "sounds/combat/dlc6/fire_lance_04.wav"
        ];
        this.m.SoundOnHit = [
            "sounds/combat/dlc6/fire_hit_01.wav",
            "sounds/combat/dlc6/fire_hit_02.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.OffensiveTargeted + 11;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsTargetingActor = false;
        this.m.IsStacking = false;
        this.m.IsAttack = true;
        this.m.IsRanged = true;
        this.m.IsAOE = true;
        this.m.IsWeaponSkill = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.IsShowingProjectile = false;
        this.m.IsUsingHitchance = true;
        this.m.IsDoingForwardMove = false;
        this.m.InjuriesOnBody = ::Const.Injury.BluntBody;
        this.m.InjuriesOnHead = ::Const.Injury.BluntHead;
        if (this.m.DamageType == null)
            this.m.DamageType = ::MSU.Class.DamageType();
        this.m.DamageType.clear();
        this.m.DamageType.add(::Const.Damage.DamageType.Blunt);
        this.m.DirectDamageMult = 0.40;
        this.m.ActionPointCost = 4;
        this.m.FatigueCost = 0;
        this.m.MinRange = 1;
        this.m.MaxRange = 2;
        this.m.MaxLevelDifference = 4;

        if ("PaleSovereign" in ::getroottable())
        {
            if ("Flight" in ::PaleSovereign)
            {
                local F = ::PaleSovereign.Flight;
                if ("registerSkillLayerRule" in F)
                    F.registerSkillLayerRule(this.m.ID, "same_layer");
                if ("NoHighAngleShotBonusSkills" in F)
                    F.NoHighAngleShotBonusSkills[this.m.ID] <- true;
                if ("MountInnateSkills" in F)
                    F.MountInnateSkills[this.m.ID] <- true;
            }
            if ("Mounts" in ::PaleSovereign)
            {
                if (!("NonPhysicalSkills" in ::PaleSovereign.Mounts))
                    ::PaleSovereign.Mounts.NonPhysicalSkills <- {};
                ::PaleSovereign.Mounts.NonPhysicalSkills[this.m.ID] <- true;
            }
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
        if (state == null || !state.Riding || state.Mount == null)
            return true;
        return state.Mount.ID != "bone_dragon";
    }

    function getActionPointCost()
    {
        return this.m.ActionPointCost;
    }

    function getFatigueCost()
    {
        return 0;
    }

    function getMountFatigueCost()
    {
        return 20;
    }

    function getMaxRange()
    {
        local actor = this.getRider();
        local airborne = actor != null && "PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && ::PaleSovereign.Flight.isAirborne(actor);
        this.m.MaxRange = airborne ? 3 : 2;
        return this.m.MaxRange;
    }

    function onAfterUpdate( _properties )
    {
        this.getMaxRange();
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

    function isAffordablePreview()
    {
        local actor = this.getRider();
        if (actor == null)
            return this.skill.isAffordablePreview();
        return this.skill.isAffordablePreview() && ::PaleSovereign.Mounts.getPreviewMountFatigueAvailable(actor) >= this.getMountFatigueCost();
    }

    function isUsable()
    {
        if (this.isHidden() || this.m.CooldownLeft > 0)
            return false;
        local actor = this.getRider();
        if (actor == null)
            return false;
        if (::PaleSovereign.Mounts.getMountFatigueAvailable(actor) < this.getMountFatigueCost())
            return false;
        return this.skill.isUsable();
    }

    function getTooltip()
    {
        local ret = this.getDefaultUtilityTooltip();
        local mFat = this.getMountFatigueCost();
        local maxR = this.getMaxRange();
        ret.push({
            id = 6,
            type = "text",
            icon = "ui/icons/vision.png",
            text = "喷射距离为 " + ::MSU.Text.colorPositive("" + maxR) + " 格（升空 3 格 / 地面 2 格），覆盖 3 格同高度层锥形区域（不伤及友方亡灵）"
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
            text = "造成 " + ::MSU.Text.colorDamage("42 – 58") + " 点冥焰伤害（40% 穿甲，115% 护甲伤害，基础命中 +15%，无视火焰与毒素免疫）"
        });
        ret.push({
            id = 9,
            type = "text",
            icon = "ui/icons/special.png",
            text = "命中非亡灵敌人时触发 " + ::MSU.Text.colorNegative("−10") + " 士气检定，并施加 2 回合【衰弱】"
        });
        local actor = this.getRider();
        if (this.m.CooldownLeft > 0)
            ret.push({ id = 11, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative("还需冷却 " + this.m.CooldownLeft + " 回合") });
        else if (actor != null && ::PaleSovereign.Mounts.getMountFatigueAvailable(actor) < mFat)
            ret.push({ id = 11, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative("不能使用：" + ::PaleSovereign.Mounts.mountTiredText(actor, mFat)) });
        return ret;
    }

    function isUndeadEntity( _ent )
    {
        if (_ent == null || ::MSU.isNull(_ent))
            return false;
        if ("PaleSovereign" in ::getroottable() && "isUndead" in ::PaleSovereign && ::PaleSovereign.isUndead(_ent))
            return true;
        local flags = _ent.getFlags();
        if (flags != null && (flags.has("undead") || flags.has("ghost") || flags.has("skeleton") || flags.has("zombie")))
            return true;
        local sc = _ent.getSkills();
        if (sc != null && (sc.hasSkill("racial.skeleton") || sc.hasSkill("racial.rf_zombie") || sc.hasSkill("racial.ghost") || sc.hasSkill("racial.pale_ghost") || sc.hasSkill("racial.rf_draugr")))
            return true;
        return false;
    }

    function getAffectedTiles( _originTile, _targetTile )
    {
        local ret = [ _targetTile ];
        if (_originTile == null || _targetTile == null)
            return ret;
        local dir = _originTile.getDirectionTo(_targetTile);
        local left = (dir + 5) % 6;
        local right = (dir + 1) % 6;
        if (_targetTile.hasNextTile(left))
            ret.push(_targetTile.getNextTile(left));
        if (_targetTile.hasNextTile(right))
            ret.push(_targetTile.getNextTile(right));
        return ret;
    }

    function onTargetSelected( _targetTile )
    {
        local actor = this.getRider();
        if (actor == null || !actor.isPlacedOnMap())
            return;
        local originTile = actor.getTile();
        local tiles = this.getAffectedTiles(originTile, _targetTile);
        foreach (t in tiles)
        {
            ::Tactical.getHighlighter().addOverlayIcon(::Const.Tactical.Settings.AreaOfEffectIcon, t, t.Pos.X, t.Pos.Y);
        }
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
        _properties.DamageRegularMin += 42;
        _properties.DamageRegularMax += 58;
        _properties.DamageArmorMult *= 1.15;
        _properties.RangedSkill += 15;
    }

    function onTargetHit( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
    {
        if (_skill != this || _targetEntity == null || ::MSU.isNull(_targetEntity) || !_targetEntity.isAlive() || _targetEntity.isDying())
            return;
        if (this.isUndeadEntity(_targetEntity))
            return;

        _targetEntity.checkMorale(-1, -10, ::Const.MoraleCheckType.MentalAttack);

        local sc = _targetEntity.getSkills();
        local wk = sc.getSkillByID("effects.pale_weaken");
        if (wk == null || wk.isGarbage())
        {
            wk = ::new("scripts/skills/effects/pale_weaken_effect");
            wk.m.Turns = 2;
            sc.add(wk);
        }
        else
        {
            wk.m.Turns = 2;
        }
    }

    function onUse( _user, _targetTile )
    {
        local state = this.getState();
        if (state == null || !state.Riding || state.Mount == null || state.Mount.ID != "bone_dragon")
            return false;

        this.m.CooldownLeft = 2;
        ::PaleSovereign.Mounts.addMountFatigue(_user, this.getMountFatigueCost());

        local originTile = _user.getTile();
        local tiles = this.getAffectedTiles(originTile, _targetTile);
        local userAir = "PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && ::PaleSovereign.Flight.isAirborne(_user);

        if ("PaleSovereign" in ::getroottable() && "playFlightSkillFX" in ::PaleSovereign)
        {
            ::PaleSovereign.playFlightSkillFX("bone_dragon_breath", originTile, _targetTile, { Tiles = tiles });
        }

        local anyHit = false;
        foreach (t in tiles)
        {
            if (!_user.isHiddenToPlayer() || t.IsVisibleForPlayer)
            {
                try
                {
                    if ("playBattleArt" in ::PaleSovereign)
                        ::PaleSovereign.playBattleArt("curse", t, 36, 0.85);
                }
                catch (_e) {}
            }

            if (t.IsOccupiedByActor)
            {
                local ent = t.getEntity();
                if (ent != null && !::MSU.isNull(ent) && ent.isAlive() && !ent.isDying() && ent.getID() != _user.getID())
                {
                    local entAir = "PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && ::PaleSovereign.Flight.isAirborne(ent);
                    if (entAir != userAir)
                        continue;
                    if (ent.isAlliedWith(_user) && this.isUndeadEntity(ent))
                        continue;
                    if (this.attackEntity(_user, ent))
                        anyHit = true;
                }
            }
        }
        _user.getSkills().update();
        return anyHit || tiles.len() > 0;
    }
});
