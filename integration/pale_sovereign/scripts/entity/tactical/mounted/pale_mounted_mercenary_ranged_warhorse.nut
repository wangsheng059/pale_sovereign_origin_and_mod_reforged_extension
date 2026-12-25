// Mounted enemy candidate subclass: mercenary_ranged (warhorse).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_mercenary_ranged_warhorse <- ::inherit("scripts/entity/tactical/humans/mercenary_ranged", {
    m = {
        PaleMountCandidateUnit = "mercenary_ranged",
        PaleMountCandidateMount = "warhorse"
    },
    function create()
    {
        this.mercenary_ranged.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "mercenary_ranged", "warhorse");
    }
});
