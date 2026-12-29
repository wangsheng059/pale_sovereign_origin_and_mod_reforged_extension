// T3 Battle Monk active: Blood-Cleansing Chant (净血圣咏).
// 4 AP / 14 Fat / Range 1 / Cooldown 2 rounds: purifies self + 1 adjacent ally of bleed/poison/fly_swarm/daze/root/fear (never Curse of Ages) + 2-turn Cleansed Zeal.
this.pale_crusader_cleanse_ally_skill <- ::inherit("scripts/skills/skill", {
    m = {
        CooldownLeft = 0
    },
    function create()
    {
        this.m.ID = "actives.pale_crusader_cleanse_ally";
        this.m.Name = "净血圣咏";
        this.m.Description = "与相邻同袍共诵苦修圣歌，同时净化自身与目标友军的中毒、流血、腐毒蝇群、茫然、定身与恐惧状态，并使双方在 2 回合内决心 +10、受到总伤害 −6% 且免疫恐惧效果。";
        this.m.Icon = "skills/pale_crusader_cleanse.png";
        this.m.IconDisabled = "skills/pale_crusader_cleanse_sw.png";
        this.m.Overlay = "pale_crusader_cleanse";
        this.m.SoundOnUse = [
            "sounds/combat/inspire_01.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.UtilityTargeted + 9;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsStacking = false;
        this.m.IsAttack = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.IsVisibleTileNeeded = false;
        this.m.ActionPointCost = 4;
        this.m.FatigueCost = 14;
        this.m.MinRange = 1;
        this.m.MaxRange = 1;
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
        if (!this.skill.onVerifyTarget(_originTile, _targetTile) || !_targetTile.IsOccupiedByActor)
            return false;
        local t = _targetTile.getEntity();
        local user = this.getContainer().getActor();
        return t != null && !::MSU.isNull(t) && t.isAlive() && !t.isDying()
            && !::MSU.isEqual(t, user) && t.isAlliedWith(user);
    }

    function purifyOne( _a )
    {
        if (_a == null || ::MSU.isNull(_a) || !_a.isAlive())
            return;
        local sk = _a.getSkills();
        foreach (id in [
            "effects.bleeding",
            "effects.spider_poison",
            "effects.goblin_poison",
            "effects.poison",
            "effects.bgp_fly_swarm",
            "effects.dazed",
            "effects.rf_dazed",
            "effects.rooted",
            "effects.net",
            "effects.web",
            "effects.horrified",
            "effects.rf_grieving_malaise",
            "effects.pale_wail_shaken",
            "effects.pale_daunted"
        ])
        {
            while (sk.hasSkill(id))
                sk.removeByID(id);
        }
        _a.getSprite("dirt").Visible = false;
        local eff = sk.getSkillByID("effects.pale_crusader_cleansed_zeal");
        if (eff != null)
            eff.m.TurnsLeft = 2;
        else
            sk.add(::new("scripts/skills/effects/pale_crusader_cleansed_zeal_effect"));
        _a.setDirty(true);
    }

    function onUse( _user, _targetTile )
    {
        local target = _targetTile.getEntity();
        if (target == null || ::MSU.isNull(target) || !target.isAlive())
            return false;
        this.m.CooldownLeft = 3;
        local beforeCleanse=::Elemental.cleanCount(_user)+::Elemental.cleanCount(target);
        this.purifyOne(_user);
        this.purifyOne(target);
        if (beforeCleanse>::Elemental.cleanCount(_user)+::Elemental.cleanCount(target))
            ::Elemental.support(_user,this,[_user,target],2,5,8);
        ::PaleSovereign.playCrusaderSkillFX("cleanse_ally", _user.isPlacedOnMap() ? _user.getTile() : null, _targetTile);
        return true;
    }
});
