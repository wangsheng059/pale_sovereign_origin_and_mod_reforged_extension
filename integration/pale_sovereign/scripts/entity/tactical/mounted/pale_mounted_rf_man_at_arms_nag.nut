// Mounted enemy candidate subclass: rf_man_at_arms (nag).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rf_man_at_arms_nag <- ::inherit("scripts/entity/tactical/humans/rf_man_at_arms", {
    m = {
        PaleMountCandidateUnit = "rf_man_at_arms",
        PaleMountCandidateMount = "nag"
    },
    function create()
    {
        this.rf_man_at_arms.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rf_man_at_arms", "nag");
    }
});
