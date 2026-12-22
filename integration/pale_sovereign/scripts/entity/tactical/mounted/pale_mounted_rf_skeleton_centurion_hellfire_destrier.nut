// Mounted enemy candidate subclass: rf_skeleton_centurion (hellfire_destrier).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rf_skeleton_centurion_hellfire_destrier <- ::inherit("scripts/entity/tactical/enemies/rf_skeleton_centurion", {
    m = {
        PaleMountCandidateUnit = "rf_skeleton_centurion",
        PaleMountCandidateMount = "hellfire_destrier"
    },
    function create()
    {
        this.rf_skeleton_centurion.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rf_skeleton_centurion", "hellfire_destrier");
    }
});
