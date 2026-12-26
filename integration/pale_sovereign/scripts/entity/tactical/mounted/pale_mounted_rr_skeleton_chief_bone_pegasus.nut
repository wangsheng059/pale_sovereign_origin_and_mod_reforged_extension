// Mounted enemy candidate subclass: rr_skeleton_chief (bone_pegasus).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rr_skeleton_chief_bone_pegasus <- ::inherit("scripts/entity/tactical/enemies/rr_skeleton_chief", {
    m = {
        PaleMountCandidateUnit = "rr_skeleton_chief",
        PaleMountCandidateMount = "bone_pegasus"
    },
    function create()
    {
        this.rr_skeleton_chief.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rr_skeleton_chief", "bone_pegasus");
    }
});
