// Mounted enemy candidate subclass: rr_skeleton_executioner (bone_warhorse).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rr_skeleton_executioner_bone_warhorse <- ::inherit("scripts/entity/tactical/enemies/rr_skeleton_executioner", {
    m = {
        PaleMountCandidateUnit = "rr_skeleton_executioner",
        PaleMountCandidateMount = "bone_warhorse"
    },
    function create()
    {
        this.rr_skeleton_executioner.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rr_skeleton_executioner", "bone_warhorse");
    }
});
