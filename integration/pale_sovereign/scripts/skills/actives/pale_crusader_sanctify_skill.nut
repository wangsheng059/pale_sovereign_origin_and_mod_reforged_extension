// T3 Priest & T4 High Priest active: Holy Fire Chastisement (圣火惩戒).
// High armor-ignoring holy strike (+25% vs Undead via racial) + corpse purification (exempts BGP_Guard & PaleSoul).
this.pale_crusader_sanctify_skill <- ::inherit("scripts/skills/skill", {
    m = {
        CooldownLeft = 0,
        IsHighPriest = false,
        DamageMin = 23,
        DamageMax = 34,
        ExtraDamageMult = 1.0
    },
    function create()
    {
        this.m.ID = "actives.pale_crusader_sanctify";
        this.m.Name = "圣火惩戒";
        this.m.Description = "自天穹召落炽白圣火轰击目标并施加 2 回合【圣火灼烧】，同时焚毁落点尸体（永恒禁卫与锁魂者残骸除外），使其无法被复活或引爆。";
        this.m.KilledString = "被净世圣火焚作飞灰";
        this.m.Icon = "skills/pale_crusader_sanctify.png";
        this.m.IconDisabled = "skills/pale_crusader_sanctify_sw.png";
        this.m.Overlay = "pale_crusader_sanctify";
        this.m.SoundOnUse = [
            "sounds/combat/dlc6/fire_pot_01.wav",
            "sounds/combat/dlc6/fire_pot_02.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.OffensiveTargeted + 25;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsStacking = false;
        this.m.IsAttack = true;
        this.m.IsRanged = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.IsUsingHitchance = false;
        this.m.IsVisibleTileNeeded = false;
        this.m.DirectDamageMult = 0.70;
        this.m.ActionPointCost = 5;
        this.m.FatigueCost = 22;
        this.m.MinRange = 2;
        this.m.MaxRange = 6;
        this.m.MaxLevelDifference = 4;
    }

    function addResources()
    {
        this.skill.addResources();
        ::Tactical.addResource("gfx/pale_crusader_fx.png");
    }

    function onCombatStarted() { this.m.CooldownLeft = 0; }
    function onTurnStart()
    {
        if (this.m.CooldownLeft > 0)
            --this.m.CooldownLeft;
    }

    function isUsable()
    {
        return this.m.CooldownLeft <= 0 && this.skill.isUsable();
    }

    function isPurifiableCorpseTile( _tile )
    {
        if (_tile == null || !_tile.IsCorpseSpawned || !_tile.Properties.has("Corpse"))
            return false;
        local corpse = _tile.Properties.get("Corpse");
        if (corpse == null || typeof corpse != "table")
            return false;
        if (("BGP_Consumed" in corpse) && corpse.BGP_Consumed)
            return false;
        if (("BGP_Guard" in corpse) || ::BGP.Necro.isGuardCorpse(corpse))
            return false;
        if (::BGP.Necro.isUnconsciousCorpse(corpse))
            return false;
        if (("PaleSoul" in corpse) && corpse.PaleSoul)
            return false;
        return true;
    }

    function purifyCorpseTile( _tile )
    {
        if (!this.isPurifiableCorpseTile(_tile))
            return false;
        local corpse = _tile.Properties.get("Corpse");
        ::BGP.Necro.consumeCorpse(corpse);
        try { corpse.IsResurrectable = false; } catch (e) {}
        try { corpse.IsConsumable = false; } catch (e2) {}
        ::BGP.Necro.removeCorpse(_tile);
        return true;
    }

    function onVerifyTarget( _originTile, _targetTile )
    {
        if (!this.skill.onVerifyTarget(_originTile, _targetTile))
            return false;
        local user = this.getContainer().getActor();
        if (_targetTile.IsOccupiedByActor)
        {
            local e = _targetTile.getEntity();
            return e != null && !::MSU.isNull(e) && e.isAlive() && !e.isDying() && !e.isAlliedWith(user);
        }
        return this.isPurifiableCorpseTile(_targetTile);
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (_skill != this)
            return;
        local lo = this.m.IsHighPriest ? 27 : this.m.DamageMin;
        local hi = this.m.IsHighPriest ? 38 : this.m.DamageMax;
        _properties.DamageRegularMin = ::Math.round(lo * this.m.ExtraDamageMult);
        _properties.DamageRegularMax = ::Math.round(hi * this.m.ExtraDamageMult);
        _properties.DamageArmorMult = 1.0;
        _properties.DamageDirectMult = 0.70;
    }

    function onUse( _user, _targetTile )
    {
        this.m.CooldownLeft = 2;
        local purified = 0;
        local purifiedTiles = [];
        if (this.purifyCorpseTile(_targetTile))
        {
            ++purified;
            purifiedTiles.push(_targetTile);
        }
        if (this.m.IsHighPriest && purified < 2)
        {
            for (local d = 0; d < 6 && purified < 2; ++d)
            {
                if (_targetTile.hasNextTile(d))
                {
                    local adj = _targetTile.getNextTile(d);
                    if (this.purifyCorpseTile(adj))
                    {
                        ++purified;
                        purifiedTiles.push(adj);
                    }
                }
            }
        }
        ::PaleSovereign.playCrusaderSkillFX("sanctify", _user.isPlacedOnMap() ? _user.getTile() : null, _targetTile, {
            IsHighPriest = this.m.IsHighPriest,
            PurifiedTiles = purifiedTiles
        });

        if (_targetTile.IsOccupiedByActor)
        {
            local target = _targetTile.getEntity();
            if (target != null && !::MSU.isNull(target) && target.isAlive() && !target.isAlliedWith(_user))
            {
                local p = _user.getCurrentProperties();
                local lo = this.m.IsHighPriest ? 27 : this.m.DamageMin;
                local hi = this.m.IsHighPriest ? 38 : this.m.DamageMax;
                local mult = this.m.ExtraDamageMult * p.DamageTotalMult;
                if (::PaleSovereign.isUndeadTarget(target) && _user.getSkills().hasSkill("racial.pale_crusader_bane_undead"))
                    mult *= 1.25;
                local aura = _user.getSkills().getSkillByID("effects.pale_crusader_aura_receiver");
                if (aura != null && ::PaleSovereign.isUndeadTarget(target) && aura.m.ActiveTier > 0 && !aura.isAltarLost())
                    mult *= (aura.m.ActiveTier == 4 ? 1.15 : 1.10);

                local hit = clone ::Const.Tactical.HitInfo;
                hit.DamageRegular = ::Math.max(1, ::Math.round(::Math.rand(lo, hi) * mult));
                hit.DamageArmor = hit.DamageRegular;
                hit.DamageDirect = 0.70;
                hit.BodyPart = ::Const.BodyPart.Body;
                hit.BodyDamageMult = 1.0;
                hit.Injuries = ::Const.Injury.BurningBody;
                hit.Tile = _targetTile;
                target.onDamageReceived(_user, this, hit);

                if (!::MSU.isNull(target) && target.isAlive() && !target.isDying())
                {
                    local burn = target.getSkills().getSkillByID("effects.pale_crusader_sanctified");
                    if (burn != null)
                        burn.m.TurnsLeft = 2;
                    else
                        target.getSkills().add(::new("scripts/skills/effects/pale_crusader_sanctified_effect"));
                }
            }
        }

        if (purified > 0 && !_user.isHiddenToPlayer())
            ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_user) + " 的【圣火惩戒】焚净了战场上的 " + purified + " 具尸体！");
        return true;
    }
});
