// Mounted enemy candidate subclass: rr_skeleton_skullwarrior (gilded_necroserpent).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_rr_skeleton_skullwarrior_gilded_necroserpent <- ::inherit("scripts/entity/tactical/enemies/rr_skeleton_skullwarrior", {
    m = {
        PaleMountCandidateUnit = "rr_skeleton_skullwarrior",
        PaleMountCandidateMount = "gilded_necroserpent"
    },
    function create()
    {
        this.rr_skeleton_skullwarrior.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "rr_skeleton_skullwarrior", "gilded_necroserpent");
    }
});
