// Active skill: Scavenge — Vulture family grounded corpse consumption (3 AP / 10 Fat, heals 15% max HP or mount DurMax, max 2/battle).
this.pale_vulture_scavenge <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = "actives.pale_vulture_scavenge";
        this.m.Name = "掠食";
        this.m.Description = "仅在地面可用。啄食脚下或相邻 1 格的真实尸体，将其销毁并恢复 15% 最大坐骑耐久（或独立飞行单位最大生命值），单场战斗限用 2 次。";
        this.m.Icon = "skills/pale_vulture_scavenge.png";
        this.m.IconDisabled = "skills/pale_vulture_scavenge_sw.png";
        this.m.Overlay = "pale_vulture_scavenge";
        this.m.SoundOnUse = [
            "sounds/enemies/gruesome_feast_01.wav",
            "sounds/enemies/gruesome_feast_02.wav",
            "sounds/enemies/gruesome_feast_03.wav",
            "sounds/enemies/gruesome_feast_04.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.UtilityTargeted + 10;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsTargetingActor = false;
        this.m.IsStacking = false;
        this.m.IsAttack = false;
        this.m.IsWeaponSkill = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.IsUsingHitchance = false;
        this.m.ActionPointCost = 3;
        this.m.FatigueCost = 10;
        this.m.MinRange = 0;
        this.m.MaxRange = 1;
        this.m.MaxLevelDifference = 1;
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

    function getUsesLeft()
    {
        local actor = this.getActorSafe();
        if (actor == null || !("Flight" in ::PaleSovereign))
            return 0;
        local st = ::PaleSovereign.Flight.getState(actor);
        local used = st != null ? st.ScavengeUses : 0;
        return ::Math.max(0, 2 - used);
    }

    function getHealAmount()
    {
        local actor = this.getActorSafe();
        if (actor == null)
            return 0;
        local M = ::PaleSovereign.Mounts;
        if (M.isMounted(actor))
        {
            local mState = M.getState(actor);
            return mState != null ? ::Math.max(1, ::Math.floor(mState.Record.DurMax * 0.15)) : 0;
        }
        return ::Math.max(1, ::Math.floor(actor.getHitpointsMax() * 0.15));
    }

    function isValidScavengeCorpseTile( _tile )
    {
        if (_tile == null || !_tile.IsCorpseSpawned || !_tile.Properties.has("Corpse"))
            return false;
        local corpse = _tile.Properties.get("Corpse");
        if (corpse == null || typeof corpse != "table" || !("IsConsumable" in corpse) || !corpse.IsConsumable)
            return false;
        // Exclude Pale Guard corpses, unconscious/protected bodies, PaleShot/consumed corpses, and mid-resurrection fake-death bodies.
        if (("IsGuardCorpse" in corpse && corpse.IsGuardCorpse)
            || ("PaleNoConsume" in corpse && corpse.PaleNoConsume)
            || ("PaleGuardID" in corpse && corpse.PaleGuardID != null)
            || ("BGP_Guard" in corpse && corpse.BGP_Guard != null)
            || ("BGP_Unconscious" in corpse && corpse.BGP_Unconscious)
            || ("PaleShot" in corpse && corpse.PaleShot)
            || ("BGP_Consumed" in corpse && corpse.BGP_Consumed))
            return false;
        if ("BGP" in ::getroottable() && ::BGP != null && "Necro" in ::BGP && ::BGP.Necro != null)
        {
            if (("isUnconsciousCorpse" in ::BGP.Necro) && ::BGP.Necro.isUnconsciousCorpse(corpse))
                return false;
            if (("isGuardCorpse" in ::BGP.Necro) && ::BGP.Necro.isGuardCorpse(corpse))
                return false;
        }
        if ("IsResurrecting" in corpse && corpse.IsResurrecting)
            return false;
        if ("Actor" in corpse && corpse.Actor != null && !::MSU.isNull(corpse.Actor))
        {
            local ca = corpse.Actor instanceof ::WeakTableRef ? corpse.Actor.get() : corpse.Actor;
            if (ca != null && !::MSU.isNull(ca))
            {
                if (ca.isAlive())
                    return false;
                if (ca.getFlags().has("pale_guard") || ca.getFlags().has("undead_guard"))
                    return false;
            }
        }
        return true;
    }

    function hasValidCorpseNearby( _actor )
    {
        if (_actor == null || !_actor.isPlacedOnMap())
            return false;
        local origin = _actor.getTile();
        if (this.isValidScavengeCorpseTile(origin))
            return true;
        for (local i = 0; i < 6; ++i)
        {
            if (!origin.hasNextTile(i))
                continue;
            local next = origin.getNextTile(i);
            if (::Math.abs(next.Level - origin.Level) <= 1 && this.isValidScavengeCorpseTile(next))
                return true;
        }
        return false;
    }

    function isHidden()
    {
        if (!("Flight" in ::PaleSovereign))
            return true;
        local F = ::PaleSovereign.Flight;
        local actor = this.getActorSafe();
        if (actor == null || F.isAirborne(actor))
            return true;
        return F.getFlyerFamilyID(actor) != "vulture";
    }

    function isUsable()
    {
        if (this.isHidden())
            return false;
        local actor = this.getActorSafe();
        if (actor == null || this.getUsesLeft() <= 0 || !this.hasValidCorpseNearby(actor))
            return false;
        return this.skill.isUsable();
    }

    function onVerifyTarget( _originTile, _targetTile )
    {
        if (_originTile == null || _targetTile == null)
            return false;
        local actor = this.getActorSafe();
        if (actor == null || ::PaleSovereign.Flight.isAirborne(actor) || this.getUsesLeft() <= 0)
            return false;
        if (_originTile.getDistanceTo(_targetTile) > 1 || ::Math.abs(_targetTile.Level - _originTile.Level) > 1)
            return false;
        return this.isValidScavengeCorpseTile(_targetTile);
    }

    function getTooltip()
    {
        local ret = this.getDefaultUtilityTooltip();
        local actor = this.getActorSafe();
        local heal = this.getHealAmount();
        local usesLeft = this.getUsesLeft();
        local isRider = actor != null && ::PaleSovereign.Mounts.isMounted(actor);
        ret.push({
            id = 10,
            type = "text",
            icon = "ui/icons/health.png",
            text = "啄食脚下或相邻 1 格真实尸体，恢复 " + ::MSU.Text.colorPositive("" + heal) + " 点" + (isRider ? "坐骑耐久" : "生命值") + "（销毁尸体，本场剩余 [b]" + usesLeft + " / 2[/b] 次）"
        });
        ret.push({
            id = 11,
            type = "text",
            icon = "ui/icons/special.png",
            text = "若恢复后超过翼伤阈值，立即解除「翼伤」状态"
        });
        if (usesLeft <= 0)
            ret.push({ id = 12, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative("本场战斗掠食次数已耗尽") });
        else if (actor != null && !this.hasValidCorpseNearby(actor))
            ret.push({ id = 12, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative("脚下及相邻格没有可掠食的尸体") });
        return ret;
    }

    function onUse( _user, _targetTile )
    {
        local F = ::PaleSovereign.Flight;
        local M = ::PaleSovereign.Mounts;
        if (_user == null || F.isAirborne(_user) || this.getUsesLeft() <= 0 || !this.isValidScavengeCorpseTile(_targetTile))
            return false;

        local corpse = _targetTile.Properties.get("Corpse");
        corpse.IsConsumable = false;
        corpse.IsResurrectable = false;
        try
        {
            if ("BGP" in ::getroottable() && "Necro" in ::BGP && "removeCorpse" in ::BGP.Necro)
                ::BGP.Necro.removeCorpse(_targetTile);
            else
            {
                ::Tactical.Entities.removeCorpse(_targetTile);
                _targetTile.clear(::Const.Tactical.DetailFlag.Corpse);
                _targetTile.Properties.remove("Corpse");
            }
        }
        catch (e)
        {
            try { ::Tactical.Entities.removeCorpse(_targetTile); } catch (e2) {}
            try { _targetTile.clear(::Const.Tactical.DetailFlag.Corpse); } catch (e3) {}
            try { _targetTile.Properties.remove("Corpse"); } catch (e4) {}
        }

        local st = F.ensureState(_user);
        st.ScavengeUses += 1;

        local heal = this.getHealAmount();
        local gained = 0;
        if (M.isMounted(_user))
        {
            local mState = M.getState(_user);
            local tr=::PaleSovereign.Mounts.Traits;
            if (tr.hasTrait(mState.Record,"vulture_carrion_nose")) tr.fatigue(_user,-5);
            local before = mState.Record.Dur;
            mState.Record.Dur = ::Math.min(mState.Record.DurMax, before + heal);
            gained = mState.Record.Dur - before;
            if (!_user.isHiddenToPlayer())
                ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_user) + " 的" + mState.Mount.Name + "掠食尸体，恢复 [b]" + gained + "[/b] 点坐骑耐久（" + mState.Record.Dur + " / " + mState.Record.DurMax + "）");
        }
        else
        {
            local before = _user.getHitpoints();
            _user.setHitpoints(::Math.min(_user.getHitpointsMax(), before + heal));
            gained = _user.getHitpoints() - before;
            if (!_user.isHiddenToPlayer())
                ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_user) + " 掠食尸体，恢复 [b]" + gained + "[/b] 点生命值");
        }

        if ("PaleSovereign" in ::getroottable() && "playFlightSkillFX" in ::PaleSovereign)
            ::PaleSovereign.playFlightSkillFX("vulture_scavenge", _user.isPlacedOnMap() ? _user.getTile() : null, _targetTile);

        F.refreshWingInjury(_user);
        _user.getSkills().update();
        _user.setDirty(true);
        return true;
    }
});
