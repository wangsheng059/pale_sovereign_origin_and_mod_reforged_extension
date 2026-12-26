// Mounted enemy candidate subclass: desert_stalker (golden_eagle).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_desert_stalker_golden_eagle <- ::inherit("scripts/entity/tactical/humans/desert_stalker", {
    m = {
        PaleMountCandidateUnit = "desert_stalker",
        PaleMountCandidateMount = "golden_eagle"
    },
    function create()
    {
        this.desert_stalker.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "desert_stalker", "golden_eagle");
    }
});
