// Spawns targeted Pale Crusader Inquisition hunting squads in Stages 1 and 2 using region anchors (no per-frame lock-on).
this.pale_crusader_send_inquisition_action <- ::inherit("scripts/factions/faction_action", {
    m = {},

    function create()
    {
        this.m.ID = "pale_crusader_send_inquisition_action";
        this.m.Cooldown = 3.5 * ::World.getTime().SecondsPerDay;
        this.m.IsSettlementsRequired = true;
        this.faction_action.create();
    }

    function onUpdate( _faction )
    {
        if (!::PaleSovereign.isCrusadersEnabled())
            return;
        local stage = ::PaleSovereign.crusaderStage();
        if (stage < 1)
            return;
        local caps = ::PaleSovereign.crusaderPartyCaps();
        if (_faction.getUnits().len() >= caps.MaxUnits)
            return;
        if (::PaleSovereign.countCrusaderInquisitionUnits(_faction) >= caps.MaxHunters)
            return;
        if (!::PaleSovereign.isCrusaderHuntCooldownReady())
            return;
        this.m.Score = 25;
    }

    function onClear()
    {
    }

    function onExecute( _faction )
    {
        local mult = this.getScaledDifficultyMult() * ::PaleSovereign.crusaderIntensityMult();
        local party = ::PaleSovereign.spawnInquisitionHunterSquad(_faction, mult, false);
        if (party != null)
        {
            ::PaleSovereign.setCrusaderHuntCooldown(3.5);
            this.m.Cooldown = 3.5 * ::World.getTime().SecondsPerDay;
        }
    }
});
