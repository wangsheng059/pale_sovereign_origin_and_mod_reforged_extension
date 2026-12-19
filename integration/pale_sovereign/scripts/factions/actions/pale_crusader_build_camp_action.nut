// Near-town non-blocking camp builder for Pale Crusaders (Outpost & Bastion).
this.pale_crusader_build_camp_action <- ::inherit("scripts/factions/faction_action", {
    m = {},

    function create()
    {
        this.m.ID = "pale_crusader_build_camp_action";
        this.m.Cooldown = 5.0 * ::World.getTime().SecondsPerDay;
        this.m.IsRunOnNewCampaign = false;
        this.faction_action.create();
    }

    function onUpdate( _faction )
    {
        if (!::PaleSovereign.isCrusadersEnabled())
            return;
        local caps = ::PaleSovereign.crusaderCampCaps();
        local counts = ::PaleSovereign.countCrusaderCamps(_faction);
        if (counts.Total >= caps.MaxTotal)
            return;
        if (!::PaleSovereign.isCrusaderCampCooldownReady())
            return;
        this.m.Score = 10;
    }

    function onClear()
    {
    }

    function onExecute( _faction )
    {
        local camp = ::PaleSovereign.spawnNextCrusaderCamp(_faction, false);
        if (camp != null)
        {
            local cdDays = ::PaleSovereign.crusaderCampBuildCooldownDays();
            ::PaleSovereign.setCrusaderCampCooldown(cdDays);
            this.m.Cooldown = cdDays * ::World.getTime().SecondsPerDay;
        }
    }
});
