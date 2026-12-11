// Unrooted Ghost racial skill modeled after Reforged ghost_racial (without passive armor-ignoring attacks).
this.pale_ghost_racial <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = "racial.pale_ghost";
        this.m.Name = "无根灵体";
        this.m.Description = "介于虚实之间的无根游魂。距离攻击者越远越难捕捉，全地形 2 AP 漂浮移动且可跨 3 级高差，免疫流血、毒素、击退抓取、定身、昏迷、缴械、火焰、夜战惩罚与临时创伤。";
        this.m.Icon = "skills/pale_ghost_ward_status.png";
        this.m.Type = ::Const.SkillType.Racial;
        this.m.Order = ::Const.SkillOrder.Last;
        this.m.IsActive = false;
        this.m.IsStacking = false;
        this.m.IsHidden = false;
        this.m.IsSerialized = false;
    }

    function getTooltip()
    {
        local ret = this.skill.getTooltip();
        ret.push({ id = 10, type = "text", icon = "ui/icons/melee_defense.png", text = "受击时，距离攻击者每超过 1 格，近战防御与远程防御各 +10。" });
        ret.push({ id = 11, type = "text", icon = "ui/icons/action_points.png", text = "全地形 2 AP 漂浮移动，可跨越 3 级高差。" });
        ret.push({ id = 12, type = "text", icon = "ui/icons/special.png", text = "免疫流血、毒素、击退与抓取、定身、昏迷、缴械、火焰、夜战惩罚、常规士气变化与临时创伤；阵亡后直接化雾消散，不留尸骸且无法被复活。" });
        return ret;
    }

    function applyMovementProfile()
    {
        if (this.getContainer() == null)
            return;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor))
            return;
        actor.m.ActionPointCosts = ::Const.SameMovementAPCost;
        actor.m.MaxTraversibleLevels = 3;
        actor.m.BloodType = ::Const.BloodType.None;
    }

    function onAdded()
    {
        this.applyMovementProfile();
    }

    function onCombatStarted()
    {
        this.applyMovementProfile();
    }

    function onUpdate( _properties )
    {
        _properties.IsImmuneToBleeding = true;
        _properties.IsImmuneToPoison = true;
        _properties.IsImmuneToKnockBackAndGrab = true;
        _properties.IsImmuneToStun = true;
        _properties.IsImmuneToRoot = true;
        _properties.IsImmuneToDisarm = true;
        _properties.IsImmuneToFire = true;
        _properties.IsAffectedByNight = false;
        _properties.IsAffectedByInjuries = false;
        _properties.IsAffectedByFreshInjuries = false;
        _properties.IsAffectedByDyingAllies = false;
        _properties.IsAffectedByFleeingAllies = false;
        _properties.IsAffectedByLosingHitpoints = false;
    }

    function onBeingAttacked( _attacker, _skill, _properties )
    {
        if (_attacker == null || ::MSU.isNull(_attacker) || this.getContainer() == null)
            return;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || !actor.isPlacedOnMap() || !_attacker.isPlacedOnMap())
            return;
        local dist = actor.getTile().getDistanceTo(_attacker.getTile());
        if (dist >= 2)
        {
            local bonus = (dist - 1) * 10;
            _properties.MeleeDefense += bonus;
            _properties.RangedDefense += bonus;
        }
    }
});
