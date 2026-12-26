// Flamewing Wyvern Boss Phase-1 Airborne Skill: (5 AP, 24 Fatigue, 1T CD, 3-tile cone filtered to target layer,
// 50-74 Burning dmg, 45% direct, 125% armor + ignites ground tiles)
this.pale_flamewing_breath <- ::inherit("scripts/skills/skill", {
    m = {
        CooldownLeft = 0
    },

    function create()
    {
        this.m.ID = "actives.pale_flamewing_breath";
        this.m.Name = "烈焰吐息";
        this.m.Description = "炎翼双足飞龙自高空俯首喷吐三格锥形熔岩火海，焚烧锥形区域内同一高度层的全部目标并点燃地面。";
        this.m.Icon = "skills/pale_flamewing_breath.png";
        this.m.IconDisabled = "skills/pale_flamewing_breath_sw.png";
        this.m.Overlay = "pale_flamewing_breath";
        this.m.SoundOnUse = [
            "sounds/combat/dlc6/fire_gonne_01.wav",
            "sounds/combat/dlc6/fire_gonne_02.wav"
        ];
        this.m.SoundOnHit = [
            "sounds/combat/dlc6/fire_hit_01.wav",
            "sounds/combat/dlc6/fire_hit_02.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.OffensiveTargeted + 4;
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
        this.m.InjuriesOnBody = ::Const.Injury.BurningBody;
        this.m.InjuriesOnHead = ::Const.Injury.BurningHead;
        if (this.m.DamageType == null)
            this.m.DamageType = ::MSU.Class.DamageType();
        this.m.DamageType.clear();
        this.m.DamageType.add(::Const.Damage.DamageType.Burning);
        this.m.DirectDamageMult = 0.45;
        this.m.ActionPointCost = 5;
        this.m.FatigueCost = 24;
        this.m.MinRange = 1;
        this.m.MaxRange = 2;
        this.m.MaxLevelDifference = 4;

        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && "registerSkillLayerRule" in ::PaleSovereign.Flight)
        {
            ::PaleSovereign.Flight.registerSkillLayerRule(this.m.ID, "ranged_cone_line");
        }
    }

    function addResources()
    {
        this.skill.addResources();
        if ("PaleSovereign" in ::getroottable() && "addFlightSkillFXResources" in ::PaleSovereign)
            ::PaleSovereign.addFlightSkillFXResources();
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

    function isActorPhase2( _actor )
    {
        if (_actor == null)
            return false;
        local p2 = false;
        try { p2 = _actor.m.IsEnragedPhase2 == true; } catch (_e) { p2 = false; }
        return p2;
    }

    function isUsable()
    {
        if (this.m.CooldownLeft > 0)
            return false;
        local actor = this.getContainer().getActor();
        if (actor == null)
            return false;
        if (this.isActorPhase2(actor))
            return false;
        if ("PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && !::PaleSovereign.Flight.isAirborne(actor))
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
            text = "喷射 " + ::MSU.Text.colorPositive("3") + " 格锥形烈焰，并点燃受影响地面（仅限一阶段升空使用）"
        });
        if (this.m.CooldownLeft > 0)
            ret.push({ id = 9, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative("还需冷却 " + this.m.CooldownLeft + " 回合") });
        return ret;
    }

    function onVerifyTarget( _originTile, _targetTile )
    {
        if (!this.skill.onVerifyTarget(_originTile, _targetTile))
            return false;
        return true;
    }

    function getAffectedTiles( _originTile, _targetTile )
    {
        local ret = [ _targetTile ];
        if (_originTile == null || _targetTile == null)
            return ret;
        local dir = _originTile.getDirectionTo(_targetTile);
        local left = dir - 1 >= 0 ? dir - 1 : 5;
        local right = dir + 1 <= 5 ? dir + 1 : 0;
        if (_targetTile.hasNextTile(left))
            ret.push(_targetTile.getNextTile(left));
        if (_targetTile.hasNextTile(right))
            ret.push(_targetTile.getNextTile(right));
        return ret;
    }

    function onTargetSelected( _targetTile )
    {
        local originTile = this.getContainer().getActor().getTile();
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
        local actor = this.getContainer().getActor();
        local p2 = this.isActorPhase2(actor);
        local baseMin = p2 ? 74 : 64;
        local baseMax = p2 ? 104 : 90;
        local baseArm = p2 ? 1.40 : 1.25;
        _properties.DamageRegularMin = _properties.DamageRegularMin - baseMin + 50;
        _properties.DamageRegularMax = _properties.DamageRegularMax - baseMax + 74;
        _properties.DamageArmorMult = (_properties.DamageArmorMult / baseArm) * 1.25;
    }

    function onUse( _user, _targetTile )
    {
        this.m.CooldownLeft = 1;
        local originTile = _user.getTile();
        local tiles = this.getAffectedTiles(originTile, _targetTile);

        local targetLayerAir = false;
        if (_targetTile.IsOccupiedByActor && "PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign)
        {
            targetLayerAir = ::PaleSovereign.Flight.isAirborne(_targetTile.getEntity());
        }

        if ("PaleSovereign" in ::getroottable() && "playFlightSkillFX" in ::PaleSovereign)
        {
            ::PaleSovereign.playFlightSkillFX("flamewing_breath", originTile, _targetTile, { Tiles = tiles, TargetLayerAir = targetLayerAir });
        }

        local anyHit = false;
        foreach (t in tiles)
        {
            if (!_user.isHiddenToPlayer() || t.IsVisibleForPlayer)
            {
                local pBrush = ::doesBrushExist("pale_fx_flamewing_breath_jet") ? "pale_fx_flamewing_breath_jet" : "fire_01";
                try
                {
                    for (local i = 0; i < ::Const.Tactical.FireParticles.len(); ++i)
                    {
                        local ep = ::Const.Tactical.FireParticles[i];
                        ::Tactical.spawnParticleEffect(false, ep.Brushes, t, ep.Delay, ep.Quantity, ep.LifeTimeQuantity, ep.SpawnRate, ep.Stages);
                    }
                    if (::doesBrushExist(pBrush))
                    {
                        ::Tactical.spawnProjectileEffect(pBrush, originTile, t, 1.0, 1.1, false, false);
                    }
                }
                catch (_e) {}
            }

            if (!targetLayerAir && ("spawnFireOnTile" in ::Tactical.State))
            {
                try { ::Tactical.State.spawnFireOnTile(t, _user.isPlayerControlled(), true); } catch (_e) {}
            }

            if (t.IsOccupiedByActor)
            {
                local ent = t.getEntity();
                if (ent != null && !::MSU.isNull(ent) && ent.isAlive() && !ent.isDying() && ent.getID() != _user.getID())
                {
                    local entAir = "PaleSovereign" in ::getroottable() && "Flight" in ::PaleSovereign && ::PaleSovereign.Flight.isAirborne(ent);
                    if (entAir == targetLayerAir)
                    {
                        if (this.attackEntity(_user, ent))
                            anyHit = true;
                    }
                }
            }
        }
        return anyHit || tiles.len() > 0;
    }
});
