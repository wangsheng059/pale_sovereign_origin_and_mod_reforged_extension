// Dynamic non-stacking receiver for Crusader T3 / T4 Auras (strictly takes highest active tier; vanishes immediately when caster dies).
this.pale_crusader_aura_receiver_effect <- ::inherit("scripts/skills/skill", {
    m = {
        ActiveTier = 0
    },
    function create()
    {
        this.m.ID = "effects.pale_crusader_aura_receiver";
        this.m.Name = "净世圣光庇护";
        this.m.Description = "沐浴在圣职人员的祈祷光环之下。";
        this.m.Icon = "skills/pale_crusader_aura_t3.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = true;
        this.m.IsSerialized = false;
    }

    function computeActiveTier()
    {
        if (!("State" in ::Tactical) || ::Tactical.State == null || !("Entities" in ::Tactical) || ::Tactical.Entities == null)
            return 0;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || !actor.isAlive() || actor.isDying() || !actor.isPlacedOnMap())
            return 0;
        local myTile = actor.getTile();
        local best = 0;
        foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying() || !a.isPlacedOnMap() || !a.isAlliedWith(actor))
                continue;
            local dist = a.getTile().getDistanceTo(myTile);
            local t4 = a.getSkills().getSkillByID("effects.pale_crusader_aura_t4");
            if (t4 != null && dist <= t4.getEffectiveRadius())
                return 4;
            local t3 = a.getSkills().getSkillByID("effects.pale_crusader_aura_t3");
            if (t3 != null && dist <= t3.m.Radius)
                best = 3;
        }
        return best;
    }

    function isHidden()
    {
        return this.m.ActiveTier == 0;
    }

    function getName()
    {
        return this.m.ActiveTier == 4 ? "净世圣域庇护" : "祝圣祈祷庇护";
    }

    function isAltarLost()
    {
        return "FH" in ::PaleSovereign && "brokenObjective" in ::PaleSovereign.FH &&
            ::PaleSovereign.FH.brokenObjective("altar") && !this.getContainer().getActor().isAlliedWithPlayer();
    }
    function getTooltip()
    {
        if (this.m.ActiveTier == 4)
        {
            return [
                { id = 1, type = "title", text = "净世圣域庇护" },
                { id = 2, type = "description", text = "受大审判官或红衣主教的净世圣域笼罩。" },
                { id = 10, type = "text", icon = "ui/icons/bravery.png", text = "决心 +15，近战防御 +5，远程防御 +5，失败士气 50% 重掷，"+(this.isAltarLost()?"祭坛已毁":"对亡灵伤害 +8%") }
            ];
        }
        return [
            { id = 1, type = "title", text = "祝圣祈祷庇护" },
            { id = 2, type = "description", text = "受圣教牧师的祈祷光环笼罩。" },
            { id = 10, type = "text", icon = "ui/icons/bravery.png", text = "决心 +10，近战防御 +3，远程防御 +3，抗恐决心 +8，"+(this.isAltarLost()?"祭坛已毁":"对亡灵伤害 +5%")+"，回合初消除 1 层流血" }
        ];
    }

    function onUpdate( _properties )
    {
        this.m.ActiveTier = this.computeActiveTier();
        if (this.m.ActiveTier == 4)
        {
            this.m.Icon = "skills/pale_crusader_aura_t4.png";
            _properties.Bravery += 15;
            _properties.MeleeDefense += 5;
            _properties.RangedDefense += 5;

            if (_properties.RerollMoraleChance < 50)
                _properties.RerollMoraleChance = 50;
        }
        else if (this.m.ActiveTier == 3)
        {
            this.m.Icon = "skills/pale_crusader_aura_t3.png";
            _properties.Bravery += 10;
            _properties.MeleeDefense += 3;
            _properties.RangedDefense += 3;
            _properties.MoraleCheckBravery[::Const.MoraleCheckType.MentalAttack] += 8;
        }
    }

    function onAnySkillUsed( _skill, _targetEntity, _properties )
    {
        if (this.m.ActiveTier == 0 || _skill == null || !_skill.isAttack() || _targetEntity == null)
            return;
        if (!this.isAltarLost() && ::PaleSovereign.isUndeadTarget(_targetEntity))
            _properties.DamageTotalMult *= (this.m.ActiveTier == 4 ? 1.08 : 1.05);
    }

    function onTurnStart()
    {
        local tier = this.computeActiveTier();
        if (tier >= 3)
        {
            local bleed = this.getContainer().getSkillByID("effects.bleeding");
            if (bleed != null)
                bleed.removeSelf();
        }
    }
});
