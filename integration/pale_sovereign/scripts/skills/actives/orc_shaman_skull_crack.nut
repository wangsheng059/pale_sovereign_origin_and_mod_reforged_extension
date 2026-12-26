// Orc Shaman Spell #2: (5 AP, 24 Fatigue, range 6, 2T CD, CanTargetAirborne = true, auto-hit Head 28-42 85% direct scaled by target Resolve, 1T Dazed + morale check)
this.orc_shaman_skull_crack <- ::inherit("scripts/skills/skill", {
    m = {
        CooldownLeft = 0,
        CanTargetAirborne = true,
        IsSpell = true,
        IsPaleNonPhysical = true
    },

    function create()
    {
        this.m.ID = "actives.orc_shaman_skull_crack";
        this.m.Name = "碎颅咒";
        this.m.Description = "隔空引爆狂暴的图腾灵压震击目标头颅。此咒术必定命中（可对【升空】目标施放），按目标决心折算造成高穿甲头部冲击，并施加 1 回合【茫然】与士气检定。";
        this.m.Icon = "skills/orc_shaman_skull_crack.png";
        this.m.IconDisabled = "skills/orc_shaman_skull_crack_sw.png";
        this.m.Overlay = "orc_shaman_skull_crack";
        this.m.SoundOnUse = [
            "sounds/enemies/orc_rage_01.wav",
            "sounds/enemies/orc_rage_02.wav"
        ];
        this.m.SoundOnHit = [
            "sounds/combat/bash_hit_01.wav",
            "sounds/combat/bash_hit_02.wav",
            "sounds/combat/bash_hit_03.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.OffensiveTargeted + 5;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsStacking = false;
        this.m.IsAttack = false;
        this.m.IsRanged = false;
        this.m.IsUsingHitchance = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.IsVisibleTileNeeded = true;
        this.m.InjuriesOnBody = ::Const.Injury.BluntBody;
        this.m.InjuriesOnHead = ::Const.Injury.BluntHead;
        if (this.m.DamageType == null)
            this.m.DamageType = ::MSU.Class.DamageType();
        this.m.DamageType.clear();
        this.m.DamageType.add(::Const.Damage.DamageType.Blunt);
        this.m.DirectDamageMult = 0.85;
        this.m.ActionPointCost = 5;
        this.m.FatigueCost = 24;
        this.m.MinRange = 1;
        this.m.MaxRange = 6;
        this.m.MaxLevelDifference = 4;

        if ("PaleSovereign" in ::getroottable())
        {
            if ("Flight" in ::PaleSovereign && "registerSkillLayerRule" in ::PaleSovereign.Flight)
                ::PaleSovereign.Flight.registerSkillLayerRule(this.m.ID, "spell_cross_layer");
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
        local ret = this.getDefaultUtilityTooltip();
        ret.push({
            id = 6,
            type = "text",
            icon = "ui/icons/vision.png",
            text = "施放距离为 " + ::MSU.Text.colorPositive("" + this.getMaxRange()) + " 格（可对【升空】目标施放，必定命中头部）"
        });
        ret.push({
            id = 7,
            type = "text",
            icon = "ui/icons/regular_damage.png",
            text = "对头部造成 " + ::MSU.Text.colorDamage("28 – 42") + " 点精神震击伤害（85% 无视护甲，随目标决心最高减免 50%）"
        });
        ret.push({
            id = 8,
            type = "text",
            icon = "ui/icons/special.png",
            text = "施加 1 回合【茫然】并触发一次负面士气检定"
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
        return this.skill.isUsable();
    }

    function onVerifyTarget( _originTile, _targetTile )
    {
        if (!this.skill.onVerifyTarget(_originTile, _targetTile))
            return false;
        if (!_targetTile.IsOccupiedByActor)
            return false;
        local target = _targetTile.getEntity();
        if (target == null || !target.isAlive() || target.isDying())
            return false;
        return !target.isAlliedWith(this.getContainer().getActor());
    }

    function computeResolveScale( _target )
    {
        local bravery = _target.getCurrentProperties().getBravery();
        local mult = 1.20 - bravery * 0.007;
        if (mult > 1.0)
            mult = 1.0;
        if (mult < 0.50)
            mult = 0.50;
        return mult;
    }

    function onUse( _user, _targetTile )
    {
        if (!_targetTile.IsOccupiedByActor)
            return false;
        local target = _targetTile.getEntity();
        if (target == null || ::MSU.isNull(target) || !target.isAlive() || target.isDying())
            return false;

        this.m.CooldownLeft = 2;

        if ("PaleSovereign" in ::getroottable() && "playFlightSkillFX" in ::PaleSovereign)
        {
            ::PaleSovereign.playFlightSkillFX("orc_skull_crack", _user.isPlacedOnMap() ? _user.getTile() : null, _targetTile);
        }

        if (this.m.SoundOnHit.len() > 0 && !target.isHiddenToPlayer())
        {
            ::Sound.play(this.m.SoundOnHit[::Math.rand(0, this.m.SoundOnHit.len() - 1)], ::Const.Sound.Volume.Skill, target.getPos());
        }

        local scale = this.computeResolveScale(target);
        local rawDmg = ::Math.max(10, ::Math.floor(::Math.rand(28, 42) * scale));

        local hitInfo = clone ::Const.Tactical.HitInfo;
        hitInfo.DamageRegular = rawDmg;
        hitInfo.DamageArmor = ::Math.floor(rawDmg * 0.50);
        hitInfo.DamageDirect = 0.85;
        hitInfo.BodyPart = ::Const.BodyPart.Head;
        hitInfo.BodyDamageMult = 1.0;
        hitInfo.FatalityChanceMult = 0.0;
        hitInfo.Injuries = ::Const.Injury.BluntHead;

        target.onDamageReceived(_user, this, hitInfo);

        if (target.isAlive() && !target.isDying())
        {
            if (!target.getCurrentProperties().IsImmuneToDaze)
            {
                local daze = ::new("scripts/skills/effects/dazed_effect");
                target.getSkills().add(daze);
                if (!daze.isGarbage())
                {
                    daze.m.TurnsLeft = 1;
                }
            }
            target.checkMorale(-1, -10, ::Const.MoraleCheckType.MentalAttack);
        }

        if (!_user.isHiddenToPlayer() && _targetTile.IsVisibleForPlayer)
        {
            ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_user) + " 对 " + ::Const.UI.getColorizedEntityName(target) + " 施放【碎颅咒】！");
        }
        return true;
    }
});
