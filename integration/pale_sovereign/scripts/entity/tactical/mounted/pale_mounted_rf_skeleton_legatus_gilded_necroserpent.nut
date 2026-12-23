// Mounted enemy candidate subclass: rf_skeleton_legatus (gilded_necroserpent).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rf_skeleton_legatus_gilded_necroserpent <- ::inherit("scripts/entity/tactical/enemies/rf_skeleton_legatus", {
    m = {
        PaleMountCandidateUnit = "rf_skeleton_legatus",
        PaleMountCandidateMount = "gilded_necroserpent"
    },
    function create()
    {
        this.rf_skeleton_legatus.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rf_skeleton_legatus", "gilded_necroserpent");
    }
});
