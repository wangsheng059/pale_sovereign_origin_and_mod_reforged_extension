// Visible aura source granted by Legendary Radiant Scepter (圣廷辉耀大权杖):
// - Turn start: restores 3 Fatigue to self and all allies within 2 tiles.
// - Passive aura: grants +6 Resolve to all allies within 4 tiles (non-stacking, works for both living & desecrated undead/mentor).
this.pale_crusader_radiant_scepter_effect <- ::inherit("scripts/skills/skill", {
    m = {},

    function create()
    {
        this.m.ID = "effects.pale_crusader_radiant_scepter";
        this.m.Name = "辉耀圣焰";
        this.m.Description = "圣廷辉耀大权杖散溢不熄圣光：每回合行动初令周围 2 格内友军（含自身）恢复 3 点疲劳值，并为 4 格内友军提供 +6 决心（不叠加）。";
        this.m.Icon = "skills/pale_crusader_aura_t4.png";
        this.m.Type = ::Const.SkillType.StatusEffect;
        this.m.Order = ::Const.SkillOrder.Item;
        this.m.IsActive = false;
        this.m.IsHidden = false;
        this.m.IsStacking = false;
        this.m.IsRemovedAfterBattle = false;
        this.m.IsSerialized = false;
    }

    function getTooltip()
    {
        return [
            { id = 1, type = "title", text = this.getName() },
            { id = 2, type = "description", text = this.getDescription() },
            { id = 10, type = "text", icon = "ui/icons/fatigue.png", text = "每回合开始：自身及 2 格内友军恢复 [color=" + ::Const.UI.Color.PositiveValue + "]3[/color] 点疲劳值" },
            { id = 11, type = "text", icon = "ui/icons/bravery.png", text = "光环：4 格内友军获得 [color=" + ::Const.UI.Color.PositiveValue + "]+6[/color] 决心（不叠加）" }
        ];
    }

    function syncAura()
    {
        if (!("State" in ::Tactical) || ::Tactical.State == null || !("Entities" in ::Tactical) || ::Tactical.Entities == null)
            return;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || !actor.isAlive() || !actor.isPlacedOnMap())
            return;
        foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying() || !a.isPlacedOnMap())
                continue;
            if (!a.isAlliedWith(actor))
                continue;
            if (!a.getSkills().hasSkill("effects.pale_crusader_radiant_scepter_buff"))
                a.getSkills().add(::new("scripts/skills/effects/pale_crusader_radiant_scepter_buff"));
            else
                a.setDirty(true);
        }
    }

    function markAlliesDirty()
    {
        if (!("Entities" in ::Tactical) || ::Tactical.Entities == null)
            return;
        foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (a != null && !::MSU.isNull(a) && a.isAlive())
                a.setDirty(true);
        }
    }

    function onCombatStarted() { this.syncAura(); }
    function onNewRound() { this.syncAura(); }
    function onMovementFinished( _tile ) { this.syncAura(); }

    function onTurnStart()
    {
        this.syncAura();
        if (!("State" in ::Tactical) || ::Tactical.State == null || !("Entities" in ::Tactical) || ::Tactical.Entities == null)
            return;
        local actor = this.getContainer().getActor();
        if (actor == null || ::MSU.isNull(actor) || !actor.isAlive() || !actor.isPlacedOnMap())
            return;
        local myTile = actor.getTile();
        foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (a == null || ::MSU.isNull(a) || !a.isAlive() || a.isDying() || !a.isPlacedOnMap())
                continue;
            if (!a.isAlliedWith(actor))
                continue;
            if (a.getTile().getDistanceTo(myTile) <= 2)
            {
                a.setFatigue(::Math.max(0, a.getFatigue() - 3));
                a.setDirty(true);
            }
        }
    }

    function onRemoved() { this.markAlliesDirty(); }
    function onDeath( _fatalityType ) { this.markAlliesDirty(); }
});
