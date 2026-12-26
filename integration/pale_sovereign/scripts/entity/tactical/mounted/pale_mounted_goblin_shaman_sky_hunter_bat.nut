// Mounted enemy candidate subclass: goblin_shaman (sky_hunter_bat).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_goblin_shaman_sky_hunter_bat <- ::inherit("scripts/entity/tactical/enemies/goblin_shaman", {
    m = {
        PaleMountCandidateUnit = "goblin_shaman",
        PaleMountCandidateMount = "sky_hunter_bat"
    },
    function create()
    {
        this.goblin_shaman.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "goblin_shaman", "sky_hunter_bat");
    }
});
