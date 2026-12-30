// Orc Shaman Spell #3: (5 AP, 20 Fatigue, range 2-7, 1T CD, IsRanged = true, +5% hit, -2%/tile, no high-angle +5;
// 2 totem projectiles ~200ms apart, each 24-36 dmg, 40% direct, 100% armor + 1T Stagger; ray continues up to 7 tiles if shot 1 kills!)
this.orc_shaman_totem_gaze <- ::inherit("scripts/skills/skill", {
    m = {
        CooldownLeft = 0,
        AdditionalAccuracy = 5,
        AdditionalHitChance = -2,
        IsSpell = true,
        IsPaleNonPhysical = true
    },

    function create()
    {
        this.m.ID = "actives.orc_shaman_totem_gaze";
        this.m.Name = "图腾凝视";
        this.m.Description = "从骨杖颅眼接连激射两道幽绿图腾灵弹轰击目标，每次命中造成穿透冲击并施加 1 回合【失衡】。若首枚灵弹击杀目标，第二枚灵弹将沿射线继续轰向最多 7 格内的下一名目标。";
        this.m.Icon = "skills/orc_shaman_totem_gaze.png";
        this.m.IconDisabled = "skills/orc_shaman_totem_gaze_sw.png";
        this.m.Overlay = "orc_shaman_totem_gaze";
        this.m.SoundOnUse = [
            "sounds/enemies/orc_rage_01.wav",
            "sounds/enemies/orc_rage_02.wav"
        ];
        this.m.SoundOnHit = [
            "sounds/combat/bash_hit_01.wav",
            "sounds/combat/bash_hit_02.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.OffensiveTargeted;
        this.m.Delay = 250;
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
        this.m.InjuriesOnBody = ::Const.Injury.BluntBody;
        this.m.InjuriesOnHead = ::Const.Injury.BluntHead;
        if (this.m.DamageType == null)
            this.m.DamageType = ::MSU.Class.DamageType();
        this.m.DamageType.clear();
        this.m.DamageType.add(::Const.Damage.DamageType.Blunt);
        this.m.DirectDamageMult = 0.40;
        this.m.ActionPointCost = 5;
        this.m.FatigueCost = 20;
        this.m.MinRange = 2;
        this.m.MaxRange = 7;
        this.m.MaxLevelDifference = 4;

        if ("PaleSovereign" in ::getroottable())
        {
            if ("Flight" in ::PaleSovereign)
            {
                if ("registerSkillLayerRule" in ::PaleSovereign.Flight)
                    ::PaleSovereign.Flight.registerSkillLayerRule(this.m.ID, "ranged_single");
                if ("NoHighAngleShotBonusSkills" in ::PaleSovereign.Flight)
                    ::PaleSovereign.Flight.NoHighAngleShotBonusSkills[this.m.ID] <- true;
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

    function getTooltip()
    {
        local ret = this.getRangedTooltip(this.getDefaultTooltip());
        ret.push({
            id = 8,
            type = "text",
            icon = "ui/icons/special.png",
            text = "连续发射 " + ::MSU.Text.colorPositive("2") + " 枚图腾灵弹（每枚 " + ::MSU.Text.colorDamage("24 – 36") + " 伤害，穿甲伤害比例 40%，100% 护甲伤害），命中施加 1 回合【踉跄】"
        });
        if (this.m.CooldownLeft > 0)
        {
            ret.push({
                id = 9,
                type = "text",
                icon = "ui/tooltips/warning.png",
                text = ::MSU.Text.colorNegative("还需冷却 " + this.m.CooldownLeft + " 回合")
            });
        }
        return ret;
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
        if (this.m.CooldownLeft > 0)
            return false;
        local user = this.getContainer().getActor();
        if (user != null && user.isPlacedOnMap() && user.isEngagedInMelee())
            return false;
        return this.skill.isUsable();
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (_skill != this)
            return;

        local actor = this.getContainer().getActor();
        if (actor != null && !::MSU.isNull(actor))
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
        _properties.DamageArmorMult *= 1.00;
        _properties.RangedSkill += this.m.AdditionalAccuracy;
        _properties.HitChanceAdditionalWithEachTile += this.m.AdditionalHitChance;
    }

    function onTargetHit( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
    {
        if (_skill != this || _targetEntity == null || ::MSU.isNull(_targetEntity) || !_targetEntity.isAlive() || _targetEntity.isDying())
            return;
        local stagger = ::new("scripts/skills/effects/staggered_effect");
        _targetEntity.getSkills().add(stagger);
        if (!stagger.isGarbage())
        {
            stagger.m.TurnsLeft = 1;
        }
    }

    function spawnTotemBolt( _user, _fromTile, _toTile )
    {
        if (_user == null || _fromTile == null || _toTile == null)
            return;
        if (_user.isHiddenToPlayer() && !_toTile.IsVisibleForPlayer)
            return;
        if ("PaleSovereign" in ::getroottable() && "playFlightSkillFX" in ::PaleSovereign)
        {
            ::PaleSovereign.playFlightSkillFX("orc_totem_gaze_shot", _fromTile, _toTile);
        }
    }

    function findRayContinuationTarget( _originTile, _deadTile, _user )
    {
        if (_originTile == null || _deadTile == null || _user == null)
            return null;
        local dir = _originTile.getDirectionTo(_deadTile);
        local cur = _deadTile;
        while (cur != null && cur.hasNextTile(dir))
        {
            cur = cur.getNextTile(dir);
            if (_originTile.getDistanceTo(cur) > this.m.MaxRange)
                break;
            if (cur.IsOccupiedByActor)
            {
                local ent = cur.getEntity();
                if (ent != null && !::MSU.isNull(ent) && ent.isAlive() && !ent.isDying())
                {
                    return ent;
                }
            }
        }
        return null;
    }

    function fireSecondShot( _tag )
    {
        if (!::Tactical.isActive()) return;
        local user = _tag.User;
        if (user != null && user instanceof ::WeakTableRef)
            user = user.get();
        if (user == null || ::MSU.isNull(user) || !user.isAlive() || user.isDying() || !user.isPlacedOnMap())
            return;

        local originTile = user.getTile();
        local target = _tag.PrimaryTarget;
        if (target != null && target instanceof ::WeakTableRef)
            target = target.get();

        if (target == null || ::MSU.isNull(target) || !target.isAlive() || target.isDying() || !target.isPlacedOnMap())
        {
            target = this.findRayContinuationTarget(originTile, _tag.TargetTile, user);
        }

        if (target == null || ::MSU.isNull(target) || !target.isAlive() || target.isDying() || !target.isPlacedOnMap())
            return;

        if (target.isAlliedWith(user) || ::Tactical.getNavigator().isTravelling(target)
            || ::Tactical.getNavigator().isTravelling(user) || originTile.getDistanceTo(target.getTile()) > this.getMaxRange()) return;
        this.spawnTotemBolt(user, originTile, target.getTile());
        this.attackEntity(user, target);
    }

    function onUse( _user, _targetTile )
    {
        if (!_targetTile.IsOccupiedByActor)
            return false;
        local target = _targetTile.getEntity();
        if (target == null || ::MSU.isNull(target) || !target.isAlive() || target.isDying())
            return false;

        this.m.CooldownLeft = 1;
        local originTile = _user.getTile();
        this.spawnTotemBolt(_user, originTile, _targetTile);
        // Hold weak references before the first bolt can kill or remove its target.
        local tag = {
            User = ::MSU.asWeakTableRef(_user),
            PrimaryTarget = ::MSU.asWeakTableRef(target),
            TargetTile = _targetTile
        };
        local firstHit = this.attackEntity(_user, target);
        ::Time.scheduleEvent(::TimeUnit.Virtual, 200, this.fireSecondShot.bindenv(this), tag);
        return firstHit;
    }
});
