// Mounted enemy candidate subclass: rr_skeleton_warrior (bone_warhorse).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rr_skeleton_warrior_bone_warhorse <- ::inherit("scripts/entity/tactical/enemies/rr_skeleton_warrior", {
    m = {
        PaleMountCandidateUnit = "rr_skeleton_warrior",
        PaleMountCandidateMount = "bone_warhorse"
    },
    function create()
    {
        this.rr_skeleton_warrior.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rr_skeleton_warrior", "bone_warhorse");
    }
});
