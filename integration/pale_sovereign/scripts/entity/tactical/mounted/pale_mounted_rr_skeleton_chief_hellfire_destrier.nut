// Mounted enemy candidate subclass: rr_skeleton_chief (hellfire_destrier).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rr_skeleton_chief_hellfire_destrier <- ::inherit("scripts/entity/tactical/enemies/rr_skeleton_chief", {
    m = {
        PaleMountCandidateUnit = "rr_skeleton_chief",
        PaleMountCandidateMount = "hellfire_destrier"
    },
    function create()
    {
        this.rr_skeleton_chief.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rr_skeleton_chief", "hellfire_destrier");
    }
});
