// Mounted enemy candidate subclass: goblin_ambusher (dire_mount_wolf).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_goblin_ambusher_dire_mount_wolf <- ::inherit("scripts/entity/tactical/enemies/goblin_ambusher", {
    m = {
        PaleMountCandidateUnit = "goblin_ambusher",
        PaleMountCandidateMount = "dire_mount_wolf"
    },
    function create()
    {
        this.goblin_ambusher.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "goblin_ambusher", "dire_mount_wolf");
    }
});
