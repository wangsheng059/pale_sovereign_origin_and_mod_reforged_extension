// Mounted enemy candidate subclass: rr_skeleton_archer (ash_vulture).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rr_skeleton_archer_ash_vulture <- ::inherit("scripts/entity/tactical/enemies/rr_skeleton_archer", {
    m = {
        PaleMountCandidateUnit = "rr_skeleton_archer",
        PaleMountCandidateMount = "ash_vulture"
    },
    function create()
    {
        this.rr_skeleton_archer.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rr_skeleton_archer", "ash_vulture");
    }
});
