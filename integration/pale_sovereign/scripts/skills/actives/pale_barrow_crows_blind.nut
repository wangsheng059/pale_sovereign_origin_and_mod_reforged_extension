// Barrow Crows Harass Skill: (3 AP, 10 Fatigue, 1T CD, range 1-4 cross-layer: applies 1T -2 Vision & -5 RDef)
this.pale_barrow_crows_blind <- ::inherit("scripts/skills/skill", {
    m = {
        CooldownLeft = 0,
        IsSpell = true,
        IsPaleNonPhysical = true
    },

    function create()
    {
        this.m.ID = "actives.pale_barrow_crows_blind";
        this.m.Name = "遮目";
        this.m.Description = "驱遣一团腐羽黑鸦掠向 1–4 格内的敌人（可跨层施放），遮蔽其视野并削弱其远程防御 1 回合。";
        this.m.Icon = "skills/pale_crow_blind.png";
        this.m.IconDisabled = "skills/pale_crow_blind_sw.png";
        this.m.Overlay = "pale_crow_blind";
        this.m.SoundOnUse = [
            "sounds/pale/flight/crow_swarm_idle_01.wav",
            "sounds/pale/flight/crow_swarm_idle_02.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.UtilityTargeted;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsStacking = false;
        this.m.IsAttack = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.ActionPointCost = 3;
        this.m.FatigueCost = 10;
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
            text = "施加 1 回合【群鸦遮目】（" + ::MSU.Text.colorNegative("−2") + " 视野，" + ::MSU.Text.colorNegative("−5") + " 远程防御）"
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

        this.m.CooldownLeft = 1;
        if ("PaleSovereign" in ::getroottable() && "playFlightSkillFX" in ::PaleSovereign)
            ::PaleSovereign.playFlightSkillFX("crows_blind", _user.isPlacedOnMap() ? _user.getTile() : null, _targetTile);
        target.getSkills().add(::new("scripts/skills/effects/pale_crow_blinded_effect"));
        if (!target.isHiddenToPlayer())
        {
            this.spawnIcon("status_effect_52", _targetTile);
        }
        return true;
    }
});
