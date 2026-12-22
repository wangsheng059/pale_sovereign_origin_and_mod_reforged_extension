// Mounted enemy candidate subclass: goblin_ambusher (venomfang_spider).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_goblin_ambusher_venomfang_spider <- ::inherit("scripts/entity/tactical/enemies/goblin_ambusher", {
    m = {
        PaleMountCandidateUnit = "goblin_ambusher",
        PaleMountCandidateMount = "venomfang_spider"
    },
    function create()
    {
        this.goblin_ambusher.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "goblin_ambusher", "venomfang_spider");
    }
});
