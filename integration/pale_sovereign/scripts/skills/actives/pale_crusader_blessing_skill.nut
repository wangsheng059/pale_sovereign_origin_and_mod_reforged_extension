// T3 Priest & T4 High Priest active: Consecrated Blessing (圣佑祷文).
// Explicitly NEVER cleanses Mentor's Curse of Ages (effects.bgp_curse_of_ages)!
this.pale_crusader_blessing_skill <- ::inherit("scripts/skills/skill", {
    m = {
        CooldownLeft = 0,
        IsHighPriest = false
    },
    function create()
    {
        this.m.ID = "actives.pale_crusader_blessing";
        this.m.Name = "圣佑祷文";
        this.m.Description = "诵念净世祝祷，驱散一名友军身上的流血、中毒、睡眠、茫然与定身（无法驱散岁月诅咒），并赋予 2 回合【圣佑】。冷却 2 回合。";
        this.m.Icon = "skills/pale_crusader_blessing.png";
        this.m.IconDisabled = "skills/pale_crusader_blessing_sw.png";
        this.m.Overlay = "pale_crusader_blessing";
        this.m.SoundOnUse = [
            "sounds/combat/inspire_01.wav",
            "sounds/combat/inspire_02.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.UtilityTargeted + 10;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsStacking = false;
        this.m.IsAttack = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.IsVisibleTileNeeded = false;
        this.m.ActionPointCost = 4;
        this.m.FatigueCost = 18;
        this.m.MinRange = 1;
        this.m.MaxRange = 5;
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

    function onVerifyTarget( _originTile, _targetTile )
    {
        if (!this.skill.onVerifyTarget(_originTile, _targetTile))
            return false;
        if (!_targetTile.IsOccupiedByActor)
            return false;
        local t = _targetTile.getEntity();
        return t != null && !::MSU.isNull(t) && t.isAlive() && !t.isDying() && t.isAlliedWith(this.getContainer().getActor());
    }

    function cleanseTarget( _target )
    {
        local sk = _target.getSkills();
        // Strictly whitelist cleansable debuffs; NEVER touch effects.bgp_curse_of_ages!
        foreach (debuffID in [
            "effects.bleeding",
            "effects.spider_poison",
            "effects.goblin_poison",
            "effects.poison",
            "effects.sleeping",
            "effects.dazed",
            "effects.rf_dazed",
            "effects.rooted",
            "effects.net",
            "effects.web"
        ])
        {
            while (sk.hasSkill(debuffID))
                sk.removeByID(debuffID);
        }
        _target.getSprite("dirt").Visible = false;
    }

    function onUse( _user, _targetTile )
    {
        local target = _targetTile.getEntity();
        if (target == null || ::MSU.isNull(target) || !target.isAlive())
            return false;
        this.m.CooldownLeft = 3; // Two full intervening rounds.
        local beforeCleanse=::Elemental.cleanCount(target);
        this.cleanseTarget(target);
        local extra=beforeCleanse>::Elemental.cleanCount(target) ? 3 : 0;

        local eff = target.getSkills().getSkillByID("effects.pale_crusader_blessed");
        if (eff == null)
        {
            eff = ::new("scripts/skills/effects/pale_crusader_blessed_effect");
            eff.m.MeleeBonus = this.m.IsHighPriest ? 12 : 10;
            target.getSkills().add(eff);
        }
        else
        {
            eff.m.TurnsLeft = 2;
            eff.m.MeleeBonus = ::Math.max(eff.m.MeleeBonus, this.m.IsHighPriest ? 12 : 10);
        }
        target.setDirty(true);
        ::PaleSovereign.playCrusaderSkillFX("blessing", _user.isPlacedOnMap() ? _user.getTile() : null, _targetTile);

        if (!_user.isHiddenToPlayer() || !target.isHiddenToPlayer())
            ::Tactical.EventLog.log(::Const.UI.getColorizedEntityName(_user) + " 向 " + ::Const.UI.getColorizedEntityName(target) + " 诵下【圣佑祷文】！");
        ::Elemental.support(_user,this,[target],1,(this.m.IsHighPriest ? 8 : 6)+extra,(this.m.IsHighPriest ? 12 : 9)+extra);
        return true;
    }
});
