// Hyena family active skill: Devour (食腐).
// 3 AP, consumes a consumable corpse (IsConsumable) on own or adjacent tile to restore 20 + Tier*10 mount durability.
// Consumed corpses cannot be resurrected. Frenzied Rotten Hyena also heals the rider for 15 HP.
this.pale_mount_devour <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = "actives.pale_mount_devour";
        this.m.Name = "食腐";
        this.m.Description = "驱使鬣狗吞食遗骸以修补坐骑伤势。";
        this.m.Icon = "skills/pale_mount_devour.png";
        this.m.IconDisabled = "skills/pale_mount_devour_sw.png";
        this.m.Overlay = "pale_mount_devour";
        this.m.SoundOnUse = [
            "sounds/enemies/gruesome_feast_01.wav",
            "sounds/enemies/gruesome_feast_02.wav",
            "sounds/enemies/gruesome_feast_03.wav",
            "sounds/enemies/gruesome_feast_04.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.UtilityTargeted + 12;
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
        this.m.FatigueCost = 0;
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

    function getHealAmount()
    {
        local state = this.getState();
        local tier = state != null ? state.Mount.Tier : 1;
        return 20 + tier * 10 + (state!=null && ::PaleSovereign.Mounts.Traits.hasTrait(state.Record,"hyena_greedy_feast")?5:0);
    }

    function isHidden()
    {
        local state = this.getState();
        return state == null || !state.Riding || state.Family.ID != "hyena";
    }

    function isConsumableCorpseTile( _tile )
    {
        if (_tile == null || !_tile.IsCorpseSpawned || !_tile.Properties.has("Corpse"))
            return false;
        local corpse = _tile.Properties.get("Corpse");
        if (corpse == null)
            return false;
        return ("IsConsumable" in corpse) && corpse.IsConsumable;
    }

    function hasValidCorpseNearby( _actor )
    {
        if (_actor == null || !_actor.isPlacedOnMap())
            return false;
        local origin = _actor.getTile();
        if (this.isConsumableCorpseTile(origin))
            return true;
        for (local i = 0; i < 6; ++i)
        {
            if (!origin.hasNextTile(i))
                continue;
            local next = origin.getNextTile(i);
            if (::Math.abs(next.Level - origin.Level) <= 1 && this.isConsumableCorpseTile(next))
                return true;
        }
        return false;
    }

    function isUsable()
    {
        if (this.isHidden())
            return false;
        local actor = this.getRider();
        if (actor == null || actor.getCurrentProperties().IsStunned)
            return false;
        return this.skill.isUsable() && this.hasValidCorpseNearby(actor);
    }

    function getTooltip()
    {
        local ret = this.getDefaultUtilityTooltip();
        local state = this.getState();
        local heal = this.getHealAmount();
        ret.push({
            id = 10,
            type = "text",
            icon = "ui/icons/health.png",
            text = "吞食脚下或相邻格尸体，恢复 [color=" + ::Const.UI.Color.PositiveValue + "]" + heal + "[/color] 点坐骑耐久（移除尸体，不可再起尸或引爆）"
        });
        if (state != null && state.Mount.ID == "frenzied_rotten_hyena")
            ret.push({ id = 11, type = "text", icon = "ui/icons/health.png", text = "同时恢复骑手 15 点生命值" });
        local actor = this.getRider();
        if (actor != null && !this.hasValidCorpseNearby(actor))
            ret.push({ id = 12, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative("周围没有可吞食的尸体") });
        return ret;
    }

    function onVerifyTarget( _originTile, _targetTile )
    {
        if (_originTile == null || _targetTile == null)
            return false;
        if (_originTile.getDistanceTo(_targetTile) > 1 || ::Math.abs(_targetTile.Level - _originTile.Level) > 1)
            return false;
        return this.isConsumableCorpseTile(_targetTile);
    }

    function onUse( _user, _targetTile )
    {
        local state = this.getState();
        if (state == null || !state.Riding || !this.isConsumableCorpseTile(_targetTile))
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

        local heal = this.getHealAmount();
        if (::PaleSovereign.Mounts.Traits.hasTrait(state.Record,"hyena_greedy_feast")) ::PaleSovereign.Mounts.addMountFatigue(_user,-6);
        local before = state.Record.Dur;
        state.Record.Dur = ::Math.min(state.Record.DurMax, state.Record.Dur + heal);
        local gained = state.Record.Dur - before;

        local riderHealText = "";
        if (state.Mount.ID == "frenzied_rotten_hyena")
        {
            local hpBefore = _user.getHitpoints();
            _user.setHitpoints(::Math.min(_user.getHitpointsMax(), hpBefore + 15));
            local hpGained = _user.getHitpoints() - hpBefore;
            if (hpGained > 0)
                riderHealText = "，骑手恢复 [b]" + hpGained + "[/b] 点生命值";
        }

        if ("PaleSovereign" in ::getroottable() && "playFlightSkillFX" in ::PaleSovereign)
            ::PaleSovereign.playFlightSkillFX("mount_devour", _user.isPlacedOnMap() ? _user.getTile() : null, _targetTile);

        if (!_user.isHiddenToPlayer())
            ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_user) + " 的" + state.Mount.Name + "吞食了尸体，恢复 [b]" + gained + "[/b] 点坐骑耐久（" + state.Record.Dur + " / " + state.Record.DurMax + "）" + riderHealText);

        _user.getSkills().update();
        _user.setDirty(true);
        return true;
    }
});
