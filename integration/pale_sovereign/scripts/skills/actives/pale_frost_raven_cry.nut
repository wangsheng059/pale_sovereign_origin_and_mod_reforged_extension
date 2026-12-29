// Draugr Frost Raven Mental/Frost Skill: (4 AP, 16 Fatigue, 2T CD, range 1-4 cross-layer: applies rf_grave_chill + 2T -10 Resolve)
this.pale_frost_raven_cry <- ::inherit("scripts/skills/skill", {
    m = {
        CooldownLeft = 0,
        IsSpell = true,
        IsPaleNonPhysical = true
    },

    function create()
    {
        this.m.ID = "actives.pale_frost_raven_cry";
        this.m.Name = "寒鸦鸣";
        this.m.Description = "霜翼渡鸦发出裹挟墓穴冻雾的凄厉鸦啼（可跨层施放），令目标染上【墓森骨寒】并削减 10 点决心。";
        this.m.Icon = "skills/pale_frost_raven_cry.png";
        this.m.IconDisabled = "skills/pale_frost_raven_cry_sw.png";
        this.m.Overlay = "pale_frost_raven_cry";
        this.m.SoundOnUse = [
            "sounds/pale/flight/raven_idle_01.wav",
            "sounds/pale/flight/raven_idle_02.wav"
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
            icon = "ui/icons/special.png",
            text = "施加【墓森骨寒】与 2 回合 " + ::MSU.Text.colorNegative("−10") + " 决心"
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
            ::PaleSovereign.playFlightSkillFX("frost_raven_cry", _user.isPlacedOnMap() ? _user.getTile() : null, _targetTile);
        local upg = null;
        try
        {
            local bodyItem = target.getItems() != null ? target.getItems().getItemAtSlot(::Const.ItemSlot.Body) : null;
            if (bodyItem != null)
                upg = bodyItem.getUpgrade();
        }
        catch (_e) {}
        if (upg == null || upg.getID() != "armor_upgrade.frost_eagle_cloak")
        {
            target.getSkills().add(::new("scripts/skills/effects/rf_grave_chill_effect"));
        }
        target.getSkills().add(::new("scripts/skills/effects/pale_frost_raven_chill_effect"));
        local before=target.getMoraleState();
        target.checkMorale(-1, -5, ::Const.MoraleCheckType.MentalAttack);
        if (::Elemental.enabled() && ::Elemental.alive(target) && target.getMoraleState()<before)
            ::Elemental.deal(target,_user,this,3,::Math.rand(4,6),"echo",-1,false);
        return true;
    }
});
