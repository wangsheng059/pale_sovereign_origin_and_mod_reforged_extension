// Mounted enemy candidate subclass: zombie_knight (rotten_warhorse).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_zombie_knight_rotten_warhorse <- ::inherit("scripts/entity/tactical/enemies/zombie_knight", {
    m = {
        PaleMountCandidateUnit = "zombie_knight",
        PaleMountCandidateMount = "rotten_warhorse"
    },
    function create()
    {
        this.zombie_knight.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "zombie_knight", "rotten_warhorse");
    }
});
