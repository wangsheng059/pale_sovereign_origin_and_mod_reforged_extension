// Mounted Vampiric Bat Innate Skill: (4 AP, 14 mount fatigue, 2T CD, range 1-4 cross-layer: applies 2T -15 Resolve + negative morale check)
this.pale_mount_bat_shriek <- ::inherit("scripts/skills/skill", {
    m = {
        CooldownLeft = 0,
        IsSpell = true,
        IsPaleNonPhysical = true
    },

    function create()
    {
        this.m.ID = "actives.pale_mount_bat_shriek";
        this.m.Name = "血啸";
        this.m.Description = "驱使吸血巨蝠向 1–4 格内目标发出刺耳血啸（可跨层施放），施加 2 回合【血啸惊魂】（−15 决心）并触发负面士气检定。";
        this.m.Icon = "skills/pale_mount_bat_shriek.png";
        this.m.IconDisabled = "skills/pale_mount_bat_shriek_sw.png";
        this.m.Overlay = "pale_mount_bat_shriek";
        this.m.SoundOnUse = [
            "sounds/pale/flight/bat_idle_01.wav",
            "sounds/pale/flight/bat_idle_02.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.UtilityTargeted + 5;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsStacking = false;
        this.m.IsAttack = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.ActionPointCost = 4;
        this.m.FatigueCost = 0;
        this.m.MinRange = 1;
        this.m.MaxRange = 4;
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
        return state.Mount.ID != "vampiric_bat_mount";
    }

    function getMountFatigueCost()
    {
        return 14;
    }

    function getFatigueCost()
    {
        return 0;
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
            icon = "ui/icons/fatigue.png",
            text = "消耗坐骑疲劳 " + ::MSU.Text.colorNegative("" + mFat) + " 点（骑手 0 疲劳）"
        });
        ret.push({
            id = 7,
            type = "text",
            icon = "ui/icons/bravery.png",
            text = "对 1–4 格目标施加 2 回合【血啸惊魂】（" + ::MSU.Text.colorNegative("−15") + " 决心）并触发负面士气检定"
        });
        local actor = this.getRider();
        if (this.m.CooldownLeft > 0)
            ret.push({ id = 11, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative("还需冷却 " + this.m.CooldownLeft + " 回合") });
        else if (actor != null && ::PaleSovereign.Mounts.getMountFatigueAvailable(actor) < mFat)
            ret.push({ id = 11, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative("不能使用：" + ::PaleSovereign.Mounts.mountTiredText(actor, mFat)) });
        return ret;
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
        if (target.getMoraleState() == ::Const.MoraleState.Ignore)
            return false;
        local actor = this.getRider();
        return actor != null && !target.isAlliedWith(actor);
    }

    function onUse( _user, _targetTile )
    {
        local state = this.getState();
        if (state == null || !state.Riding || !_targetTile.IsOccupiedByActor)
            return false;
        local target = _targetTile.getEntity();
        this.m.CooldownLeft = 2;
        ::PaleSovereign.Mounts.addMountFatigue(_user, this.getMountFatigueCost());
        if ("PaleSovereign" in ::getroottable() && "playFlightSkillFX" in ::PaleSovereign)
            ::PaleSovereign.playFlightSkillFX("bat_shriek", _user.isPlacedOnMap() ? _user.getTile() : null, _targetTile);
        target.getSkills().add(::new("scripts/skills/effects/pale_bat_shrieked_effect"));
        local before=target.getMoraleState();
        target.checkMorale(-1, -15, ::Const.MoraleCheckType.MentalAttack);
        if (::Elemental.enabled() && ::Elemental.alive(target) && target.getMoraleState()<before)
            ::Elemental.deal(target,_user,this,7,::Math.rand(4,6),"echo",-1,false);
        if (!target.isHiddenToPlayer())
        {
            this.spawnIcon("status_effect_81", _targetTile);
        }
        _user.getSkills().update();
        return true;
    }
});
