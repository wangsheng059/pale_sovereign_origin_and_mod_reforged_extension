// Necropolis Knight Tier-3 Skeleton cavalry background (Champion route exclusive).
// Guarantees the Horsemanship special perk group.
this.pale_necropolis_knight_background <- ::inherit("pale_sovereign/classes/pale_tier_background", {
    m = { PaleBranch = "necropolis_knight" },

    function getPerkGroupMultiplier( _groupID, _tree )
    {
        if (_groupID == ::PaleSovereign.Mounts.PerkGroupID)
            return -1;
        return this.pale_tier_background.getPerkGroupMultiplier(_groupID, _tree);
    }
});
