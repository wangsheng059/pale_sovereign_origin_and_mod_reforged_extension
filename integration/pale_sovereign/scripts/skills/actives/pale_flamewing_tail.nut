// Flamewing Wyvern Boss Phase-2 Grounded AoE Skill: (6 AP, 22 Fatigue, round_swing-style 6-tile sweep around Boss: 60-88 Blunt/Cutting dmg, 35% direct, 120% armor + stagger)
this.pale_flamewing_tail <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = "actives.pale_flamewing_tail";
        this.m.Name = "扫尾";
        this.m.Description = "折翼狂暴的炎翼双足飞龙疯狂横扫巨尾，重击周身全部相邻地格上的地面单位并使其【踉跄】。";
        this.m.Icon = "skills/pale_flamewing_tail.png";
        this.m.IconDisabled = "skills/pale_flamewing_tail_sw.png";
        this.m.Overlay = "pale_flamewing_tail";
        this.m.SoundOnUse = [
            "sounds/enemies/lindwurm_tail_slam_01.wav",
            "sounds/enemies/lindwurm_tail_slam_02.wav",
            "sounds/enemies/lindwurm_tail_slam_03.wav"
        ];
        this.m.SoundOnHit = [
            "sounds/enemies/lindwurm_tail_slam_hit_01.wav",
            "sounds/enemies/lindwurm_tail_slam_hit_02.wav",
            "sounds/enemies/lindwurm_tail_slam_hit_03.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.OffensiveTargeted + 6;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsStacking = false;
        this.m.IsAttack = true;
        this.m.IsAOE = true;
        this.m.IsWeaponSkill = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.InjuriesOnBody = ::Const.Injury.BluntBody;
        this.m.InjuriesOnHead = ::Const.Injury.BluntHead;
        if (this.m.DamageType == null)
            this.m.DamageType = ::MSU.Class.DamageType();
        this.m.DamageType.clear();
        this.m.DamageType.add(::Const.Damage.DamageType.Blunt);
        this.m.DirectDamageMult = 0.35;
        this.m.ActionPointCost = 6;
        this.m.FatigueCost = 22;
        this.m.MinRange = 1;
        this.m.MaxRange = 1;
        this.m.ChanceSmash = 40;

        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && "registerSkillLayerRule" in ::PaleSovereign.Flight)
        {
            ::PaleSovereign.Flight.registerSkillLayerRule(this.m.ID, "ground_only");
        }
    }

    function isActorPhase2( _actor )
    {
        if (_actor == null)
            return false;
        local p2 = false;
        try { p2 = _actor.m.IsEnragedPhase2 == true; } catch (_e) { p2 = false; }
        return p2;
    }

    function isHidden()
    {
        local actor = this.getContainer() != null ? this.getContainer().getActor() : null;
        if (actor == null)
            return false;
        return !this.isActorPhase2(actor);
    }

    function isUsable()
    {
        if (this.isHidden())
            return false;
        local actor = this.getContainer().getActor();
        if (actor != null && "PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && ::PaleSovereign.Flight.isAirborne(actor))
            return false;
        return this.skill.isUsable();
    }

    function getTooltip()
    {
        local ret = this.getDefaultTooltip();
        ret.push({
            id = 7,
            type = "text",
            icon = "ui/icons/special.png",
            text = "横扫周围全部 " + ::MSU.Text.colorPositive("6") + " 格相邻地面目标，命中施加【踉跄】"
        });
        return ret;
    }

    function onTargetSelected( _targetTile )
    {
        local originTile = this.getContainer().getActor().getTile();
        for (local i = 0; i < 6; ++i)
        {
            if (originTile.hasNextTile(i))
            {
                local tile = originTile.getNextTile(i);
                ::Tactical.getHighlighter().addOverlayIcon(::Const.Tactical.Settings.AreaOfEffectIcon, tile, tile.Pos.X, tile.Pos.Y);
            }
        }
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (_skill != this)
            return;
        local actor = this.getContainer().getActor();
        local p2 = this.isActorPhase2(actor);
        local baseMin = p2 ? 74 : 64;
        local baseMax = p2 ? 104 : 90;
        local baseArm = p2 ? 1.40 : 1.25;
        _properties.DamageRegularMin = _properties.DamageRegularMin - baseMin + 60;
        _properties.DamageRegularMax = _properties.DamageRegularMax - baseMax + 88;
        _properties.DamageArmorMult = (_properties.DamageArmorMult / baseArm) * 1.20;
        _properties.MeleeSkill -= 5;
    }

    function onTargetHit( _skill, _targetEntity, _bodyPart, _damageInflictedHitpoints, _damageInflictedArmor )
    {
        if (_skill != this || _targetEntity == null || ::MSU.isNull(_targetEntity) || !_targetEntity.isAlive() || _targetEntity.isDying())
            return;
        _targetEntity.getSkills().add(::new("scripts/skills/effects/staggered_effect"));
    }

    function onUse( _user, _targetTile )
    {
        local originTile = _user.getTile();
        local anyHit = false;
        for (local i = 0; i < 6; ++i)
        {
            if (!originTile.hasNextTile(i))
                continue;
            local tile = originTile.getNextTile(i);
            if (!tile.IsOccupiedByActor)
                continue;
            local ent = tile.getEntity();
            if (ent == null || ::MSU.isNull(ent) || !ent.isAlive() || ent.isDying())
                continue;
            if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && ::PaleSovereign.Flight.isAirborne(ent))
                continue;
            this.spawnAttackEffect(tile, ::Const.Tactical.AttackEffectSwing);
            if (this.attackEntity(_user, ent))
                anyHit = true;
        }
        return anyHit;
    }
});
