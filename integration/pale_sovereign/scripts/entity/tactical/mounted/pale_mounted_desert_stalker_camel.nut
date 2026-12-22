// Mounted enemy candidate subclass: desert_stalker (camel).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_desert_stalker_camel <- ::inherit("scripts/entity/tactical/humans/desert_stalker", {
    m = {
        PaleMountCandidateUnit = "desert_stalker",
        PaleMountCandidateMount = "camel"
    },
    function create()
    {
        this.desert_stalker.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "desert_stalker", "camel");
    }
});
