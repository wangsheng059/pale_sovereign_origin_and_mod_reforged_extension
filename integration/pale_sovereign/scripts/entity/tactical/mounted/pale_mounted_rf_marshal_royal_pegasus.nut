// Mounted enemy candidate subclass: rf_marshal (royal_pegasus).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rf_marshal_royal_pegasus <- ::inherit("scripts/entity/tactical/humans/rf_marshal", {
    m = {
        PaleMountCandidateUnit = "rf_marshal",
        PaleMountCandidateMount = "royal_pegasus"
    },
    function create()
    {
        this.rf_marshal.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rf_marshal", "royal_pegasus");
    }
});
