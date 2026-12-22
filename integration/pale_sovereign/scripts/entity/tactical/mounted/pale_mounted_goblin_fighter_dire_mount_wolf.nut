// Mounted enemy candidate subclass: goblin_fighter (dire_mount_wolf).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_goblin_fighter_dire_mount_wolf <- ::inherit("scripts/entity/tactical/enemies/goblin_fighter", {
    m = {
        PaleMountCandidateUnit = "goblin_fighter",
        PaleMountCandidateMount = "dire_mount_wolf"
    },
    function create()
    {
        this.goblin_fighter.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "goblin_fighter", "dire_mount_wolf");
    }
});
