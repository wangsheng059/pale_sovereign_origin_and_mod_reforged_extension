// Mounted enemy candidate subclass: goblin_fighter (tamed_direwolf).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_goblin_fighter_tamed_direwolf <- ::inherit("scripts/entity/tactical/enemies/goblin_fighter", {
    m = {
        PaleMountCandidateUnit = "goblin_fighter",
        PaleMountCandidateMount = "tamed_direwolf"
    },
    function create()
    {
        this.goblin_fighter.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "goblin_fighter", "tamed_direwolf");
    }
});
