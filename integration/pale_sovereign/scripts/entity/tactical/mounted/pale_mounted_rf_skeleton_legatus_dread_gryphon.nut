// Mounted enemy candidate subclass: rf_skeleton_legatus (dread_gryphon).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rf_skeleton_legatus_dread_gryphon <- ::inherit("scripts/entity/tactical/enemies/rf_skeleton_legatus", {
    m = {
        PaleMountCandidateUnit = "rf_skeleton_legatus",
        PaleMountCandidateMount = "dread_gryphon"
    },
    function create()
    {
        this.rf_skeleton_legatus.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rf_skeleton_legatus", "dread_gryphon");
    }
});
