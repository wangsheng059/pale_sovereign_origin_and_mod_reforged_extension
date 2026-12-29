// T4 Paladin Exemplar & Boss Grandmaster active: Holy Inspiration (圣佑激励).
// 4 AP / 20 Fat / Range 1-2 / Max 2 uses per battle -> restores 22 Fatigue, boosts morale, grants 2-turn Holy Prayer (+15 MSkill, +3 AP).
this.pale_crusader_inspiration_skill <- ::inherit("scripts/skills/skill", {
    m = {
        UsesLeft = 2,
        MaxUses = 2
    },
    function create()
    {
        this.m.ID = "actives.pale_crusader_inspiration";
        this.m.Name = "圣佑激励";
        this.m.Description = "高举祝圣兵刃振奋同袍：为 1-2 格内一名友军恢复 22 点疲劳、提振士气并赋予 2 回合【圣祈】（近战技能 +15、行动点 +3，每场限用 2 次）。";
        this.m.Icon = "skills/pale_crusader_inspiration.png";
        this.m.IconDisabled = "skills/pale_crusader_inspiration_sw.png";
        this.m.Overlay = "pale_crusader_inspiration";
        this.m.SoundOnUse = [
            "sounds/combat/inspire_01.wav",
            "sounds/combat/inspire_02.wav"
        ];
        this.m.Type = ::Const.SkillType.Active;
        this.m.Order = ::Const.SkillOrder.UtilityTargeted + 12;
        this.m.IsSerialized = false;
        this.m.IsActive = true;
        this.m.IsTargeted = true;
        this.m.IsStacking = false;
        this.m.IsAttack = false;
        this.m.IsIgnoredAsAOO = true;
        this.m.IsVisibleTileNeeded = false;
        this.m.ActionPointCost = 4;
        this.m.FatigueCost = 20;
        this.m.MinRange = 1;
        this.m.MaxRange = 2;
        this.m.MaxLevelDifference = 4;
    }

    function addResources()
    {
        this.skill.addResources();
        ::Tactical.addResource("gfx/pale_crusader_fx.png");
    }

    function onCombatStarted() { this.m.UsesLeft = this.m.MaxUses; }

    function isUsable()
    {
        return this.m.UsesLeft > 0 && this.skill.isUsable();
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

    function onUse( _user, _targetTile )
    {
        local target = _targetTile.getEntity();
        if (target == null || ::MSU.isNull(target) || !target.isAlive())
            return false;
        this.m.UsesLeft = ::Math.max(0, this.m.UsesLeft - 1);
        target.setFatigue(::Math.max(0, target.getFatigue() - 22));
        if (target.getMoraleState() != ::Const.MoraleState.Ignore)
            target.checkMorale(1, 17);
        local eff = target.getSkills().getSkillByID("effects.pale_crusader_holy_prayer");
        local hadPrayer = eff != null;
        if (eff != null)
            eff.m.TurnsLeft = 2;
        else
            target.getSkills().add(::new("scripts/skills/effects/pale_crusader_holy_prayer_effect"));
        target.getSkills().update();
        if (!hadPrayer && !target.isTurnDone())
            target.setActionPoints(::Math.min(target.getActionPointsMax(), target.getActionPoints() + 3));
        target.setDirty(true);
        ::PaleSovereign.playCrusaderSkillFX("inspiration", _user.isPlacedOnMap() ? _user.getTile() : null, _targetTile);
        local bonus=target.getSkills().getSkillByID("effects.pale_crusader_holy_prayer");
        if (bonus!=null) bonus.m.FHSpent <- false;
        return true;
    }
});
