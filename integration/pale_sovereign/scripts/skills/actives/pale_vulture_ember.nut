// Solo Ash Vulture Skill: (4 AP, 16 Fatigue, 1T CD, range 1-3 air / 1-2 ground, 24-36 Burning dmg, 30% direct, 85% armor + ignites ground tile)
this.pale_vulture_ember <- ::inherit("scripts/skills/skill", {
    m = {
        CooldownLeft = 0
    },

    function create()
    {
        this.m.ID = "actives.pale_vulture_ember";
        this.m.Name = "撒余烬";
        this.m.Description = "荒野腐鹫振翅抖落羽间夹带的炽红炭屑与余烬，灼伤目标并点燃其脚下地格。";
        this.m.Icon = "skills/pale_vulture_ember.png";
        this.m.IconDisabled = "skills/pale_vulture_ember_sw.png";
        this.m.Overlay = "pale_vulture_ember";
        this.m.SoundOnUse = [
            "sounds/combat/dlc6/fire_pot_01.wav",
            "sounds/combat/dlc6/fire_pot_02.wav"
        ];
        this.m.SoundOnHit = [
            "sounds/combat/dlc6/fire_hit_01.wav",
            "sounds/combat/dlc6/fire_hit_02.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.OffensiveTargeted + 6;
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
        this.m.FatigueCost = 16;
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

    function onAfterUpdate( _properties )
    {
        local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
        local airborne = actor != null && "PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && ::PaleSovereign.Flight.isAirborne(actor);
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
        if (this.m.CooldownLeft > 0)
            return false;
        return this.skill.isUsable();
    }

    function getTooltip()
    {
        local ret = this.getRangedTooltip(this.getDefaultTooltip());
        ret.push({
            id = 8,
            type = "text",
            icon = "ui/icons/special.png",
            text = "命中后点燃目标所在地格"
        });
        if (this.m.CooldownLeft > 0)
            ret.push({ id = 9, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative("还需冷却 " + this.m.CooldownLeft + " 回合") });
        return ret;
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (_skill != this)
            return;
        // Replace pale_vulture_bite's 32-46 / 0.80 passive values with exact 24-36 / 0.85 ember values.
        _properties.DamageRegularMin = _properties.DamageRegularMin - 32 + 24;
        _properties.DamageRegularMax = _properties.DamageRegularMax - 46 + 36;
        _properties.DamageArmorMult = (_properties.DamageArmorMult / 0.80) * 0.85;
        _properties.RangedSkill += 10;
    }

    function onUse( _user, _targetTile )
    {
        if (!_targetTile.IsOccupiedByActor)
            return false;
        local target = _targetTile.getEntity();
        this.m.CooldownLeft = 1;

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
            local targetAirborne = target != null && !::MSU.isNull(target) && "PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && ::PaleSovereign.Flight.isAirborne(target);
            if (!targetAirborne)
            {
                try { ::Tactical.State.spawnFireOnTile(_targetTile, _user.isPlayerControlled(), true); } catch (_e) {}
            }
        }
        return hit;
    }
});
