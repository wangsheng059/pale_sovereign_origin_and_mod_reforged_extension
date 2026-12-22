// Spectral Knight Tier-3 Ghost background (Champion route exclusive).
// Guarantees the Horsemanship special perk group and uses a verified placeholder icon
// until dedicated Spectral Knight background art is produced.
this.pale_spectral_knight_background <- ::inherit("pale_sovereign/classes/pale_tier_background", {
    m = { PaleBranch = "spectral_knight" },

    function create()
    {
        this.pale_tier_background.create();
        this.m.Icon = "ui/backgrounds/pale_spectral_knight.png";
    }

    function getPerkGroupMultiplier( _groupID, _tree )
    {
        if (_groupID == ::PaleSovereign.Mounts.PerkGroupID)
            return -1;
        return this.pale_tier_background.getPerkGroupMultiplier(_groupID, _tree);
    }
});
