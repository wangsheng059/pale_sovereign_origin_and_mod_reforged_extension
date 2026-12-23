// Headless Rider Tier-3 Zombie cavalry background (Champion route exclusive).
// Guarantees the Horsemanship special perk group and flags the unit as headless.
this.pale_headless_rider_background <- ::inherit("pale_sovereign/classes/pale_tier_background", {
    m = { PaleBranch = "headless_rider" },

    function onAdded()
    {
        this.pale_tier_background.onAdded();
        local c = this.getContainer();
        if (c != null && !::MSU.isNull(c))
        {
            local actor = c.getActor();
            if (actor != null && !::MSU.isNull(actor))
                actor.getFlags().set("PaleHeadless", true);
        }
    }

    function getPerkGroupMultiplier( _groupID, _tree )
    {
        if (_groupID == ::PaleSovereign.Mounts.PerkGroupID)
            return -1;
        return this.pale_tier_background.getPerkGroupMultiplier(_groupID, _tree);
    }
});
