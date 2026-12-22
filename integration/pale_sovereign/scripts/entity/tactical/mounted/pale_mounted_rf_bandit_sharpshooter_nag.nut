// Mounted enemy candidate subclass: rf_bandit_sharpshooter (nag).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rf_bandit_sharpshooter_nag <- ::inherit("scripts/entity/tactical/enemies/rf_bandit_sharpshooter", {
    m = {
        PaleMountCandidateUnit = "rf_bandit_sharpshooter",
        PaleMountCandidateMount = "nag"
    },
    function create()
    {
        this.rf_bandit_sharpshooter.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rf_bandit_sharpshooter", "nag");
    }
});
