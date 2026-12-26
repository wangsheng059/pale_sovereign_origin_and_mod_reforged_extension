// Mounted enemy candidate subclass: rf_marshal (tamed_gryphon).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rf_marshal_tamed_gryphon <- ::inherit("scripts/entity/tactical/humans/rf_marshal", {
    m = {
        PaleMountCandidateUnit = "rf_marshal",
        PaleMountCandidateMount = "tamed_gryphon"
    },
    function create()
    {
        this.rf_marshal.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rf_marshal", "tamed_gryphon");
    }
});
