// Mounted enemy candidate subclass: rf_skeleton_centurion (bone_pegasus).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rf_skeleton_centurion_bone_pegasus <- ::inherit("scripts/entity/tactical/enemies/rf_skeleton_centurion", {
    m = {
        PaleMountCandidateUnit = "rf_skeleton_centurion",
        PaleMountCandidateMount = "bone_pegasus"
    },
    function create()
    {
        this.rf_skeleton_centurion.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rf_skeleton_centurion", "bone_pegasus");
    }
});
