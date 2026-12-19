// Spawns Pale Crusader roaming patrol and crusade armies across Stages 0, 1, and 2.
this.pale_crusader_send_patrol_action <- ::inherit("scripts/factions/faction_action", {
    m = {},

    function create()
    {
        this.m.ID = "pale_crusader_send_patrol_action";
        this.m.Cooldown = 0.75 * ::World.getTime().SecondsPerDay;
        this.m.IsSettlementsRequired = true;
        this.faction_action.create();
    }

    function onUpdate( _faction )
    {
        if (!::PaleSovereign.isCrusadersEnabled())
            return;
        local caps = ::PaleSovereign.crusaderPartyCaps();
        if (_faction.getUnits().len() >= caps.MaxUnits)
            return;
        if (!::PaleSovereign.isCrusaderPatrolCooldownReady())
            return;
        if (_faction.getSettlements().len() == 0)
            return;
        this.m.Score = 15;
    }

    function onClear()
    {
    }

    function onExecute( _faction )
    {
        local party = ::PaleSovereign.spawnCrusaderRoamingPatrol(_faction, this.getScaledDifficultyMult());
        if (party != null)
        {
            local cdDays = ::PaleSovereign.crusaderPatrolSpawnCooldownDays();
            ::PaleSovereign.setCrusaderPatrolCooldown(cdDays);
            this.m.Cooldown = cdDays * ::World.getTime().SecondsPerDay;
        }
    }
});
