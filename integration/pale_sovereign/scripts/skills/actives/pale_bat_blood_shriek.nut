// Solo Vampiric Bat Mental Skill: (4 AP, 16 Fatigue, 2T CD, range 1-4 cross-layer: applies 2T -15 Resolve + negative morale check)
this.pale_bat_blood_shriek <- ::inherit("scripts/skills/skill", {
    m = {
        CooldownLeft = 0,
        IsSpell = true,
        IsPaleNonPhysical = true
    },

    function create()
    {
        this.m.ID = "actives.pale_bat_blood_shriek";
        this.m.Name = "血啸";
        this.m.Description = "吸血巨蝠发出撕裂夜空的高频声波尖啸（可在空中跨层施放），削减目标 15 点决心并触发负面士气检定。";
        this.m.Icon = "skills/pale_bat_shriek.png";
        this.m.IconDisabled = "skills/pale_bat_shriek_sw.png";
        this.m.Overlay = "pale_bat_shriek";
        this.m.SoundOnUse = [
            "sounds/pale/flight/bat_idle_01.wav",
            "sounds/pale/flight/bat_idle_02.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.UtilityTargeted;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsStacking = false;
        this.m.IsAttack = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.ActionPointCost = 4;
        this.m.FatigueCost = 16;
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
        local ret = this.getDefaultUtilityTooltip();
        ret.push({
            id = 6,
            type = "text",
            icon = "ui/icons/vision.png",
            text = "施放距离为 " + ::MSU.Text.colorPositive("4") + " 格（可跨层作用于地面或升空敌人）"
        });
        ret.push({
            id = 7,
            type = "text",
            icon = "ui/icons/bravery.png",
            text = "施加 2 回合【血啸惊魂】（" + ::MSU.Text.colorNegative("−15") + " 决心）并触发一次负面士气检定"
        });
        if (this.m.CooldownLeft > 0)
            ret.push({ id = 9, type = "text", icon = "ui/tooltips/warning.png", text = ::MSU.Text.colorNegative("还需冷却 " + this.m.CooldownLeft + " 回合") });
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
        return !target.isAlliedWith(this.getContainer().getActor());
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
        return true;
    }
});
