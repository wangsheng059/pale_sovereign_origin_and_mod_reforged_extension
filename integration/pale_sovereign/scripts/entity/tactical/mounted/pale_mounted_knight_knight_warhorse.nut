// Mounted enemy candidate subclass: knight (knight_warhorse).
// Only registers mount candidate metadata; mounting activates only after final equipment and champion promotion.
this.pale_mounted_knight_knight_warhorse <- ::inherit("scripts/entity/tactical/humans/knight", {
    m = {
        PaleMountCandidateUnit = "knight",
        PaleMountCandidateMount = "knight_warhorse"
    },
    function create()
    {
        this.knight.create();
        if ("PaleSovereign" in ::getroottable() && "Mounts" in ::PaleSovereign && "Enemies" in ::PaleSovereign.Mounts)
            ::PaleSovereign.Mounts.Enemies.registerCandidate(this, "knight", "knight_warhorse");
    }
});
