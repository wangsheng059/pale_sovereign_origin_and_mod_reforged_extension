// Enemy-safe Abyssal Resonance for Davkul Prophet (4 tiles, 65% Bravery / 50% MDef) & High Priest (6 tiles, 70% Bravery / 50% MDef).
// Strictly applies ONLY to allied non-player factions, never to Player / PlayerAnimals.
this.perk_pale_davkul_abyssal_resonance <- ::inherit("scripts/skills/skill", {
    m = {
        Radius = 4,
        BraveryRatio = 0.65,
        MDefRatio = 0.50
    },
    function create()
    {
        this.m.ID = "perk.pale_davkul_abyssal_resonance";
        this.m.Name = "深渊共鸣";
        this.m.Description = "达库尔的黑暗意志通过高阶祭司笼罩周遭信徒，使其决心与近战防御保底抬升至祭司的一定比例。";
        this.m.Icon = "ui/perks/perk_bgp_abyssal_resonance.png";
        this.m.Type = ::Const.SkillType.Perk;
        this.m.Order = ::Const.SkillOrder.Perk;
    }

    function syncAllies()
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
            local af = a.getFaction();
            if (af == ::Const.Faction.Player || af == ::Const.Faction.PlayerAnimals)
                continue;
            if (!a.getSkills().hasSkill("effects.pale_davkul_resonance_aura"))
                a.getSkills().add(::new("scripts/skills/effects/pale_davkul_resonance_aura_effect"));
            else
                a.setDirty(true);
        }
    }

    function onCombatStarted() { this.syncAllies(); }
    function onNewRound() { this.syncAllies(); }
    function onTurnStart() { this.syncAllies(); }
    function onMovementFinished( _tile ) { this.syncAllies(); }

    function onDeath( _fatalityType )
    {
        if (!("Entities" in ::Tactical) || ::Tactical.Entities == null)
            return;
        foreach (a in ::Tactical.Entities.getAllInstancesAsArray())
        {
            if (a != null && !::MSU.isNull(a) && a.isAlive())
                a.setDirty(true);
        }
    }
});
