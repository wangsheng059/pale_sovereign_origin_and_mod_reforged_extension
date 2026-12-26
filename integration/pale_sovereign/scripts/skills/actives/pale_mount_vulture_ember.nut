// Mounted Ash Vulture Innate Skill: (4 AP, 14 mount fatigue, 1T CD, range 1-3 air / 1-2 ground, rider RangedSkill + 10, 24-36 Burning dmg + ground fire)
this.pale_mount_vulture_ember <- ::inherit("scripts/skills/skill", {
    m = {
        CooldownLeft = 0
    },

    function create()
    {
        this.m.ID = "actives.pale_mount_vulture_ember";
        this.m.Name = "撒余烬";
        this.m.Description = "驱使焦骨腐鹫振翅抖落炽热矿灰余烬，升空时射程为 3 格（地面 2 格），造成灼烧伤害并点燃地面地格。";
        this.m.Icon = "skills/pale_mount_vulture_ember.png";
        this.m.IconDisabled = "skills/pale_mount_vulture_ember_sw.png";
        this.m.Overlay = "pale_mount_vulture_ember";
        this.m.SoundOnUse = [
            "sounds/combat/dlc6/fire_pot_01.wav",
            "sounds/combat/dlc6/fire_pot_02.wav"
        ];
        this.m.SoundOnHit = [
            "sounds/combat/dlc6/fire_hit_01.wav",
            "sounds/combat/dlc6/fire_hit_02.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.OffensiveTargeted + 13;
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
        this.m.InjuriesOnBody = ::Const.Injury.BurningBody;
        this.m.InjuriesOnHead = ::Const.Injury.BurningHead;
        if (this.m.DamageType == null)
            this.m.DamageType = ::MSU.Class.DamageType();
        this.m.DamageType.clear();
        this.m.DamageType.add(::Const.Damage.DamageType.Burning);
        this.m.DirectDamageMult = 0.30;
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
        if (state == null || !state.Riding || state.Mount == null)
            return true;
        return state.Mount.ID != "ash_vulture" && state.Mount.ID != "ash_vulture_mount";
    }

    function getMountFatigueCost()
    {
        return 14;
    }

    function getFatigueCost()
    {
        return 0;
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
        if (this.isHidden() || this.m.CooldownLeft > 0)
            return false;
        local actor = this.getRider();
        if (actor == null)
            return false;
        if (::PaleSovereign.Mounts.getMountFatigueAvailable(actor) < this.getMountFatigueCost())
            return false;
        if (actor.getCurrentProperties().IsStunned && !actor.getSkills().hasSkill("effects.pale_rider_stunned_aloft"))
            return false;
        if (this.getActionPointCost() > actor.getActionPoints())
            return false;
        return true;
    }

    function getTooltip()
    {
        local ret = this.getDefaultUtilityTooltip();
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
            text = "造成 " + ::MSU.Text.colorDamage("24 – 36") + " 点火焰灼烧伤害（30% 穿甲，85% 护甲伤害，基础命中 +10%）并点燃地面地格"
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
        _properties.DamageRegularMin += 24;
        _properties.DamageRegularMax += 36;
        _properties.DamageArmorMult *= 0.85;
        _properties.RangedSkill += 10;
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
            local brush = ::doesBrushExist("pale_proj_vulture_ember") ? "pale_proj_vulture_ember" : ::Const.ProjectileSprite[::Const.ProjectileType.FlamingArrow][0];
            try { ::Tactical.spawnProjectileEffect(brush, _user.getTile(), _targetTile, 1.0, 1.25, true, false); } catch (_e) {}
        }
        if ("PaleSovereign" in ::getroottable() && "playFlightSkillFX" in ::PaleSovereign)
            ::PaleSovereign.playFlightSkillFX("vulture_ember", _user.isPlacedOnMap() ? _user.getTile() : null, _targetTile);

        local hit = this.attackEntity(_user, target);
        if (hit && ("spawnFireOnTile" in ::Tactical.State))
        {
            local targetAirborne = target != null && !::MSU.isNull(target) && "Flight" in ::PaleSovereign && ::PaleSovereign.Flight.isAirborne(target);
            if (!targetAirborne)
            {
                try { ::Tactical.State.spawnFireOnTile(_targetTile, _user.isPlayerControlled(), true); } catch (_e) {}
            }
        }
        _user.getSkills().update();
        return hit;
    }
});
