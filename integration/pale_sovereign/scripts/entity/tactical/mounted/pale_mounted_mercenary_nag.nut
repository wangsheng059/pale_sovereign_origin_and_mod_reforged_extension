// Mounted enemy candidate subclass: mercenary (nag).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_mercenary_nag <- ::inherit("scripts/entity/tactical/humans/mercenary", {
    m = {
        PaleMountCandidateUnit = "mercenary",
        PaleMountCandidateMount = "nag"
    },
    function create()
    {
        this.mercenary.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "mercenary", "nag");
    }
});
