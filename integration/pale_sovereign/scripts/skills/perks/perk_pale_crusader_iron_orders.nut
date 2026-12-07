// Faction-relative Iron Orders for Crusader Priests & High Priests (4-tile allies get +25 Init, +5 MSkill/RSkill for Rounds 1-2).
this.perk_pale_crusader_iron_orders <- ::inherit("scripts/skills/skill", {
    m = {
        Radius = 4,
        IsPending = false
    },
    function create()
    {
        this.m.ID = "perk.pale_crusader_iron_orders";
        this.m.Name = "军令如山";
        this.m.Description = "战斗开始时向周围 4 格内所有同盟友军颁布圣战军令，使其在前 2 回合内主动值 +25、近战与远程技能 +5。";
        this.m.Icon = "ui/perks/perk_bgp_iron_orders.png";
        this.m.Type = ::Const.SkillType.Perk;
        this.m.Order = ::Const.SkillOrder.Perk;
    }

    function issueOrders()
    {
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || !actor.isAlive() || !actor.isPlacedOnMap())
            return false;
        local myTile = actor.getTile();
        foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (a == null || ::MSU.isNull(a) || !a.isAlive() || !a.isPlacedOnMap())
                continue;
            if (!a.isAlliedWith(actor) || a.getTile().getDistanceTo(myTile) > this.m.Radius)
                continue;
            if (!a.getSkills().hasSkill("effects.bgp_iron_orders"))
                a.getSkills().add(::new("scripts/skills/effects/bgp_iron_orders_effect"));
        }
        return true;
    }

    function onCombatStarted()
    {
        this.m.IsPending = !this.issueOrders();
    }

    function onNewRound()
    {
        if (this.m.IsPending)
            this.m.IsPending = !this.issueOrders();
    }

    function onTurnStart()
    {
        if (this.m.IsPending)
            this.m.IsPending = !this.issueOrders();
    }

    function onCombatFinished()
    {
        this.skill.onCombatFinished();
        this.m.IsPending = false;
    }
});
