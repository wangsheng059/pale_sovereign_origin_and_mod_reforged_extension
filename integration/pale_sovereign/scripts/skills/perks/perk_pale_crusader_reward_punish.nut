// Faction-relative Reward and Punish for T4 High Priest & Boss Cardinal.
this.perk_pale_crusader_reward_punish <- ::inherit("scripts/skills/skill", {
    m = {
        Radius = 4,
        FatigueRecovered = 8
    },
    function create()
    {
        this.m.ID = "perk.pale_crusader_reward_punish";
        this.m.Name = "赏罚分明";
        this.m.Description = "4 格内的同盟友军每次斩杀敌人时，立即恢复 8 点疲劳值并获得 +15 决心的士气提振检定。";
        this.m.Icon = "ui/perks/perk_bgp_reward_punish.png";
        this.m.Type = ::Const.SkillType.Perk;
        this.m.Order = ::Const.SkillOrder.Perk;
    }

    function onOtherActorDeath( _killer, _victim, _skill, _deathTile, _corpseTile, _fatalityType )
    {
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || !actor.isAlive() || !actor.isPlacedOnMap())
            return;
        if (_killer == null || ::MSU.isNull(_killer) || !_killer.isAlive() || !_killer.isPlacedOnMap() || _victim == null)
            return;
        if (!_killer.isAlliedWith(actor) || _victim.isAlliedWith(actor))
            return;
        if (_killer.getTile().getDistanceTo(actor.getTile()) > this.m.Radius)
            return;

        _killer.setFatigue(::Math.max(0, _killer.getFatigue() - this.m.FatigueRecovered));
        if (_killer.getMoraleState() != ::Const.MoraleState.Ignore)
            _killer.checkMorale(1, 15);
        _killer.setDirty(true);
    }
});
