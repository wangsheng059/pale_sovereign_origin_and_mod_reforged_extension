// Mounted enemy candidate subclass: rf_bandit_baron (nag).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rf_bandit_baron_nag <- ::inherit("scripts/entity/tactical/enemies/rf_bandit_baron", {
    m = {
        PaleMountCandidateUnit = "rf_bandit_baron",
        PaleMountCandidateMount = "nag"
    },
    function create()
    {
        this.rf_bandit_baron.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rf_bandit_baron", "nag");
    }
});
