// Mounted enemy candidate subclass: zombie_yeoman (bone_warhorse).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_zombie_yeoman_bone_warhorse <- ::inherit("scripts/entity/tactical/enemies/zombie_yeoman", {
    m = {
        PaleMountCandidateUnit = "zombie_yeoman",
        PaleMountCandidateMount = "bone_warhorse"
    },
    function create()
    {
        this.zombie_yeoman.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "zombie_yeoman", "bone_warhorse");
    }
});
