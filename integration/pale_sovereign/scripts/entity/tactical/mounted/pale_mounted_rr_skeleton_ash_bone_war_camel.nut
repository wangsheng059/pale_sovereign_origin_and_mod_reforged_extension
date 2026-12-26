// Mounted enemy candidate subclass: rr_skeleton_ash (bone_war_camel).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rr_skeleton_ash_bone_war_camel <- ::inherit("scripts/entity/tactical/enemies/rr_skeleton_ash", {
    m = {
        PaleMountCandidateUnit = "rr_skeleton_ash",
        PaleMountCandidateMount = "bone_war_camel"
    },
    function create()
    {
        this.rr_skeleton_ash.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rr_skeleton_ash", "bone_war_camel");
    }
});
