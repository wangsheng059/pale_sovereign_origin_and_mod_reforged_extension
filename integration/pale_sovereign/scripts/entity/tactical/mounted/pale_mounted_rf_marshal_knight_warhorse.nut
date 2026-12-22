// Mounted enemy candidate subclass: rf_marshal (knight_warhorse).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rf_marshal_knight_warhorse <- ::inherit("scripts/entity/tactical/humans/rf_marshal", {
    m = {
        PaleMountCandidateUnit = "rf_marshal",
        PaleMountCandidateMount = "knight_warhorse"
    },
    function create()
    {
        this.rf_marshal.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rf_marshal", "knight_warhorse");
    }
});
