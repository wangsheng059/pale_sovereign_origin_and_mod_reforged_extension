// Mounted enemy candidate subclass: master_archer (knight_warhorse).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_master_archer_knight_warhorse <- ::inherit("scripts/entity/tactical/humans/master_archer", {
    m = {
        PaleMountCandidateUnit = "master_archer",
        PaleMountCandidateMount = "knight_warhorse"
    },
    function create()
    {
        this.master_archer.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "master_archer", "knight_warhorse");
    }
});
