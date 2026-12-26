// Mounted enemy candidate subclass: rf_fencer (pegasus).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rf_fencer_pegasus <- ::inherit("scripts/entity/tactical/humans/rf_fencer", {
    m = {
        PaleMountCandidateUnit = "rf_fencer",
        PaleMountCandidateMount = "pegasus"
    },
    function create()
    {
        this.rf_fencer.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rf_fencer", "pegasus");
    }
});
