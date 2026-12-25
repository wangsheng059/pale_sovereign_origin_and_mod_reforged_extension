// Mounted enemy candidate subclass: mercenary (warhorse).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_mercenary_warhorse <- ::inherit("scripts/entity/tactical/humans/mercenary", {
    m = {
        PaleMountCandidateUnit = "mercenary",
        PaleMountCandidateMount = "warhorse"
    },
    function create()
    {
        this.mercenary.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "mercenary", "warhorse");
    }
});
