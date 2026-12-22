// Mounted enemy candidate subclass: goblin_shaman (venomfang_spider).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_goblin_shaman_venomfang_spider <- ::inherit("scripts/entity/tactical/enemies/goblin_shaman", {
    m = {
        PaleMountCandidateUnit = "goblin_shaman",
        PaleMountCandidateMount = "venomfang_spider"
    },
    function create()
    {
        this.goblin_shaman.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "goblin_shaman", "venomfang_spider");
    }
});
