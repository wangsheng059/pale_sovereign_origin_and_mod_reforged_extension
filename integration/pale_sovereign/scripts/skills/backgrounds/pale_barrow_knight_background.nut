this.pale_barrow_knight_background <- ::inherit("pale_sovereign/classes/pale_tier_background", {
    m = { PaleBranch = "barrow_knight" },

    function getPerkGroupMultiplier( _groupID, _tree )
    {
        if (_groupID == ::PaleSovereign.Mounts.PerkGroupID)
            return -1;
        return this.pale_tier_background.getPerkGroupMultiplier(_groupID, _tree);
    }
});
